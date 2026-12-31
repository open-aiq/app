FLUTTER ?= flutter

# The Flutter version the app is pinned to (environment.flutter in
# pubspec.yaml); flutter:check compares it with the one installed.
FLUTTER_PIN := $(shell sed -n 's/^  flutter: *\([0-9][0-9.]*\) *$$/\1/p' pubspec.yaml)

# Prints each CI step's header, command and result (scripts/ci-step.sh).
CI_STEP := bash scripts/ci-step.sh

# Settings compiled into the app (API_URL, CLERK_PUBLISHABLE_KEY) live in
# env/<ENV>.json and are passed with --dart-define-from-file.
ENV ?= production
ENV_FILE = env/$(ENV).json

# `make dev` talks to the backend on this machine. A phone cannot reach
# "localhost", so default to this machine's LAN address.
LAN_IP := $(shell ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || hostname -I 2>/dev/null | awk '{print $$1}')
LOCAL_API_URL ?= http://$(LAN_IP):8080/api/v1

# Optional device id from `make devices`, e.g. make dev DEVICE=00008130-...
DEVICE ?=
DEVICE_FLAG = $(if $(DEVICE),-d $(DEVICE))

# Builds for ENV=local also need the LAN API URL, which env/local.json omits.
DEFINES = --dart-define-from-file=$(ENV_FILE) $(if $(filter local,$(ENV)),--dart-define=API_URL=$(LOCAL_API_URL))

# Android release signing (see android/key.properties.example).
KEYSTORE ?= $(HOME)/.config/open-aiq/upload-keystore.jks

# Release configuration.
RELEASE_BRANCH ?= main
DIST           ?= dist

.PHONY: help init flutter\:check devices dev dev\:prod gallery gallery\:web format\:fix format\:check lint\:check lint\:fix test verify ci ci\:flutter ci\:format ci\:lint ci\:test ci\:readme ci\:workflows readme\:check build\:apk build\:aab build\:ios keystore clean release

## help: Show available commands
help:
	@echo "Available commands:"
	@echo ""
	@sed -n 's/^## //p' $(MAKEFILE_LIST) | awk '{ i = index($$0, ": "); if (i) printf "  %-20s %s\n", substr($$0, 1, i - 1), substr($$0, i + 2); else print "" }'

## init: Check Flutter (pubspec.yaml), then flutter pub get
init:
	@$(MAKE) --no-print-directory flutter:check
	$(FLUTTER) pub get
	@test -f android/key.properties || echo "note: android/key.properties is missing; release builds use the debug key until you run 'make keystore'."
	@command -v pod >/dev/null 2>&1 || echo "note: CocoaPods isn't installed. iOS builds need it: mise use -g cocoapods (or brew install cocoapods)."

