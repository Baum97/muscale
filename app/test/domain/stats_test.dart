import 'package:flutter_test/flutter_test.dart';
import 'package:muscale/domain/stats.dart';

void main() {
  final today = DateTime.utc(2026, 10, 15);

  group('Serie', () {
    test('zählt bis heute', () {
      expect(trackingStreak({'2026-10-13', '2026-10-14', '2026-10-15'}, today), 3);
    });
    test('heute noch leer: Serie bis gestern bleibt', () {
      expect(trackingStreak({'2026-10-13', '2026-10-14'}, today), 2);
    });
    test('Lücke beendet die Serie', () {
      expect(trackingStreak({'2026-10-12', '2026-10-14', '2026-10-15'}, today), 2);
      expect(trackingStreak({'2026-10-12'}, today), 0);
    });
  });

  test('Kennzahlen nur über Tage mit Einträgen', () {
    final stats = PeriodStats.of(
      [(kcal: 2500, protein: 160), (kcal: 0, protein: 0), (kcal: 1900, protein: 120)],
      kcalTarget: 2400,
      proteinTarget: 150,
    );
    expect(stats.trackedDays, 2);
    expect(stats.averageKcal, 2200);
    expect(stats.averageProtein, 140);
    expect(stats.proteinGoalDays, 1);
    expect(stats.withinKcalDays, 1);
  });

  test('Ohne Einträge keine Durchschnitte', () {
    final stats = PeriodStats.of(const [], kcalTarget: 2000, proteinTarget: 100);
    expect((stats.trackedDays, stats.averageKcal), (0, null));
  });
}
