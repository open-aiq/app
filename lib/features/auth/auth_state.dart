import 'dart:async';

import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';

import 'native_sign_in.dart';
import 'secure_persistor.dart';

/// The signed-in state, on Clerk's plain-Dart client (`clerk_auth`).
///
/// The same Clerk accounts sign in to the web dashboard and the backend.
/// This replaces `clerk_flutter`, which the app only used for this state,
/// a GitHub/Google sign-in web view and an error snackbar, and which
/// pulled in Flutter's old Material library and a stack of unused packages.
///
/// Screens read it with `AuthScope.of(context)` and rebuild when it changes.
/// While something listens to [errorStream] (the app's `AuthErrorListener`),
/// Clerk errors go there instead of being thrown.
class AuthState extends clerk.Auth with ChangeNotifier {
  AuthState._(clerk.AuthConfig config, this._native) : super(config: config);

  final NativeSignIn _native;

  /// Starts Clerk for [publishableKey], with the session kept in secure
  /// storage.
  static Future<AuthState> create({
    required String publishableKey,
    clerk.Persistor? persistor,
    @visibleForTesting clerk.HttpService? httpService,
    @visibleForTesting NativeSignIn? native,
  }) async {
    final state = AuthState._(
      clerk.AuthConfig(
        publishableKey: publishableKey,
        persistor: persistor ?? SecurePersistor(),
        httpService: httpService,
      ),
      native ?? NativeSignIn(),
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
    // Forget the Google account picked here too. A GitHub sign-in belongs
    // to the phone's browser, so it stays there.
    await _native.signOut(webId: _googleWebId);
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

  /// The Google web client ID on Clerk's Google connection; empty if unset.
  String get _googleWebId => env.display.googleOneTapClientId ?? '';

  /// Signs in with an OAuth provider: Google's account picker where the phone
  /// has one, otherwise the phone's browser sheet. Returns false if the user
  /// closed it or it couldn't open.
  Future<bool> ssoSignIn(clerk.Strategy strategy) async {
    final method = _native.methodFor(strategy, webId: _googleWebId);
    if (method == SignInMethod.googleNative) {
      switch (await _native.google(webId: _googleWebId)) {
        case GoogleToken(:final idToken):
          await safelyCall(
            () => idTokenSignIn(
              provider: clerk.IdTokenProvider.google,
              token: idToken,
            ),
          );
          return true;
        case GoogleCanceled():
          return false;
        case GoogleUnavailable():
          break; // The browser sheet still works.
      }
    }
    await safelyCall(
      () => oauthSignIn(strategy: strategy, redirect: NativeSignIn.redirect),
    );
    final url =
        client.signIn?.firstFactorVerification?.externalVerificationRedirectUrl;
    if (url == null) return false;
    final redirect = await _openBrowser(url);
    if (redirect == null) return false;
    await safelyCall(() => _completeSso(redirect));
    return true;
  }

  /// Connects an OAuth account to the signed-in user in the browser sheet.
  /// Clerk has no way to connect one from an ID token.
  Future<void> ssoConnect(clerk.Strategy strategy) async {
    await safelyCall(
      () => oauthConnect(strategy: strategy, redirect: NativeSignIn.redirect),
    );
    final pending = user?.externalAccounts?.firstWhereOrNull(
      (account) =>
          account.verification.strategy == strategy && !account.isVerified,
    );
    final url = pending?.verification.externalVerificationRedirectUrl;
    if (pending == null || url == null) return;
    if (await _openBrowser(url) == null) return;
    // super, because this class skips refreshes during a safelyCall.
    await safelyCall(() => super.refreshClient());
    final connected = user?.externalAccounts?.any(
      (account) => account.id == pending.id && account.isVerified,
    );
    if (connected != true) {
      handleError(
        clerk.ClerkError.clientAppError(
          message: 'That account wasn’t connected. Try again.',
        ),
      );
    }
  }

  /// Opens the browser sheet; null if it was closed or couldn't open.
  Future<Uri?> _openBrowser(String url) async {
    try {
      return await _native.browser(Uri.parse(url));
    } on Exception catch (error) {
      debugPrint('AuthState: browser sheet: $error');
      handleError(
        clerk.ClerkError.clientAppError(
          message: 'Couldn’t open the sign-in page. Try again.',
        ),
      );
      return null;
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
      // super, because this class skips refreshes during a safelyCall.
      await super.refreshClient();
    }
    // A new user: the sign-in becomes a sign-up. Otherwise this does nothing.
    await transfer();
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
