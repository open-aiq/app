import 'dart:async';

import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:material_ui/material_ui.dart';

import 'auth_state.dart';

/// Starts Clerk and provides the [AuthState] to everything below, rebuilding
/// dependants whenever it changes. Shows [loading] until Clerk is ready.
class AuthScope extends StatefulWidget {
  const AuthScope({
    super.key,
    required this.publishableKey,
    required this.loading,
    required this.child,
  });

  final String publishableKey;
  final Widget loading;
  final Widget child;

  /// The nearest [AuthState]; the caller rebuilds when it changes.
  static AuthState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_AuthScopeData>();
    assert(scope != null, 'No AuthScope above this widget');
    return scope!.notifier!;
  }

  @override
  State<AuthScope> createState() => _AuthScopeState();
}

class _AuthScopeState extends State<AuthScope> {
  AuthState? _auth;

  @override
  void initState() {
    super.initState();
    unawaited(
      AuthState.create(publishableKey: widget.publishableKey).then((auth) {
        if (mounted) {
          setState(() => _auth = auth);
        } else {
          auth.terminate();
        }
      }),
    );
  }

  @override
  void dispose() {
    _auth?.terminate();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = _auth;
    if (auth == null) return widget.loading;
    return _AuthScopeData(notifier: auth, child: widget.child);
  }
}

class _AuthScopeData extends InheritedNotifier<AuthState> {
  const _AuthScopeData({required super.notifier, required super.child});
}

/// Shows Clerk errors from [AuthState.errorStream] as snackbars. Needs a
/// [ScaffoldMessenger] above it (MaterialApp provides one).
class AuthErrorListener extends StatefulWidget {
  const AuthErrorListener({super.key, required this.child});

  final Widget child;

  @override
  State<AuthErrorListener> createState() => _AuthErrorListenerState();
}

class _AuthErrorListenerState extends State<AuthErrorListener> {
  AuthState? _auth;
  StreamSubscription<clerk.ClerkError>? _errors;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // This runs on every auth change; subscribe again only for a new state.
    final auth = AuthScope.of(context);
    if (identical(auth, _auth)) return;
    _auth = auth;
    _errors?.cancel();
    _errors = auth.errorStream.listen(_show);
  }

  void _show(clerk.ClerkError error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(authErrorMessage(error))));
  }

  @override
  void dispose() {
    _errors?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
