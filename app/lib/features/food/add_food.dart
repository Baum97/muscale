import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../domain/nutrients.dart';
import '../../domain/portions.dart';
import '../../providers.dart';
import '../../theme.dart';
import '../../widgets/format.dart';
import '../../widgets/micros_view.dart';
import '../scan/scan_screen.dart';
import '../capture/text_entry.dart';
import 'manual_food_screen.dart';
import 'recipe_screen.dart';
import 'search_screen.dart';

/// Einstieg „Essen hinzufügen“: Lebensmittel wählen, dann Menge.
Future<void> showAddFoodSheet(BuildContext context, WidgetRef ref, {required String day, required Meal meal}) async {
  PickerAction? action;
  final food = await showFoodPicker(
    context,
    title: '${meal.label} hinzufügen',
    offerNewRecipe: true,
    onAction: (a) => action = a,
  );
  if (!context.mounted) return;
  if (action == PickerAction.quickAdd) {
    await showQuickAddSheet(context, day: day, meal: meal);
  } else if (action == PickerAction.photo) {
    await openCapture(context, day: day, meal: meal);
  } else if (action == PickerAction.text) {
    await openTextEntry(context, ref, day: day, meal: meal);
  } else if (food != null) {
    await showAmountSheet(context, food: food, day: day, meal: meal);
  }
}

/// Lebensmittel wählen: scannen, suchen, manuell eingeben, Rezepte oder „Zuletzt gegessen“.
/// [excludeId] blendet ein Lebensmittel aus (das Rezept, das gerade bearbeitet wird).
/// Was die Auswahl statt eines Lebensmittels auslösen kann.
enum PickerAction { quickAdd, photo, text }

/// [onAction]: zeigt Foto, Eintippen und Schnelleintrag; wird aufgerufen, bevor die Auswahl ohne Lebensmittel schließt.
Future<Food?> showFoodPicker(
  BuildContext context, {
  required String title,
  bool offerNewRecipe = false,
  int? excludeId,
  ValueChanged<PickerAction>? onAction,
}) {
  return showModalBottomSheet<Food>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _FoodPicker(title: title, offerNewRecipe: offerNewRecipe, excludeId: excludeId, onAction: onAction),
  );
}

class _FoodPicker extends ConsumerWidget {
  const _FoodPicker({
    required this.title,
    required this.offerNewRecipe,
    required this.excludeId,
    required this.onAction,
  });
  final String title;
  final bool offerNewRecipe;
  final int? excludeId;
  final ValueChanged<PickerAction>? onAction;

  /// Führt [open] aus und schließt danach die Auswahl mit dem gewählten Lebensmittel.
  Future<void> _via(BuildContext context, Future<Food?> Function() open) async {
    final food = await open();
    if (food != null && context.mounted) Navigator.of(context).pop(food);
  }

