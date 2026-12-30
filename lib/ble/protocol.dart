// Open AIQ BLE provisioning protocol over the Nordic UART Service:
// framing, parsing and the request/response session. The vocabulary
// (UUIDs, commands, replies, error codes) lives in ble_wire.dart.
// Spec: https://docs.air-iq.net/device/ble/
//
// Phone -> device: newline-terminated text commands written to RX.
// Device -> phone: newline-terminated reply lines notified on TX,
// split into MTU-sized chunks that must be reassembled.

import 'dart:async';
import 'dart:convert';

import '../monitor_location.dart';
import 'ble_wire.dart';

export 'ble_wire.dart';

class BleProtocolException implements Exception {
  BleProtocolException(this.message) : code = null;

  /// An `ERROR:<code>` reply, with the sentence from [deviceErrorMessages].
  BleProtocolException.device(String this.code)
    : message =
          deviceErrorMessages[code] ?? 'The monitor reported an error ($code).';

  /// The link dropped mid-command: the reply stream ended or a write failed.
  BleProtocolException.disconnected()
    : message = 'The monitor disconnected. Move closer and try again.',
      code = null;

  final String message;

  /// The [DeviceErrorCode] from an `ERROR:` reply, if that's what this was.
  final String? code;

  @override
  String toString() => message;
}

/// Reassembles notification chunks into lines.
class LineAssembler {
  final List<int> _buffer = [];

  List<String> push(List<int> bytes) {
    _buffer.addAll(bytes);
    final lines = <String>[];
    while (true) {
      final newline = _buffer.indexOf(0x0A);
      if (newline < 0) break;
      var line = _buffer.sublist(0, newline);
      _buffer.removeRange(0, newline + 1);
      if (line.isNotEmpty && line.last == 0x0D) {
        line = line.sublist(0, line.length - 1);
      }
      lines.add(utf8.decode(line, allowMalformed: true));
    }
    return lines;
  }

  void clear() => _buffer.clear();
}

/// Everything after the first `:`; values (SSID, ids) may themselves contain `:`.
String _value(String line) {
  final index = line.indexOf(separator);
  return index < 0 ? '' : line.substring(index + 1);
}

/// `INFO` reply.
class DeviceInfo {
  const DeviceInfo({
    required this.firmwareVersion,
    required this.mac,
    required this.deviceId,
    required this.deviceKeySet,
    required this.wifiConnected,
    required this.ssid,
    required this.ip,
    this.lastUploadHttp,
    this.lastUploadSecondsAgo,
  });

  final String firmwareVersion;
  final String mac;

  /// Empty when the device has never been registered.
  final String deviceId;
  final bool deviceKeySet;
  final bool wifiConnected;
  final String ssid;
  final String ip;
  final int? lastUploadHttp;
  final int? lastUploadSecondsAgo;

  bool get hasCredentials => deviceId.isNotEmpty && deviceKeySet;
}

DeviceInfo parseInfo(List<String> lines) {
  final fields = <String, String>{};
  for (final line in lines) {
    final index = line.indexOf(separator);
    if (index > 0) fields[line.substring(0, index)] = _value(line);
  }
  int? uploadHttp;
  int? uploadAgo;
  final upload = fields[Reply.lastUpload];
  if (upload != null && upload != Reply.none) {
    final parts = upload.split(listSeparator);
    uploadHttp = int.tryParse(parts.first);
    if (parts.length > 1) uploadAgo = int.tryParse(parts[1]);
  }
  return DeviceInfo(
    firmwareVersion: fields[Reply.firmware] ?? '',
    mac: fields[Reply.mac] ?? '',
    deviceId: fields[Reply.deviceId] ?? '',
    deviceKeySet: fields[Reply.deviceKeySet] == Reply.flagSet,
    wifiConnected: fields[Reply.wifi] == Reply.connected,
    ssid: fields[Reply.ssid] ?? '',
    ip: fields[Reply.ip] ?? '',
    lastUploadHttp: uploadHttp,
    lastUploadSecondsAgo: uploadAgo,
  );
}

class WifiNetwork {
  const WifiNetwork({
    required this.ssid,
    required this.rssi,
    required this.secured,
  });

  final String ssid;
  final int rssi;
  final bool secured;

  /// 0–4 signal bars.
  int get bars => rssi >= -55
      ? 4
      : rssi >= -65
      ? 3
      : rssi >= -75
      ? 2
      : rssi >= -85
      ? 1
      : 0;
}

