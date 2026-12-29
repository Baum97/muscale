import 'dart:math';

import 'micros.dart';

/// Nährwerte pro 100 g bzw. 100 ml, wie auf dem Etikett. Fehlende Angaben sind null.
class Nutrients {
  const Nutrients({
    this.kcal,
    this.protein,
    this.carbs,
    this.sugar,
    this.fiber,
    this.fat,
    this.saturatedFat,
    this.monoUnsaturatedFat,
    this.polyUnsaturatedFat,
    this.salt,
    this.micros = const {},
  });

  final double? kcal;
  final double? protein;
  final double? carbs;
  final double? sugar;
  final double? fiber;
  final double? fat;
  final double? saturatedFat;
  final double? monoUnsaturatedFat;
  final double? polyUnsaturatedFat;
  final double? salt;

  /// Vitamine und Mineralstoffe in g – meist nur ein Teil oder gar keine bekannt.
  final Micros micros;

  /// Langkettige Kohlenhydrate (v. a. Stärke) = Kohlenhydrate − Zucker. Immer berechnet.
  double? get starch => carbs == null || sugar == null ? null : max(0, carbs! - sugar!);

  /// Ungesättigte Fette: exakt, wenn einfach und mehrfach ungesättigt angegeben sind, sonst Fett − gesättigte.
  double? get unsaturatedFat {
    if (monoUnsaturatedFat != null && polyUnsaturatedFat != null) return monoUnsaturatedFat! + polyUnsaturatedFat!;
    if (fat == null || saturatedFat == null) return null;
    return max(0, fat! - saturatedFat!);
  }

  /// True, wenn [unsaturatedFat] aus Fett − gesättigte berechnet ist.
  bool get unsaturatedFatIsDerived => monoUnsaturatedFat == null || polyUnsaturatedFat == null;

  /// Nährwerte für [amount] g bzw. ml.
  Nutrients forAmount(double amount) {
    final f = amount / 100;
    double? s(double? v) => v == null ? null : v * f;
    return Nutrients(
      kcal: s(kcal),
      protein: s(protein),
      carbs: s(carbs),
      sugar: s(sugar),
      fiber: s(fiber),
      fat: s(fat),
      saturatedFat: s(saturatedFat),
      monoUnsaturatedFat: s(monoUnsaturatedFat),
      polyUnsaturatedFat: s(polyUnsaturatedFat),
      salt: s(salt),
      micros: scaleMicros(micros, f),
    );
  }
}

/// Summe über mehrere Einträge. Fehlende Angaben zählen als 0; [incomplete] zeigt, ob etwas fehlte.
class NutrientTotals {
  double kcal = 0;
  double protein = 0;
  double carbs = 0;
  double sugar = 0;
  double starch = 0;
  double fiber = 0;
  double fat = 0;
  double saturatedFat = 0;
  double unsaturatedFat = 0;
  double salt = 0;
  bool incomplete = false;

  /// Summe je Mikronährstoff (g) und wie viele Einträge ihn angeben.
  final Micros micros = {};
  final Map<Micro, int> microCounts = {};
  int count = 0;

  void add(Nutrients n) {
    double v(double? x) {
      if (x == null) incomplete = true;
      return x ?? 0;
    }

    kcal += v(n.kcal);
    protein += v(n.protein);
    carbs += v(n.carbs);
    sugar += v(n.sugar);
    starch += v(n.starch);
    fiber += n.fiber ?? 0;
    fat += v(n.fat);
    saturatedFat += v(n.saturatedFat);
    unsaturatedFat += v(n.unsaturatedFat);
    salt += n.salt ?? 0;
    count++;
    for (final e in n.micros.entries) {
      micros[e.key] = (micros[e.key] ?? 0) + e.value;
      microCounts[e.key] = (microCounts[e.key] ?? 0) + 1;
    }
  }

  static NutrientTotals of(Iterable<Nutrients> items) {
    final totals = NutrientTotals();
    items.forEach(totals.add);
    return totals;
  }
}

/// Nährwerte pro 100 g eines Rezepts aus seinen Zutaten (Nährwerte pro 100, Menge) und dem Gewicht des
/// fertigen Gerichts. Fehlende Angaben einzelner Zutaten zählen als 0; ein Wert ist nur dann unbekannt, wenn ihn
/// keine Zutat angibt. Einfach/mehrfach ungesättigte Fette nur, wenn alle Zutaten sie angeben – sonst würden die
/// ungesättigten Fette zu niedrig ausfallen.
Nutrients recipeNutrientsPer100(List<(Nutrients, double)> ingredients, double totalWeight) {
  final parts = [for (final (n, amount) in ingredients) n.forAmount(amount)];
  double? sum(double? Function(Nutrients) field, {bool requireAll = false}) {
    final values = parts.map(field);
    if (requireAll && values.any((v) => v == null)) return null;
    final known = values.whereType<double>();
    return known.isEmpty ? null : known.reduce((a, b) => a + b) * 100 / totalWeight;
  }

  return Nutrients(
    kcal: sum((n) => n.kcal),
    protein: sum((n) => n.protein),
    carbs: sum((n) => n.carbs),
    sugar: sum((n) => n.sugar),
    fiber: sum((n) => n.fiber),
    fat: sum((n) => n.fat),
    saturatedFat: sum((n) => n.saturatedFat),
    monoUnsaturatedFat: sum((n) => n.monoUnsaturatedFat, requireAll: true),
    polyUnsaturatedFat: sum((n) => n.polyUnsaturatedFat, requireAll: true),
    salt: sum((n) => n.salt),
    micros: {
      for (final m in Micro.values)
        if (parts.any((p) => p.micros.containsKey(m)))
          m: parts.fold<double>(0, (a, p) => a + (p.micros[m] ?? 0)) * 100 / totalWeight,
    },
  );
}
