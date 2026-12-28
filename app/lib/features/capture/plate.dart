import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../domain/food_text.dart';
import '../../providers.dart';
import '../../services/food_matcher.dart';
import '../../services/photo_reader.dart';
import '../../widgets/format.dart';
import '../food/add_food.dart';
import '../food/search_screen.dart';
import 'text_entry.dart';

final photoReaderProvider = Provider<PhotoReader>((ref) => LocalPhotoReader());

final foodMatcherProvider = Provider<FoodMatcher>(
  (ref) => FoodMatcher(ref.watch(databaseProvider), ref.watch(openFoodFactsProvider)),
);

/// Ein Posten auf dem Teller: aus Text, Barcode oder Foto, mit Vorschlägen und Menge.
class PlateItem {
  PlateItem({this.photoPath, required this.label, this.amount, this.unit = AmountUnit.base});

  final String? photoPath;

  /// Was der Nutzer eingegeben hat bzw. was erkannt wurde – für „nicht gefunden“.
  String label;
  double? amount;
  AmountUnit unit;
  List<FoodCandidate> candidates = const [];
  int selected = 0;
  bool busy = true;

  /// Vom Nutzer selbst gewählt (z. B. über die Suche) – nicht mehr durch die Erkennung überschreiben.
  Food? chosen;

  FoodCandidate? get choice =>
      chosen != null ? FoodCandidate.local(chosen!) : (candidates.isEmpty ? null : candidates[selected]);

  /// Menge in g/ml für die aktuelle Wahl; null, wenn sie noch fehlt.
  double? get grams {
    final c = choice;
    if (c == null) return null;
    return resolveAmount(amount, unit, servingSize: c.servingSize);
  }

  bool get ready => !busy && choice != null && (grams ?? 0) > 0;
}

/// Sammelt Posten, erkennt sie im Hintergrund und trägt am Ende alle auf einmal ein.
class PlateController extends ChangeNotifier {
  PlateController(this._matcher, this._reader);

  final FoodMatcher _matcher;
  final PhotoReader _reader;
  final items = <PlateItem>[];
  bool _disposed = false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  PlateItem _add(PlateItem item) {
    items.add(item);
    _changed();
    return item;
  }

  Future<void> _run(PlateItem item, Future<List<FoodCandidate>> Function() find) async {
    try {
      final found = await find();
      if (item.chosen == null) {
        item.candidates = found;
        item.selected = 0;
      }
    } catch (e) {
      debugPrint('Erkennung: $e');
    } finally {
      item.busy = false;
      _changed();
    }
  }

  PlateItem addText(FoodTextItem t) {
    final item = _add(PlateItem(label: t.query, amount: t.amount, unit: t.unit));
    _run(item, () => _matcher.byText(t.query));
    return item;
  }

  PlateItem addBarcode(String barcode, {double? amount}) {
    final item = _add(PlateItem(label: 'Barcode $barcode', amount: amount));
    _run(item, () async => [?await _matcher.byBarcode(barcode)]);
    return item;
  }

  /// Foto: zuerst ein Strichcode im Bild (eindeutig), sonst die Schrift auf der Packung.
  PlateItem addPhoto(String path, {double? amount}) {
    final item = _add(PlateItem(photoPath: path, label: 'Foto', amount: amount));
    _run(item, () async {
      final barcode = await _reader.barcode(path).catchError((_) => null);
      if (barcode != null) {
        item.label = 'Barcode $barcode';
        final hit = await _matcher.byBarcode(barcode);
        if (hit != null) return [hit];
      }
      final text = await _reader.text(path);
      final tokens = ocrTokens(text);
      if (tokens.isNotEmpty) item.label = tokens.take(3).join(' ');
      return _matcher.byPhotoText(text);
    });
    return item;
  }

  void setAmount(PlateItem item, double? amount, {AmountUnit unit = AmountUnit.base}) {
    item
      ..amount = amount
      ..unit = unit;
    _changed();
  }

  void select(PlateItem item, int index) {
    item
      ..selected = index
      ..chosen = null;
    _changed();
  }

  void choose(PlateItem item, Food food) {
    item
      ..chosen = food
      ..busy = false;
    _changed();
  }

  void remove(PlateItem item) {
    items.remove(item);
    _deletePhoto(item);
    _changed();
  }

  /// Trägt alle fertigen Posten ein. Liefert die Anzahl.
  Future<int> commit(AppDatabase db, {required String day, required Meal meal}) async {
    var count = 0;
    for (final item in [...items]) {
      if (!item.ready) continue;
      final food = await item.choice!.resolve(db);
      await db.addEntry(day: day, meal: meal, foodId: food.id, amount: item.grams!);
      items.remove(item);
      _deletePhoto(item);
      count++;
    }
    _changed();
    return count;
  }

  static void _deletePhoto(PlateItem item) {
    final path = item.photoPath;
    if (path != null) File(path).delete().catchError((_) => File(path));
  }

  @override
  void dispose() {
    _disposed = true;
    items.forEach(_deletePhoto);
    super.dispose();
  }
}

/// Prüfliste: Vorschläge ansehen, Menge korrigieren, alles mit einem Tipp eintragen.
class PlateScreen extends ConsumerStatefulWidget {
  const PlateScreen({super.key, required this.controller, required this.day, required this.meal});
  final PlateController controller;
  final String day;
  final Meal meal;

  @override
  ConsumerState<PlateScreen> createState() => _PlateScreenState();
}

class _PlateScreenState extends ConsumerState<PlateScreen> {
  late Meal _meal = widget.meal;
  bool _saving = false;

  PlateController get _plate => widget.controller;

