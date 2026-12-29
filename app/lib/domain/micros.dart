import 'dart:convert';

import 'energy.dart';

enum MicroGroup {
  vitamins('Vitamine'),
  minerals('Mineralstoffe');

  const MicroGroup(this.label);
  final String label;
}

/// Vitamine und Mineralstoffe. Gespeichert wird – wie bei Open Food Facts – in Gramm pro 100 g/ml; angezeigt in
/// [unit]. Referenzwerte: DGE-Referenzwerte für Erwachsene (19–65 Jahre), gerundet; nur zur Orientierung.
enum Micro {
  vitaminA('Vitamin A', 'vitamin-a', MicroGroup.vitamins, MicroUnit.microgram, male: 850, female: 700),
  vitaminD('Vitamin D', 'vitamin-d', MicroGroup.vitamins, MicroUnit.microgram, male: 20, female: 20),
  vitaminE('Vitamin E', 'vitamin-e', MicroGroup.vitamins, MicroUnit.milligram, male: 14, female: 12),
  vitaminK('Vitamin K', 'vitamin-k', MicroGroup.vitamins, MicroUnit.microgram, male: 70, female: 60),
  vitaminC('Vitamin C', 'vitamin-c', MicroGroup.vitamins, MicroUnit.milligram, male: 110, female: 95),
  thiamin('Vitamin B1', 'vitamin-b1', MicroGroup.vitamins, MicroUnit.milligram, male: 1.2, female: 1.0),
  riboflavin('Vitamin B2', 'vitamin-b2', MicroGroup.vitamins, MicroUnit.milligram, male: 1.4, female: 1.1),
  niacin('Niacin', 'vitamin-pp', MicroGroup.vitamins, MicroUnit.milligram, male: 15, female: 12),
  vitaminB6('Vitamin B6', 'vitamin-b6', MicroGroup.vitamins, MicroUnit.milligram, male: 1.6, female: 1.4),
  folate('Folat', 'vitamin-b9', MicroGroup.vitamins, MicroUnit.microgram, male: 300, female: 300),
  vitaminB12('Vitamin B12', 'vitamin-b12', MicroGroup.vitamins, MicroUnit.microgram, male: 4, female: 4),
  calcium('Calcium', 'calcium', MicroGroup.minerals, MicroUnit.milligram, male: 1000, female: 1000),
  magnesium('Magnesium', 'magnesium', MicroGroup.minerals, MicroUnit.milligram, male: 350, female: 300),
  potassium('Kalium', 'potassium', MicroGroup.minerals, MicroUnit.milligram, male: 4000, female: 4000),
  phosphorus('Phosphor', 'phosphorus', MicroGroup.minerals, MicroUnit.milligram, male: 550, female: 550),
  iron('Eisen', 'iron', MicroGroup.minerals, MicroUnit.milligram, male: 11, female: 14),
  zinc('Zink', 'zinc', MicroGroup.minerals, MicroUnit.milligram, male: 14, female: 8),
  iodine('Jod', 'iodine', MicroGroup.minerals, MicroUnit.microgram, male: 200, female: 200),
  selenium('Selen', 'selenium', MicroGroup.minerals, MicroUnit.microgram, male: 70, female: 60);

  const Micro(this.label, this.offKey, this.group, this.unit, {required this.male, required this.female});

  final String label;

  /// Schlüssel bei Open Food Facts („vitamin-c_100g“) und in der Datenbank.
  final String offKey;
  final MicroGroup group;
  final MicroUnit unit;
  final double male;
  final double female;

  /// Tagesreferenz in [unit]. Divers: Mittelwert.
  double reference(Sex? sex) => switch (sex) {
    Sex.male => male,
    Sex.female => female,
    _ => (male + female) / 2,
  };

  /// Gramm → Anzeigeeinheit.
  double display(double grams) => grams * unit.perGram;

  /// Anzeigeeinheit → Gramm.
  double toGrams(double value) => value / unit.perGram;

  static final _byKey = {for (final m in values) m.offKey: m};
  static Micro? byKey(String key) => _byKey[key];
}

enum MicroUnit {
  milligram('mg', 1000),
  microgram('µg', 1000000);

  const MicroUnit(this.symbol, this.perGram);
  final String symbol;
  final double perGram;
}

/// Mikronährstoffe in Gramm (pro 100 g oder für eine Menge). Unbekannte fehlen in der Map.
typedef Micros = Map<Micro, double>;

Micros decodeMicros(String? json) {
  if (json == null || json.isEmpty) return const {};
  final Object? raw;
  try {
    raw = jsonDecode(json);
  } on FormatException {
    return const {};
  }
  if (raw is! Map) return const {};
  return {
    for (final e in raw.entries)
      if (Micro.byKey(e.key as String) case final m? when e.value is num) m: (e.value as num).toDouble(),
  };
}

String? encodeMicros(Micros micros) {
  final known = {
    for (final e in micros.entries)
      if (e.value.isFinite && e.value >= 0) e.key.offKey: e.value,
  };
  return known.isEmpty ? null : jsonEncode(known);
}

Micros scaleMicros(Micros micros, double factor) => {for (final e in micros.entries) e.key: e.value * factor};

/// Wert in Anzeigeeinheit, sinnvoll gerundet: „0,8 mg“, „12 mg“, „140 µg“.
String formatMicro(Micro m, double grams) {
  final v = m.display(grams);
  final digits = v >= 100 ? 0 : (v >= 10 ? 0 : (v >= 1 ? 1 : 2));
  final text = v.toStringAsFixed(digits).replaceAll('.', ',');
  final trimmed = text.contains(',') ? text.replaceFirst(RegExp(r',?0+$'), '') : text;
  return '${trimmed.isEmpty ? '0' : trimmed} ${m.unit.symbol}';
}
