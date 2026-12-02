import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// Keeps Clerk's session (client token, session id, cached client and
/// environment) in the Keychain on iOS and the Keystore-backed storage on
/// Android, instead of a plain JSON file.
///
/// Everything lives under one key as JSON, written a moment after the last
/// change so a burst of updates costs one write. On first run it moves an
/// existing session from `clerk_sdk.json` (where clerk_flutter kept it, in
/// the app's documents folder) and deletes that file, so nobody is signed
/// out by the update.
class SecurePersistor implements clerk.Persistor {
  SecurePersistor({
    FlutterSecureStorage? storage,
    Future<Directory> Function()? legacyDirectory,
  }) : _legacyDirectory = legacyDirectory ?? getApplicationDocumentsDirectory,
       _storage =
           storage ??
           const FlutterSecureStorage(
             // Readable once the phone has been unlocked after a restart, so
             // background refreshes keep working; never synced to other devices.
             iOptions: IOSOptions(
               accessibility: KeychainAccessibility.first_unlock_this_device,
             ),
           );

  static const _key = 'clerk_session';
  static const _legacyFile = 'clerk_sdk.json';
  static const _writeDelay = Duration(milliseconds: 600);

  final FlutterSecureStorage _storage;

  /// Where clerk_flutter kept `clerk_sdk.json`: the documents folder.
  final Future<Directory> Function() _legacyDirectory;
  final _cache = <String, dynamic>{};
  Timer? _timer;

  @override
  Future<void> initialize() async {
    try {
      final stored = await _storage.read(key: _key);
      if (stored != null) {
        _cache.addAll(jsonDecode(stored) as Map<String, dynamic>);
      } else {
        await _moveLegacyFile();
      }
    } on Object catch (error) {
      // Unreadable or corrupt: start signed out rather than not at all.
      debugPrint('SecurePersistor: starting fresh ($error)');
      _cache.clear();
    }
  }

  Future<void> _moveLegacyFile() async {
    final dir = await _legacyDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}$_legacyFile');
    if (!file.existsSync()) return;
    try {
      _cache.addAll(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
      await _storage.write(key: _key, value: jsonEncode(_cache));
    } finally {
      // Delete it even if it couldn't be read: it must not stay on disk.
      await file.delete();
    }
  }

  @override
  void terminate() {
    if (_timer?.isActive ?? false) {
      _timer!.cancel();
      unawaited(_flush());
    }
  }

  @override
  FutureOr<T?> read<T>(String key) => _cache[key] as T?;

  @override
  FutureOr<void> write<T>(String key, T value) {
    _cache[key] = value;
    _schedule();
  }

  @override
  FutureOr<void> delete(String key) {
    if (_cache.remove(key) != null) _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(_writeDelay, _flush);
  }

  Future<void> _flush() => _cache.isEmpty
      ? _storage.delete(key: _key)
      : _storage.write(key: _key, value: jsonEncode(_cache));
}
