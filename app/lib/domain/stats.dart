import 'days.dart';

/// Tage in Folge mit Einträgen, bis heute. Ist heute noch leer, zählt die Serie bis gestern (der Tag läuft noch).
int trackingStreak(Set<String> trackedDays, DateTime today) {
  var day = trackedDays.contains(dayKey(today)) ? today : today.subtract(const Duration(days: 1));
  var streak = 0;
  while (trackedDays.contains(dayKey(day))) {
    streak++;
    day = day.subtract(const Duration(days: 1));
  }
  return streak;
}

/// Kennzahlen über einen Zeitraum. Durchschnitte nur über Tage mit Einträgen – leere Tage sind meist
/// nicht getrackt und würden den Schnitt verfälschen.
class PeriodStats {
  const PeriodStats({
    required this.trackedDays,
    required this.averageKcal,
    required this.averageProtein,
    required this.proteinGoalDays,
    required this.withinKcalDays,
  });

  final int trackedDays;
  final double? averageKcal;
  final double? averageProtein;

  /// Tage, an denen mindestens 90 % des Eiweißziels erreicht wurden.
  final int proteinGoalDays;

  /// Tage innerhalb ±10 % des Kalorienziels.
  final int withinKcalDays;

  static PeriodStats of(
    Iterable<({double kcal, double protein})> days, {
    required int kcalTarget,
    required double proteinTarget,
  }) {
    final list = days.where((d) => d.kcal > 0).toList();
    if (list.isEmpty) {
      return const PeriodStats(
        trackedDays: 0,
        averageKcal: null,
        averageProtein: null,
        proteinGoalDays: 0,
        withinKcalDays: 0,
      );
    }
    double avg(double Function(({double kcal, double protein})) f) => list.map(f).reduce((a, b) => a + b) / list.length;
    return PeriodStats(
      trackedDays: list.length,
      averageKcal: avg((d) => d.kcal),
      averageProtein: avg((d) => d.protein),
      proteinGoalDays: list.where((d) => d.protein >= proteinTarget * 0.9).length,
      withinKcalDays: list.where((d) => (d.kcal - kcalTarget).abs() <= kcalTarget * 0.1).length,
    );
  }
}
