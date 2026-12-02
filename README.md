# Open AIQ mobile app

Flutter companion app for Open AIQ air monitors (ESP32-S3 Rust firmware).

- **Sign in** with the same Clerk account as the web dashboard.
- **Add a monitor over Bluetooth.** Pair with a passkey, register it in your
  account if it's new (the device key goes straight to the monitor), send WiFi
  and the phone's location, then wait for the first reading online. That's
  usually within a minute or two, and up to about 5 minutes, because the
  monitor samples the air first.
- **Live readings.** Over BLE, temperature and humidity refresh every 20 s.
  Particles and AQI change every 5 minutes, because the monitor rests its
  particle sensor between 60 s sampling bursts. The Overview tab sits alongside
  (last-hour average, history chart).
- **Every dashboard setting.** Name, outdoor, public, location sharing, replace
  the device key (sent to the monitor in the same step) and delete. Settings stored on the monitor
  itself: WiFi, location, details and factory reset.
- **Firmware updates.** An "Update available" badge, owner approval, and
  progress while the monitor downloads and installs.
- **Device logs.** Warnings, errors and important events uploaded by the
  monitor.
- **Your account.** Change your username, manage the ways you sign in (email
  addresses, Google, GitHub and a password) and delete your account, which also
  deletes every monitor and its data.

## Configuration

Values are compiled in with `--dart-define-from-file`, one file per environment:

| File | `API_URL` | Clerk key |
| --- | --- | --- |
| [`env/local.json`](env/local.json) | `http://<this machine's LAN IP>:8080/api/v1`, added by `make dev` | development instance (`pk_test_...`) |
| [`env/production.json`](env/production.json) | `https://api.air-iq.net/api/v1` | production instance (`pk_live_...`) |

Clerk publishable keys are public, so these files are committed. Override the
local URL with `make dev LOCAL_API_URL=http://192.168.1.10:8080/api/v1`.

To make `make dev` work over plain HTTP, debug Android builds allow cleartext
traffic and iOS allows local-network hosts only (`NSAllowsLocalNetworking`).
Release builds and internet traffic still require HTTPS.

The backend must accept native Clerk tokens, which have no `azp` claim. Set
`CLERK_ALLOW_NATIVE_CLIENTS=true` in its environment, and enable the Native API
in the Clerk dashboard.

Sign-in runs on Clerk's Dart client (`clerk_auth`) with the app's own screens,
in [`lib/features/auth/`](lib/features/auth). Your session stays in the iOS
Keychain or Android's encrypted storage, never in a plain file. Google and
GitHub open in an in-app web view and come back on their own.

## Bluetooth

- The protocol lives in [`lib/ble/protocol.dart`](lib/ble/protocol.dart) and
  must stay in sync with `device/src/ble/mod.rs`, `device/src/main.rs` and
  `device/README.md`.
- The monitor only advertises in pairing mode: hold the pair button for 3 s,
  or type `BTN:PAIR` in the serial monitor. Pairing mode lasts 5 minutes.
- Every command requires passkey pairing. The 6-digit code is shown on the
  monitor's screen and in its serial log.
- One connection is shared by the monitor's screens (Live, Settings,
  firmware). It closes when you leave the monitor or the add-monitor wizard
  (`BleLease` in [`lib/ble/connection_manager.dart`](lib/ble/connection_manager.dart)).
- **iOS 18+** uses AccessorySetupKit (`ios/Runner/AppDelegate.swift`, channel
  `org.openaiq/accessory_setup`). A system sheet picks the monitor, so there is
  no general Bluetooth permission prompt. Earlier iOS versions and Android use a
  FlutterBluePlus scan filtered by the Nordic UART service.
- FlutterBluePlus 2.x is distributed under the FlutterBluePlus License, which
  requires a paid commercial license for for-profit use. `AppConfig.bleLicense`
  in [`lib/config.dart`](lib/config.dart) declares the license used on connect.

## Development

Run `make help` for every command.

The app is pinned to one Flutter release: `environment.flutter` in
[`pubspec.yaml`](pubspec.yaml). CI installs exactly that, and `make init` and
`make ci` stop with a short note if yours is different. To upgrade Flutter,
raise it there, then fix whatever `make ci` finds. A new Flutter can also need
newer Gradle or Android Gradle Plugin versions, so try `make build:apk` too.

```sh
make init                  # check the pinned Flutter, then flutter pub get
make devices               # find your phone's device id
make dev                   # run against the backend on this machine (cd ../backend && make dev)
make dev:prod              # run against production
make gallery               # the shared components with mock data, no sign-in
make gallery:web           # the gallery as a static web page, for the hosted prototype
make dev DEVICE=<id>       # pick a device when several are connected
make verify                # format-check, analyze, test
make build:apk             # release APK; ENV=local builds against the local backend
make build:ios             # unsigned iOS build
```

The tests run the protocol, the API client and the provisioning wizard against
an in-memory monitor emulator ([`test/support/fake_device.dart`](test/support/fake_device.dart))
and a mocked HTTP backend.

## Releases

`main` only takes PRs, and nothing on it ships by itself. A release is a
branch: `make release` cuts `release/vX.Y.Z`, and merging its PR into `deploy`
ships it.

```sh
make release version=patch info="Pair copy"
make release version=0.4.7 info="Pair copy" commit=abc1234   # an older commit on main
```

