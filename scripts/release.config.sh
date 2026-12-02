# shellcheck shell=bash
# App settings for scripts/release.sh (sourced, not run).
#
# Release files:
#   open-aiq-vX.Y.Z.apk             the signed APK. Android versionCode and iOS
#                                   CFBundleVersion come from the version:
#                                   1.2.3 -> 10203, so they always grow.
#                                   Pre-releases share their final's number.
#   prototype-mobile-vX.Y.Z.tar.gz  the gallery built for the web, served by
#                                   the docs site at /prototype/mobile/ (docs
#                                   `make prototype:sync` downloads it)

COMPONENT=app
VERSION_FILES="pubspec.yaml lib/config.dart"
FLUTTER="${FLUTTER:-flutter}"
ENV_FILE="env/production.json"

build_number() {
	local core="${1%%-*}" major minor patch
	IFS=. read -r major minor patch <<<"$core"
	[ "$minor" -lt 100 ] && [ "$patch" -lt 100 ] ||
		die "minor and patch must be below 100 to derive the build number"
	echo $((major * 10000 + minor * 100 + patch))
}

preflight_extra() {
	[ -f android/key.properties ] ||
		die "android/key.properties is missing; run 'make keystore' and see android/key.properties.example"
	[ "$(build_number "$version")" -ge 1 ] || die "$next gives build number 0; use at least 0.0.1"
}

# The signing config isn't committed, so the worktree borrows it. Packages
# are fetched before make ci, as in CI, which runs make init first.
prepare_worktree() {
	cp "$1/android/key.properties" "$2/android/key.properties"
	echo "==> Fetching packages in the worktree"
	(cd "$2" && "$FLUTTER" pub get)
}

bump_version() {
	local number
	number="$(build_number "$1")"
	sed -i.bak "s/^version:.*/version: $1+$number/" pubspec.yaml
	sed -i.bak "s/static const appVersion = '[^']*';/static const appVersion = '$1';/" lib/config.dart
	rm -f pubspec.yaml.bak lib/config.dart.bak
	grep -q "^version: $1+$number\$" pubspec.yaml || die "could not set the version in pubspec.yaml"
}

build_artifacts() {
	local next="$1" out="$2" name="${1#v}"
	"$FLUTTER" build apk --release \
		--build-name="$name" \
		--build-number="$(build_number "$name")" \
		--dart-define-from-file="$ENV_FILE"
	cp build/app/outputs/flutter-apk/app-release.apk "$out/open-aiq-$next.apk"
	make gallery:web FLUTTER="$FLUTTER" BASE_HREF=/prototype/mobile/ GALLERY_WEB_DIR=build/gallery_web
	tar -czf "$out/prototype-mobile-$next.tar.gz" -C build/gallery_web .
}

# make cd:deploy. Nothing to deploy: the published GitHub release with its
# signed APK is the delivery.
deploy_release() {
	echo "The $1 APK is on its GitHub release."
}
