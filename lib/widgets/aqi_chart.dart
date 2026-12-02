import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../aqi.dart';
import '../theme.dart';
import '../tokens.g.dart';
import 'history_series.dart';

/// The AQI history line for one range, from [buildHistorySeries]. Gaps
/// without readings break the line; a lone reading shows as a dot.
class AqiHistoryChart extends StatelessWidget {
  const AqiHistoryChart({super.key, required this.slots});

  /// Every bucket of the timeline; empty buckets break the line.
  final List<HistorySlot> slots;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Axis labels scale with the system text size, so size the y-axis gutter
    // from the widest label instead of a fixed width.
    const axisStyle = TextStyle(fontSize: 10);
    final textScaler = MediaQuery.textScalerOf(context);
    final leftAxisWidth =
        (TextPainter(
          text: const TextSpan(text: '000', style: axisStyle),
          textDirection: Directionality.of(context),
          textScaler: textScaler,
        )..layout()).width +
        8;
    final spots = [
      for (var i = 0; i < slots.length; i++)
        if (slots[i].aqi case final aqi?)
          FlSpot(i.toDouble(), aqi.toDouble())
        else
          FlSpot.nullSpot,
    ];
    // A reading with no neighbouring readings can't be drawn as a line.
    bool hasData(int i) => i >= 0 && i < slots.length && slots[i].aqi != null;
    final isolated = {
      for (var i = 0; i < slots.length; i++)
        if (hasData(i) && !hasData(i - 1) && !hasData(i + 1)) i,
    };
    final maxAqi = spots
        .where((s) => s.isNotNull())
        .map((s) => s.y)
        .fold<double>(50, (a, b) => a > b ? a : b);
    final step = (slots.length / 4).ceil().clamp(1, slots.length);
    final latest = slots.lastWhere((s) => s.aqi != null);
    final missing = slots.where((s) => s.aqi == null).length;
    return Semantics(
      label:
          'AQI history chart, ${slots.length} periods'
          '${missing > 0 ? ', $missing without data' : ''}, latest ${latest.aqi} '
          '(${aqiInfo(latest.aqi).label}) at ${latest.tooltipLabel}',
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: (slots.length - 1).toDouble(),
          minY: 0,
          maxY: (maxAqi * 1.2).ceilToDouble(),
          gridData: FlGridData(
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(
              color: Theme.of(context).colorScheme.outlineVariant,
              strokeWidth: 1,
              dashArray: const [1, 6],
            ),
          ),
          borderData: FlBorderData(show: false),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              fitInsideHorizontally: true,
              getTooltipItems: (touched) => [
                for (final spot in touched)
                  LineTooltipItem(
                    '${slots[spot.x.round()].tooltipLabel}\n'
                    'AQI ${spot.y.round()}',
                    TextStyle(color: scheme.onInverseSurface, fontSize: 12),
                  ),
              ],
              getTooltipColor: (_) => scheme.inverseSurface,
            ),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: leftAxisWidth,
                // Skip the off-grid top and bottom edge labels, which would
                // crowd the nearest gridline label.
                getTitlesWidget: (value, meta) =>
                    (value == meta.max || value == meta.min) &&
                        value % meta.appliedInterval != 0
                    ? const SizedBox.shrink()
                    : SideTitleWidget(
                        meta: meta,
                        child: Text(
                          meta.formattedValue,
                          style: axisStyle,
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: step.toDouble(),
                getTitlesWidget: (value, meta) {
                  final index = value.round();
                  if (index < 0 || index >= slots.length) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(
                    meta: meta,
                    // Keep the first and last labels inside the chart.
                    fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                    child: Text(
                      slots[index].axisLabel,
                      style: axisStyle,
                      maxLines: 1,
                      softWrap: false,
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              preventCurveOverShooting: true,
              color: scheme.primary,
              barWidth: 3,
              dotData: FlDotData(
                checkToShowDot: (spot, _) =>
                    slots.length < 15 || isolated.contains(spot.x.round()),
              ),
              belowBarData: BarAreaData(
                show: true,
                color: scheme.primary.withValues(alpha: 0.12),
              ),
            ),
          ],
        ),
        // Fresh data for the same range eases into place.
        duration: calmDuration(context, AiqMotion.chart),
        curve: Curves.easeInOutCubic,
      ),
    );
  }
}
