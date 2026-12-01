import 'package:flutter/material.dart';

import '../../api/models.dart';
import '../../errors.dart';
import '../../services.dart';
import '../../tokens.g.dart';
import '../../widgets/aqi_chart.dart';
import '../../widgets/history_series.dart';
import '../../widgets/keep_last.dart';
import '../../widgets/monitor_illustration.dart';
import '../../widgets/poller.dart';
import '../../widgets/sections.dart';
import '../../widgets/soft_card.dart';
import '../../widgets/states.dart';
import '../../widgets/tiles.dart';

/// The Overview tab: the latest uploaded reading and the AQI history.
class OverviewTab extends StatefulWidget {
  const OverviewTab({
    super.key,
    required this.device,
    required this.current,
    required this.reloadCurrent,
  });

  final Device device;

  /// Owned by the monitor screen, which also shows it in the top bar.
  final KeepLast<CurrentReading?> current;
  final Future<void> Function() reloadCurrent;

  @override
  State<OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<OverviewTab>
    with AutomaticKeepAliveClientMixin {
  static const _timelines = {
    'daily': '24 h',
    'weekly': '7 d',
    'monthly': '30 d',
    'yearly': '12 mo',
  };

  late final _current = widget.current;

  /// Every range at once, so picking 24 h, 7 d, 30 d or 12 mo only switches
  /// what's shown. Refreshed together on each poll.
  final _history = KeepLast<Map<String, List<HistoricalPoint>>>();
  String _timeline = 'daily';

  /// Pauses while another tab is showing.
  late final _poller = Poller(
    interval: const Duration(minutes: 1),
    onTick: _loadHistory,
  );

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _poller.watch(context);
  }

  @override
  void dispose() {
    _poller.dispose();
    _history.dispose();
    super.dispose();
  }

  Future<void> _load() => Future.wait([_loadCurrent(), _loadHistory()]);

  Future<void> _loadCurrent() => widget.reloadCurrent();

  Future<void> _loadHistory() {
    final api = AppServices.of(context).api;
    final id = widget.device.id;
    return _history.load(() async {
      final ranges = _timelines.keys.toList();
      final results = await Future.wait(
        ranges.map((range) => api.historical(id, range)),
      );
      return {for (var i = 0; i < ranges.length; i++) ranges[i]: results[i]};
    });
  }

  /// The chart for the selected range, or the skeleton it fades in from.
  Widget _historyBody() {
    if (_history.isFirstLoad) {
      return const Skeleton(
        key: ValueKey('loading'),
        label: 'Loading AQI history',
        child: SkeletonBlock(height: 220, radius: AiqRadii.md),
      );
    }
    if (!_history.hasData) {
      return KeyedSubtree(
        key: const ValueKey('error'),
        child: ErrorView(
          message: _message(_history.error),
          onRetry: _loadHistory,
        ),
      );
    }
    final slots = buildHistorySeries(
      _history.data![_timeline] ?? const [],
      _timeline,
    );
    return Column(
      key: const ValueKey('history'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_history.error != null)
          QuietNote(updatedAt: _history.updatedAt, onRetry: _loadHistory),
        SizedBox(
          height: 220,
          // Each range fades into the next; a refresh of the same range
          // animates inside the chart instead.
          child: SoftSwitcher(
            child: slots.any((s) => s.aqi != null)
                ? AqiHistoryChart(key: ValueKey(_timeline), slots: slots)
                : Center(
                    key: ValueKey('empty-$_timeline'),
                    child: const Text('No data for this period.'),
                  ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: pagePadding,
        children: [
          ListenableBuilder(
            listenable: _current,
            builder: (context, _) => SoftSwitcher(
              child: Builder(
                key: ValueKey(
                  _current.isFirstLoad
                      ? 'loading'
                      : _current.hasData
                      ? 'reading'
                      : 'error',
                ),
                builder: (context) {
                  if (_current.isFirstLoad) {
                    return const _CurrentSkeleton();
                  }
                  if (!_current.hasData) {
                    return ErrorView(
                      message: _message(_current.error),
                      onRetry: _loadCurrent,
                    );
                  }
                  final current = _current.data;
                  final note = _current.error == null
                      ? null
                      : QuietNote(
                          updatedAt: _current.updatedAt,
                          onRetry: _loadCurrent,
                        );
                  if (current == null) {
                    return Column(
                      children: [
                        ?note,
                        const EmptyView(
                          illustration: MonitorIllustration(size: 110),
                          title: 'No readings yet',
                          message:
                              'The first reading appears shortly after the monitor joins WiFi.',
                        ),
                      ],
                    );
                  }
                  final m = current.metrics;
                  final hasData = current.sampleCount > 0;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ?note,
                      AqiTile(aqi: hasData ? m.aqi : null),
                      const SizedBox(height: 16),
                      MetricGroups(
                        groups: metricGroups(
                          pm25: hasData ? m.pm25 : null,
                          pm10: hasData ? m.pm10 : null,
                          pm1: hasData ? m.pm1 : null,
                          temperature: hasData ? m.temperature : null,
                          humidity: hasData ? m.humidity : null,
                          heatIndex: hasData ? m.heatIndex : null,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SectionLabel('History'),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    for (final entry in _timelines.entries)
                      ButtonSegment(value: entry.key, label: Text(entry.value)),
                  ],
                  selected: {_timeline},
                  onSelectionChanged: (selection) =>
                      setState(() => _timeline = selection.first),
                ),
                const SizedBox(height: 18),
                ListenableBuilder(
                  listenable: _history,
                  builder: (context, _) => SoftSwitcher(child: _historyBody()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// First-load placeholder: the AQI tile and reading cards drawn as soft shapes
/// from the real widgets, so the reading fades in without moving anything.
class _CurrentSkeleton extends StatelessWidget {
  const _CurrentSkeleton();

  @override
  Widget build(BuildContext context) {
    return Skeleton(
      label: 'Loading the latest reading',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SkeletonShape(
            radius: AiqRadii.sheet,
            child: AqiTile(aqi: null),
          ),
          const SizedBox(height: 16),
          MetricGroups(groups: metricGroups(), loading: true),
        ],
      ),
    );
  }
}

String _message(Object? error) => friendlyError(
  error ?? '',
  fallback: "Couldn't load data. Check your connection.",
);
