import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../data/open_food_facts.dart';
import '../domain/food_text.dart';

/// Vorschlag für einen Posten: ein gespeichertes Lebensmittel oder ein Produkt von Open Food Facts.
class FoodCandidate {
  FoodCandidate.local(Food this.food, {this.score = 1}) : product = null;
  FoodCandidate.online(FoodsCompanion this.product, {this.score = 1}) : food = null;

  final Food? food;
  final FoodsCompanion? product;
  final double score;

  String get name => food?.name ?? product!.name.value;
  String? get brand => food != null ? food!.brand : product!.brand.value;
  double? get kcal => food != null ? food!.kcal : product!.kcal.value;
  double? get protein => food != null ? food!.protein : product!.protein.value;
  bool get isLiquid => food?.isLiquid ?? product!.isLiquid.value;
  double? get servingSize => food != null ? food!.servingSize : product!.servingSize.value;
  String? get barcode => food != null ? food!.barcode : product!.barcode.value;

  /// Gespeichertes Lebensmittel; Produkte von Open Food Facts werden dafür lokal angelegt.
  Future<Food> resolve(AppDatabase db) async => food ?? await db.upsertFood(product!);
}

/// Menge in g/ml für ein Lebensmittel. Ohne Angabe: eine Portion, sonst 100.
/// Stück ohne bekannte Portionsgröße: null (muss der Nutzer angeben).
double? resolveAmount(double? amount, AmountUnit unit, {required double? servingSize}) {
  if (amount == null) return servingSize ?? 100;
  if (unit == AmountUnit.piece) return servingSize == null ? null : amount * servingSize;
  return amount;
}

/// Findet Lebensmittel zu Text, Barcode oder Verpackungsfoto – zuerst unter den eigenen, dann online.
class FoodMatcher {
  FoodMatcher(this.db, this.off);

  final AppDatabase db;
  final OpenFoodFacts off;

  static const _minScore = 0.6;

  Future<List<Food>> _localFoods() =>
      (db.select(db.foods)..where((f) => f.source.equalsValue(FoodSource.quickAdd).not())).get();

  /// Vorschläge zu einem Suchtext, beste zuerst. Passt ein eigenes Lebensmittel sehr gut, wird nicht online gesucht
  /// (schnell und offline).
  Future<List<FoodCandidate>> byText(String query, {int limit = 6}) async {
    final recent = {for (final (i, f) in (await db.watchRecentFoods(limit: 50).first).indexed) f.id: i};
    final local = [
      for (final f in await _localFoods())
        if (matchScore(query, f.name, f.brand) case final s when s >= _minScore)
          // Oft Gegessenes leicht bevorzugen.
          FoodCandidate.local(f, score: s + (recent.containsKey(f.id) ? 0.05 - recent[f.id]! * 0.001 : 0)),
    ]..sort((a, b) => b.score.compareTo(a.score));
    if (local.isNotEmpty && local.first.score >= 0.95) return local.take(limit).toList();

    final known = {for (final c in local) c.barcode};
    List<FoodsCompanion> online;
    try {
      online = await off.search(query);
    } catch (e) {
      debugPrint('Open Food Facts: $e');
      online = const [];
    }
    final remote = [
      for (final p in online)
        if (!known.contains(p.barcode.value))
          FoodCandidate.online(p, score: matchScore(query, p.name.value, p.brand.value)),
    ]..sort((a, b) => b.score.compareTo(a.score));
    return [...local, ...remote].take(limit).toList();
  }

  Future<FoodCandidate?> byBarcode(String barcode) async {
    final cached = await db.foodByBarcode(barcode);
    if (cached != null) return FoodCandidate.local(cached);
    final product = await off.productByBarcode(barcode);
    return product == null ? null : FoodCandidate.online(product);
  }

  /// Vorschläge zu erkanntem Verpackungstext: bekannte Lebensmittel, deren Name auf dem Foto steht, dann online.
  Future<List<FoodCandidate>> byPhotoText(String text, {int limit = 6}) async {
    final tokens = ocrTokens(text);
    if (tokens.isEmpty) return const [];
    final local = [
      for (final f in await _localFoods())
        if (ocrMatchScore(tokens, f.name, f.brand) case final s when s >= _minScore) FoodCandidate.local(f, score: s),
    ]..sort((a, b) => b.score.compareTo(a.score));
    if (local.isNotEmpty && local.first.score >= 0.99) return local.take(limit).toList();
    final query = ocrQuery(tokens);
    if (query.isEmpty) return local;
    final online = await byText(query, limit: limit);
    final known = {for (final c in local) c.food?.id};
    return [...local, ...online.where((c) => c.food == null || !known.contains(c.food!.id))].take(limit).toList();
  }
}
