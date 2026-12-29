import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/database.dart';
import '../../domain/days.dart';
import '../../domain/macros.dart';
import '../../domain/nutrients.dart';
import '../../domain/targets.dart';
import '../../providers.dart';
import '../../theme.dart';
import '../../domain/micros.dart';
import '../../widgets/micros_view.dart';
import '../../widgets/format.dart';
import '../../widgets/progress_ring.dart';
import '../capture/text_entry.dart';
import '../food/add_food.dart';
import '../info/info_screen.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  Future<void> _pickDay(BuildContext context, WidgetRef ref) async {
    final now = ref.read(currentDayProvider);
    final picked = await showDatePicker(
      context: context,
      initialDate: ref.read(selectedDayProvider),
      firstDate: DateTime.utc(2020),
      lastDate: now,
    );
    if (picked != null) ref.read(selectedDayProvider.notifier).select(picked);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(selectedDayProvider);
    final key = dayKey(day);
    final hidden = ref.watch(hiddenEntriesProvider);
    final entries = (ref.watch(dayEntriesProvider(key)).value ?? const <EntryWithFood>[])
        .where((e) => !hidden.contains(e.entry.id))
        .toList();
    final complete = ref.watch(dayCompleteProvider(key)).value ?? false;
    final targets = ref.watch(targetsProvider);
    final totals = NutrientTotals.of(entries.map((e) => e.nutrients));
    final now = ref.watch(currentDayProvider);
    final isToday = day == now;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _pickDay(context, ref),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: Text(_dayTitle(day, now), overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 4),
                const Icon(Icons.expand_more_rounded, size: 22),
              ],
            ),
          ),
        ),
        actions: [
          if (!isToday)
            TextButton(onPressed: () => ref.read(selectedDayProvider.notifier).showToday(), child: const Text('Heute')),
          IconButton(
            tooltip: 'Wissen',
            icon: const Icon(Icons.school_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InfoScreen())),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.photo_camera_rounded),
        label: const Text('Erfassen'),
        onPressed: () => openCapture(context, day: key, meal: isToday ? mealForNow() : Meal.snacks),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        children: [
          _WeekStrip(selected: day, today: now, target: targets?.calorieTarget),
          const SizedBox(height: 12),
          if (targets != null) _SummaryCard(totals: totals, targets: targets),
          if (entries.isNotEmpty) ...[const SizedBox(height: 12), _MicrosCard(totals: totals)],
          const SizedBox(height: 12),
          _WaterCard(day: key),
          const SizedBox(height: 12),
          for (final meal in Meal.values)
            _MealSection(
              meal: meal,
              day: day,
              today: now,
              entries: entries.where((e) => e.entry.meal == meal).toList(),
            ),
          Card(
            color: complete ? theme.colorScheme.secondaryContainer : null,
            child: CheckboxListTile(
              value: complete,
              onChanged: (v) {
                HapticFeedback.selectionClick();
                ref.read(databaseProvider).setDayComplete(key, v ?? false);
              },
              title: const Text('Tag vollständig getrackt'),
              subtitle: const Text('Nur vollständige Tage zählen für deinen gemessenen Bedarf.'),
            ),
          ),
        ],
      ),
    );
  }
}

String _dayTitle(DateTime day, DateTime today) {
  final diff = daysBetween(day, today);
  if (diff == 0) return 'Heute';
  if (diff == 1) return 'Gestern';
  return DateFormat('EEE, d. MMMM', 'de').format(day);
}

/// Mahlzeit passend zur Uhrzeit (für Scans ohne gewählte Mahlzeit).
Meal mealForNow() {
  final hour = DateTime.now().hour;
  if (hour < 11) return Meal.breakfast;
  if (hour < 15) return Meal.lunch;
  if (hour >= 17 && hour < 22) return Meal.dinner;
  return Meal.snacks;
}

/// Woche Mo–So: Tag antippen zum Wechseln, wischen für die Woche davor/danach. Ein kleiner Ring zeigt je Tag,
/// wie viel vom Kalorienziel gegessen wurde.
class _WeekStrip extends ConsumerWidget {
  const _WeekStrip({required this.selected, required this.today, required this.target});
  final DateTime selected;
  final DateTime today;
  final int? target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final monday = selected.subtract(Duration(days: selected.weekday - 1));
    final days = [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];
    final totals = ref.watch(dayTotalsProvider((dayKey(days.first), dayKey(days.last)))).value ?? const {};
    final palette = ref.watch(paletteProvider);

