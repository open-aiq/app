import 'dart:convert';

import 'package:app/features/auth/auth_state.dart';
import 'package:app/features/auth/native_sign_in.dart';
import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const _google = clerk.Strategy.oauthGoogle;
const _github = clerk.Strategy.oauthGithub;

/// Stands in for the phone's sign-in screens.
class _FakeNative extends NativeSignIn {
  SignInMethod method = SignInMethod.googleNative;
  GoogleResult result = const GoogleToken('google-id-token');
  Uri? comesBackWith;
  Object? browserError;
  final opened = <Uri>[];
  bool signedOut = false;

  @override
  SignInMethod methodFor(clerk.Strategy strategy, {required String webId}) =>
      strategy == _google ? method : SignInMethod.systemBrowser;

  @override
  Future<GoogleResult> google({required String webId}) async => result;

  @override
  Future<Uri?> browser(Uri url) async {
    opened.add(url);
    if (browserError case final error?) throw error;
    return comesBackWith;
  }

  @override
  Future<void> signOut({required String webId}) async => signedOut = true;
}

typedef _Reply = ({int status, Map<String, dynamic> body});

/// Answers Clerk's API from [replies], keyed by "METHOD /path".
class _FakeClerk implements clerk.HttpService {
  final replies = <String, _Reply>{};
  _Reply other = _client();
  final calls = <({String route, Map<String, dynamic> params})>[];

  Iterable<Map<String, dynamic>> sent(String route) =>
      calls.where((c) => c.route == route).map((c) => c.params);

  @override
  Future<void> initialize() async {}

  @override
  void terminate() {}

  @override
  Future<bool> ping(Uri uri, {required Duration timeout}) async => true;