  Future<Food?> _push(BuildContext context, Widget screen) =>
      Navigator.of(context).push<Food>(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    bool keep(Food f) => f.id != excludeId;
    final favorites = (ref.watch(favoritesProvider).value ?? const <Food>[]).where(keep).toList();
    final recipes = (ref.watch(recipesProvider).value ?? const <Food>[]).where(keep).toList();
    final recent = (ref.watch(recentFoodsProvider).value ?? const <Food>[]).where(keep).toList();
    final theme = Theme.of(context);
    final action = onAction;
    void pick(PickerAction a) {
      action!(a);
      Navigator.of(context).pop();
    }

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Text(text, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
    );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(title, style: theme.textTheme.titleLarge),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: action != null
                      ? _BigAction(
                          icon: Icons.photo_camera_rounded,
                          label: 'Foto',
                          onTap: () => pick(PickerAction.photo),
                        )
                      : _BigAction(
                          icon: Icons.qr_code_scanner_rounded,
                          label: 'Scannen',
                          onTap: () => _via(context, () => scanAndLookup(context, ref)),
                        ),
                ),
                if (action != null) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: _BigAction(
                      icon: Icons.keyboard_alt_outlined,
                      label: 'Eintippen',
                      onTap: () => pick(PickerAction.text),
                    ),
                  ),
                ],
                const SizedBox(width: 12),
                Expanded(
                  child: _BigAction(
                    icon: Icons.search_rounded,
                    label: 'Suchen',
                    onTap: () => _via(context, () => _push(context, const SearchScreen())),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (action != null)
            ListTile(
              leading: const Icon(Icons.bolt_rounded),
              title: const Text('Schnelleintrag'),
              subtitle: const Text('Nur Kalorien und Makros, ohne Lebensmittel'),
              onTap: () => pick(PickerAction.quickAdd),
            ),
          ListTile(
            leading: const Icon(Icons.edit_note_rounded),
            title: const Text('Lebensmittel anlegen'),
            subtitle: const Text('Nährwerte von der Packung abtippen'),
            onTap: () => _via(context, () => _push(context, const ManualFoodScreen())),
          ),
          if (offerNewRecipe)
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('Neues Rezept'),
              onTap: () => _via(context, () => _push(context, const RecipeScreen())),
            ),
          if (favorites.isNotEmpty) ...[
            header('Favoriten'),
            for (final food in favorites) FoodTile(food, onTap: () => Navigator.of(context).pop(food)),
          ],
          if (recent.isNotEmpty) ...[
            header('Zuletzt gegessen'),
            for (final food in recent) FoodTile(food, onTap: () => Navigator.of(context).pop(food)),
          ],
          if (recipes.isNotEmpty) ...[
            header('Meine Rezepte'),
            for (final food in recipes) FoodTile(food, onTap: () => Navigator.of(context).pop(food)),
          ],
        ],
      ),
    );
  }
}

class _BigAction extends StatelessWidget {
  const _BigAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primaryContainer,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Column(
            children: [
              Icon(icon, size: 28, color: scheme.onPrimaryContainer),
              const SizedBox(height: 6),
              Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: scheme.onPrimaryContainer)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lebensmittel in Listen: Name, Marke, kcal und Eiweiß pro 100.
class FoodTile extends StatelessWidget {
  const FoodTile(this.food, {super.key, required this.onTap});
  final Food food;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FoodListTile(
      name: food.name,
      brand: food.brand,
      kcalPer100: food.kcal,
      proteinPer100: food.protein,
      isLiquid: food.isLiquid,
      onTap: onTap,
    );
  }
}

class FoodListTile extends StatelessWidget {
  const FoodListTile({
    super.key,
    required this.name,
    required this.brand,
    required this.kcalPer100,
    required this.proteinPer100,
    required this.isLiquid,
    required this.onTap,
  });

  final String name;
  final String? brand;
  final double? kcalPer100;
  final double? proteinPer100;
  final bool isLiquid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unit = isLiquid ? '100 ml' : '100 g';
    return ListTile(
      title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [?brand, if (proteinPer100 != null) '${grams(proteinPer100)} Eiweiß', 'pro $unit'].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(
        kcal(kcalPer100?.round()),
        style: theme.textTheme.labelLarge?.copyWith(fontFeatures: tabularFigures),
      ),
      onTap: onTap,
    );
  }
}

/// Scannt einen Barcode und sucht das Produkt: erst lokal, dann bei Open Food Facts, sonst manuelle Eingabe.
Future<Food?> scanAndLookup(BuildContext context, WidgetRef ref) async {
  final barcode = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanScreen()));
  if (barcode == null || !context.mounted) return null;

  final db = ref.read(databaseProvider);
  final cached = await db.foodByBarcode(barcode);
  if (cached != null) return cached;
  if (!context.mounted) return null;

  final messenger = ScaffoldMessenger.of(context);
  try {
    final product = await _withProgress(context, ref.read(openFoodFactsProvider).productByBarcode(barcode));
    if (product != null) return await db.upsertFood(product);
    messenger.showSnackBar(const SnackBar(content: Text('Produkt unbekannt – trag die Nährwerte einmal ein.')));
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Keine Verbindung zu Open Food Facts. Bitte manuell eingeben.')),
    );
  }
  if (!context.mounted) return null;
  return Navigator.of(context).push<Food>(MaterialPageRoute(builder: (_) => ManualFoodScreen(barcode: barcode)));
}

