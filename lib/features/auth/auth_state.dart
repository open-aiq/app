import 'dart:async';

import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'secure_persistor.dart';
import 'sso_web_view.dart';

/// The signed-in state, on Clerk's plain-Dart client (`clerk_auth`).
///
/// The same Clerk accounts sign in to the web dashboard and the backend.
/// This replaces `clerk_flutter`, which the app only used for this state,
/// the GitHub/Google sign-in web view and an error snackbar, and which
/// pulled in Flutter's old Material library and a stack of unused packages.
///
/// Screens read it with `AuthScope.of(context)` and rebuild when it changes.
/// While something listens to [errorStream] (the app's `AuthErrorListener`),
/// Clerk errors go there instead of being thrown.
class AuthState extends clerk.Auth with ChangeNotifier {
  AuthState._(clerk.AuthConfig config) : super(config: config);

  /// Starts Clerk for [publishableKey], with the session kept in secure
  /// storage.
  static Future<AuthState> create({
    required String publishableKey,
    clerk.Persistor? persistor,
  }) async {
    final state = AuthState._(
      clerk.AuthConfig(
        publishableKey: publishableKey,
        persistor: persistor ?? SecurePersistor(),
      ),
    );
    await state.initialize();
    return state;
  }

  final _errors = StreamController<clerk.ClerkError>.broadcast();

  /// Clerk errors, while something listens; otherwise they're thrown.
  Stream<clerk.ClerkError> get errorStream => _errors.stream;

  /// Counts the [safelyCall]s in flight; updates wait until they're done.
  int _calls = 0;

  /// True while [refreshClient] runs, so a stale refresh can't overwrite a
  /// client that a sign-in step just wrote.
  bool _refreshing = false;

  @override
  void handleError(Object error) {
    if (!_errors.hasListener) return super.handleError(error);
    _errors.add(
      error is clerk.ClerkError ? error : clerk.ClerkError.external(error),
    );
  }

  @override
  void update() {
    if (_calls > 0) return;
    super.update();
    notifyListeners();
  }

  // Only screen refreshes: Clerk doesn't move `updated_at` forward as a
  // sign-in progresses, so checking every write would drop real progress.
  @override
  set client(clerk.Client newClient) {
    if (_refreshing) {
      final next = newClient.updatedAt.microsecondsSinceEpoch;
      final current = client.updatedAt.microsecondsSinceEpoch;
      if (next > 0 && current > 0 && next <= current) return;
    }
    super.client = newClient;
  }

  // Skip the background refresh while a sign-in step is running.
  @override
  Future<void> refreshClient() async {
    if (_calls > 0) return;
    _refreshing = true;
    try {
      await super.refreshClient();
    } finally {
      _refreshing = false;
    }
  }

  @override
  Future<void> signOut() async {
    // Forget the provider's sign-in too, so the next person on this phone
    // isn't signed straight back in to someone else's GitHub or Google.
    await WebViewCookieManager().clearCookies();
    await super.signOut();
  }

  @override
  void terminate() {
    dispose();
    super.terminate();
    _errors.close();
  }

  /// Runs a Clerk call, reporting a failure through [handleError] instead of
  /// throwing, and holds back updates until it's done.
  Future<T?> safelyCall<T>(Future<T> Function() fn) async {
    _calls++;
    try {
      return await fn();
    } on clerk.ClerkError catch (error) {
      handleError(error);
    } on Exception catch (error, stack) {
      debugPrint('AuthState: $error\n$stack');
      handleError(clerk.ClerkError.external(error));
    } finally {
      _calls--;
      if (_calls == 0) update();
    }
    return null;
  }

  /// Signs in with an OAuth provider (Google, GitHub, …) in an in-app web view.
  Future<void> ssoSignIn(BuildContext context, clerk.Strategy strategy) async {
    await safelyCall(() => oauthSignIn(strategy: strategy, redirect: null));
    final url =
        client.signIn?.firstFactorVerification?.externalVerificationRedirectUrl;
    if (url == null || !context.mounted) return;
    final redirect = await SsoWebView.open(context, strategy, Uri.parse(url));
    if (redirect == null) return;
    await safelyCall(() => _completeSso(Uri.parse(redirect)));
  }

  /// Connects an OAuth account to the signed-in user in an in-app web view.
  Future<void> ssoConnect(BuildContext context, clerk.Strategy strategy) async {
    final before = user?.externalAccounts?.toSet() ?? {};
    await safelyCall(() => oauthConnect(strategy: strategy, redirect: null));
    final pending = user?.externalAccounts?.firstWhereOrNull(
      (account) =>
          account.verification.strategy == strategy && !account.isVerified,
    );
    final url = pending?.verification.externalVerificationRedirectUrl;
    if (url == null || !context.mounted) return;
    final redirect = await SsoWebView.open(context, strategy, Uri.parse(url));
    if (redirect == null) return;
    await safelyCall(refreshClient);
    final after = user?.externalAccounts?.toSet() ?? {};
    if (after.difference(before).isEmpty) {
      handleError(
        clerk.ClerkError.clientAppError(
          message: 'That account wasn’t connected. Try again.',
        ),
      );
    }
  }

  /// Finishes an OAuth sign-in from the provider's redirect back to the app.
  Future<void> _completeSso(Uri redirect) async {
    final verification = signIn?.verification;
    if (verification == null || verification.status.isVerified) return;
    if (!verification.strategy.isSSO) return;
    if (redirect.queryParameters['rotating_token_nonce'] case final token?) {
      await completeOAuthSignIn(token: token);
    } else {
      // A new user: the sign-in becomes a sign-up.
      await refreshClient();
      await transfer();
    }
  }
}

/// A short, readable message for a Clerk error, for snackbars and dialogs.
String authErrorMessage(clerk.ClerkError error) {
  final text = switch (error.code) {
    clerk.ClerkErrorCode.serverErrorResponse => error.argument,
    // A network or platform failure; its text means nothing to a person.
    clerk.ClerkErrorCode.externalError => null,
    _ => error.toString(),
  };
  return text == null || text.isEmpty
      ? 'That didn’t go through. Check your connection and try again.'
      : text;
}