Everything is built on your Mac:

1. **Checks.** You're on `main`, the commit is on `origin/main` and holds
   everything already on `deploy`, the version is new and higher, and its
   major.minor is in the docs
   [version registry](https://docs.air-iq.net/versions.json). A new major or
   minor has to be registered there first. `info` is the 1-3 word label on the
   releases page.
2. **A release branch.** A temporary worktree at that commit, on
   `release/vX.Y.Z`, with `deploy` merged in so the PR merges cleanly. Your
   checkout and its uncommitted work aren't touched.
3. **Build.** `pubspec.yaml` and `appVersion` in `lib/config.dart` (shown on the Settings screen) get the new version, then `make ci`, then the signed APK. The build number (Android `versionCode`, iOS `CFBundleVersion`) comes from the version: `1.2.3` becomes `10203`.
4. **Tag and draft.** One commit, `Release vX.Y.Z: <info>`, and an annotated
   tag. Branch and tag are pushed together, and a draft GitHub release gets
   the files plus `SHA256SUMS`.

Actions then opens the PR into `deploy`, and its `release-guard` check makes
sure it's a clean release. Merge it with **Create a merge commit**: that
publishes the release, which is the delivery for the app, and tells the docs site, which lists the release
with its label. To drop a release, close the PR instead; the tag stays, so the
next release takes a higher version.

Every stage runs through make, so Actions and your Mac run the same
thing. `make ci` is what every PR into `main` has to pass
(`make ci:<step>` runs one step), and `make release` runs it too. After
the tag, Actions runs the `make cd:*` targets from
[`scripts/cd.mk`](scripts/cd.mk); `make help` lists them.

Once a release ships, Actions merges `deploy` back into `main`
(`make cd:backmerge`), so `main` has the release commit and the next
release merges cleanly. Its message carries `[skip ci]`, so CI doesn't run
again on code it already checked.

`DRY_RUN=1 make release ...` runs every step up to the tag, then throws it
away. [`scripts/release.sh`](scripts/release.sh) is the same in every Open AIQ
repository; this one's settings and build steps are in
[`scripts/release.config.sh`](scripts/release.config.sh). It needs an
authenticated [`gh`](https://cli.github.com) CLI.

### Android signing

Release builds need an upload key. Create it once and back it up; every update
of an installed app must be signed with the same key.

```sh
make keystore                                      # ~/.config/open-aiq/upload-keystore.jks
cp android/key.properties.example android/key.properties   # then fill in path and passwords
```

`android/key.properties` and keystores are git-ignored. Without them, local
release builds fall back to the debug key and `make release` refuses to run.

## Look and feel

Colors, radii, motion and AQI bands come from the shared design tokens in
`docs/src/data/tokens.json`. Change them there and run `make tokens:sync` in
`docs/`, which rewrites `lib/tokens.g.dart`. The docs site's visual playground
page is the spec for the monitor card, the view inside a monitor and the shared
states. `make gallery` shows the app's versions so you can compare them.

## Gallery and prototype

`make gallery` runs [`lib/main_gallery.dart`](lib/main_gallery.dart) with no
sign-in or network. It opens on the component gallery, and it can also open the
app's real screens on mock data: monitors from
[`lib/gallery/fixtures.dart`](lib/gallery/fixtures.dart) (the same ones as the
web's `make review`), a mock backend in
[`lib/gallery/mock_api.dart`](lib/gallery/mock_api.dart) and a sample account in
[`lib/gallery/mock_account_actions.dart`](lib/gallery/mock_account_actions.dart).
Changes you make there last until you reload. Bluetooth isn't faked, so
Bluetooth actions won't find a monitor.

`make gallery:web` builds it for the hosted
[prototype](https://docs.air-iq.net/prototype/#mobile), whose Mobile view loads
`mobile/?screen=<key>`. Each release attaches that build as
`prototype-mobile-vX.Y.Z.tar.gz`, and the docs site serves the latest one at
`/prototype/mobile/`.

| Key | Screen |
| --- | --- |
| `gallery` (or none) | The component gallery |
| `monitors` | My monitors |
| `monitor` | Back garden, Overview |
| `monitor-new` | New sensor, which has no readings yet |
| `monitor-logs` | Back garden, Logs |
| `monitor-settings` | Back garden, Settings |
| `settings` | App settings |
| `account` | Your account: username, sign-in methods and deleting it |

The keys live in `galleryScreens` in
[`lib/gallery/gallery_app.dart`](lib/gallery/gallery_app.dart). The prototype's
Screen picker (`docs/public/prototype/index.html`) uses the same keys, so change
them together.

## Layout

```text
lib/
  api/            Backend client and models (Clerk bearer token, problem+json errors)
  ble/            Protocol (pure Dart), FlutterBluePlus transport, discovery, connection manager
  features/       account, auth, devices, device_detail (overview, live), provisioning, settings, firmware, logs
  gallery/        Mock-data gallery and prototype screens for `make gallery`
  widgets/        Monitor card, AQI tiles and chart, WiFi picker, status pills, polling, loading/empty/error states
  aqi.dart        US EPA breakpoints, with Open AIQ's band names, from the shared design tokens
  theme.dart      Sand & Sage theme, built from tokens.g.dart
  tokens.g.dart   Generated from docs/src/data/tokens.json; don't edit
```
