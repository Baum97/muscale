import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../domain/energy.dart';
import '../domain/micros.dart';
import '../domain/nutrients.dart';

part 'database.g.dart';

// Enums werden als Index gespeichert (auch in Sicherungen): neue Werte nur hinten anhängen, nie umsortieren.

enum Meal {
  breakfast('Frühstück'),
  lunch('Mittagessen'),
  dinner('Abendessen'),
  snacks('Snacks');

  const Meal(this.label);
  final String label;
}

/// quickAdd: Schnelleintrag ohne Lebensmittel – Nährwerte gelten für den ganzen Eintrag (Menge immer 100).
enum FoodSource { openFoodFacts, custom, recipe, quickAdd }

/// Profil – genau eine Zeile (id = 1).
class Profiles extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  IntColumn get sex => intEnum<Sex>()();
  IntColumn get birthYear => integer()();
  RealColumn get heightCm => real()();
  IntColumn get activity => intEnum<ActivityLevel>()();
  IntColumn get goal => intEnum<Goal>()();

  /// Tempo in Prozent des Körpergewichts pro Woche.
  RealColumn get pacePercent => real()();
  RealColumn get proteinPerKg => real()();

  /// Vom Nutzer bestätigtes Kalorienziel aus dem Check-in; null = Startschätzung verwenden.
  IntColumn get calorieTargetOverride => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Lebensmittel: Zwischenspeicher von Open Food Facts und eigene Einträge. Nährwerte pro 100 g / 100 ml.
class Foods extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get barcode => text().nullable().unique()();
  TextColumn get name => text()();
  TextColumn get brand => text().nullable()();
  BoolColumn get isLiquid => boolean().withDefault(const Constant(false))();
  RealColumn get servingSize => real().nullable()();
  IntColumn get source => intEnum<FoodSource>()();

  /// Nur Rezepte: Gewicht des fertigen Gerichts in g.
  RealColumn get recipeTotalWeight => real().nullable()();

  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  RealColumn get kcal => real().nullable()();
  RealColumn get protein => real().nullable()();
  RealColumn get carbs => real().nullable()();
  RealColumn get sugar => real().nullable()();
  RealColumn get fiber => real().nullable()();
  RealColumn get fat => real().nullable()();
  RealColumn get saturatedFat => real().nullable()();
  RealColumn get monoUnsaturatedFat => real().nullable()();
  RealColumn get polyUnsaturatedFat => real().nullable()();
  RealColumn get salt => real().nullable()();

  /// Vitamine/Mineralstoffe als JSON {"vitamin-c": 0.012, …} in g pro 100 g/ml (siehe Micro).
  TextColumn get micros => text().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

