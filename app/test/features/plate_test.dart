import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muscale/data/database.dart';
import 'package:muscale/data/open_food_facts.dart';
import 'package:muscale/domain/food_text.dart';
import 'package:muscale/features/capture/plate.dart';
import 'package:muscale/services/food_matcher.dart';
import 'package:muscale/services/photo_reader.dart';

class _FakeReader implements PhotoReader {
  _FakeReader({this.code, this.ocr = ''});
  final String? code;
  final String ocr;

  @override
  Future<String?> barcode(String path) async => code;

  @override
  Future<String> text(String path) async => ocr;
}

Future<void> _settle(PlateController plate) async {
  for (var i = 0; i < 50 && plate.items.any((i) => i.busy); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late AppDatabase db;
  late List<Uri> requests;
  late Map<String, dynamic> searchResult;

  OpenFoodFacts off() => OpenFoodFacts(
    client: MockClient((r) async {
      requests.add(r.url);
      if (r.url.path.contains('/product/')) {
        return http.Response(jsonEncode({'status': 0}), 200);
      }
      return http.Response.bytes(utf8.encode(jsonEncode(searchResult)), 200);
    }),
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    requests = [];
    searchResult = {'products': <Object>[]};
    await db.upsertFood(
      FoodsCompanion.insert(
        name: 'Chocos',
        brand: const Value("Kellogg's"),
        barcode: const Value('5050083000000'),
        source: FoodSource.openFoodFacts,
        kcal: const Value(375),
        servingSize: const Value(30),
      ),
    );
    await db.upsertFood(
      FoodsCompanion.insert(
        name: 'Eier',
        source: FoodSource.custom,
        kcal: const Value(155),
        servingSize: const Value(60),
      ),
    );
  });
  tearDown(() => db.close());

  test('Text: eigenes Lebensmittel ohne Netzabfrage, Stück über Portionsgröße', () async {
    final plate = PlateController(FoodMatcher(db, off()), _FakeReader());
    for (final t in parseFoodText('kelloggs chocos 20g, 2 Eier')) {
      plate.addText(t);
    }
    await _settle(plate);
    expect(requests, isEmpty);
    expect(plate.items.map((i) => i.choice?.name), ['Chocos', 'Eier']);
    expect(plate.items.map((i) => i.grams), [20, 120]);

    final n = await plate.commit(db, day: '2026-12-28', meal: Meal.breakfast);
    expect(n, 2);
    expect(plate.items, isEmpty);
    final entries = await db.watchDay('2026-12-28').first;
    expect(entries.map((e) => e.entry.amount), unorderedEquals([20.0, 120.0]));
  });

  test('Text: Unbekanntes wird online gesucht und beim Eintragen gespeichert', () async {
    searchResult = {
      'products': [
        {
          'code': '4012345000001',
          'product_name': 'Skyr Natur',
          'brands': 'Arla',
          'nutriments': {'energy-kcal_100g': 63, 'proteins_100g': 11},
        },
      ],
    };
    final plate = PlateController(FoodMatcher(db, off()), _FakeReader());
    plate.addText(parseFoodText('skyr 150').single);
    await _settle(plate);
    expect(requests, isNotEmpty);
    expect(plate.items.single.choice?.name, 'Skyr Natur');
    expect(plate.items.single.ready, isTrue);
    await plate.commit(db, day: '2026-12-28', meal: Meal.snacks);
    expect(await db.foodByBarcode('4012345000001'), isNotNull);
  });

  test('Foto: Barcode im Bild hat Vorrang vor Texterkennung', () async {
    final plate = PlateController(FoodMatcher(db, off()), _FakeReader(code: '5050083000000', ocr: 'Eier'));
    final item = plate.addPhoto('/nicht/da.jpg', amount: 40);
    await _settle(plate);
    expect(item.choice?.name, 'Chocos');
    expect(item.grams, 40);
  });

  test('Foto: Vorderseite über die Schrift, ohne Menge eine Portion', () async {
    final plate = PlateController(FoodMatcher(db, off()), _FakeReader(ocr: "Kellogg's\nCHOCOS\nmit Vollkorn 375g"));
    final item = plate.addPhoto('/nicht/da.jpg');
    await _settle(plate);
    expect(item.choice?.name, 'Chocos');
    expect(item.grams, 30);
    expect(requests, isEmpty);
  });

  test('Nicht erkannt: nicht bereit, bis etwas gewählt ist', () async {
    final plate = PlateController(FoodMatcher(db, off()), _FakeReader(ocr: '~~ ||'));
    final item = plate.addPhoto('/nicht/da.jpg', amount: 20);
    await _settle(plate);
    expect(item.choice, isNull);
    expect(item.ready, isFalse);
    expect(await plate.commit(db, day: '2026-12-28', meal: Meal.lunch), 0);

    plate.choose(item, (await db.foodByBarcode('5050083000000'))!);
    expect(item.ready, isTrue);
  });

  test('Stück ohne Portionsgröße braucht eine Menge', () {
    expect(resolveAmount(2, AmountUnit.piece, servingSize: null), isNull);
    expect(resolveAmount(null, AmountUnit.base, servingSize: null), 100);
    expect(resolveAmount(null, AmountUnit.base, servingSize: 30), 30);
  });
}
