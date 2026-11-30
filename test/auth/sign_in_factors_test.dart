import 'package:app/features/auth/sign_in_factors.dart';
import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('with no factors on offer, sign-in falls back to a password', () {
    expect(
      preferredStrategy(const [], [clerk.Strategy.emailCode]),
      clerk.Strategy.password,
    );
  });

  test('second factors get a plain label', () {
    expect(factorLabel(clerk.Strategy.totp), 'Use authenticator app');
    expect(factorLabel(clerk.Strategy.backupCode), 'Use a backup code');
    expect(factorLabel(clerk.Strategy.password), isNull);
  });
}
