import 'dart:convert';
import 'dart:io';

import 'package:app/features/auth/native_sign_in.dart';
import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const both = GoogleClientIds(web: 'web-id', ios: 'ios-id');

  SignInMethod method(
    clerk.Strategy strategy,
    TargetPlatform platform, [
    GoogleClientIds google = both,
  ]) => signInMethod(strategy, platform: platform, google: google);

  test('Google is native on both phones once its IDs are set', () {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      expect(
        method(clerk.Strategy.oauthGoogle, platform),
        SignInMethod.googleNative,
      );
    }
  });

  test('Google uses the browser sheet without the IDs it needs', () {
    const noWeb = GoogleClientIds(web: '', ios: 'ios-id');
    const noIos = GoogleClientIds(web: 'web-id', ios: '');
    const google = clerk.Strategy.oauthGoogle;
    const sheet = SignInMethod.systemBrowser;
    expect(method(google, TargetPlatform.android, noWeb), sheet);
    expect(method(google, TargetPlatform.iOS, noWeb), sheet);
    expect(method(google, TargetPlatform.iOS, noIos), sheet);
    expect(
      method(google, TargetPlatform.android, noIos),
      SignInMethod.googleNative,
      reason: 'Android has no use for the iOS ID',
    );
  });

  test('GitHub always uses the browser sheet', () {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      expect(
        method(clerk.Strategy.oauthGithub, platform),
        SignInMethod.systemBrowser,
      );
    }
  });

  test('Android registers the scheme the browser sheet returns to', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(
      manifest,
      contains('android:scheme="${NativeSignIn.redirect.scheme}"'),
    );
  });

  // The Google SDK crashes the app if this URL scheme is missing.
  test('Info.plist has the URL scheme of the iOS client ID', () {
    final env = jsonDecode(File('env/production.json').readAsStringSync());
    final id = (env as Map<String, dynamic>)['GOOGLE_IOS_CLIENT_ID'] as String;
    if (id.isEmpty) return; // The browser sheet is used instead.
    final reversed = id.split('.').reversed.join('.');
    expect(
      File('ios/Runner/Info.plist').readAsStringSync(),
      contains('<string>$reversed</string>'),
    );
  });
}
