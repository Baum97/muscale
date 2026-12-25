import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';
import '../../domain/days.dart';
import '../../domain/stats.dart';
import '../../providers.dart';
import '../../theme.dart';
import '../../widgets/format.dart';

enum _Period {
  week('7 Tage', 7),
  month('30 Tage', 30);

  const _Period(this.label, this.days);
  final String label;
  final int days;
}

/// Ernährung im Überblick: kcal pro Tag als Balken mit Ziellinie, Durchschnitte, Eiweiß-Tage und Serie.
class NutritionStatsCard extends ConsumerStatefulWidget {
  const NutritionStatsCard({super.key});

  @override
  ConsumerState<NutritionStatsCard> createState() => _NutritionStatsCardState();
}

class _NutritionStatsCardState extends ConsumerState<NutritionStatsCard> {
  _Period _period = _Period.week;
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final targets = ref.watch(targetsProvider);
    final today = ref.watch(currentDayProvider);
    final from = today.subtract(Duration(days: _period.days - 1));
    final totals = ref.watch(dayTotalsProvider((dayKey(from), dayKey(today)))).value ?? const <String, DayTotals>{};
    final tracked = ref.watch(trackedDaysProvider).value ?? const <String>{};
    final days = [for (var i = 0; i < _period.days; i++) from.add(Duration(days: i))];
    final values = [for (final d in days) totals[dayKey(d)]];
    final kcalTarget = targets?.calorieTarget ?? 0;
    final stats = PeriodStats.of(
      [for (final v in values) (kcal: v?.kcal ?? 0, protein: v?.protein ?? 0)],
      kcalTarget: kcalTarget,
      proteinTarget: targets?.macros.protein ?? 0,
    );
    final streak = trackingStreak(tracked, today);
    final selected = _selected != null && _selected! < days.length ? _selected : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('Ernährung', style: theme.textTheme.titleMedium)),
                SegmentedButton<_Period>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: [for (final p in _Period.values) ButtonSegment(value: p, label: Text(p.label))],
                  selected: {_period},
                  onSelectionChanged: (s) => setState(() {
                    _period = s.single;
                    _selected = null;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 20,
              child: Text(
                selected == null
                    ? 'Kalorien pro Tag · Ziel ${kcal(kcalTarget)}'
                    : '${DateFormat('EEE, d. MMM', 'de').format(days[selected])}: '
                          '${kcal(values[selected]?.kcal.round() ?? 0)} · '
                          '${grams(values[selected]?.protein.roundToDouble() ?? 0)} Eiweiß',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, 140);
                void pick(Offset p) {
                  final i = (p.dx / size.width * days.length).floor().clamp(0, days.length - 1);
                  if (i != _selected) setState(() => _selected = i);
                }

                return GestureDetector(
                  onTapDown: (d) => pick(d.localPosition),
                  onHorizontalDragUpdate: (d) => pick(d.localPosition),
                  child: CustomPaint(
                    size: size,
                    painter: _BarsPainter(
                      values: [for (final v in values) v?.kcal ?? 0],
                      target: kcalTarget.toDouble(),
                      bar: scheme.primary,
                      over: scheme.tertiary,
                      track: scheme.surfaceContainerHighest,
                      line: scheme.onSurfaceVariant,
                      selected: selected,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(shortDate(days.first), style: theme.textTheme.labelSmall),
                Text('Heute', style: theme.textTheme.labelSmall),
              ],
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, c) => Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in <Widget>[
                    _Metric(label: 'Ø Kalorien', value: kcal(stats.averageKcal?.round())),
                    _Metric(
                      label: 'Ø Eiweiß',
                      value: stats.averageProtein == null ? '–' : grams(stats.averageProtein!.roundToDouble()),
                      color: MacroColors.protein(theme.brightness),
                    ),
                    _Metric(
                      label: 'Eiweißziel erreicht',
                      value: '${stats.proteinGoalDays} / ${stats.trackedDays} Tage',
                    ),
                    _Metric(
                      label: 'Im Kalorienziel ±10 %',
                      value: '${stats.withinKcalDays} / ${stats.trackedDays} Tage',
                    ),
                    _Metric(
                      label: 'Serie',
                      value: '$streak ${streak == 1 ? 'Tag' : 'Tage'}',
                      icon: Icons.local_fire_department_rounded,
                    ),
                  ])
                    SizedBox(width: (c.maxWidth - 8) / 2, child: m),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, this.color, this.icon});
  final String label;
  final String value;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 18, color: scheme.tertiary), const SizedBox(width: 4)],
              Text(
                value,
                style: theme.textTheme.titleSmall?.copyWith(color: color, fontFeatures: tabularFigures),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.values,
    required this.target,
    required this.bar,
    required this.over,
    required this.track,
    required this.line,
    required this.selected,
  });

  final List<double> values;
  final double target;
  final Color bar;
  final Color over;
  final Color track;
  final Color line;
  final int? selected;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final top = max(values.fold<double>(0, max), target) * 1.15;
    if (top <= 0) return;
    final slot = size.width / values.length;
    final width = max(2.0, min(slot * 0.62, 28.0));
    final radius = Radius.circular(min(width / 2, 6));
    double y(double v) => size.height - v / top * size.height;

    for (var i = 0; i < values.length; i++) {
      final cx = slot * i + slot / 2;
      final rect = Rect.fromLTRB(cx - width / 2, 0, cx + width / 2, size.height);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), Paint()..color = track.withValues(alpha: 0.5));
      final v = values[i];
      if (v <= 0) continue;
      final over = target > 0 && v > target * 1.1;
      final color = (over ? this.over : bar).withValues(alpha: selected == null || selected == i ? 1 : 0.45);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(rect.left, y(v), rect.right, size.height), radius),
        Paint()..color = color,
      );
    }

    if (target > 0) {
      // Gestrichelte Ziellinie.
      final paint = Paint()
        ..color = line
        ..strokeWidth = 1.2;
      final ty = y(target);
      for (double x = 0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, ty), Offset(min(x + 4, size.width), ty), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.selected != selected ||
      old.target != target ||
      old.bar != bar ||
      old.track != track ||
      !_sameValues(old.values, values);

  static bool _sameValues(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