## flutter:check: Check the installed Flutter is the one pubspec.yaml pins
flutter\:check:
	@have="$$($(FLUTTER) --version --machine 2>/dev/null | sed -n 's/.*"frameworkVersion": *"\([^"]*\)".*/\1/p')"; \
	if [ "$$have" = "$(FLUTTER_PIN)" ]; then echo "Flutter $$have, as pinned."; exit 0; fi; \
	if [ -z "$$have" ]; then \
		echo "error: Flutter $(FLUTTER_PIN) is needed (pinned in pubspec.yaml), but $(FLUTTER) isn't installed."; \
	else \
		echo "error: Flutter $(FLUTTER_PIN) is needed (pinned in pubspec.yaml), but $(FLUTTER) is $$have."; \
	fi; \
	echo "Install it, then run make init again:"; \
	echo "  mise (recommended): mise use -g flutter@$(FLUTTER_PIN)"; \
	echo "  FVM:                fvm install $(FLUTTER_PIN) && fvm use $(FLUTTER_PIN)"; \
	echo "  or download it:     https://docs.flutter.dev/install/archive"; \
	echo "With mise, change versions through mise, not flutter upgrade (that edits the install in place)."; \
	echo "To move to a new Flutter, raise environment.flutter in pubspec.yaml and fix what the analyzer finds."; \
	exit 1

## devices: List connected phones, simulators and emulators
devices:
	$(FLUTTER) devices

## dev: Run against the backend on this machine (LAN IP, port 8080) — make dev [DEVICE=<id>] [LOCAL_API_URL=...]
dev:
	@test -n "$(LAN_IP)" || { echo "error: could not detect this machine's LAN IP; pass LOCAL_API_URL=http://<ip>:8080/api/v1"; exit 1; }
	@echo "API_URL=$(LOCAL_API_URL)"
	$(FLUTTER) run $(DEVICE_FLAG) --dart-define-from-file=env/local.json --dart-define=API_URL=$(LOCAL_API_URL)

## dev:prod: Run against the production backend (api.air-iq.net) — make dev:prod [DEVICE=<id>]
dev\:prod:
	$(FLUTTER) run $(DEVICE_FLAG) --dart-define-from-file=env/production.json

## gallery: Show the shared components with mock data, no sign-in needed — make gallery [DEVICE=<id>]
gallery:
	$(FLUTTER) run $(DEVICE_FLAG) -t lib/main_gallery.dart

## gallery:web: Build the gallery as a static web page for the hosted prototype — make gallery:web [BASE_HREF=/prototype/mobile/]
BASE_HREF ?= /prototype/mobile/
GALLERY_WEB_DIR ?= build/gallery_web
gallery\:web:
	$(FLUTTER) build web -t lib/main_gallery.dart --base-href $(BASE_HREF) --pwa-strategy=none --no-wasm-dry-run -o $(GALLERY_WEB_DIR)

## format:fix: Format Dart sources
format\:fix:
	dart format lib test

## format:check: Check Dart formatting without changing files
format\:check:
	dart format --output=none --set-exit-if-changed lib test

## lint:check: Run the Dart analyzer
lint\:check:
	$(FLUTTER) analyze

## lint:fix: Apply the analyzer's automatic fixes (dart fix)
lint\:fix:
	dart fix --apply

## test: Run unit and widget tests (the README check runs in readme:check)
test:
	$(FLUTTER) test --exclude-tags readme

## readme:check: Check README.md is a link stub to the docs site
readme\:check:
	$(FLUTTER) test --tags readme

## verify: Run format:check, lint:check, test and readme:check
verify:
	@$(MAKE) --no-print-directory format:check
	@$(MAKE) --no-print-directory lint:check
	@$(MAKE) --no-print-directory test
	@$(MAKE) --no-print-directory readme:check

## ci: Run every CI step, as PRs into main and make release do: ci:flutter, ci:format, ci:lint, ci:test, ci:readme, ci:workflows
ci:
	@$(MAKE) --no-print-directory ci:flutter
	@$(MAKE) --no-print-directory ci:format
	@$(MAKE) --no-print-directory ci:lint
	@$(MAKE) --no-print-directory ci:test
	@$(MAKE) --no-print-directory ci:readme
	@$(MAKE) --no-print-directory ci:workflows

## ci:flutter: CI step: check the installed Flutter is the pinned one
ci\:flutter:
	@$(CI_STEP) ci:flutter "Flutter version" "flutter --version = $(FLUTTER_PIN)" \
		$(MAKE) --no-print-directory --silent flutter:check

## ci:format: CI step: check Dart formatting
ci\:format:
	@$(CI_STEP) ci:format "Dart formatting" "dart format --set-exit-if-changed lib test" \
		$(MAKE) --no-print-directory --silent format:check

## ci:lint: CI step: run the Dart analyzer
ci\:lint:
	@$(CI_STEP) ci:lint "Dart analyzer" "flutter analyze" \
		$(MAKE) --no-print-directory --silent lint:check

## ci:test: CI step: run unit and widget tests
ci\:test:
	@$(CI_STEP) ci:test "Unit and widget tests" "flutter test" \
		$(MAKE) --no-print-directory --silent test

## ci:workflows: CI step: check workflows build their JSON with jq
ci\:workflows:
	@$(CI_STEP) ci:workflows "Workflow JSON is built with jq" "bash scripts/check-workflow-json.sh" \
		bash scripts/check-workflow-json.sh

## ci:readme: CI step: check README.md is a link stub to the docs site
ci\:readme:
	@$(CI_STEP) ci:readme "README stub" "flutter test --tags readme" \
		$(MAKE) --no-print-directory --silent readme:check

## build:apk: Build a release APK — make build:apk [ENV=production|local]
build\:apk:
	$(FLUTTER) build apk --release $(DEFINES)

## build:aab: Build a Play Store bundle — make build:aab [ENV=production|local]
build\:aab:
	$(FLUTTER) build appbundle --release $(DEFINES)

## build:ios: Build the iOS app without code signing — make build:ios [ENV=production|local]
build\:ios:
	$(FLUTTER) build ios --release --no-codesign $(DEFINES)

## keystore: Create the Android upload keystore — make keystore [KEYSTORE=path]
keystore:
	@test ! -e "$(KEYSTORE)" || { echo "error: $(KEYSTORE) already exists"; exit 1; }
	@mkdir -p "$(dir $(KEYSTORE))"
	keytool -genkeypair -v -keystore "$(KEYSTORE)" -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
	@echo "Now copy android/key.properties.example to android/key.properties and set storeFile=$(KEYSTORE) and the passwords."
	@echo "Back up the keystore and its passwords: updates to an installed app must be signed with the same key."

## clean: Remove build output
clean:
	$(FLUTTER) clean
	rm -rf $(DIST)/

## release: Cut release/vX.Y.Z, tag and draft the GitHub release; its PR into deploy ships it — make release version=<major|minor|patch|x.y.z> info="<1-3 words>" [commit=<sha>]
release:
	@RELEASE_BRANCH="$(RELEASE_BRANCH)" RELEASE_VERSION="$(version)" RELEASE_INFO="$(info)" RELEASE_COMMIT="$(commit)" FLUTTER="$(FLUTTER)" \
		bash scripts/release.sh

include scripts/cd.mk