  @override
  Future<http.Response> send(
    clerk.HttpMethod method,
    Uri uri, {
    Map<String, String>? headers,
    Map<String, dynamic>? params,
    String? body,
  }) async {
    // Clerk sends some reads as POST with `_method` in the query.
    final verb = uri.queryParameters['_method'] ?? '$method';
    final route = '$verb ${uri.path.replaceFirst('/v1', '')}';
    calls.add((route: route, params: params ?? const {}));
    final reply = replies[route] ?? other;
    return http.Response(
      jsonEncode(reply.body),
      reply.status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  @override
  Future<http.Response> sendByteStream(
    clerk.HttpMethod method,
    Uri uri,
    http.ByteStream byteStream,
    int length,
    Map<String, String> headers,
  ) => throw UnimplementedError();
}

/// Each reply is newer than the last; a refresh ignores any that isn't.
int _clock = DateTime.now().millisecondsSinceEpoch;

_Reply _client({
  Map<String, dynamic>? signIn,
  Map<String, dynamic>? signUp,
  Map<String, dynamic>? session,
}) {
  final now = _clock += 1000;
  return (
    status: 200,
    body: {
      'response': {
        'object': 'client',
        'id': 'client_1',
        'sessions': [?session],
        'last_active_session_id': session?['id'],
        'sign_in': signIn,
        'sign_up': signUp,
        'created_at': now,
        'updated_at': now,
      },
    },
  );
}

_Reply _error(String code, String message) => (
  status: 422,
  body: {
    'errors': [
      {'code': code, 'message': message, 'long_message': message},
    ],
  },
);

Map<String, dynamic> _signIn(String status, {String? url}) => {
  'object': 'sign_in',
  'id': 'sia_1',
  'status': 'needs_identifier',
  'supported_first_factors': <dynamic>[],
  'supported_second_factors': <dynamic>[],
  'first_factor_verification': {
    'status': status,
    'strategy': 'oauth_github',
    'external_verification_redirect_url': url,
    'attempts': null,
    'expire_at': DateTime.now()
        .add(const Duration(minutes: 5))
        .millisecondsSinceEpoch,
  },
  'abandon_at': DateTime.now()
      .add(const Duration(hours: 1))
      .millisecondsSinceEpoch,
};

/// A signed-in session whose GitHub account has this verification [status].
Map<String, dynamic> _session({String? status, String? url}) {
  final now = DateTime.now();
  final soon = now.add(const Duration(hours: 1)).millisecondsSinceEpoch;
  final at = now.millisecondsSinceEpoch;
  return {
    'id': 'sess_1',
    'status': 'active',
    'last_active_at': at,
    'expire_at': soon,
    'abandon_at': soon,
    'public_user_data': {'identifier': 'user@example.test'},
    'user': {
      'id': 'user_1',
      'create_organization_enabled': false,
      'last_sign_in_at': at,
      'updated_at': at,
      'created_at': at,
      'last_active_at': at,
      'external_accounts': [
        if (status != null)
          {
            'id': 'eac_1',
            'provider': 'oauth_github',
            'provider_user_id': '1',
            'approved_scopes': '',
            'email_address': 'user@example.test',
            'updated_at': at,
            'created_at': at,
            'verification': {
              'status': status,
              'strategy': 'oauth_github',
              'external_verification_redirect_url': url,
              'expire_at': soon,
            },
          },
      ],
    },
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const signIns = 'POST /client/sign_ins';
  const signUps = 'POST /client/sign_ups';
  const providerUrl = 'https://github.test/login';

  late _FakeNative native;
  late _FakeClerk api;
  late AuthState auth;
  late List<clerk.ClerkError> errors;

  setUp(() async {
    native = _FakeNative();
    api = _FakeClerk();
    auth = await AuthState.create(
      publishableKey: 'pk_test_${base64Encode(utf8.encode('clerk.test\$'))}',
      persistor: clerk.Persistor.none,
      httpService: api,
      native: native,
    );
    errors = [];
    auth.errorStream.listen(errors.add);
    api.calls.clear();
  });

  tearDown(() => auth.terminate());

  /// The error stream delivers asynchronously.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  group('Google picker', () {
    test('sends its ID token to Clerk', () async {
      expect(await auth.ssoSignIn(_google), isTrue);

      final sent = api.sent(signIns).single;
      expect('${sent['strategy']}', 'google_one_tap');
      expect(sent['token'], 'google-id-token');
      expect(native.opened, isEmpty);
    });

    test('signs up someone Clerk has not seen', () async {
      api.replies[signIns] = _error('external_account_not_found', 'No account');

      await auth.ssoSignIn(_google);
      await settle();

      expect(api.sent(signUps).single['token'], 'google-id-token');
      expect(errors, isEmpty);
    });

    test('reports a token Clerk refuses', () async {
      api.replies[signIns] = _error('authorization_invalid', 'Not allowed');

      await auth.ssoSignIn(_google);
      await settle();

      expect(errors, hasLength(1));
      expect(authErrorMessage(errors.single), contains('Not allowed'));
    });

    test('closing it does nothing', () async {
      native.result = const GoogleCanceled();

      expect(await auth.ssoSignIn(_google), isFalse);
      await settle();

      expect(api.sent(signIns), isEmpty);
      expect(native.opened, isEmpty);
      expect(errors, isEmpty);
    });

    test('falls back to the browser sheet when it cannot run', () async {
      native.result = const GoogleUnavailable();
      api.replies[signIns] = _client(
        signIn: _signIn('unverified', url: providerUrl),
      );

      await auth.ssoSignIn(_google);

      expect(native.opened, [Uri.parse(providerUrl)]);
    });
  });

  group('browser sheet', () {
    setUp(() {
      api.replies[signIns] = _client(
        signIn: _signIn('unverified', url: providerUrl),
      );
    });

    test('opens the provider and returns to this app', () async {
      await auth.ssoSignIn(_github);

      expect(api.sent(signIns).first['redirect_url'], 'com.oaiq://callback');
      expect(native.opened, [Uri.parse(providerUrl)]);
    });

    test('closing it does nothing', () async {
      expect(await auth.ssoSignIn(_github), isFalse);
      await settle();

      expect(api.sent(signUps), isEmpty);
      expect(errors, isEmpty);
    });

    test('says so when it cannot open', () async {
      native.browserError = PlatformException(code: 'NO_BROWSER');

      expect(await auth.ssoSignIn(_github), isFalse);
      await settle();

      expect(
        authErrorMessage(errors.single),
        'Couldn’t open the sign-in page. Try again.',
      );
    });

    // The refresh used to be skipped, so new users never got an account.
    test('turns a new user into a sign-up', () async {
      native.comesBackWith = NativeSignIn.redirect;
      api.replies['GET /client'] = _client(signIn: _signIn('transferable'));

      expect(await auth.ssoSignIn(_github), isTrue);
      await settle();

      expect('${api.sent(signUps).single['transfer']}', 'true');
      expect(errors, isEmpty);
    });
  });

  group('connecting an account', () {
    setUp(() async {
      api.other = _client(session: _session());
      await auth.refreshClient();
      expect(auth.isSignedIn, isTrue);
      api.replies['POST /me/external_accounts'] = _client(
        session: _session(status: 'unverified', url: providerUrl),
      );
    });

    test('shows it as connected straight away', () async {
      native.comesBackWith = NativeSignIn.redirect;
      api.replies['GET /client'] = _client(
        session: _session(status: 'verified'),
      );

      await auth.ssoConnect(_github);
      await settle();

      expect(native.opened, [Uri.parse(providerUrl)]);
      expect(auth.user?.externalAccounts?.single.isVerified, isTrue);
      expect(errors, isEmpty);
    });

    test('says so when the provider refused', () async {
      native.comesBackWith = NativeSignIn.redirect;
      api.replies['GET /client'] = _client(
        session: _session(status: 'unverified', url: providerUrl),
      );

      await auth.ssoConnect(_github);
      await settle();

      expect(
        authErrorMessage(errors.single),
        'That account wasn’t connected. Try again.',
      );
    });

    test('closing the sheet does nothing', () async {
      await auth.ssoConnect(_github);
      await settle();
      expect(errors, isEmpty);
    });
  });

  test('signing out forgets the Google account', () async {
    await auth.signOut();
    expect(native.signedOut, isTrue);
  });
}
