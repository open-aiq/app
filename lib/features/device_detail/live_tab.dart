import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../api/models.dart';
import '../../ble/connection_manager.dart';
import '../../ble/protocol.dart';
import '../../errors.dart';
import '../../services.dart';
import '../../theme.dart';
import '../../widgets/monitor_illustration.dart';
import '../../widgets/sections.dart';
import '../../widgets/states.dart';
import '../../widgets/tiles.dart';
import '../provisioning/connect_screen.dart';

/// The Live tab: instant readings over Bluetooth while you're nearby.
class LiveTab extends StatefulWidget {
  const LiveTab({super.key, required this.device});

  final Device device;

  @override
  State<LiveTab> createState() => _LiveTabState();
}

class _LiveTabState extends State<LiveTab> with AutomaticKeepAliveClientMixin {
  StreamSubscription<LiveReading>? _readings;
  AiqSession? _session;
  LiveReading? _latest;
  DateTime? _receivedAt;
  String? _error;
  bool _starting = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _stop() {
    _readings?.cancel();
    _readings = null;
    final session = _session;
    _session = null;
    if (session != null) unawaited(session.setLive(false).catchError((_) {}));
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    final ble = AppServices.of(context).ble;
    try {
      if (!await ConnectScreen.ensureConnected(
        context,
        expectedDeviceId: widget.device.deviceId,
      )) {
        return;
      }
      final session = ble.session!;
      _session = session;
      // After a dropped link the old subscription is still around; let it go
      // before listening to the new session.
      await _readings?.cancel();
      _readings = session.readings.listen((reading) {
        if (mounted) {
          setState(() {
            _latest = reading;
            _receivedAt = DateTime.now();
          });
        }
      });
      await session.setLive(true);
      final first = await session.read();
      if (first != null && mounted) {
        setState(() {
          _latest = first;
          _receivedAt = DateTime.now();
        });
      }
    } catch (e) {
      _error = friendlyError(
        e,
        fallback: "Couldn't start live readings. Try again.",
      );
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ble = AppServices.of(context).ble;
    return ListenableBuilder(
      listenable: ble,
      builder: (context, _) {
        final live =
            _session != null && ble.isConnectedTo(widget.device.deviceId);
        return SoftSwitcher(child: live ? _liveView(ble) : _connectView());
      },
    );
  }

  Widget _connectView() {
    return ListView(
      key: const ValueKey('connect'),
      padding: pagePadding,
      children: [
        const SizedBox(height: 32),
        EmptyView(
          illustration: const MonitorIllustration(),
          title: 'See it live',
          message:
              "Connect over Bluetooth to watch it live while you're nearby. Temperature and humidity refresh every 20 seconds, particles and AQI every 5 minutes.",
          action: FilledButton.icon(
            onPressed: _starting ? null : _start,
            icon: const Icon(Icons.bluetooth_connected),
            label: Text(_starting ? 'Connecting…' : 'Connect'),
          ),
        ),
        InlineError(_error),
      ],
    );
  }

  Widget _liveView(BleConnectionManager ble) {
    final reading = _latest;
    return ListView(
      key: const ValueKey('live'),
      padding: pagePadding,
      children: [
        AqiTile(
          aqi: reading?.aqi,
          caption: _receivedAt == null
              ? 'Waiting for a sample…'
              : 'Live · ${DateFormat.Hms().format(_receivedAt!)}',
        ),
        const SizedBox(height: 8),
        MetricGroups(
          groups: metricGroups(
            pm25: reading?.pm25,
            pm10: reading?.pm10,
            pm1: reading?.pm1,
            temperature: reading?.temperature,
            humidity: reading?.humidity,
            heatIndex: reading?.heatIndex,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'These are instant readings. Overview shows the averages uploaded every 10 minutes.',
          textAlign: TextAlign.center,
          style: Theme.of(context).mutedSmall,
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () async {
            _stop();
            await ble.disconnect();
            if (mounted) setState(() {});
          },
          icon: const Icon(Icons.bluetooth_disabled),
          label: const Text('Disconnect'),
        ),
      ],
    );
  }
}
