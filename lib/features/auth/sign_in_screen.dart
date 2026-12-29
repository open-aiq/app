import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:material_ui/material_ui.dart';

import '../../widgets/wind_glyph.dart';
import 'auth_scope.dart';
import 'auth_state.dart';
import 'auth_widgets.dart';
import 'sign_in_factors.dart';

/// Sign in or sign up with the same Clerk account used on the web dashboard.
///
/// The screen drives Clerk's client ([AuthState]) directly, with the app's
/// own layout. It covers what the Clerk instances enable: email + password,
/// email codes, Google/GitHub, sign-up with email verification, password
/// reset, and optional second factors / new-device verification. Errors
/// surface through the app's `AuthErrorListener`.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

enum _Mode { signIn, signUp, resetPassword }

/// Very large accessibility text sizes overflow the fixed control heights.
/// Text still scales, up to this factor.
const double _maxTextScale = 1.3;

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();

  _Mode _mode = _Mode.signIn;

  /// The factor the user is currently completing during sign-in.
  clerk.Strategy _strategy = clerk.Strategy.password;
  bool _resetCodeSent = false;
  bool _obscurePassword = true;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Actions

  Future<void> _run(AuthState auth, Future<void> Function() fn) async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = true);
    try {
      await auth.safelyCall(fn);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _oauth(AuthState auth, clerk.Strategy strategy) async {
    if (_busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = true);
    try {
      // ssoSignIn handles its own errors and the phone's sign-in screens.
      final finished = await auth.ssoSignIn(strategy);
      if (!finished || !mounted || auth.isSignedIn) return;
      await auth.safelyCall(() async {
        await _prepareSecondStage(auth);
        await _continueSignUp(auth);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitEmail(AuthState auth) {
    final email = _email.text.trim();
    if (email.isEmpty) return Future.value();
    return _run(auth, () async {
      await auth.attemptSignIn(
        strategy: clerk.Strategy.password,
        identifier: email,
      );
      final signIn = auth.signIn;
      if (signIn != null && signIn.needsFirstFactor) {
        final strategy = signIn.canUsePassword
            ? clerk.Strategy.password
            : preferredStrategy(signIn.factorsFor(clerk.Stage.first), const [
                clerk.Strategy.emailCode,
              ]);
        await _switchTo(auth, strategy);
      }
    });
  }

  Future<void> _submitPassword(AuthState auth) {
    if (_password.text.isEmpty) return Future.value();
    return _run(auth, () async {
      await auth.attemptSignIn(
        strategy: clerk.Strategy.password,
        password: _password.text,
      );
      await _prepareSecondStage(auth);
    });
  }

  Future<void> _submitCode(AuthState auth) {
    final code = _code.text.trim();
    if (!_strategy.mightAccept(code)) return Future.value();
    return _run(auth, () async {
      await auth.attemptSignIn(strategy: _strategy, code: code);
      _code.clear();
      await _prepareSecondStage(auth);
    });
  }

  /// After a first factor, Clerk may ask for a second factor or to verify a new
  /// device. Pick the most convenient factor and send its code if needed.
  Future<void> _prepareSecondStage(AuthState auth) async {
    final signIn = auth.signIn;
    if (signIn == null) return;
    if (signIn.needsSecondFactor || signIn.needsClientTrust) {
      final strategy = preferredStrategy(
        signIn.factorsFor(clerk.Stage.second),
        const [
          clerk.Strategy.totp,
          clerk.Strategy.emailCode,
          clerk.Strategy.phoneCode,
          clerk.Strategy.backupCode,
        ],
      );
      await _switchTo(auth, strategy);
    }
  }

  /// Make [strategy] the active factor, sending a code when it needs one.
  Future<void> _switchTo(AuthState auth, clerk.Strategy strategy) async {
    _code.clear();
    setState(() => _strategy = strategy);
    var signIn = auth.signIn;
    if (signIn == null || !strategy.requiresPreparation) return;

    // Clerk only prepares a factor when no verification is in progress. If the
    // user already tried another first factor (e.g. a wrong password), start a
    // fresh sign-in for the same email so the code is actually sent.
    if (signIn.needsFirstFactor &&
        signIn.verification != null &&
        signIn.verification!.strategy != strategy) {
      final identifier = signIn.identifier ?? _email.text.trim();
      await auth.resetClient();
      await auth.attemptSignIn(
        strategy: clerk.Strategy.password,
        identifier: identifier,
      );
      signIn = auth.signIn;
    }
    if (signIn != null && signIn.requiresPreparationFor(strategy)) {
      await auth.attemptSignIn(strategy: strategy);
    }
  }

  Future<void> _resendCode(AuthState auth) => _run(auth, () async {
    await auth.resendCode(_strategy);
  });

  Future<void> _startOver(AuthState auth, {_Mode? mode}) =>
      _run(auth, () async {
        _password.clear();
        _code.clear();
        _strategy = clerk.Strategy.password;
        _resetCodeSent = false;
        _mode = mode ?? _Mode.signIn;
        if (auth.signIn != null || auth.signUp != null) {
          await auth.resetClient();
        }
      });

  Future<void> _submitSignUp(AuthState auth) {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) return Future.value();
    return _run(auth, () async {
      await auth.attemptSignUp(
        strategy: clerk.Strategy.password,
        emailAddress: email,
        password: password,
        passwordConfirmation: password,
      );
      await _continueSignUp(auth);
    });
  }

  /// Moves a new account on to what Clerk still needs, if anything.
  Future<void> _continueSignUp(AuthState auth) async {
    final signUp = auth.signUp;
    if (signUp == null) return; // Signed in already.
    if (signUp.unverified(clerk.Field.emailAddress)) {
      // Google and GitHub sign-ups can start from the sign-in page.
      _mode = _Mode.signUp;
      // Sends the verification email.
      await auth.attemptSignUp(strategy: clerk.Strategy.emailCode);
    } else if (signUp.missingFields.isNotEmpty) {
      auth.handleError(
        clerk.ClerkError.clientAppError(
          message:
              'Your account needs more details. Finish signing up on the '
              'web dashboard.',
        ),
      );
    }
  }

  Future<void> _submitSignUpCode(AuthState auth) {
    final code = _code.text.trim();
    if (!clerk.Strategy.emailCode.mightAccept(code)) return Future.value();
    return _run(auth, () async {
      await auth.attemptSignUp(strategy: clerk.Strategy.emailCode, code: code);
    });
  }

  Future<void> _sendResetCode(AuthState auth) {
    final email = _email.text.trim();
    if (email.isEmpty) return Future.value();
    return _run(auth, () async {
      await auth.initiatePasswordReset(
        identifier: email,
        strategy: clerk.Strategy.resetPasswordEmailCode,
      );
      if (auth.signIn?.needsFirstFactor == true) {
        _code.clear();
        _password.clear();
        setState(() => _resetCodeSent = true);
      }
    });
  }

  Future<void> _submitReset(AuthState auth) {
    final code = _code.text.trim();
    if (_password.text.isEmpty ||
        !clerk.Strategy.resetPasswordEmailCode.mightAccept(code)) {
      return Future.value();
    }
    return _run(auth, () async {
      await auth.attemptSignIn(
        strategy: clerk.Strategy.resetPasswordEmailCode,
        identifier: _email.text.trim(),
        password: _password.text,
        code: code,
      );
      if (auth.isSignedIn) return;
      if (auth.signIn case final signIn?
          when signIn.needsSecondFactor || signIn.needsClientTrust) {
        _password.clear();
        setState(() => _mode = _Mode.signIn);
        await _prepareSecondStage(auth);
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Build

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: _maxTextScale,
      child: Scaffold(
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: auth.isNotAvailable
                  ? const Center(child: CircularProgressIndicator())
                  : AutofillGroup(
                      child: ListView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: WindGlyph(
                              size: 40,
                              color: Theme.of(context).colorScheme.primary,
                              semanticLabel: 'Open AIQ',
                            ),
                          ),
                          const SizedBox(height: 24),
                          ..._buildStep(context, auth),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildStep(BuildContext context, AuthState auth) {
    switch (_mode) {
      case _Mode.resetPassword:
        return _resetStep(context, auth);
      case _Mode.signUp:
        final signUp = auth.signUp;
        if (signUp != null && signUp.unverified(clerk.Field.emailAddress)) {
          return _signUpCodeStep(context, auth);
        }
        return _signUpStep(context, auth);
      case _Mode.signIn:
        final signIn = auth.signIn;
        if (signIn == null || signIn.status.isUnknown) {
          return _emailStep(context, auth);
        }
        if (signIn.needsFirstFactor) return _firstFactorStep(context, auth);
        if (signIn.needsSecondFactor || signIn.needsClientTrust) {
          return _secondFactorStep(context, auth, signIn);
        }
        return const [Center(child: CircularProgressIndicator())];
    }
  }

  List<Widget> _emailStep(BuildContext context, AuthState auth) => [
    const AuthTitle('Sign in'),
    AuthField(
      controller: _email,
      hint: 'Email address',
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email, AutofillHints.username],
      onSubmitted: (_) => _submitEmail(auth),
    ),
    const SizedBox(height: authGap),
    AuthPrimaryButton(
      label: 'Continue',
      busy: _busy,
      onPressed: () => _submitEmail(auth),
    ),
    ..._socialSection(auth),
    const SizedBox(height: 32),
    AuthSwitchLink(
      prompt: "Don't have an account?",
      action: 'Sign up',
      onTap: _busy ? null : () => _startOver(auth, mode: _Mode.signUp),
    ),
  ];

  List<Widget> _firstFactorStep(BuildContext context, AuthState auth) {
    final signIn = auth.signIn!;
    final identifier = signIn.identifier ?? _email.text.trim();
    final hasEmailCode =
        signIn.factorFor(clerk.Strategy.emailCode, stage: clerk.Stage.first) !=
        null;
    final canReset = auth.env.config.firstFactors.any(
      (s) => s.isPasswordResetter && !s.isPhone,
    );

    return [
      const AuthTitle('Sign in'),
      IdentifierChip(
        identifier: identifier,
        onChange: _busy ? null : () => _startOver(auth),
      ),
      const SizedBox(height: authGap),
      if (_strategy.isPassword) ...[
        AuthField(
          controller: _password,
          hint: 'Password',
          obscureText: _obscurePassword,
          autofocus: true,
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => _submitPassword(auth),
          suffix: ObscureToggle(
            obscured: _obscurePassword,
            onPressed: () =>
                setState(() => _obscurePassword = !_obscurePassword),
          ),
        ),
        const SizedBox(height: authGap),
        AuthPrimaryButton(
          label: 'Continue',
          busy: _busy,
          onPressed: () => _submitPassword(auth),
        ),
        const SizedBox(height: 8),
        if (canReset)
          AuthTextLink(
            'Forgot password?',
            onTap: _busy
                ? null
                : () => setState(() {
                    _mode = _Mode.resetPassword;
                    _resetCodeSent = false;
                    _email.text = identifier;
                  }),
          ),
        if (hasEmailCode)
          AuthTextLink(
            'Email me a sign-in code instead',
            onTap: _busy
                ? null
                : () => _run(
                    auth,
                    () => _switchTo(auth, clerk.Strategy.emailCode),
                  ),
          ),
      ] else ...[
        ..._codeEntry(
          auth,
          message: codeMessage(signIn, _strategy),
          onSubmit: () => _submitCode(auth),
        ),
        if (signIn.canUsePassword)
          AuthTextLink(
            'Use password instead',
            onTap: _busy
                ? null
                : () => setState(() => _strategy = clerk.Strategy.password),
          ),
      ],
    ];
  }

  List<Widget> _secondFactorStep(
    BuildContext context,
    AuthState auth,
    clerk.SignIn signIn,
  ) {
    final others = signIn
        .factorsFor(clerk.Stage.second)
        .map((f) => f.strategy)
        .where((s) => s != _strategy && factorLabel(s) != null)
        .toSet();
    return [
      AuthTitle(
        signIn.needsClientTrust
            ? 'Verify this device'
            : 'Two-step verification',
      ),
      ..._codeEntry(
        auth,
        message: codeMessage(signIn, _strategy),
        onSubmit: () => _submitCode(auth),
      ),
      for (final strategy in others)
        AuthTextLink(
          factorLabel(strategy)!,
          onTap: _busy
              ? null
              : () => _run(auth, () => _switchTo(auth, strategy)),
        ),
      AuthTextLink('Start over', onTap: _busy ? null : () => _startOver(auth)),
    ];
  }

  /// Code field, Verify button and (for sent codes) a resend link.
  List<Widget> _codeEntry(
    AuthState auth, {
    required String message,
    required VoidCallback onSubmit,
    bool canResend = true,
  }) {
    final sentCode =
        _strategy == clerk.Strategy.emailCode ||
        _strategy == clerk.Strategy.phoneCode;
    return [
      AuthMessage(message),
      const SizedBox(height: authGap),
      AuthField(
        controller: _code,
        hint: _strategy == clerk.Strategy.backupCode ? 'Backup code' : 'Code',
        autofocus: true,
        keyboardType: _strategy == clerk.Strategy.backupCode
            ? TextInputType.text
            : TextInputType.number,
        autofillHints: const [AutofillHints.oneTimeCode],
        onSubmitted: (_) => onSubmit(),
      ),
      const SizedBox(height: authGap),
      AuthPrimaryButton(label: 'Verify', busy: _busy, onPressed: onSubmit),
      const SizedBox(height: 8),
      if (sentCode && canResend)
        AuthTextLink(
          'Resend code',
          onTap: _busy ? null : () => _resendCode(auth),
        ),
    ];
  }

  List<Widget> _signUpStep(BuildContext context, AuthState auth) => [
    const AuthTitle('Create account'),
    AuthField(
      controller: _email,
      hint: 'Email address',
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      textInputAction: TextInputAction.next,
    ),
    const SizedBox(height: authGap),
    AuthField(
      controller: _password,
      hint: 'Password',
      obscureText: _obscurePassword,
      autofillHints: const [AutofillHints.newPassword],
      onSubmitted: (_) => _submitSignUp(auth),
      suffix: ObscureToggle(
        obscured: _obscurePassword,
        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
      ),
    ),
    const SizedBox(height: authGap),
    AuthPrimaryButton(
      label: 'Continue',
      busy: _busy,
      onPressed: () => _submitSignUp(auth),
    ),
    ..._socialSection(auth),
    const SizedBox(height: 32),
    AuthSwitchLink(
      prompt: 'Already have an account?',
      action: 'Sign in',
      onTap: _busy ? null : () => _startOver(auth),
    ),
  ];

  List<Widget> _signUpCodeStep(BuildContext context, AuthState auth) {
    final email = auth.signUp?.emailAddress ?? _email.text.trim();
    return [
      const AuthTitle('Verify your email'),
      AuthMessage('Enter the 6-digit code sent to $email.'),
      const SizedBox(height: authGap),
      AuthField(
        controller: _code,
        hint: 'Code',
        autofocus: true,
        keyboardType: TextInputType.number,
        autofillHints: const [AutofillHints.oneTimeCode],
        onSubmitted: (_) => _submitSignUpCode(auth),
      ),
      const SizedBox(height: authGap),
      AuthPrimaryButton(
        label: 'Verify',
        busy: _busy,
        onPressed: () => _submitSignUpCode(auth),
      ),
      const SizedBox(height: 8),
      AuthTextLink(
        'Resend code',
        onTap: _busy
            ? null
            : () => _run(auth, () async {
                await auth.resendCode(clerk.Strategy.emailCode);
              }),
      ),
      AuthTextLink(
        'Start over',
        onTap: _busy ? null : () => _startOver(auth, mode: _Mode.signUp),
      ),
    ];
  }

  List<Widget> _resetStep(BuildContext context, AuthState auth) {
    if (!_resetCodeSent) {
      return [
        const AuthTitle('Reset password'),
        const AuthMessage('A code goes to your email to set a new password.'),
        const SizedBox(height: authGap),
        AuthField(
          controller: _email,
          hint: 'Email address',
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          onSubmitted: (_) => _sendResetCode(auth),
        ),
        const SizedBox(height: authGap),
        AuthPrimaryButton(
          label: 'Send code',
          busy: _busy,
          onPressed: () => _sendResetCode(auth),
        ),
        const SizedBox(height: 8),
        AuthTextLink(
          'Back to sign in',
          onTap: _busy ? null : () => _startOver(auth),
        ),
      ];
    }
    return [
      const AuthTitle('Reset password'),
      AuthMessage('Enter the code sent to ${_email.text.trim()}.'),
      const SizedBox(height: authGap),
      AuthField(
        controller: _code,
        hint: 'Code',
        autofocus: true,
        keyboardType: TextInputType.number,
        autofillHints: const [AutofillHints.oneTimeCode],
        textInputAction: TextInputAction.next,
      ),
      const SizedBox(height: authGap),
      AuthField(
        controller: _password,
        hint: 'New password',
        obscureText: _obscurePassword,
        autofillHints: const [AutofillHints.newPassword],
        onSubmitted: (_) => _submitReset(auth),
        suffix: ObscureToggle(
          obscured: _obscurePassword,
          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
        ),
      ),
      const SizedBox(height: authGap),
      AuthPrimaryButton(
        label: 'Reset password',
        busy: _busy,
        onPressed: () => _submitReset(auth),
      ),
      const SizedBox(height: 8),
      AuthTextLink(
        'Resend code',
        onTap: _busy ? null : () => _sendResetCode(auth),
      ),
      AuthTextLink(
        'Back to sign in',
        onTap: _busy ? null : () => _startOver(auth),
      ),
    ];
  }

  List<Widget> _socialSection(AuthState auth) {
    final connections = auth.env.socialConnections;
    if (connections.isEmpty) return const [];
    return [
      const SizedBox(height: 24),
      const OrDivider(),
      const SizedBox(height: 24),
      Row(
        children: [
          for (final (i, connection) in connections.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(
              child: SocialButton(
                connection: connection,
                onPressed: _busy
                    ? null
                    : () => _oauth(auth, connection.strategy),
              ),
            ),
          ],
        ],
      ),
    ];
  }
}
