import 'package:material_ui/material_ui.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../ble/connection_manager.dart';
import '../../format.dart';
import '../../services.dart';
import '../../widgets/aiq_app_bar.dart';
import '../../widgets/keep_last.dart';
import '../../widgets/ota_badge.dart';
import '../../widgets/poller.dart';
import '../firmware/firmware_screen.dart' show OtaPoller, OtaState;
import '../logs/logs_screen.dart' show LogsView;
import '../settings/device_settings_screen.dart' show DeviceSettingsView;
import 'live_tab.dart';
import 'overview_tab.dart';

/// The sections of a monitor, in bottom-bar order.
enum DeviceTab { overview, live, logs, settings }

/// One monitor. A bottom navigation bar switches between its sections; tabs
/// never change on a swipe, so the history chart keeps horizontal drags.
class DeviceDetailScreen extends StatefulWidget {
  const DeviceDetailScreen({
    super.key,
    required this.device,
    this.initialTab = DeviceTab.overview,
  });

  final Device device;
  final DeviceTab initialTab;

  @override
  State<DeviceDetailScreen> createState() => _DeviceDetailScreenState();
}

class _DeviceDetailScreenState extends State<DeviceDetailScreen> {
  late Device _device = widget.device;
  late DeviceTab _tab = widget.initialTab;

  /// Tabs are built the first time they're opened, then kept, so switching
  /// back doesn't reload or lose your place.
  late final Set<DeviceTab> _opened = {widget.initialTab};

  /// The latest reading, shared by the top bar's status and the Overview tab.
  final _current = KeepLast<CurrentReading?>();

  // Monitors upload every 10 minutes; refreshing every minute is plenty.
  late final _currentPoller = Poller(
    interval: const Duration(minutes: 1),
    onTick: _loadCurrent,
  );

  /// Firmware state, shared by the top bar's badge, the Settings tab's dot
  /// and the Firmware section, so an update's progress shows everywhere.
  late final _ota = OtaState(
    api: AppServices.of(context).api,
    deviceId: widget.device.id,
  );
  late final _otaPoller = OtaPoller(_ota);

  /// Keeps Bluetooth connected while this monitor is open (Live, Settings);
  /// leaving it disconnects.
  BleLease? _lease;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lease ??= AppServices.of(context).ble.lease();
    _currentPoller.watch(context);
    _otaPoller.watch(context);
  }

  @override
  void dispose() {
    _lease?.release();
    _currentPoller.dispose();
    _otaPoller.dispose();
    _ota.dispose();
    _current.dispose();
    super.dispose();
  }

  Future<void> _loadCurrent() {
    final api = AppServices.of(context).api;
    return _current.load(() async {
      try {
        return await api.current(_device.id);
      } on ApiException catch (e) {
        if (e.isNoReadings) return null;
        rethrow;
      }
    });
  }

  String? get _status {
    final current = _current.data;
    if (current == null) return null;
    final seen = current.lastSeen;
    final state = current.online ? 'Online' : 'Offline';
    return seen == null ? state : '$state · ${shortAgo(seen)}';
  }

  void _select(DeviceTab tab) => setState(() {
    _tab = tab;
    _opened.add(tab);
  });

  Widget _build(DeviceTab tab) => switch (tab) {
    DeviceTab.overview => OverviewTab(
      device: _device,
      current: _current,
      reloadCurrent: _loadCurrent,
    ),
    DeviceTab.live => LiveTab(device: _device),
    DeviceTab.logs => LogsView(device: _device),
    DeviceTab.settings => DeviceSettingsView(
      device: _device,
      ota: _ota,
      onChanged: (device) => setState(() => _device = device),
      onDeleted: () => Navigator.of(context).pop(),
    ),
  };

  /// The latest firmware state once loaded, else the list's summary.
  OtaSummary? get _otaSummary => _ota.hasData ? _ota.summary : _device.ota;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const AiqAppBar(title: '').preferredSize,
        child: ListenableBuilder(
          listenable: Listenable.merge([_current, _ota]),
          builder: (context, _) => AiqAppBar(
            title: _device.name,
            subtitle: _status,
            chip: _tab == DeviceTab.settings
                ? null
                : OtaBadge(
                    summary: _otaSummary,
                    onTap: () => _select(DeviceTab.settings),
                  ),
          ),
        ),
      ),
      body: IndexedStack(
        index: _tab.index,
        children: [
          for (final tab in DeviceTab.values)
            _opened.contains(tab)
                ? TickerMode(enabled: tab == _tab, child: _build(tab))
                : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: _ota,
        builder: (context, _) => _navigationBar(),
      ),
    );
  }

  Widget _navigationBar() => NavigationBar(
    selectedIndex: _tab.index,
    onDestinationSelected: (index) => _select(DeviceTab.values[index]),
    destinations: [
      const NavigationDestination(
        icon: Icon(Icons.insights_outlined),
        selectedIcon: Icon(Icons.insights),
        label: 'Overview',
      ),
      const NavigationDestination(
        icon: Icon(Icons.bluetooth),
        selectedIcon: Icon(Icons.bluetooth_connected),
        label: 'Live',
      ),
      const NavigationDestination(
        icon: Icon(Icons.receipt_long_outlined),
        selectedIcon: Icon(Icons.receipt_long),
        label: 'Logs',
      ),
      NavigationDestination(
        // A waiting firmware update shows as a dot on Settings.
        icon: Badge(
          isLabelVisible: _otaSummary?.needsAttention ?? false,
          child: const Icon(Icons.tune_outlined),
        ),
        selectedIcon: const Icon(Icons.tune),
        label: 'Settings',
      ),
    ],
  );
}
