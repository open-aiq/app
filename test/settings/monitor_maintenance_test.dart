import 'dart:convert';

import 'package:app/api/api_client.dart';
import 'package:app/ble/protocol.dart';
import 'package:app/features/settings/monitor_maintenance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/fake_device.dart';

ApiClient _api() => ApiClient(
  baseUrl: 'https://api.test/api/v1',
  tokenProvider: () async => 'jwt',
  httpClient: MockClient((request) async {
    if (request.url.path == '/api/v1/devices/uuid-1/rotate-key') {
      return http.Response(
        jsonEncode({
          'data': {
            'id': 'uuid-1',
            'device_id': 'dev_1',
            'name': 'Kitchen',
            'device_key': 'sk_new',
          },
        }),
        200,
      );
    }
    return http.Response('', 404);
  }),
);

void main() {
  late FakeDevice device;
  late MonitorMaintenance maintenance;

  setUp(() {
    device = FakeDevice();
    maintenance = MonitorMaintenance(session: AiqSession(device), api: _api());
  });

  test('changing WiFi stages it and saves', () async {
    await maintenance.setWifi('Home', 'secret');
    expect(device.saved['ssid'], 'Home');
    expect(device.saved['pass'], 'secret');
  });

  test('a WiFi the monitor cannot join says so', () async {
    device.wifiJoins = false;
    await expectLater(
      maintenance.setWifi('Cafe', ''),
      throwsA(
        isA<BleProtocolException>().having(
          (e) => e.message,
          'message',
          contains("couldn't join WiFi"),
        ),
      ),
    );
  });

  test('replacing the key stores the new one on the monitor', () async {
    // Out of WiFi range is fine: the key is still saved.
    device.wifiJoins = false;
    await maintenance.replaceKey('uuid-1');
    expect(device.saved['devid'], 'dev_1');
    expect(device.saved['devkey'], 'sk_new');
  });

  test('a link that drops mid-change says the monitor disconnected', () async {
    device.dropOnNextCommand = true;
    await expectLater(
      maintenance.setWifi('Home', 'secret'),
      throwsA(
        isA<BleProtocolException>().having(
          (e) => e.message,
          'message',
          BleProtocolException.disconnected().message,
        ),
      ),
    );
  });
}