/// Zutaten eines Rezepts. Das Rezept selbst ist ein Lebensmittel (Quelle „recipe“) mit Nährwerten pro 100 g.
class RecipeIngredients extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get recipeId => integer().references(Foods, #id)();
  IntColumn get foodId => integer().references(Foods, #id)();

  /// Gramm bzw. Milliliter.
  RealColumn get amount => real()();
}

@TableIndex(name: 'diary_entries_day', columns: {#day})
class DiaryEntries extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Kalendertag „2026-10-14“.
  TextColumn get day => text()();
  IntColumn get meal => intEnum<Meal>()();
  IntColumn get foodId => integer().references(Foods, #id)();

  /// Gramm bzw. Milliliter.
  RealColumn get amount => real()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// Vom Nutzer als „vollständig getrackt“ abgehakte Tage.
class CompletedDays extends Table {
  TextColumn get day => text()();

  @override
  Set<Column> get primaryKey => {day};
}

/// Höchstens eine Wiegung pro Tag.
class WeightEntries extends Table {
  TextColumn get day => text()();
  RealColumn get kg => real()();

  @override
  Set<Column> get primaryKey => {day};
}

/// Getrunkenes Wasser pro Tag in ml.
class WaterIntakes extends Table {
  TextColumn get day => text()();
  IntColumn get ml => integer()();

  @override
  Set<Column> get primaryKey => {day};
}

extension FoodNutrients on Food {
  Nutrients get nutrients => Nutrients(
    kcal: kcal,
    protein: protein,
    carbs: carbs,
    sugar: sugar,
    fiber: fiber,
    fat: fat,
    saturatedFat: saturatedFat,
    monoUnsaturatedFat: monoUnsaturatedFat,
    polyUnsaturatedFat: polyUnsaturatedFat,
    salt: salt,
    micros: decodeMicros(micros),
  );
}

class Ingredient {
  const Ingredient(this.food, this.amount);
  final Food food;
  final double amount;
}

class EntryWithFood {
  const EntryWithFood(this.entry, this.food);
  final DiaryEntry entry;
  final Food food;

  Nutrients get nutrients => food.nutrients.forAmount(entry.amount);

  bool get isQuickAdd => food.source == FoodSource.quickAdd;
}

/// Nährwerte eines Tages (für Wochenleiste und Statistik).
class DayTotals {
  const DayTotals({required this.kcal, required this.protein, required this.carbs, required this.fat});
  final double kcal;
  final double protein;
  final double carbs;
  final double fat;
}

@DriftDatabase(tables: [Profiles, Foods, DiaryEntries, CompletedDays, WeightEntries, RecipeIngredients, WaterIntakes])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? driftDatabase(name: 'muscale'));

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(foods, foods.recipeTotalWeight);
        await m.createTable(recipeIngredients);
      }
      if (from < 3) await m.addColumn(foods, foods.isFavorite);
      if (from < 4) {
        await m.createTable(waterIntakes);
        await m.createIndex(diaryEntriesDay);
      }
      if (from < 5) {
        await m.addColumn(foods, foods.micros);
      }
    },
  );

  // Profil

  Stream<Profile?> watchProfile() => select(profiles).watchSingleOrNull();

  Future<void> saveProfile(ProfilesCompanion profile) => into(profiles).insertOnConflictUpdate(profile);

  Future<void> setCalorieTargetOverride(int? kcal) =>
      update(profiles).write(ProfilesCompanion(calorieTargetOverride: Value(kcal)));

  // Lebensmittel

  Future<Food?> foodByBarcode(String barcode) =>
      (select(foods)..where((f) => f.barcode.equals(barcode))).getSingleOrNull();

  /// Legt ein Lebensmittel an oder aktualisiert es (bei gleichem Barcode).
  Future<Food> upsertFood(FoodsCompanion food) async {
    final barcode = food.barcode.present ? food.barcode.value : null;
    if (barcode != null) {
      final existing = await foodByBarcode(barcode);
      if (existing != null) {
        await (update(
          foods,
        )..where((f) => f.id.equals(existing.id))).write(food.copyWith(updatedAt: Value(DateTime.now())));
        return (await foodByBarcode(barcode))!;
      }
    }
    return into(foods).insertReturning(food);
  }

  /// Gespeicherte Lebensmittel, deren Name oder Marke den Suchtext enthält.
  Future<List<Food>> searchFoods(String query, {int limit = 30}) {
    final pattern = '%${query.trim()}%';
    return (select(foods)
          ..where(
            (f) => (f.name.like(pattern) | f.brand.like(pattern)) & f.source.equalsValue(FoodSource.quickAdd).not(),
          )
          ..orderBy([(f) => OrderingTerm.asc(f.name)])
          ..limit(limit))
        .get();
  }

  /// Zuletzt gegessene Lebensmittel, neueste zuerst, ohne Duplikate.
  Stream<List<Food>> watchRecentFoods({int limit = 20}) {
    final lastUse = diaryEntries.createdAt.max();
    final query = select(foods).join([innerJoin(diaryEntries, diaryEntries.foodId.equalsExp(foods.id))])
      ..where(foods.source.equalsValue(FoodSource.quickAdd).not())
      ..groupBy([foods.id])
      ..orderBy([OrderingTerm.desc(lastUse)])
      ..limit(limit);
    return query.watch().map((rows) => [for (final r in rows) r.readTable(foods)]);
  }

  // Favoriten

  Stream<List<Food>> watchFavorites() =>
      (select(foods)
            ..where((f) => f.isFavorite.equals(true))
            ..orderBy([(f) => OrderingTerm.asc(f.name)]))
          .watch();

  Stream<bool> watchIsFavorite(int foodId) =>
      (select(foods)..where((f) => f.id.equals(foodId))).watchSingle().map((f) => f.isFavorite);

  Future<void> setFavorite(int foodId, bool favorite) =>
      (update(foods)..where((f) => f.id.equals(foodId))).write(FoodsCompanion(isFavorite: Value(favorite)));

  // Rezepte

  Stream<List<Food>> watchRecipes() =>
      (select(foods)
            ..where((f) => f.source.equalsValue(FoodSource.recipe))
            ..orderBy([(f) => OrderingTerm.asc(f.name)]))
          .watch();

  Future<List<Ingredient>> recipeIngredientsOf(int recipeId) async {
    final query = select(recipeIngredients).join([innerJoin(foods, foods.id.equalsExp(recipeIngredients.foodId))])
      ..where(recipeIngredients.recipeId.equals(recipeId))
      ..orderBy([OrderingTerm.asc(recipeIngredients.id)]);
    final rows = await query.get();
    return [for (final r in rows) Ingredient(r.readTable(foods), r.readTable(recipeIngredients).amount)];
  }

  /// Legt ein Rezept an oder überschreibt es. [totalWeight] = Gewicht des fertigen Gerichts (nach dem Kochen).
  Future<Food> saveRecipe({
    int? recipeId,
    required String name,
    required int portions,
    required double totalWeight,
    required List<Ingredient> ingredients,
  }) {
    final n = recipeNutrientsPer100([for (final i in ingredients) (i.food.nutrients, i.amount)], totalWeight);
    final row = FoodsCompanion(
      name: Value(name),
      source: const Value(FoodSource.recipe),
      isLiquid: const Value(false),
      servingSize: Value(totalWeight / portions),
      recipeTotalWeight: Value(totalWeight),
      kcal: Value(n.kcal),
      protein: Value(n.protein),
      carbs: Value(n.carbs),
      sugar: Value(n.sugar),
      fiber: Value(n.fiber),
      fat: Value(n.fat),
      saturatedFat: Value(n.saturatedFat),
      monoUnsaturatedFat: Value(n.monoUnsaturatedFat),
      polyUnsaturatedFat: Value(n.polyUnsaturatedFat),
      salt: Value(n.salt),
      micros: Value(encodeMicros(n.micros)),
      updatedAt: Value(DateTime.now()),
    );
    return transaction(() async {
      final int id;
      if (recipeId == null) {
        id = await into(foods).insert(row);
      } else {
        id = recipeId;
        await (update(foods)..where((f) => f.id.equals(id))).write(row);
        await (delete(recipeIngredients)..where((r) => r.recipeId.equals(id))).go();
      }
      for (final i in ingredients) {
        await into(recipeIngredients)
            .insert(RecipeIngredientsCompanion.insert(recipeId: id, foodId: i.food.id, amount: i.amount));
      }
      return (select(foods)..where((f) => f.id.equals(id))).getSingle();
    });
  }

  // Tagebuch

  Stream<List<EntryWithFood>> watchDay(String day) {
    final query = select(diaryEntries).join([innerJoin(foods, foods.id.equalsExp(diaryEntries.foodId))])
      ..where(diaryEntries.day.equals(day))
      ..orderBy([OrderingTerm.asc(diaryEntries.createdAt)]);
    return query.watch().map(
      (rows) => [for (final r in rows) EntryWithFood(r.readTable(diaryEntries), r.readTable(foods))],
    );
  }

  /// Alle Einträge in einem Zeitraum (Tagesschlüssel, einschließlich).
  Future<List<EntryWithFood>> entriesBetween(String from, String to) async {
    final query = select(diaryEntries).join([innerJoin(foods, foods.id.equalsExp(diaryEntries.foodId))])
      ..where(diaryEntries.day.isBetweenValues(from, to));
    final rows = await query.get();
    return [for (final r in rows) EntryWithFood(r.readTable(diaryEntries), r.readTable(foods))];
  }

  /// Liefert die ID des neuen Eintrags (für „Rückgängig“).
  Future<int> addEntry({required String day, required Meal meal, required int foodId, required double amount}) =>
      into(diaryEntries).insert(DiaryEntriesCompanion.insert(day: day, meal: meal, foodId: foodId, amount: amount));

  Future<void> updateEntry(int id, {required double amount, required Meal meal}) => (update(
    diaryEntries,
  )..where((e) => e.id.equals(id))).write(DiaryEntriesCompanion(amount: Value(amount), meal: Value(meal)));

  Future<void> deleteEntry(int id) => (delete(diaryEntries)..where((e) => e.id.equals(id))).go();

  /// Stellt einen gelöschten Eintrag wieder her (Rückgängig) – mit derselben ID und Uhrzeit.
  Future<void> restoreEntry(DiaryEntry entry) => into(diaryEntries).insertOnConflictUpdate(entry);

  /// Schnelleintrag: legt ein eigenes „Lebensmittel“ mit den Werten für den ganzen Eintrag an.
  Future<void> addQuickEntry({
    required String day,
    required Meal meal,
    required String name,
    required double kcal,
    double? protein,
    double? carbs,
    double? fat,
  }) => transaction(() async {
    final food = await into(foods).insertReturning(
      FoodsCompanion.insert(
        name: name,
        source: FoodSource.quickAdd,
        kcal: Value(kcal),
        protein: Value(protein),
        carbs: Value(carbs),
        fat: Value(fat),
      ),
    );
    await addEntry(day: day, meal: meal, foodId: food.id, amount: 100);
  });

  /// Werte eines Schnelleintrags ändern.
  Future<void> updateQuickEntry(
    int foodId, {
    required String name,
    required double kcal,
    double? protein,
    double? carbs,
    double? fat,
  }) => (update(foods)..where((f) => f.id.equals(foodId))).write(
    FoodsCompanion(
      name: Value(name),
      kcal: Value(kcal),
      protein: Value(protein),
      carbs: Value(carbs),
      fat: Value(fat),
      updatedAt: Value(DateTime.now()),
    ),
  );

  /// Kopiert alle Einträge einer Mahlzeit auf einen anderen Tag (und ggf. eine andere Mahlzeit). Liefert die Anzahl.
  Future<int> copyMeal({required String fromDay, required Meal meal, required String toDay, Meal? toMeal}) =>
      transaction(() async {
        final source =
            await (select(diaryEntries)
                  ..where((e) => e.day.equals(fromDay) & e.meal.equalsValue(meal))
                  ..orderBy([(e) => OrderingTerm.asc(e.createdAt)]))
                .get();
        for (final e in source) {
          var foodId = e.foodId;
          // Schnelleinträge gehören zu genau einem Eintrag – für die Kopie ein eigenes Exemplar anlegen.
          final food = await (select(foods)..where((f) => f.id.equals(e.foodId))).getSingle();
          if (food.source == FoodSource.quickAdd) {
            foodId = await into(foods).insert(food.toCompanion(false).copyWith(id: const Value.absent()));
          }
          await addEntry(day: toDay, meal: toMeal ?? meal, foodId: foodId, amount: e.amount);
        }
        return source.length;
      });

  /// Löscht alle Einträge einer Mahlzeit und gibt sie für „Rückgängig“ zurück.
  Future<List<DiaryEntry>> clearMeal(String day, Meal meal) => transaction(() async {
    final filter = diaryEntries.day.equals(day) & diaryEntries.meal.equalsValue(meal);
    final removed = await (select(diaryEntries)..where((_) => filter)).get();
    await (delete(diaryEntries)..where((_) => filter)).go();
    return removed;
  });

  Future<void> restoreEntries(List<DiaryEntry> entries) =>
      batch((b) => b.insertAllOnConflictUpdate(diaryEntries, entries));

  /// Alle Tage mit mindestens einem Eintrag.
  Stream<Set<String>> watchTrackedDays() {
    final query = selectOnly(diaryEntries, distinct: true)..addColumns([diaryEntries.day]);
    return query.watch().map((rows) => {for (final r in rows) r.read(diaryEntries.day)!});
  }

  /// Nährwerte pro Tag im Zeitraum (einschließlich). Tage ohne Einträge fehlen.
  Stream<Map<String, DayTotals>> watchDayTotals(String from, String to) {
    final query = select(diaryEntries).join([innerJoin(foods, foods.id.equalsExp(diaryEntries.foodId))])
      ..where(diaryEntries.day.isBetweenValues(from, to));
    return query.watch().map((rows) {
      final sums = <String, List<double>>{};
      for (final r in rows) {
        final e = EntryWithFood(r.readTable(diaryEntries), r.readTable(foods));
        final n = e.nutrients;
        final s = sums.putIfAbsent(e.entry.day, () => [0, 0, 0, 0]);
        s[0] += n.kcal ?? 0;
        s[1] += n.protein ?? 0;
        s[2] += n.carbs ?? 0;
        s[3] += n.fat ?? 0;
      }
      return {
        for (final MapEntry(:key, :value) in sums.entries)
          key: DayTotals(kcal: value[0], protein: value[1], carbs: value[2], fat: value[3]),
      };
    });
  }

  Stream<bool> watchDayComplete(String day) =>
      (select(completedDays)..where((d) => d.day.equals(day))).watchSingleOrNull().map((d) => d != null);

  Future<void> setDayComplete(String day, bool complete) async {
    if (complete) {
      await into(completedDays).insertOnConflictUpdate(CompletedDaysCompanion.insert(day: day));
    } else {
      await (delete(completedDays)..where((d) => d.day.equals(day))).go();
    }
  }

  Stream<List<CompletedDay>> watchCompletedDays() => select(completedDays).watch();

  // Gewicht

  Stream<List<WeightEntry>> watchWeights() =>
      (select(weightEntries)..orderBy([(w) => OrderingTerm.asc(w.day)])).watch();

  Future<void> saveWeight(String day, double kg) =>
      into(weightEntries).insertOnConflictUpdate(WeightEntriesCompanion.insert(day: day, kg: kg));

  Future<void> deleteWeight(String day) => (delete(weightEntries)..where((w) => w.day.equals(day))).go();

  // Wasser

  Stream<int> watchWater(String day) =>
      (select(waterIntakes)..where((w) => w.day.equals(day))).watchSingleOrNull().map((w) => w?.ml ?? 0);

  /// Ändert die Wassermenge eines Tages um [deltaMl] (nie unter 0).
  Future<void> addWater(String day, int deltaMl) => transaction(() async {
    final current = await (select(waterIntakes)..where((w) => w.day.equals(day))).getSingleOrNull();
    final ml = ((current?.ml ?? 0) + deltaMl).clamp(0, 20000);
    if (ml == 0) {
      await (delete(waterIntakes)..where((w) => w.day.equals(day))).go();
    } else {
      await into(waterIntakes).insertOnConflictUpdate(WaterIntakesCompanion.insert(day: day, ml: ml));
    }
  });

  // Lebensmittel bearbeiten

  /// Überschreibt Name und Nährwerte eines Lebensmittels (z. B. falsche Angaben bei Open Food Facts).
  Future<Food> updateFood(int id, FoodsCompanion values) async {
    await (update(foods)..where((f) => f.id.equals(id))).write(values.copyWith(updatedAt: Value(DateTime.now())));
    return (select(foods)..where((f) => f.id.equals(id))).getSingle();
  }
}