    void shiftWeek(int weeks) {
      final target = selected.add(Duration(days: 7 * weeks));
      ref.read(selectedDayProvider.notifier).select(target.isAfter(today) ? today : target);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() < 200) return;
        HapticFeedback.selectionClick();
        shiftWeek(v > 0 ? -1 : 1);
      },
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            for (final d in days)
              Expanded(
                child: _DayCell(
                  day: d,
                  selected: d == selected,
                  isToday: d == today,
                  enabled: !d.isAfter(today),
                  progress: target == null || target! <= 0 ? 0 : (totals[dayKey(d)]?.kcal ?? 0) / target!,
                  ringColor: ringColors(scheme, palette).last,
                  onTap: () => ref.read(selectedDayProvider.notifier).select(d),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.selected,
    required this.isToday,
    required this.enabled,
    required this.progress,
    required this.ringColor,
    required this.onTap,
  });

  final DateTime day;
  final bool selected;
  final bool isToday;
  final bool enabled;
  final double progress;
  final Color ringColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant.withValues(alpha: enabled ? 1 : 0.4);
    return Semantics(
      button: true,
      selected: selected,
      label: DateFormat('EEEE, d. MMMM', 'de').format(day),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              Text(
                DateFormat('EEEEE', 'de').format(day),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: isToday ? scheme.primary : muted,
                  fontWeight: isToday ? FontWeight.w700 : null,
                ),
              ),
              const SizedBox(height: 4),
              ProgressRing(
                progress: enabled ? progress : 0,
                colors: [ringColor],
                size: 38,
                strokeWidth: 3,
                child: Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: selected ? scheme.primary : null, shape: BoxShape.circle),
                  child: Text(
                    '${day.day}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: selected ? scheme.onPrimary : (enabled ? scheme.onSurface : muted),
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends ConsumerWidget {
  const _SummaryCard({required this.totals, required this.targets});
  final NutrientTotals totals;
  final Targets targets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final b = theme.brightness;
    final eaten = totals.kcal.round();
    final left = targets.calorieTarget - eaten;
    final m = targets.macros;
    final numberStyle = theme.textTheme.displaySmall?.copyWith(fontFeatures: tabularFigures, height: 1);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        child: Column(
          children: [
            Row(
              children: [
                ProgressRing(
                  progress: eaten / targets.calorieTarget,
                  colors: ringColors(scheme, ref.watch(paletteProvider)),
                  size: 156,
                  strokeWidth: 16,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(number(left.abs().toDouble()), style: numberStyle),
                      const SizedBox(height: 2),
                      Text(
                        left >= 0 ? 'kcal übrig' : 'kcal drüber',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: left >= 0 ? scheme.onSurfaceVariant : scheme.error,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Stat(label: 'Gegessen', value: kcal(eaten)),
                      const SizedBox(height: 12),
                      _Stat(label: 'Tagesziel', value: kcal(targets.calorieTarget)),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          targets.fromCheckIn ? 'Aus deinem Check-in' : 'Startschätzung',
                          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSecondaryContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: _MacroGauge(
                    label: 'Eiweiß',
                    color: MacroColors.protein(b),
                    value: totals.protein,
                    target: m.protein,
                  ),
                ),
                Expanded(
                  child: _MacroGauge(
                    label: 'Kohlenhydrate',
                    color: MacroColors.carbs(b),
                    value: totals.carbs,
                    target: m.carbs,
                  ),
                ),
                Expanded(
                  child: _MacroGauge(label: 'Fett', color: MacroColors.fat(b), value: totals.fat, target: m.fat),
                ),
              ],
            ),
            Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 12),
                title: Text('Details', style: theme.textTheme.labelLarge),
                children: [
                  _DetailGroup(
                    title: 'Kohlenhydrate',
                    color: MacroColors.carbs(b),
                    rows: [
                      ('Kurzkettig (Zucker)', grams(totals.sugar)),
                      ('Langkettig (Stärke) ≈', grams(totals.starch)),
                      ('Ballaststoffe · Richtwert ${grams(MacroTargets.fiberGuide)}', grams(totals.fiber)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _DetailGroup(
                    title: 'Fett',
                    color: MacroColors.fat(b),
                    rows: [
                      (
                        'Gesättigt · unter '
                            '${grams(MacroTargets.saturatedFatLimit(targets.calorieTarget.toDouble()).roundToDouble())}',
                        grams(totals.saturatedFat),
                      ),
                      ('Ungesättigt ≈', grams(totals.unsaturatedFat)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _DetailGroup(
                    title: 'Sonstiges',
                    color: scheme.outline,
                    rows: [('Salz · unter 6 g', grams(totals.salt))],
                  ),
                  if (totals.incomplete)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        'Bei manchen Lebensmitteln fehlen Angaben.',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Vitamine und Mineralstoffe des Tages – eingeklappt, oben die Zahl der bekannten.
class _MicrosCard extends ConsumerWidget {
  const _MicrosCard({required this.totals});
  final NutrientTotals totals;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final sex = ref.watch(profileProvider).value?.sex;
    final known = totals.micros.length;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          leading: Icon(Icons.eco_outlined, color: theme.colorScheme.primary),
          title: const Text('Vitamine & Mineralstoffe'),
          subtitle: Text(
            known == 0 ? 'Keine Angaben zu den heutigen Lebensmitteln' : '$known von ${Micro.values.length} bekannt',
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [MicroList(values: totals.micros, sex: sex, counts: totals.microCounts, entries: totals.count)],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        Text(value, style: theme.textTheme.titleLarge?.copyWith(fontFeatures: tabularFigures)),
      ],
    );
  }
}

/// Kleiner Ring pro Makro mit Prozent in der Mitte und „gegessen / Ziel“ darunter.
class _MacroGauge extends StatelessWidget {
  const _MacroGauge({required this.label, required this.color, required this.value, required this.target});
  final String label;
  final Color color;
  final double value;
  final double target;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = target <= 0 ? 0.0 : value / target;
    return Column(
      children: [
        ProgressRing(
          progress: progress,
          colors: [color],
          size: 64,
          strokeWidth: 7,
          child: Text(
            '${(progress * 100).round()} %',
            style: theme.textTheme.labelMedium?.copyWith(fontFeatures: tabularFigures),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: theme.textTheme.labelLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(
          '${number(value.roundToDouble())} / ${grams(target.roundToDouble())}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontFeatures: tabularFigures,
          ),
        ),
      ],
    );
  }
}

class _DetailGroup extends StatelessWidget {
  const _DetailGroup({required this.title, required this.color, required this.rows});
  final String title;
  final Color color;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Text(title, style: theme.textTheme.labelLarge),
          ],
        ),
        for (final (name, v) in rows)
          Padding(
            padding: const EdgeInsets.only(left: 16, top: 6),
            child: Row(
              children: [
                Expanded(child: Text(name, style: theme.textTheme.bodyMedium)),
                Text(v, style: theme.textTheme.bodyMedium?.copyWith(fontFeatures: tabularFigures)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Wasser: Gläser à 250 ml antippen; Ziel nach Körpergewicht.
class _WaterCard extends ConsumerWidget {
  const _WaterCard({required this.day});
  final String day;

  static const glassMl = 250;
  static const _water = Color(0xFF3B9BE0);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ml = ref.watch(waterProvider(day)).value ?? 0;
    final target = ref.watch(waterTargetProvider);
    final glasses = (target / glassMl).ceil();
    final filled = ml ~/ glassMl;
    final db = ref.read(databaseProvider);
    String liters(int v) => '${NumberFormat('0.0#', 'de').format(v / 1000)} l';

    void change(int delta) {
      HapticFeedback.selectionClick();
      db.addWater(day, delta);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _water.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.water_drop_rounded, color: _water, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Wasser', style: theme.textTheme.titleMedium),
                      Text(
                        '${liters(ml)} von ${liters(target)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Ein Glas weniger',
                  onPressed: ml > 0 ? () => change(-glassMl) : null,
                  icon: const Icon(Icons.remove_rounded),
                ),
                IconButton.filledTonal(
                  tooltip: 'Ein Glas (250 ml)',
                  onPressed: () => change(glassMl),
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                for (var i = 0; i < glasses; i++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: '${i + 1} ${i == 0 ? 'Glas' : 'Gläser'}',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        // Segment antippen: bis hierhin füllen – oder das letzte volle Glas wieder leeren.
                        onTap: () => change(((i + 1 == filled ? i : i + 1) * glassMl) - ml),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            height: 10,
                            decoration: BoxDecoration(
                              color: i < filled ? _water : scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

enum _MealAction { copyFromPrevious, copyToToday, clear }

class _MealSection extends ConsumerWidget {
  const _MealSection({required this.meal, required this.day, required this.today, required this.entries});
  final Meal meal;
  final DateTime day;
  final DateTime today;
  final List<EntryWithFood> entries;

  Future<void> _onAction(BuildContext context, WidgetRef ref, _MealAction action) async {
    final db = ref.read(databaseProvider);
    final messenger = ScaffoldMessenger.of(context);
    final key = dayKey(day);
    void show(String text, {SnackBarAction? action}) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));

    switch (action) {
      case _MealAction.copyFromPrevious:
        final previous = dayKey(day.subtract(const Duration(days: 1)));
        final n = await db.copyMeal(fromDay: previous, meal: meal, toDay: key);
        show(
          n == 0
              ? 'Am Vortag war bei ${meal.label} nichts eingetragen.'
              : '$n ${n == 1 ? 'Eintrag' : 'Einträge'} übernommen.',
        );
      case _MealAction.copyToToday:
        final n = await db.copyMeal(fromDay: key, meal: meal, toDay: dayKey(today));
        show('$n ${n == 1 ? 'Eintrag' : 'Einträge'} nach heute kopiert.');
      case _MealAction.clear:
        final removed = await db.clearMeal(key, meal);
        show(
          '${meal.label} geleert',
          action: SnackBarAction(label: 'Rückgängig', onPressed: () => db.restoreEntries(removed)),
        );
    }
  }

  void _delete(BuildContext context, WidgetRef ref, EntryWithFood e) {
    final db = ref.read(databaseProvider);
    final hidden = ref.read(hiddenEntriesProvider.notifier);
    hidden.hide(e.entry.id);
    db.deleteEntry(e.entry.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${e.food.name} gelöscht'),
          action: SnackBarAction(
            label: 'Rückgängig',
            onPressed: () async {
              await db.restoreEntry(e.entry);
              hidden.show(e.entry.id);
            },
          ),
        ),
      );
  }

  void _edit(BuildContext context, EntryWithFood e) {
    if (e.isQuickAdd) {
      showQuickAddSheet(context, day: e.entry.day, meal: e.entry.meal, entry: e);
    } else {
      showAmountSheet(context, food: e.food, day: e.entry.day, meal: e.entry.meal, entry: e.entry);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final totals = NutrientTotals.of(entries.map((e) => e.nutrients));
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontFeatures: tabularFigures);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(12)),
                  child: Icon(mealIcon(meal), color: scheme.onSecondaryContainer, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(meal.label, style: theme.textTheme.titleMedium),
                      Text(
                        entries.isEmpty
                            ? 'Noch nichts eingetragen'
                            : '${kcal(totals.kcal.round())} · E ${number(totals.protein.roundToDouble())} · '
                                  'K ${number(totals.carbs.roundToDouble())} · F ${number(totals.fat.roundToDouble())} g',
                        style: muted,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: '${meal.label} hinzufügen',
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () => showAddFoodSheet(context, ref, day: dayKey(day), meal: meal),
                ),
                PopupMenuButton<_MealAction>(
                  tooltip: 'Mehr',
                  icon: const Icon(Icons.more_vert_rounded),
                  onSelected: (a) => _onAction(context, ref, a),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: _MealAction.copyFromPrevious, child: Text('Vom Vortag übernehmen')),
                    if (day != today && entries.isNotEmpty)
                      const PopupMenuItem(value: _MealAction.copyToToday, child: Text('Nach heute kopieren')),
                    if (entries.isNotEmpty)
                      const PopupMenuItem(value: _MealAction.clear, child: Text('Mahlzeit leeren')),
                  ],
                ),
              ],
            ),
          ),
          for (final e in entries)
            Dismissible(
              key: ValueKey(e.entry.id),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                color: scheme.errorContainer,
                child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
              ),
              onDismissed: (_) => _delete(context, ref, e),
              child: ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                title: Text(e.food.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  [
                    e.isQuickAdd ? 'Schnelleintrag' : '${number(e.entry.amount)} ${e.food.isLiquid ? 'ml' : 'g'}',
                    if (e.nutrients.protein case final p?) '${grams(p.roundToDouble())} Eiweiß',
                  ].join(' · '),
                  style: muted,
                ),
                trailing: Text(
                  kcal(e.nutrients.kcal?.round()),
                  style: theme.textTheme.labelLarge?.copyWith(fontFeatures: tabularFigures),
                ),
                onTap: () => _edit(context, e),
              ),
            ),
          if (entries.isNotEmpty) const SizedBox(height: 8),
        ],
      ),
    );
  }
}
