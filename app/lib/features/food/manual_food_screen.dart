import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../domain/micros.dart';
import '../../providers.dart';
import '../../widgets/format.dart';

/// Eingabe eines Lebensmittels wie auf der Nährwerttabelle (pro 100 g / 100 ml). Gibt das Lebensmittel zurück.
/// Mit [food] werden die Angaben eines vorhandenen Lebensmittels korrigiert (auch von Open Food Facts).
class ManualFoodScreen extends ConsumerStatefulWidget {
  const ManualFoodScreen({super.key, this.barcode, this.food});

  final String? barcode;
  final Food? food;

  @override
  ConsumerState<ManualFoodScreen> createState() => _ManualFoodScreenState();
}

class _ManualFoodScreenState extends ConsumerState<ManualFoodScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _brand = TextEditingController();
  final _serving = TextEditingController();
  final _fields = {for (final f in _NutrientField.values) f: TextEditingController()};
  final _micros = {for (final m in Micro.values) m: TextEditingController()};
  bool _isLiquid = false;

  @override
  void initState() {
    super.initState();
    final food = widget.food;
    if (food == null) return;
    String fmt(double? v) => v == null ? '' : number(v);
    _name.text = food.name;
    _brand.text = food.brand ?? '';
    _serving.text = fmt(food.servingSize);
    _isLiquid = food.isLiquid;
    final values = {
      _NutrientField.kcal: food.kcal,
      _NutrientField.fat: food.fat,
      _NutrientField.saturatedFat: food.saturatedFat,
      _NutrientField.carbs: food.carbs,
      _NutrientField.sugar: food.sugar,
      _NutrientField.fiber: food.fiber,
      _NutrientField.protein: food.protein,
      _NutrientField.salt: food.salt,
    };
    for (final MapEntry(:key, :value) in values.entries) {
      _fields[key]!.text = fmt(value);
    }
    for (final MapEntry(:key, :value) in food.nutrients.micros.entries) {
      _micros[key]!.text = number(key.display(value));
    }
  }

  /// Eingegebene Mikronährstoffe in g pro 100 (Eingabe in mg bzw. µg).
  String? _microsJson() => encodeMicros({
    for (final MapEntry(:key, :value) in _micros.entries)
      if (parseNumber(value.text) case final v? when v >= 0) key: key.toGrams(v),
  });

  @override
  void dispose() {
    for (final c in [_name, _brand, _serving, ..._fields.values, ..._micros.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Value<double?> _v(_NutrientField f) => Value(parseNumber(_fields[f]!.text));

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final db = ref.read(databaseProvider);
    final existing = widget.food;
    final values = FoodsCompanion(
      name: Value(_name.text.trim()),
      brand: Value(_brand.text.trim().isEmpty ? null : _brand.text.trim()),
      isLiquid: Value(_isLiquid),
      servingSize: Value(_isLiquid ? null : parseNumber(_serving.text)),
      kcal: _v(_NutrientField.kcal),
      protein: _v(_NutrientField.protein),
      carbs: _v(_NutrientField.carbs),
      sugar: _v(_NutrientField.sugar),
      fiber: _v(_NutrientField.fiber),
      fat: _v(_NutrientField.fat),
      saturatedFat: _v(_NutrientField.saturatedFat),
      salt: _v(_NutrientField.salt),
      micros: Value(_microsJson()),
    );
    if (existing != null) {
      // Einfach/mehrfach ungesättigt passen nach einer Korrektur ggf. nicht mehr zum Fett – dann neu berechnen.
      final fatChanged = values.fat.value != existing.fat || values.saturatedFat.value != existing.saturatedFat;
      final updated = await db.updateFood(
        existing.id,
        fatChanged
            ? values.copyWith(monoUnsaturatedFat: const Value(null), polyUnsaturatedFat: const Value(null))
            : values,
      );
      if (mounted) Navigator.of(context).pop(updated);
      return;
    }
    final food = await db.upsertFood(
      FoodsCompanion.insert(
        barcode: Value(widget.barcode),
        name: _name.text.trim(),
        brand: Value(_brand.text.trim().isEmpty ? null : _brand.text.trim()),
        isLiquid: Value(_isLiquid),
        servingSize: Value(_isLiquid ? null : parseNumber(_serving.text)),
        source: FoodSource.custom,
        kcal: _v(_NutrientField.kcal),
        protein: _v(_NutrientField.protein),
        carbs: _v(_NutrientField.carbs),
        sugar: _v(_NutrientField.sugar),
        fiber: _v(_NutrientField.fiber),
        fat: _v(_NutrientField.fat),
        saturatedFat: _v(_NutrientField.saturatedFat),
        salt: _v(_NutrientField.salt),
        micros: Value(_microsJson()),
      ),
    );
    if (mounted) Navigator.of(context).pop(food);
  }

  String? _validate(_NutrientField f, String? text) {
    final v = parseNumber(text ?? '');
    if (v == null) return f.required ? 'Bitte angeben' : null;
    if (v < 0 || (f != _NutrientField.kcal && v > 100)) return 'Ungültiger Wert';
    if (f == _NutrientField.sugar && v > (parseNumber(_fields[_NutrientField.carbs]!.text) ?? double.infinity)) {
      return 'Mehr als Kohlenhydrate';
    }
    if (f == _NutrientField.saturatedFat && v > (parseNumber(_fields[_NutrientField.fat]!.text) ?? double.infinity)) {
      return 'Mehr als Fett';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final unit = _isLiquid ? '100 ml' : '100 g';
    return Scaffold(
      appBar: AppBar(title: Text(widget.food == null ? 'Lebensmittel eingeben' : 'Nährwerte bearbeiten')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.food?.source == FoodSource.openFoodFacts)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text(
                  'Deine Korrektur gilt nur in MuScale. Alte Einträge im Tagebuch rechnen mit den neuen Werten.',
                ),
              ),
            if (widget.barcode != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text('Barcode ${widget.barcode} ist noch unbekannt. Übertrage die Nährwerttabelle.'),
              ),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (t) => (t ?? '').trim().isEmpty ? 'Bitte angeben' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _brand,
              decoration: const InputDecoration(labelText: 'Marke (optional)'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Getränk (Angaben pro 100 ml)'),
              value: _isLiquid,
              onChanged: (v) => setState(() => _isLiquid = v),
            ),
            if (!_isLiquid)
              TextFormField(
                controller: _serving,
                decoration: const InputDecoration(labelText: 'Portionsgröße (optional)', suffixText: 'g'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
              ),
            const SizedBox(height: 16),
            Text('Nährwerte pro $unit', style: Theme.of(context).textTheme.titleMedium),
            for (final f in _NutrientField.values)
              Padding(
                padding: EdgeInsets.only(top: 12, left: f.indented ? 24 : 0),
                child: TextFormField(
                  controller: _fields[f],
                  decoration: InputDecoration(labelText: f.label, suffixText: f.unit),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (t) => _validate(f, t),
                ),
              ),
            const SizedBox(height: 16),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Vitamine & Mineralstoffe (optional)'),
              subtitle: Text('pro $unit, nur was auf der Packung steht'),
              initiallyExpanded: _micros.values.any((c) => c.text.isNotEmpty),
              children: [
                for (final m in Micro.values)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TextFormField(
                      controller: _micros[m],
                      decoration: InputDecoration(labelText: m.label, suffixText: m.unit.symbol),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      validator: (t) {
                        final v = parseNumber(t ?? '');
                        return v != null && (v < 0 || m.toGrams(v) >= 10) ? 'Ungültiger Wert' : null;
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: _save, child: const Text('Speichern')),
          ],
        ),
      ),
    );
  }
}

/// Reihenfolge wie auf der EU-Nährwerttabelle.
enum _NutrientField {
  kcal('Energie', 'kcal', required: true),
  fat('Fett', 'g', required: true),
  saturatedFat('davon gesättigte Fettsäuren', 'g', indented: true),
  carbs('Kohlenhydrate', 'g', required: true),
  sugar('davon Zucker', 'g', indented: true),
  fiber('Ballaststoffe', 'g'),
  protein('Eiweiß', 'g', required: true),
  salt('Salz', 'g');

  const _NutrientField(this.label, this.unit, {this.required = false, this.indented = false});
  final String label;
  final String unit;
  final bool required;
  final bool indented;
}
