// The BLE provisioning vocabulary: the service UUIDs and every command the
// phone sends and every line the device sends back. Mirrors
// device/src/ble/ble_wire/ (command.rs, reply.rs, error.rs, service.rs);
// keep the two in step. Spec:
// https://docs.air-iq.net/device/ble/
//
// Lines are `KEY` or `KEY:value`. test/ble/ble_wire_test.dart pins every string.

/// The Nordic UART Service the monitor advertises in pairing mode.
const nusServiceUuid = '6E400001-B5A3-F393-E0A9-E50E24DCCA9E';

/// Phone -> device characteristic (write).
const nusRxUuid = '6E400002-B5A3-F393-E0A9-E50E24DCCA9E';

/// Device -> phone characteristic (notify).
const nusTxUuid = '6E400003-B5A3-F393-E0A9-E50E24DCCA9E';

/// The device rejects lines longer than this (RX_BUFFER_LIMIT).
const maxCommandBytes = 512;

/// Splits a key from its value, as in `SSID:home`.
const separator = ':';

/// Splits the parts of a value, as in `NET:-61,open,Home`.
const listSeparator = ',';

/// Phone -> device commands that take no value.
abstract final class Command {
  static const ping = 'PING';
  static const status = 'STATUS';
  static const info = 'INFO';
  static const scan = 'SCAN';
  static const read = 'READ';
  static const liveOn = 'LIVE:ON';
  static const liveOff = 'LIVE:OFF';
  static const otaCheck = 'OTA:CHECK';
  static const save = 'SAVE';
  static const load = 'LOAD';
  static const clear = 'CLEAR';
}

/// Phone -> device setters, sent as `<KEY>:<value>` (build them with
/// `setter` in protocol.dart).
abstract final class Setter {
  static const ssid = 'SSID';
  static const password = 'PASS';
  static const latitude = 'LAT';
  static const longitude = 'LON';

  /// Sent after both coordinates: a new one clears these two.
  static const address = 'ADDR';

  /// When the phone took the location, in Unix seconds.
  static const locationTime = 'LOCTIME';
  static const deviceId = 'DEVID';
  static const deviceKey = 'DEVKEY';
}

/// Device -> phone lines, field keys and values.
abstract final class Reply {
  // Whole lines.
  static const pong = 'PONG';
  static const infoBegin = 'INFO_BEGIN';
  static const infoEnd = 'INFO_END';
  static const scanBegin = 'SCAN_BEGIN';
  static const scanEnd = 'SCAN_END';
  static const saveBegin = 'SAVE_BEGIN';
  static const saveEnd = 'SAVE_END';
  static const loadBegin = 'LOAD_BEGIN';
  static const loadEnd = 'LOAD_END';
  static const wifiConnecting = 'WIFI_CONNECTING';
  static const saveOk = 'SAVE_OK';
  static const cleared = 'CLEARED all stored config';
  static const okLiveOn = 'OK: live on';
  static const okLiveOff = 'OK: live off';
  static const okOtaCheck = 'OK: ota check';
  static const okPasswordSet = 'OK: password set';
  static const okDeviceKeySet = 'OK: device key set';
  static const okAddressSet = 'OK: address set';
  static const otaNone = 'OTA:NONE';
  static const otaFailed = 'OTA:FAILED';

  /// Followed by a space and the version being installed.
  static const otaStarting = 'OTA:STARTING';

  // Field keys, sent as `<KEY>:<value>`.
  static const firmware = 'FW';
  static const mac = 'MAC';
  static const deviceId = 'DEVID';
  static const deviceKeySet = 'DEVKEY_SET';
  static const passwordSet = 'PASS_SET';
  static const wifi = 'WIFI';
  static const ssid = 'SSID';
  static const ip = 'IP';
  static const latitude = 'LAT';
  static const longitude = 'LON';
  static const lastUpload = 'LAST_UPLOAD';
  static const network = 'NET';
  static const reading = 'READING';
  static const saveFailed = 'SAVE_FAILED';
  static const error = 'ERROR';

  // Values.
  static const connected = 'connected';
  static const disconnected = 'disconnected';
  static const noIp = '0.0.0.0';
  static const none = 'none';
  static const open = 'open';
  static const secured = 'secured';
  static const flagSet = '1';
  static const flagUnset = '0';
  static const failedWifi = 'WIFI';
  static const failedStorage = 'STORAGE';

  /// `<KEY>:<value>`.
  static String field(String key, Object value) => '$key$separator$value';

  /// `<KEY>:`, the start of a field line.
  static String prefix(String key) => '$key$separator';

  /// `OK: <KEY>`, the start of the answer to a setter
  /// (`OK: <KEY> set to <value>`).
  static String okSet(String key) => 'OK: $key';
}

/// Every failure reply starts with this, followed by a [DeviceErrorCode].
const errorPrefix = '${Reply.error}$separator';

/// The codes the device sends after [errorPrefix].
abstract final class DeviceErrorCode {
  static const scan = 'SCAN';
  static const noReading = 'NO_READING';
  static const storage = 'STORAGE';
  static const commandTooLong = 'COMMAND_TOO_LONG';
  static const invalidUtf8 = 'INVALID_UTF8';
  static const invalidLat = 'INVALID_LAT';
  static const invalidLon = 'INVALID_LON';
  static const invalidAddress = 'INVALID_ADDR';
  static const invalidLocationTime = 'INVALID_LOCTIME';
  static const unknownCommand = 'UNKNOWN_COMMAND';
}

/// What the app says for each [DeviceErrorCode]. Codes missing here get a
/// generic sentence with the code in it.
const deviceErrorMessages = <String, String>{
  DeviceErrorCode.scan: "The monitor couldn't scan for WiFi networks.",
  DeviceErrorCode.noReading: "The monitor doesn't have a reading yet.",
  DeviceErrorCode.storage: "The monitor couldn't save that setting.",
  DeviceErrorCode.commandTooLong: "That's too long for the monitor.",
  DeviceErrorCode.invalidUtf8: "The monitor couldn't read that text.",
  DeviceErrorCode.invalidLat: 'That latitude is out of range (-90 to 90).',
  DeviceErrorCode.invalidLon: 'That longitude is out of range (-180 to 180).',
  DeviceErrorCode.invalidAddress: "That address is too long for the monitor.",
  DeviceErrorCode.invalidLocationTime:
      "The monitor couldn't use this phone's time. Check the phone's clock.",
  DeviceErrorCode.unknownCommand:
      "The monitor didn't recognize that. Its firmware may need an update.",
};

/// The keys of the JSON object in a `READING:{json}` line. The device
/// builds it from the `LiveReading` fields in
/// device/src/telemetry/mod.rs. A key set to null and a missing key both
/// mean "no value yet" (the sensor hasn't read, or isn't fitted).
abstract final class ReadingKey {
  static const pm1 = 'pm1_0';
  static const pm25 = 'pm2_5';
  static const pm10 = 'pm10_0';
  static const aqi = 'aqi';
  static const temperature = 'temperature';
  static const humidity = 'humidity';
  static const heatIndex = 'heat_index';
}