  Future<void> _commit() async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final open = _plate.items.length;
    final n = await _plate.commit(ref.read(databaseProvider), day: widget.day, meal: _meal);
    HapticFeedback.lightImpact();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$n ${n == 1 ? 'Eintrag' : 'Einträge'} bei ${_meal.label}')));
    if (n == open) {
      navigator.popUntil((r) => r.isFirst);
    } else if (mounted) {
      setState(() => _saving = false);
    }
  }

  Future<void> _change(PlateItem item) async {
    final picked = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _CandidateSheet(item: item),
    );
    if (!mounted) return;
    if (picked is int) _plate.select(item, picked);
    if (picked == _CandidateSheet.search) {
      final food = await Navigator.of(context).push<Food>(
        MaterialPageRoute(
          builder: (_) => SearchScreen(initialQuery: item.label.startsWith('Barcode') ? '' : item.label),
        ),
      );
      if (food != null) _plate.choose(item, food);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _plate,
      builder: (context, _) {
        final items = _plate.items;
        final ready = items.where((i) => i.ready).length;
        final kcalSum = items
            .where((i) => i.ready)
            .fold<double>(0, (s, i) => s + (i.choice!.kcal ?? 0) * i.grams! / 100);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Teller prüfen'),
            actions: [
              IconButton(
                tooltip: 'Mehr eintippen',
                icon: const Icon(Icons.add_rounded),
                onPressed: () async {
                  final typed = await askFoodText(context);
                  typed.forEach(_plate.addText);
                },
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              for (final item in items)
                _PlateTile(
                  key: ObjectKey(item),
                  item: item,
                  onChange: () => _change(item),
                  onAmount: (v) => _plate.setAmount(item, v),
                  onRemove: () => _plate.remove(item),
                ),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('Nichts mehr offen.', textAlign: TextAlign.center),
                ),
              const SizedBox(height: 8),
              MealChips(value: _meal, onChanged: (m) => setState(() => _meal = m)),
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                onPressed: ready == 0 || _saving ? null : _commit,
                child: Text(
                  ready == 0
                      ? (items.any((i) => i.busy) ? 'Erkenne …' : 'Nichts bereit')
                      : '$ready eintragen · ${kcal(kcalSum.round())}',
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PlateTile extends StatefulWidget {
  const _PlateTile({
    super.key,
    required this.item,
    required this.onChange,
    required this.onAmount,
    required this.onRemove,
  });
  final PlateItem item;
  final VoidCallback onChange;
  final ValueChanged<double?> onAmount;
  final VoidCallback onRemove;

  @override
  State<_PlateTile> createState() => _PlateTileState();
}

class _PlateTileState extends State<_PlateTile> {
  late final _amount = TextEditingController(text: _initial());

  String _initial() {
    final item = widget.item;
    if (item.amount == null) return '';
    return item.unit == AmountUnit.piece ? '' : number(item.amount!);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final item = widget.item;
    final c = item.choice;
    final grams = item.grams;
    final unit = (c?.isLiquid ?? false) ? 'ml' : 'g';
    final pieces = item.unit == AmountUnit.piece && item.amount != null;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox.square(
                dimension: 56,
                child: item.photoPath != null
                    ? Image.file(File(item.photoPath!), fit: BoxFit.cover, cacheWidth: 168)
                    : ColoredBox(
                        color: scheme.secondaryContainer,
                        child: Icon(
                          item.label.startsWith('Barcode') ? Icons.qr_code_2_rounded : Icons.short_text_rounded,
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: item.busy ? null : widget.onChange,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (item.busy)
                      Row(
                        children: [
                          const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                          const SizedBox(width: 8),
                          Flexible(child: Text('Erkenne …', style: theme.textTheme.titleSmall)),
                        ],
                      )
                    else
                      Text(
                        c?.name ?? 'Nicht erkannt – antippen',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(color: c == null ? scheme.error : null),
                      ),
                    Text(
                      [
                        if (c?.brand != null) c!.brand!,
                        if (c != null && grams != null) kcal(((c.kcal ?? 0) * grams / 100).round()),
                        if (pieces && grams != null) '${number(item.amount!)} Stück = ${number(grams)} $unit',
                        if (c != null && item.amount == null)
                          c.servingSize != null ? '1 Portion' : '100 $unit angenommen',
                        if (pieces && grams == null) 'Stückgewicht unbekannt – Menge eintragen',
                        if (!item.busy && item.candidates.length > 1) 'ändern',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 84,
              child: TextField(
                controller: _amount,
                textAlign: TextAlign.end,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: grams != null && !pieces ? '${number(grams)} $unit' : null,
                  suffixText: unit,
                ),
                onChanged: (t) => widget.onAmount(parseNumber(t)),
              ),
            ),
            IconButton(tooltip: 'Entfernen', icon: const Icon(Icons.close_rounded), onPressed: widget.onRemove),
          ],
        ),
      ),
    );
  }
}

class _CandidateSheet extends StatelessWidget {
  const _CandidateSheet({required this.item});
  final PlateItem item;

  static const search = 'search';

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Welches Produkt?', style: Theme.of(context).textTheme.titleLarge),
          ),
          for (final (i, c) in item.candidates.indexed)
            FoodListTile(
              name: c.name,
              brand: c.brand,
              kcalPer100: c.kcal,
              proteinPer100: c.protein,
              isLiquid: c.isLiquid,
              onTap: () => Navigator.pop(context, i),
            ),
          ListTile(
            leading: const Icon(Icons.search),
            title: const Text('Anderes suchen …'),
            onTap: () => Navigator.pop(context, search),
          ),
        ],
      ),
    );
  }
}
