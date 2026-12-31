import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// Build-time configuration from `env/<env>.json`, which `make dev` and the
/// build targets pass with `--dart-define-from-file` (see the Makefile).
class AppConfig {
  AppConfig._();

  /// Backend base URL including `/api/v1`, without a trailing slash.
  static const apiUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'https://api.air-iq.net/api/v1',
  );

  /// The Open AIQ docs, linked from the avatar menu.
  static const docsUrl = 'https://docs.air-iq.net';

  /// The web dashboard, whose public map is linked from the avatar menu.
  static const webUrl = 'https://open.air-iq.net';

  /// Clerk publishable key of the same Clerk instance the web dashboard uses.
  static const clerkPublishableKey = String.fromEnvironment(
    'CLERK_PUBLISHABLE_KEY',
  );

  /// This app's Google client ID on iOS; it isn't secret. Info.plist needs the
  /// same ID reversed as a URL scheme. While it's empty, Google sign-in on iOS
  /// uses the browser sheet. Android needs no ID here.
  static const googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
  );

  /// Shown on the Settings screen. `make release` keeps it in step with pubspec.yaml.
  static const appVersion = '0.4.10';

  /// FlutterBluePlus 2.x requires declaring a license on connect. `nonprofit`
  /// covers personal, nonprofit and educational use; a for-profit organization
  /// must buy a commercial license and switch this to [License.commercial].
  static const bleLicense = License.nonprofit;
}
