import '../../api/api_client.dart';
import '../../ble/protocol.dart';

/// Changes stored on a connected monitor over Bluetooth. Each one stages the
/// new values and then saves them (`SAVE`), which also rejoins WiFi.
///
/// It has no UI, so Settings and the add-monitor wizard share the same steps
/// and wording, and the tests can run it against the fake monitor.
class MonitorMaintenance {
  MonitorMaintenance({required this.session, required this.api});

  final AiqSession session;
  final ApiClient api;

  Future<void> setWifi(String ssid, String password) async {
    await session.setWifi(ssid, password);
    await _save();
  }

  Future<void> setLocation(double lat, double lon) async {
    await session.setLocation(lat, lon);
    await _save();
  }

  /// Issues a new device key for the monitor with internal id [id] and
  /// stores it on the monitor. The old key stops working at once, so this
  /// only runs while connected, when the monitor can take the new one.
  Future<void> replaceKey(String id) async {
    final replaced = await api.rotateKey(id);
    await session.setCredentials(replaced.device.deviceId, replaced.deviceKey);
    final result = await session.save();
    // A WiFi failure doesn't matter here: the key is stored either way.
    if (!result.ok && result.failure == SaveFailure.storage) {
      throw BleProtocolException(
        "The monitor couldn't save the new key. Try again while connected.",
      );
    }
  }

  Future<void> _save() async {
    final result = await session.save();
    if (result.ok) return;
    throw BleProtocolException(
      result.failure == SaveFailure.wifi
          ? "Saved, but the monitor couldn't join WiFi. Check the network and password."
          : "The monitor couldn't save the settings. Try again.",
    );
  }
}