/// `SCAN` reply: `NET:<rssi>,<open|secured>,<ssid>` lines (SSID may contain commas).
List<WifiNetwork> parseScan(List<String> lines) {
  final networks = <WifiNetwork>[];
  for (final line in lines) {
    if (line.startsWith(errorPrefix)) {
      throw BleProtocolException.device(DeviceErrorCode.scan);
    }
    if (!line.startsWith(Reply.prefix(Reply.network))) continue;
    final parts = _value(line).split(listSeparator);
    if (parts.length < 3) continue;
    networks.add(
      WifiNetwork(
        rssi: int.tryParse(parts[0]) ?? -100,
        secured: parts[1] != Reply.open,
        ssid: parts.sublist(2).join(listSeparator),
      ),
    );
  }
  return networks;
}

enum SaveFailure { wifi, storage }

class SaveResult {
  const SaveResult.ok(this.ip) : failure = null;
  const SaveResult.failed(this.failure) : ip = null;

  final String? ip;
  final SaveFailure? failure;

  bool get ok => failure == null;
}

/// `SAVE` reply: `SAVE_OK` + `IP:<ip>`, or `SAVE_FAILED:WIFI|STORAGE`.
SaveResult parseSave(List<String> lines) {
  for (final line in lines) {
    if (line == Reply.field(Reply.saveFailed, Reply.failedStorage)) {
      return const SaveResult.failed(SaveFailure.storage);
    }
    if (line.startsWith(Reply.saveFailed)) {
      return const SaveResult.failed(SaveFailure.wifi);
    }
  }
  if (!lines.contains(Reply.saveOk)) {
    return const SaveResult.failed(SaveFailure.wifi);
  }
  final ip = lines.firstWhere(
    (line) => line.startsWith(Reply.prefix(Reply.ip)),
    orElse: () => Reply.prefix(Reply.ip),
  );
  return SaveResult.ok(_value(ip));
}

/// One 20-second sample streamed as `READING:{json}`; null fields are missing sensors.
class LiveReading {
  const LiveReading({
    this.pm1,
    this.pm25,
    this.pm10,
    this.aqi,
    this.temperature,
    this.humidity,
    this.heatIndex,
  });

  final int? pm1;
  final int? pm25;
  final int? pm10;
  final int? aqi;
  final double? temperature;
  final double? humidity;
  final double? heatIndex;
}

LiveReading? parseReading(String line) {
  final prefix = Reply.prefix(Reply.reading);
  if (!line.startsWith(prefix)) return null;
  try {
    final json = jsonDecode(line.substring(prefix.length));
    if (json is! Map<String, dynamic>) return null;
    int? asInt(String key) => (json[key] as num?)?.toInt();
    double? asDouble(String key) => (json[key] as num?)?.toDouble();
    return LiveReading(
      pm1: asInt(ReadingKey.pm1),
      pm25: asInt(ReadingKey.pm25),
      pm10: asInt(ReadingKey.pm10),
      aqi: asInt(ReadingKey.aqi),
      temperature: asDouble(ReadingKey.temperature),
      humidity: asDouble(ReadingKey.humidity),
      heatIndex: asDouble(ReadingKey.heatIndex),
    );
  } on FormatException {
    return null;
  }
}

/// Builds a setter command, rejecting values that would break line framing.
String setter(String key, String value) {
  if (value.contains('\n') || value.contains('\r')) {
    throw BleProtocolException("That can't contain line breaks.");
  }
  final command = '$key$separator$value';
  if (utf8.encode(command).length >= maxCommandBytes) {
    throw BleProtocolException("That's too long for the monitor.");
  }
  return command;
}

/// A bidirectional line channel to one device (implemented over BLE in
/// ble_transport.dart; faked in tests).
///
/// [lines] closes when the link drops, and [writeLine] throws
/// [BleProtocolException.disconnected] once it has.
abstract class LineTransport {
  Stream<String> get lines;
  Future<void> writeLine(String line);
}

/// Request/response helpers for the device protocol.
class AiqSession {
  AiqSession(this.transport);

  final LineTransport transport;
  static const _timeout = Duration(seconds: 10);

  /// Serializes commands so replies are never interleaved.
  Future<void> _queue = Future.value();

  Future<T> _serial<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  /// Sends [command] and returns the first reply line accepted by [matches].
  /// `ERROR:` replies throw.
  Future<String> expect(
    String command,
    bool Function(String line) matches, {
    Duration timeout = _timeout,
  }) => _serial(() async {
    final reply = transport.lines
        .firstWhere((line) => matches(line) || line.startsWith(errorPrefix))
        // The stream ended before an answer: the link dropped.
        .catchError(
          (Object _) => throw BleProtocolException.disconnected(),
          test: (error) => error is StateError,
        )
        .timeout(
          timeout,
          onTimeout: () => throw BleProtocolException(
            "The monitor didn't answer. Move closer and try again.",
          ),
        );
    // The reply can fail (link dropped) while the write is still going;
    // that's reported when it's awaited below, not as an uncaught error.
    reply.ignore();
    await transport.writeLine(command);
    final line = await reply;
    if (line.startsWith(errorPrefix)) {
      throw BleProtocolException.device(_value(line));
    }
    return line;
  });

