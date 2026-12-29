import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../config.dart';

/// How the phone signs in with a provider.
enum SignInMethod {
  /// Google's own account picker, which hands back an ID token.
  googleNative,

  /// The phone's secure browser sheet, which shares its browser's sign-ins.
  systemBrowser,
}

/// Google's client IDs. Neither is secret.
@immutable
class GoogleClientIds {
  const GoogleClientIds({required this.web, required this.ios});

  /// The web client on Clerk's Google connection. Clerk only accepts ID tokens
  /// issued for it, and publishes it to the app.
  final String web;

  /// This app's iOS client.
  final String ios;
}

/// Picks the method for [strategy]. Google needs its web client ID everywhere,
/// and its own client ID on iOS; without them it uses the browser sheet.
SignInMethod signInMethod(
  clerk.Strategy strategy, {
  required TargetPlatform platform,
  required GoogleClientIds google,
}) {
  if (strategy != clerk.Strategy.oauthGoogle || google.web.isEmpty) {
    return SignInMethod.systemBrowser;
  }
  return switch (platform) {
    TargetPlatform.android => SignInMethod.googleNative,
    TargetPlatform.iOS when google.ios.isNotEmpty => SignInMethod.googleNative,
    _ => SignInMethod.systemBrowser,
  };
}

/// What came back from Google's account picker.
sealed class GoogleResult {
  const GoogleResult();
}

class GoogleToken extends GoogleResult {
  const GoogleToken(this.idToken);
  final String idToken;
}

/// The user closed the picker.
class GoogleCanceled extends GoogleResult {
  const GoogleCanceled();
}

/// The picker can't run here, such as a phone without Google Play services.
class GoogleUnavailable extends GoogleResult {
  const GoogleUnavailable();
}

/// The phone's own sign-in screens: Google's picker and the browser sheet.
class NativeSignIn {
  /// Where the browser sheet returns to. Clerk must allow this exact URL, and
  /// AndroidManifest.xml registers its scheme.
  static final Uri redirect = Uri.parse('com.oaiq://callback');

  bool _googleStarted = false;

  SignInMethod methodFor(clerk.Strategy strategy, {required String webId}) =>
      signInMethod(
        strategy,
        platform: defaultTargetPlatform,
        google: _ids(webId),
      );

  GoogleClientIds _ids(String webId) =>
      GoogleClientIds(web: webId, ios: AppConfig.googleIosClientId);

  /// Shows Google's account picker and returns an ID token for Clerk.
  Future<GoogleResult> google({required String webId}) async {
    try {
      await _startGoogle(_ids(webId));
      final account = await GoogleSignIn.instance.authenticate();
      final token = account.authentication.idToken;
      return token == null || token.isEmpty
          ? const GoogleUnavailable()
          : GoogleToken(token);
    } on GoogleSignInException catch (error) {
      debugPrint('NativeSignIn: Google ${error.code}: ${error.description}');
      return error.code == GoogleSignInExceptionCode.canceled
          ? const GoogleCanceled()
          : const GoogleUnavailable();
    } on PlatformException catch (error) {
      debugPrint('NativeSignIn: Google ${error.code}: ${error.message}');
      return const GoogleUnavailable();
    }
  }

  /// Opens [url] in the browser sheet and returns the URL it came back with,
  /// or null if the user closed it.
  Future<Uri?> browser(Uri url) async {
    try {
      final result = await FlutterWebAuth2.authenticate(
        url: url.toString(),
        callbackUrlScheme: redirect.scheme,
      );
      return Uri.parse(result);
    } on PlatformException catch (error) {
      if (error.code == 'CANCELED') return null;
      rethrow;
    }
  }

  /// Forgets the Google account picked in this app. Failing is harmless: the
  /// Clerk session ends either way.
  Future<void> signOut({required String webId}) async {
    final method = methodFor(clerk.Strategy.oauthGoogle, webId: webId);
    if (method != SignInMethod.googleNative) return;
    try {
      await _startGoogle(_ids(webId));
      await GoogleSignIn.instance.signOut();
    } on Exception catch (error) {
      debugPrint('NativeSignIn: Google sign-out: $error');
    }
  }

  /// Google's plugin must start exactly once.
  Future<void> _startGoogle(GoogleClientIds ids) async {
    if (_googleStarted) return;
    await GoogleSignIn.instance.initialize(
      clientId: defaultTargetPlatform == TargetPlatform.iOS ? ids.ios : null,
      serverClientId: ids.web,
    );
    _googleStarted = true;
  }
}