/// Kleiner Ladedialog, solange [future] läuft – damit nach dem Scan sichtbar etwas passiert.
Future<T> _withProgress<T>(BuildContext context, Future<T> future) async {
  final navigator = Navigator.of(context);
  var open = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(canPop: false, child: Center(child: CircularProgressIndicator())),
  ).whenComplete(() => open = false);
  try {
    return await future;
  } finally {
    if (open) navigator.pop();
  }
}

/// Mengenauswahl: Schnellauswahl (Portion, 50/100/150 g bzw. Getränkegrößen) oder eigene Menge.
/// Mit [entry] wird ein vorhandener Eintrag bearbeitet (Menge, Mahlzeit) oder gelöscht.
Future<void> showAmountSheet(
  BuildContext context, {
  required Food food,
  required String day,
  required Meal meal,
  DiaryEntry? entry,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AmountSheet(food: food, day: day, meal: meal, entry: entry),
  );
}

/// Zeigt „… hinzugefügt“ mit Rückgängig.
void _confirmAdded(ScaffoldMessengerState messenger, AppDatabase db, int entryId, String text) {
  HapticFeedback.lightImpact();
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        action: SnackBarAction(label: 'Rückgängig', onPressed: () => db.deleteEntry(entryId)),
      ),
    );
}

class _AmountSheet extends ConsumerStatefulWidget {
  const _AmountSheet({required this.food, required this.day, required this.meal, required this.entry});
  final Food food;
  final String day;
  final Meal meal;
  final DiaryEntry? entry;

