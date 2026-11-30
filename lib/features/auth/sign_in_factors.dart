import 'package:clerk_auth/clerk_auth.dart' as clerk;

// Which sign-in factor to offer, and how to describe it.

clerk.Strategy preferredStrategy(
  List<clerk.Factor> factors,
  List<clerk.Strategy> order,
) {
  final available = factors.map((f) => f.strategy).toSet();
  for (final strategy in order) {
    if (available.contains(strategy)) return strategy;
  }
  return factors.isEmpty ? clerk.Strategy.password : factors.first.strategy;
}

String codeMessage(clerk.SignIn signIn, clerk.Strategy strategy) {
  final target = signIn.factorFor(strategy)?.safeIdentifier;
  return switch (strategy) {
    clerk.Strategy.totp => 'Enter the code from your authenticator app.',
    clerk.Strategy.backupCode => 'Enter one of your backup codes.',
    _ when target != null => 'Enter the 6-digit code sent to $target.',
    _ => 'Enter the 6-digit code you were sent.',
  };
}

String? factorLabel(clerk.Strategy strategy) => switch (strategy) {
  clerk.Strategy.totp => 'Use authenticator app',
  clerk.Strategy.emailCode => 'Email me a code',
  clerk.Strategy.phoneCode => 'Text me a code',
  clerk.Strategy.backupCode => 'Use a backup code',
  _ => null,
};
