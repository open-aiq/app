import 'package:app/ble/ble_wire.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The one place the wire strings are spelled out. If this fails, the
  // firmware (device/src/ble/ble_wire/) and the protocol docs need the same
  // change.
  test('wire format is unchanged', () {
    const lines = {
      Command.ping: 'PING',
      Command.status: 'STATUS',
      Command.info: 'INFO',
      Command.scan: 'SCAN',
      Command.read: 'READ',
      Command.liveOn: 'LIVE:ON',
      Command.liveOff: 'LIVE:OFF',
      Command.otaCheck: 'OTA:CHECK',
      Command.save: 'SAVE',
      Command.load: 'LOAD',
      Command.clear: 'CLEAR',
      Setter.ssid: 'SSID',
      Setter.password: 'PASS',
      Setter.latitude: 'LAT',
      Setter.longitude: 'LON',
      Setter.address: 'ADDR',
      Setter.locationTime: 'LOCTIME',
      Setter.deviceId: 'DEVID',
      Setter.deviceKey: 'DEVKEY',
      Reply.pong: 'PONG',
      Reply.infoBegin: 'INFO_BEGIN',
      Reply.infoEnd: 'INFO_END',
      Reply.scanBegin: 'SCAN_BEGIN',
      Reply.scanEnd: 'SCAN_END',
      Reply.saveBegin: 'SAVE_BEGIN',
      Reply.saveEnd: 'SAVE_END',
      Reply.loadBegin: 'LOAD_BEGIN',
      Reply.loadEnd: 'LOAD_END',
      Reply.wifiConnecting: 'WIFI_CONNECTING',
      Reply.saveOk: 'SAVE_OK',
      Reply.cleared: 'CLEARED all stored config',
      Reply.okLiveOn: 'OK: live on',
      Reply.okLiveOff: 'OK: live off',
      Reply.okOtaCheck: 'OK: ota check',
      Reply.okPasswordSet: 'OK: password set',
      Reply.okDeviceKeySet: 'OK: device key set',
      Reply.okAddressSet: 'OK: address set',
      Reply.otaNone: 'OTA:NONE',
      Reply.otaFailed: 'OTA:FAILED',
      Reply.otaStarting: 'OTA:STARTING',
    };
    lines.forEach((actual, expected) => expect(actual, expected));

    expect(Reply.field(Reply.firmware, '1.2.3'), 'FW:1.2.3');
    expect(Reply.field(Reply.deviceKeySet, Reply.flagSet), 'DEVKEY_SET:1');
    expect(Reply.field(Reply.passwordSet, Reply.flagUnset), 'PASS_SET:0');
    expect(Reply.field(Reply.wifi, Reply.connected), 'WIFI:connected');
    expect(Reply.field(Reply.wifi, Reply.disconnected), 'WIFI:disconnected');
    expect(Reply.field(Reply.ip, Reply.noIp), 'IP:0.0.0.0');
    expect(Reply.field(Reply.lastUpload, Reply.none), 'LAST_UPLOAD:none');
    expect(Reply.field(Reply.ssid, 'Home'), 'SSID:Home');
    expect(Reply.field(Reply.mac, 'AA'), 'MAC:AA');
    expect(Reply.field(Reply.deviceId, 'd'), 'DEVID:d');
    expect(Reply.field(Reply.latitude, '1'), 'LAT:1');
    expect(Reply.field(Reply.longitude, '1'), 'LON:1');
    expect(
      Reply.field(Reply.network, '-61$listSeparator${Reply.open}'),
      'NET:-61,open',
    );
    expect(Reply.field(Reply.network, Reply.secured), 'NET:secured');
    expect(Reply.prefix(Reply.reading), 'READING:');
    expect(
      Reply.field(Reply.saveFailed, Reply.failedStorage),
      'SAVE_FAILED:STORAGE',
    );
    expect(Reply.field(Reply.saveFailed, Reply.failedWifi), 'SAVE_FAILED:WIFI');
    expect(Reply.okSet(Setter.latitude), 'OK: LAT');

    const errors = {
      DeviceErrorCode.scan: 'ERROR:SCAN',
      DeviceErrorCode.noReading: 'ERROR:NO_READING',
      DeviceErrorCode.storage: 'ERROR:STORAGE',
      DeviceErrorCode.commandTooLong: 'ERROR:COMMAND_TOO_LONG',
      DeviceErrorCode.invalidUtf8: 'ERROR:INVALID_UTF8',
      DeviceErrorCode.invalidLat: 'ERROR:INVALID_LAT',
      DeviceErrorCode.invalidLon: 'ERROR:INVALID_LON',
      DeviceErrorCode.invalidAddress: 'ERROR:INVALID_ADDR',
      DeviceErrorCode.invalidLocationTime: 'ERROR:INVALID_LOCTIME',
      DeviceErrorCode.unknownCommand: 'ERROR:UNKNOWN_COMMAND',
    };
    errors.forEach((code, line) => expect('$errorPrefix$code', line));

    // Every code the device can send has its own sentence.
    expect(deviceErrorMessages.keys.toSet(), errors.keys.toSet());
  });

  // The service and limits the firmware is built with
  // (UUIDs: device/src/ble/ble_wire/service.rs; RX_BUFFER_LIMIT:
  // device/src/ble/mod.rs).
  test('service and framing are unchanged', () {
    expect(nusServiceUuid, '6E400001-B5A3-F393-E0A9-E50E24DCCA9E');
    expect(nusRxUuid, '6E400002-B5A3-F393-E0A9-E50E24DCCA9E');
    expect(nusTxUuid, '6E400003-B5A3-F393-E0A9-E50E24DCCA9E');
    expect(maxCommandBytes, 512);
    expect(separator, ':');
    expect(listSeparator, ',');
  });

  // The JSON keys of a `READING:` line (device/src/telemetry/mod.rs
  // `LiveReading`). A renamed field there blanks the live view here.
  test('reading keys are unchanged', () {
    const keys = {
      ReadingKey.pm1: 'pm1_0',
      ReadingKey.pm25: 'pm2_5',
      ReadingKey.pm10: 'pm10_0',
      ReadingKey.aqi: 'aqi',
      ReadingKey.temperature: 'temperature',
      ReadingKey.humidity: 'humidity',
      ReadingKey.heatIndex: 'heat_index',
    };
    keys.forEach((actual, expected) => expect(actual, expected));
  });
}
