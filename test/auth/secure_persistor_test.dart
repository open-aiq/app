import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/features/auth/secure_persistor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory documents;
  const storage = FlutterSecureStorage();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    documents = Directory.systemTemp.createTempSync('persistor_test');
  });

  tearDown(() => documents.deleteSync(recursive: true));

  SecurePersistor persistor() =>
      SecurePersistor(storage: storage, legacyDirectory: () async => documents);

  File legacyFile() => File('${documents.path}/clerk_sdk.json');

  test('keeps values in secure storage across restarts', () async {
    final first = persistor();
    await first.initialize();
    await first.write('client_token', 'abc');
    first.terminate(); // flushes the pending write

    // terminate's write is async; give it a moment.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final second = persistor();
    await second.initialize();
    expect(await second.read<String>('client_token'), 'abc');
  });

  test('moves a clerk_flutter session out of the plain file', () async {
    legacyFile().writeAsStringSync(jsonEncode({'client_token': 'old'}));

    final moved = persistor();
    await moved.initialize();

    expect(await moved.read<String>('client_token'), 'old');
    expect(legacyFile().existsSync(), isFalse, reason: 'file must be gone');
    expect(await storage.read(key: 'clerk_session'), contains('old'));
  });

  test('deletes an unreadable legacy file and starts signed out', () async {
    legacyFile().writeAsStringSync('not json');

    final fresh = persistor();
    await fresh.initialize();

    expect(await fresh.read<String>('client_token'), isNull);
    expect(legacyFile().existsSync(), isFalse);
  });

  test('removes the stored session once everything is deleted', () async {
    final p = persistor();
    await p.initialize();
    await p.write('client_token', 'abc');
    await p.delete('client_token');
    p.terminate();
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(await storage.read(key: 'clerk_session'), isNull);
  });
}