  /// Sends [command] and collects the lines between [begin] and [end].
  Future<List<String>> block(
    String command,
    String begin,
    String end, {
    Duration timeout = _timeout,
  }) => _serial(() async {
    final lines = <String>[];
    var inside = false;
    final done = Completer<List<String>>();
    final subscription = transport.lines.listen(
      (line) {
        if (line == begin) {
          inside = true;
        } else if (line == end && inside) {
          if (!done.isCompleted) done.complete(lines);
        } else if (inside) {
          lines.add(line);
        }
      },
      onDone: () {
        if (!done.isCompleted) {
          done.completeError(BleProtocolException.disconnected());
        }
      },
    );
    try {
      done.future.ignore();
      await transport.writeLine(command);
      return await done.future.timeout(
        timeout,
        onTimeout: () => throw BleProtocolException(
          "The monitor didn't finish in time. Try again.",
        ),
      );
    } finally {
      await subscription.cancel();
    }
  });

  Future<void> ping() => expect(Command.ping, (line) => line == Reply.pong);

  Future<DeviceInfo> info() async =>
      parseInfo(await block(Command.info, Reply.infoBegin, Reply.infoEnd));

  /// Scanning takes a few seconds on the device.
  Future<List<WifiNetwork>> scanWifi() async => parseScan(
    await block(
      Command.scan,
      Reply.scanBegin,
      Reply.scanEnd,
      timeout: const Duration(seconds: 20),
    ),
  );

  Future<void> setWifi(String ssid, String password) async {
    await expect(
      setter(Setter.ssid, ssid),
      (line) => line.startsWith(Reply.okSet(Setter.ssid)),
    );
    await expect(
      setter(Setter.password, password),
      (line) => line == Reply.okPasswordSet,
    );
  }

  /// Stages [location] on the monitor, which sends it to the backend once
  /// it's saved and online. Returns false when the firmware is too old to
  /// send it; the app then has to.
  Future<bool> setLocation(MonitorLocation location) async {
    await expect(
      setter(Setter.latitude, location.lat.toStringAsFixed(6)),
      (line) => line.startsWith(Reply.okSet(Setter.latitude)),
    );
    await expect(
      setter(Setter.longitude, location.lon.toStringAsFixed(6)),
      (line) => line.startsWith(Reply.okSet(Setter.longitude)),
    );
    try {
      await expect(
        setter(Setter.address, location.address),
        (line) => line == Reply.okAddressSet,
      );
      await expect(
        setter(Setter.locationTime, '${location.timestamp}'),
        (line) => line.startsWith(Reply.okSet(Setter.locationTime)),
      );
      return true;
    } on BleProtocolException catch (e) {
      if (e.code == DeviceErrorCode.unknownCommand) return false;
      rethrow;
    }
  }

  Future<void> setCredentials(String deviceId, String deviceKey) async {
    await expect(
      setter(Setter.deviceId, deviceId),
      (line) => line.startsWith(Reply.okSet(Setter.deviceId)),
    );
    await expect(
      setter(Setter.deviceKey, deviceKey),
      (line) => line == Reply.okDeviceKeySet,
    );
  }

  /// Persists the staged settings and reconnects WiFi (up to ~15 s on the device).
  Future<SaveResult> save() async => parseSave(
    await block(
      Command.save,
      Reply.saveBegin,
      Reply.saveEnd,
      timeout: const Duration(seconds: 40),
    ),
  );

  /// Factory reset: wipes provisioning and BLE bonds on the device.
  Future<void> clear() =>
      expect(Command.clear, (line) => line == Reply.cleared);

  Future<LiveReading?> read() async {
    try {
      return parseReading(
        await expect(
          Command.read,
          (line) => line.startsWith(Reply.prefix(Reply.reading)),
        ),
      );
    } on BleProtocolException {
      return null;
    }
  }

  Future<void> setLive(bool enabled) => expect(
    enabled ? Command.liveOn : Command.liveOff,
    (line) => line == (enabled ? Reply.okLiveOn : Reply.okLiveOff),
  );

  /// Streamed samples while live mode is on.
  Stream<LiveReading> get readings => transport.lines
      .map(parseReading)
      .where((reading) => reading != null)
      .cast<LiveReading>();

  /// Asks the device to check for an approved OTA update right away.
  Future<void> otaCheck() =>
      expect(Command.otaCheck, (line) => line == Reply.okOtaCheck);
}
