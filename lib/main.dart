import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:material_ui/material_ui.dart';

import 'api/api_client.dart';
import 'ble/connection_manager.dart';
import 'config.dart';
import 'features/account/account.dart';
import 'features/account/clerk_account_actions.dart';
import 'features/auth/auth_scope.dart';
import 'features/auth/auth_state.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/devices/device_list_screen.dart';
import 'services.dart';
import 'widgets/aiq_app_bar.dart';
import 'widgets/states.dart';
import 'theme.dart';

void main() {
  runApp(const OpenAiqApp());
}

final _navigatorKey = GlobalKey<NavigatorState>();

class OpenAiqApp extends StatelessWidget {
  const OpenAiqApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = buildTheme(Brightness.light);
    if (AppConfig.clerkPublishableKey.isEmpty) {
      return MaterialApp(
        title: 'Open AIQ',
        theme: theme,
        home: const _MissingConfigScreen(),
      );
    }
    return AuthScope(
      publishableKey: AppConfig.clerkPublishableKey,
      // Clerk is starting (reading the saved session, reaching Clerk).
      loading: MaterialApp(
        title: 'Open AIQ',
        theme: theme,
        home: const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: themeModePreference,
        builder: (context, themeMode, _) =>
            _buildApp(context, theme, themeMode),
      ),
    );
  }

  Widget _buildApp(BuildContext context, ThemeData theme, ThemeMode themeMode) {
    return MaterialApp(
      title: 'Open AIQ',
      theme: theme,
      darkTheme: buildTheme(Brightness.dark),
      themeMode: themeMode,
      // Cross-fade between light and dark only when motion is welcome.
      themeAnimationDuration:
          MediaQueryData.fromView(View.of(context)).disableAnimations
          ? Duration.zero
          : kThemeAnimationDuration,
      navigatorKey: _navigatorKey,
      // AppServices must wrap the Navigator, not `home`: pushed routes are
      // siblings of `home` and could not otherwise look it up.
      builder: (context, child) => _DismissKeyboardOnTap(
        child: Builder(
          builder: (context) {
            final auth = AuthScope.of(context);
            return auth.isSignedIn
                ? _SignedIn(authState: auth, child: child!)
                : child!;
          },
        ),
      ),
      home: AuthErrorListener(
        child: Builder(
          builder: (context) => AuthScope.of(context).isSignedIn
              ? const DeviceListScreen()
              : const SignInScreen(),
        ),
      ),
    );
  }
}

Account? _account(clerk.User? user) {
  if (user == null) return null;
  final name = user.name.trim();
  return Account(
    name: name.isNotEmpty ? name : (user.email ?? 'Your account'),
    email: user.email,
    username: user.username,
    imageUrl: user.hasImage == true ? user.imageUrl : null,
  );
}

/// Closes the keyboard when the user taps outside a text field. iOS has no
/// system gesture for this, so without it the keyboard can only be closed from
/// a field's submit action.
class _DismissKeyboardOnTap extends StatelessWidget {
  const _DismissKeyboardOnTap({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: child,
    );
  }
}

/// Creates the API client, BLE manager and account actions for the signed-in
/// user and provides them to every route.
class _SignedIn extends StatefulWidget {
  const _SignedIn({required this.authState, required this.child});

  final AuthState authState;
  final Widget child;

  @override
  State<_SignedIn> createState() => _SignedInState();
}

class _SignedInState extends State<_SignedIn> {
  late final ApiClient _api = ApiClient(
    baseUrl: AppConfig.apiUrl,
    tokenProvider: () async => (await widget.authState.sessionToken()).jwt,
  );
  final BleConnectionManager _ble = BleConnectionManager();
  late final ClerkAccountActions _actions = ClerkAccountActions(
    auth: widget.authState,
    api: _api,
  );

  @override
  void dispose() {
    _actions.dispose();
    _ble.dispose();
    // Signed out (or the session ended) while a pushed route may be open; those
    // routes need AppServices, so return to the sign-in screen.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _navigatorKey.currentState?.popUntil((route) => route.isFirst),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppServices(
      api: _api,
      ble: _ble,
      child: AccountScope(
        account: _account(widget.authState.user),
        onSignOut: _signOut,
        actions: _actions,
        child: widget.child,
      ),
    );
  }

  Future<void> _signOut(BuildContext context) async {
    if (!await confirmDialog(
      context,
      title: 'Sign out?',
      message: 'You can sign in again any time.',
      confirmLabel: 'Sign out',
    )) {
      return;
    }
    await _ble.disconnect();
    await widget.authState.signOut();
  }
}

class _MissingConfigScreen extends StatelessWidget {
  const _MissingConfigScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(
            child: Text(
              "CLERK_PUBLISHABLE_KEY isn't set.\n\n"
              'Run the app with `make dev` or `make dev:prod`, which pass '
              'it with --dart-define-from-file (see app/README.md).',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
