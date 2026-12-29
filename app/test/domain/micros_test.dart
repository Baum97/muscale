import 'package:flutter_test/flutter_test.dart';
import 'package:muscale/data/open_food_facts.dart';
import 'package:muscale/domain/energy.dart';
import 'package:muscale/domain/micros.dart';
import 'package:muscale/domain/nutrients.dart';

void main() {
  test('Open Food Facts: Vitamine/Mineralstoffe in g, Unsinn verworfen', () {
    final food = parseProduct('1', {
      'product_name': 'Cornflakes',
      'nutriments': {
        'energy-kcal_100g': 380,
        'vitamin-c_100g': 0.0425,
        'iron_100g': '0,008',
        'vitamin-b12_100g': 0.0000021,
        'calcium_100g': 50, // offensichtlich falsch (50 g pro 100 g)
        'unbekannt_100g': 1,
      },
    });
    final micros = decodeMicros(food.micros.value);
    expect(micros.keys, unorderedEquals([Micro.vitaminC, Micro.iron, Micro.vitaminB12]));
    expect(formatMicro(Micro.vitaminC, micros[Micro.vitaminC]!), '43 mg');
    expect(formatMicro(Micro.iron, micros[Micro.iron]!), '8 mg');
    expect(formatMicro(Micro.vitaminB12, micros[Micro.vitaminB12]!), '2,1 µg');
  });

  test('ohne Angaben: nichts gespeichert', () {
    expect(parseProduct('1', {'nutriments': <String, Object>{}}).micros.value, isNull);
    expect(decodeMicros(null), isEmpty);
    expect(decodeMicros('kaputt{'.replaceAll('{', '"')), isEmpty);
  });

  test('Menge, Tagessumme und Rezept', () {
    const milk = Nutrients(kcal: 64, micros: {Micro.calcium: 0.12});
    const oats = Nutrients(kcal: 372, micros: {Micro.iron: 0.0045, Micro.magnesium: 0.13});
    expect(milk.forAmount(250).micros[Micro.calcium], closeTo(0.3, 1e-9));

    final day = NutrientTotals.of([milk.forAmount(200), oats.forAmount(50), const Nutrients(kcal: 100)]);
    expect(day.count, 3);
    expect(day.micros[Micro.calcium], closeTo(0.24, 1e-9));
    expect(day.microCounts[Micro.calcium], 1);

    final porridge = recipeNutrientsPer100([(milk, 200), (oats, 50)], 250);
    expect(porridge.micros[Micro.calcium], closeTo(0.24 * 100 / 250, 1e-9));
    expect(porridge.micros[Micro.iron], closeTo(0.00225 * 100 / 250, 1e-9));
    expect(porridge.micros.containsKey(Micro.vitaminC), isFalse);
  });

  test('Referenzwerte nach Geschlecht', () {
    expect(Micro.iron.reference(Sex.female), 14);
    expect(Micro.iron.reference(Sex.male), 11);
    expect(Micro.iron.reference(Sex.diverse), 12.5);
    expect(Micro.zinc.reference(null), 11);
  });
}
