import 'dart:convert';

import 'package:app/ble/protocol.dart';
import 'package:app/monitor_location.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_device.dart';

void main() {
  group('LineAssembler', () {
    test('reassembles fragmented and coalesced notifications', () {
      final assembler = LineAssembler();
      expect(assembler.push(utf8.encode('INFO_BE')), isEmpty);
      expect(assembler.push(utf8.encode('GIN\r\nFW:0.1')), ['INFO_BEGIN']);
      expect(assembler.push(utf8.encode('.0\nSSID:Caf')), ['FW:0.1.0']);
      // A multi-byte character split across two 20-byte notifications.
      final bytes = utf8.encode('é\n');
      expect(assembler.push(bytes.sublist(0, 1)), isEmpty);
      expect(assembler.push(bytes.sublist(1)), ['SSID:Café']);
    });
  });

  group('parsers', () {
    test('parses INFO', () {
      final info = parseInfo([
        'FW:0.2.0',
        'MAC:AABBCCDDEEFF',
        'DEVID:dev_abc',
        'DEVKEY_SET:1',
        'WIFI:connected',
        'SSID:Home:5G',
        'IP:192.168.1.5',
        'LAST_UPLOAD:201,42',
      ]);
      expect(info.firmwareVersion, '0.2.0');
      expect(info.hasCredentials, isTrue);
      expect(info.wifiConnected, isTrue);
      expect(info.ssid, 'Home:5G', reason: 'values may contain colons');
      expect(info.lastUploadHttp, 201);
      expect(info.lastUploadSecondsAgo, 42);
      final fresh = parseInfo(['DEVID:', 'DEVKEY_SET:0', 'LAST_UPLOAD:none']);
      expect(fresh.hasCredentials, isFalse);
      expect(fresh.lastUploadHttp, isNull);
    });

    test('parses SCAN with commas in SSIDs and reports errors', () {
      final networks = parseScan([
        'NET:-48,secured,Home, Upstairs',
        'NET:-90,open,Cafe',
        'garbage',
      ]);
      expect(networks.map((n) => n.ssid), ['Home, Upstairs', 'Cafe']);
      expect(networks.first.secured, isTrue);
      expect(networks.first.bars, 4);
      expect(networks.last.bars, 0);
      expect(
        () => parseScan(['$errorPrefix${DeviceErrorCode.scan}']),
        throwsA(isA<BleProtocolException>()),
      );
    });

    test('parses SAVE outcomes', () {
      final ok = parseSave(['WIFI_CONNECTING', 'SAVE_OK', 'IP:10.0.0.2']);
      expect(ok.ok, isTrue);
      expect(ok.ip, '10.0.0.2');
      expect(
        parseSave(['WIFI_CONNECTING', 'SAVE_FAILED:WIFI']).failure,
        SaveFailure.wifi,
      );
      expect(parseSave(['SAVE_FAILED:STORAGE']).failure, SaveFailure.storage);
      expect(parseSave([]).ok, isFalse);
    });

    test('parses live readings with missing sensors', () {
      final reading = parseReading(
        'READING:{"pm1_0":3,"pm2_5":12,"pm10_0":18,"aqi":57,"temperature":24.5,"humidity":null,"heat_index":null,"uptime_ms":20000}',
      )!;
      expect(reading.pm25, 12);
      expect(reading.aqi, 57);
      expect(reading.temperature, 24.5);
      expect(reading.humidity, isNull);
      expect(reading.heatIndex, isNull);

      // A missing key means the same as null: no value yet.
      final partial = parseReading('READING:{"pm2_5":12,"uptime_ms":20000}')!;
      expect(partial.pm25, 12);
      expect(partial.pm1, isNull);
      expect(partial.aqi, isNull);
      expect(partial.temperature, isNull);
      expect(partial.humidity, isNull);
      expect(partial.heatIndex, isNull);

      expect(parseReading('READING:not json'), isNull);
      expect(parseReading('OK: live on'), isNull);
    });

    test('setter rejects values that break framing', () {
      expect(setter('SSID', 'Home'), 'SSID:Home');
      expect(
        () => setter('SSID', 'a\nPASS:x'),
        throwsA(isA<BleProtocolException>()),
      );
      expect(
        () => setter('PASS', 'x' * 600),
        throwsA(isA<BleProtocolException>()),
      );
    });
  });

  group('AiqSession', () {
    late FakeDevice device;
    late AiqSession session;

    setUp(() {
      device = FakeDevice();
      session = AiqSession(device);
    });

    test('provisions WiFi, location and credentials, then saves', () async {
      await session.ping();
      await session.setCredentials('dev_1', 'sk_secret');
      await session.setWifi('Home', 'p:ss');
      final sends = await session.setLocation(
        MonitorLocation(
          lat: 24.8607,
          lon: 67.0011,
          address: '1 Example Street, Karachi',
          takenAt: DateTime.fromMillisecondsSinceEpoch(1793700000000),
        ),
      );
      expect(sends, isTrue);
      expect(device.address, '1 Example Street, Karachi');
      expect(device.locationTime, 1793700000);
      // A new coordinate clears the address and time, so they go last.
      expect(
        device.received
            .map((line) => line.split(separator).first)
            .where(
              const {
                Setter.latitude,
                Setter.longitude,
                Setter.address,
                Setter.locationTime,
              }.contains,
            ),
        [
          Setter.latitude,
          Setter.longitude,
          Setter.address,
          Setter.locationTime,
        ],
      );
      final result = await session.save();
      expect(result.ok, isTrue);
      expect(result.ip, '192.168.1.20');
      expect(device.saved, {
        'ssid': 'Home',
        'pass': 'p:ss',
        'devid': 'dev_1',
        'devkey': 'sk_secret',
      });
      expect(
        device.received,
        contains(Reply.field(Setter.latitude, '24.860700')),
      );
      final info = await session.info();
      expect(info.deviceId, 'dev_1');
      expect(info.deviceKeySet, isTrue);
    });

    test('serializes concurrent commands', () async {
      final results = await Future.wait([
        session.info(),
        session.scanWifi(),
        session.info(),
      ]);
      expect((results[1] as List<WifiNetwork>).length, 2);
      expect(device.received, [Command.info, Command.scan, Command.info]);
    });

    test('device errors surface as exceptions', () async {
      expect(
        await session.read(),
        isNull,
        reason: 'READ before the first sample returns ERROR:NO_READING',
      );
      await expectLater(
        session.expect(
          Command.read,
          (line) => line.startsWith(Reply.prefix(Reply.reading)),
        ),
        throwsA(isA<BleProtocolException>()),
      );
    });

    test('times out when the device does not answer', () async {
      device.silent = true;
      await expectLater(
        session.expect(
          Command.ping,
          (line) => line == Reply.pong,
          timeout: const Duration(milliseconds: 50),
        ),
        throwsA(
          isA<BleProtocolException>().having(
            (e) => e.message,
            'message',
            contains("didn't answer"),
          ),
        ),
      );
    });

    group('when the link drops', () {
      final disconnected = isA<BleProtocolException>().having(
        (e) => e.message,
        'message',
        BleProtocolException.disconnected().message,
      );

      test('a waiting command fails right away, not at its timeout', () async {
        device.dropOnNextCommand = true;
        await expectLater(
          session.ping().timeout(const Duration(seconds: 1)),
          throwsA(disconnected),
        );
      });

      test('a waiting block command fails right away', () async {
        device.dropOnNextCommand = true;
        await expectLater(
          session.info().timeout(const Duration(seconds: 1)),
          throwsA(disconnected),
        );
      });

      test('later commands fail with the same message', () async {
        device.drop();
        await expectLater(session.ping(), throwsA(disconnected));
        await expectLater(session.scanWifi(), throwsA(disconnected));
        expect(device.received, isEmpty);
      });
    });

    test('an unknown command is refused right away', () async {
      await expectLater(
        session.expect('NOPE', (line) => line == 'NEVER'),
        throwsA(
          isA<BleProtocolException>().having(
            (e) => e.code,
            'code',
            DeviceErrorCode.unknownCommand,
          ),
        ),
      );
      // The session is still usable afterwards.
      await session.ping();
    });

    test('older firmware takes the place but cannot send it', () async {
      device.oldFirmware = true;
      final sends = await session.setLocation(
        MonitorLocation(lat: 24.86, lon: 67, takenAt: DateTime.utc(2027)),
      );
      expect(sends, isFalse);
      expect(device.lat, 24.86);
    });

    test('coordinates out of range are refused when set', () async {
      await expectLater(
        session.setLocation(
          MonitorLocation(lat: 91, lon: 67, takenAt: DateTime.utc(2027)),
        ),
        throwsA(
          isA<BleProtocolException>().having(
            (e) => e.code,
            'code',
            DeviceErrorCode.invalidLat,
          ),
        ),
      );
      await expectLater(
        session.setLocation(
          MonitorLocation(lat: 24.86, lon: 181, takenAt: DateTime.utc(2027)),
        ),
        throwsA(
          isA<BleProtocolException>().having(
            (e) => e.code,
            'code',
            DeviceErrorCode.invalidLon,
          ),
        ),
      );
      expect(device.lon, 0, reason: 'the bad longitude was not stored');
      expect(
        device.received,
        isNot(contains(Reply.field(Setter.longitude, '67.000000'))),
      );
    });

    test('streams live readings', () async {
      await session.setLive(true);
      final next = session.readings.first;
      device.emitReading();
      expect((await next).pm25, 12);
      await session.setLive(false);
      expect(device.live, isFalse);
    });
  });
}
