import 'dart:async';

import 'package:flutter/foundation.dart';

import 'ble_transport.dart';
import 'discovery.dart';
import 'protocol.dart';

/// Holds the single active BLE session so every screen (live data, settings,
/// firmware) reuses one connection to the device.
///
/// Screens that use the connection hold a [BleLease] while they're open.
/// When the last one is released, the manager disconnects, so the link
/// never outlives the screens that need it (and the monitor's Bluetooth is
/// free for the next phone).
class BleConnectionManager extends ChangeNotifier {
  int _leases = 0;
  BleLineTransport? _transport;
  AiqSession? _session;
  DeviceInfo? _info;
  StreamSubscription<void>? _disconnects;
  bool _disposed = false;

  AiqSession? get session => _session;

  /// `INFO` read right after connecting.
  DeviceInfo? get info => _info;
  bool get isConnected => _session != null;

  /// Whether the connected device carries [deviceId] (`dev_…`).
  bool isConnectedTo(String deviceId) =>
      _info?.deviceId == deviceId && isConnected;

  Future<AiqSession> connect(FoundDevice found) async {
    await disconnect();
    final transport = await BleLineTransport.connect(found.bluetoothDevice);
    final session = AiqSession(transport);
    try {
      _info = await session.info();
    } catch (_) {
      await transport.close();
      rethrow;
    }
    _transport = transport;
    _session = session;
    // The link dropped by itself: still close the transport, so its stream
    // controller and notification subscription don't leak.
    _disconnects = transport.disconnected.listen((_) {
      if (identical(_transport, transport)) {
        unawaited(_clear()?.close().catchError((_) {}));
      }
    });
    _notify();
    return session;
  }

  /// Re-reads `INFO` (e.g. after SAVE changed WiFi or credentials).
  Future<DeviceInfo?> refreshInfo() async {
    final session = _session;
    if (session == null) return null;
    _info = await session.info();
    _notify();
    return _info;
  }

  Future<void> disconnect() async {
    await _clear()?.close();
  }

  /// Keeps the connection while the caller is open; see the class docs.
  BleLease lease() {
    _leases++;
    return BleLease._(this);
  }

  /// How many screens hold the connection.
  @visibleForTesting
  int get leases => _leases;

  void _release() {
    _leases--;
    if (_leases == 0 && !_disposed) unawaited(disconnect());
  }

  /// Forgets the current connection and hands back its transport, which the
  /// caller must close.
  BleLineTransport? _clear() {
    final transport = _transport;
    _disconnects?.cancel();
    _disconnects = null;
    _transport = null;
    _session = null;
    _info = null;
    _notify();
    return transport;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(disconnect());
    super.dispose();
  }
}

/// A screen's hold on the Bluetooth connection, from
/// [BleConnectionManager.lease]. Release it in `dispose`.
class BleLease {
  BleLease._(this._manager);

  final BleConnectionManager _manager;
  bool _released = false;

  void release() {
    if (_released) return;
    _released = true;
    _manager._release();
  }
}