  @override
  ConsumerState<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends ConsumerState<_AmountSheet> {
  late Food _food = widget.food;
  late final List<PortionOption> _options = portionOptions(isLiquid: _food.isLiquid, servingSize: _food.servingSize);
  late final _amount = TextEditingController(text: number(widget.entry?.amount ?? _options.first.amount));
  late Meal _meal = widget.entry?.meal ?? widget.meal;

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save(double amount) async {
    final db = ref.read(databaseProvider);
    final messenger = ScaffoldMessenger.of(context);
    final entry = widget.entry;
    if (entry == null) {
      final id = await db.addEntry(day: widget.day, meal: _meal, foodId: _food.id, amount: amount);
      _confirmAdded(messenger, db, id, '${_food.name} · ${_meal.label}');
    } else {
      await db.updateEntry(entry.id, amount: amount, meal: _meal);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final entry = widget.entry!;
    final db = ref.read(databaseProvider);
    final messenger = ScaffoldMessenger.of(context);
    await db.deleteEntry(entry.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${_food.name} gelöscht'),
          action: SnackBarAction(label: 'Rückgängig', onPressed: () => db.restoreEntry(entry)),
        ),
      );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _editFood() async {
    final screen = _food.source == FoodSource.recipe ? RecipeScreen(recipe: _food) : ManualFoodScreen(food: _food);
    final updated = await Navigator.of(context).push<Food>(MaterialPageRoute(builder: (_) => screen));
    if (updated != null && mounted) setState(() => _food = updated);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final food = _food;
    final unit = food.isLiquid ? 'ml' : 'g';
    final amount = parseNumber(_amount.text);
    final valid = amount != null && amount > 0 && amount <= 5000;
    final n = valid ? food.nutrients.forAmount(amount) : null;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(food.name, style: theme.textTheme.titleLarge),
                      if (food.brand != null)
                        Text(
                          food.brand!,
                          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                _FavoriteButton(foodId: food.id),
                IconButton(
                  tooltip: 'Nährwerte bearbeiten',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _editFood,
                ),
              ],
            ),
            const SizedBox(height: 16),
            NutrientPreview(nutrients: n),
            if (food.nutrients.micros.isNotEmpty)
              Theme(
                data: theme.copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                  childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  title: Text(
                    'Vitamine & Mineralstoffe (${food.nutrients.micros.length})',
                    style: theme.textTheme.labelLarge,
                  ),
                  children: [
                    MicroList(
                      values: (n ?? food.nutrients.forAmount(100)).micros,
                      sex: ref.watch(profileProvider).value?.sex,
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in _options)
                  ChoiceChip(
                    label: Text(o.label),
                    selected: amount == o.amount,
                    onSelected: (_) => _amount.text = number(o.amount),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _amount,
              decoration: InputDecoration(
                labelText: 'Menge',
                suffixText: unit,
                errorText: amount != null && !valid ? 'Zwischen 0 und 5000 $unit' : null,
              ),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => valid ? _save(amount) : null,
            ),
            const SizedBox(height: 16),
            MealChips(value: _meal, onChanged: (m) => setState(() => _meal = m)),
            const SizedBox(height: 20),
            Row(
              children: [
                if (widget.entry != null) ...[
                  TextButton.icon(
                    onPressed: _delete,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Löschen'),
                    style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: FilledButton(
                    onPressed: valid ? () => _save(amount) : null,
                    child: Text(widget.entry == null ? 'Hinzufügen' : 'Speichern'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Mahlzeit wählen.
class MealChips extends StatelessWidget {
  const MealChips({super.key, required this.value, required this.onChanged});
  final Meal value;
  final ValueChanged<Meal> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final m in Meal.values)
          ChoiceChip(
            avatar: Icon(mealIcon(m), size: 18),
            label: Text(m.label),
            selected: value == m,
            showCheckmark: false,
            onSelected: (_) => onChanged(m),
          ),
      ],
    );
  }
}

IconData mealIcon(Meal meal) => switch (meal) {
  Meal.breakfast => Icons.wb_twilight_rounded,
  Meal.lunch => Icons.lunch_dining_rounded,
  Meal.dinner => Icons.dinner_dining_rounded,
  Meal.snacks => Icons.cookie_rounded,
};

/// kcal groß, darunter Eiweiß, Kohlenhydrate und Fett in ihren Farben.
class NutrientPreview extends StatelessWidget {
  const NutrientPreview({super.key, required this.nutrients});
  final Nutrients? nutrients;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final b = theme.brightness;
    final n = nutrients;
    Widget macro(String label, double? value, Color color) => Expanded(
      child: Column(
        children: [
          Text(
            n == null ? '–' : grams(value?.roundToDouble()),
            style: theme.textTheme.titleMedium?.copyWith(fontFeatures: tabularFigures),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(label, style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              children: [
                Text(
                  n == null ? '–' : number((n.kcal ?? 0).roundToDouble()),
                  style: theme.textTheme.headlineSmall?.copyWith(fontFeatures: tabularFigures),
                ),
                Text('kcal', style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          macro('Eiweiß', n?.protein, MacroColors.protein(b)),
          macro('KH', n?.carbs, MacroColors.carbs(b)),
          macro('Fett', n?.fat, MacroColors.fat(b)),
        ],
      ),
    );
  }
}

class _FavoriteButton extends ConsumerWidget {
  const _FavoriteButton({required this.foodId});
  final int foodId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorite = ref.watch(isFavoriteProvider(foodId)).value ?? false;
    return IconButton(
      tooltip: favorite ? 'Aus Favoriten entfernen' : 'Zu Favoriten',
      icon: Icon(favorite ? Icons.star_rounded : Icons.star_border_rounded),
      color: favorite ? Theme.of(context).colorScheme.tertiary : null,
      onPressed: () {
        HapticFeedback.selectionClick();
        ref.read(databaseProvider).setFavorite(foodId, !favorite);
      },
    );
  }
}

/// Schnelleintrag: Kalorien (und optional Makros) direkt eintragen. Mit [entry] wird er bearbeitet.
Future<void> showQuickAddSheet(BuildContext context, {required String day, required Meal meal, EntryWithFood? entry}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _QuickAddSheet(day: day, meal: meal, entry: entry),
  );
}

class _QuickAddSheet extends ConsumerStatefulWidget {
  const _QuickAddSheet({required this.day, required this.meal, required this.entry});
  final String day;
  final Meal meal;
  final EntryWithFood? entry;

  @override
  ConsumerState<_QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends ConsumerState<_QuickAddSheet> {
  static const _defaultName = 'Schnelleintrag';
  late final Food? _existing = widget.entry?.food;
  late final _name = TextEditingController(text: _existing?.name == _defaultName ? '' : _existing?.name ?? '');
  late final _kcal = TextEditingController(text: _fmt(_existing?.kcal));
  late final _protein = TextEditingController(text: _fmt(_existing?.protein));
  late final _carbs = TextEditingController(text: _fmt(_existing?.carbs));
  late final _fat = TextEditingController(text: _fmt(_existing?.fat));
  late Meal _meal = widget.entry?.entry.meal ?? widget.meal;

  static String _fmt(double? v) => v == null ? '' : number(v);

  @override
  void initState() {
    super.initState();
    _kcal.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in [_name, _kcal, _protein, _carbs, _fat]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final kcalValue = parseNumber(_kcal.text);
    if (kcalValue == null) return;
    final db = ref.read(databaseProvider);
    final messenger = ScaffoldMessenger.of(context);
    final name = _name.text.trim().isEmpty ? _defaultName : _name.text.trim();
    double? macro(TextEditingController c) => parseNumber(c.text);
    final entry = widget.entry;
    if (entry == null) {
      await db.addQuickEntry(
        day: widget.day,
        meal: _meal,
        name: name,
        kcal: kcalValue,
        protein: macro(_protein),
        carbs: macro(_carbs),
        fat: macro(_fat),
      );
      HapticFeedback.lightImpact();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('${kcal(kcalValue.round())} · ${_meal.label}')));
    } else {
      await db.updateQuickEntry(
        entry.food.id,
        name: name,
        kcal: kcalValue,
        protein: macro(_protein),
        carbs: macro(_carbs),
        fat: macro(_fat),
      );
      await db.updateEntry(entry.entry.id, amount: 100, meal: _meal);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final kcalValue = parseNumber(_kcal.text);
    final valid = kcalValue != null && kcalValue >= 0 && kcalValue <= 10000;
    Widget field(TextEditingController c, String label, String unit) => Expanded(
      child: TextField(
        controller: c,
        decoration: InputDecoration(labelText: label, suffixText: unit),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.entry == null ? 'Schnelleintrag' : 'Schnelleintrag bearbeiten',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _kcal,
              autofocus: widget.entry == null,
              decoration: const InputDecoration(labelText: 'Kalorien', suffixText: 'kcal'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                field(_protein, 'Eiweiß', 'g'),
                const SizedBox(width: 8),
                field(_carbs, 'KH', 'g'),
                const SizedBox(width: 8),
                field(_fat, 'Fett', 'g'),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Bezeichnung (optional)', hintText: 'z. B. Restaurant'),
            ),
            const SizedBox(height: 16),
            MealChips(value: _meal, onChanged: (m) => setState(() => _meal = m)),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: valid ? _save : null,
              child: Text(widget.entry == null ? 'Hinzufügen' : 'Speichern'),
            ),
          ],
        ),
      ),
    );
  }
}
