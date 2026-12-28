import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/database.dart';
import '../../providers.dart';
import 'add_food.dart';

/// Suche nach Name: erst gespeicherte Lebensmittel, dann Open Food Facts. Gibt das gewählte Lebensmittel zurück.
/// Ohne Suchtext: letzte Suchen und zuletzt gegessene Lebensmittel.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.initialQuery = ''});

  /// Startet direkt mit diesem Suchtext (z. B. aus einer Foto- oder Texteingabe).
  final String initialQuery;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  static const _debounce = Duration(milliseconds: 450);
  static const _historyKey = 'search_history';
  static const _historySize = 8;

  final _controller = TextEditingController();
  Timer? _timer;
  String _query = '';
  List<Food> _local = const [];
  List<FoodsCompanion>? _online;
  bool _loading = false;
  String? _error;
  List<String> _history = const [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
    final q = widget.initialQuery.trim();
    if (q.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _searchFor(q));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) setState(() => _history = prefs.getStringList(_historyKey) ?? const []);
    } catch (_) {
      // Ohne Verlauf geht es auch.
    }
  }

  Future<void> _remember(String query) async {
    if (query.length < 2) return;
    final next = [query, ..._history.where((q) => q.toLowerCase() != query.toLowerCase())].take(_historySize).toList();
    _history = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_historyKey, next);
    } catch (_) {}
  }

  void _onChanged(String text) {
    _timer?.cancel();
    setState(() {}); // Löschen-Knopf ein-/ausblenden
    _timer = Timer(_debounce, () => _search(text.trim()));
  }

  void _searchFor(String query) {
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    _timer?.cancel();
    _search(query);
  }

  Future<void> _search(String query) async {
    if (query == _query) return;
    _query = query;
    if (query.length < 2) {
      setState(() {
        _local = const [];
        _online = null;
        _loading = false;
        _error = null;
      });
      return;
    }
    final local = await ref.read(databaseProvider).searchFoods(query);
    if (!mounted || query != _query) return;
    setState(() {
      _local = local;
      _online = null;
      _loading = true;
      _error = null;
    });
    try {
      final online = await ref.read(openFoodFactsProvider).search(query);
      if (!mounted || query != _query) return;
      final known = {for (final f in local) f.barcode};
      setState(() => _online = online.where((f) => !known.contains(f.barcode.value)).toList());
    } catch (_) {
      if (mounted && query == _query) {
        setState(() => _error = 'Open Food Facts nicht erreichbar. Gespeicherte Treffer stehen oben.');
      }
    } finally {
      if (mounted && query == _query) setState(() => _loading = false);
    }
  }

  void _pick(Food food) {
    _remember(_query);
    Navigator.of(context).pop(food);
  }

  Future<void> _pickOnline(FoodsCompanion product) async {
    final food = await ref.read(databaseProvider).upsertFood(product);
    if (mounted) _pick(food);
  }

  Widget _header(String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(text, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
    );
  }

  List<Widget> _idle() {
    final recent = ref.watch(recentFoodsProvider).value ?? const <Food>[];
    return [
      if (_history.isNotEmpty) ...[
        _header('Letzte Suchen'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final q in _history)
                ActionChip(avatar: const Icon(Icons.history, size: 18), label: Text(q), onPressed: () => _searchFor(q)),
            ],
          ),
        ),
      ],
      if (recent.isNotEmpty) ...[
        _header('Zuletzt gegessen'),
        for (final f in recent) FoodTile(f, onTap: () => Navigator.of(context).pop(f)),
      ],
      if (_history.isEmpty && recent.isEmpty)
        const Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Tipp: Marke und Produkt zusammen finden am schnellsten, z. B. „Ehrmann Skyr“.',
            textAlign: TextAlign.center,
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final online = _online;
    final searching = _query.length >= 2;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Lebensmittel oder Marke',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: (t) {
            _timer?.cancel();
            _search(t.trim());
          },
        ),
        actions: [
          if (_controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Leeren',
              icon: const Icon(Icons.close),
              onPressed: () {
                _controller.clear();
                _onChanged('');
              },
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: _loading ? const LinearProgressIndicator(minHeight: 2) : const SizedBox(height: 2),
        ),
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          if (!searching) ..._idle(),
          if (searching && _local.isNotEmpty) ...[
            _header('Meine Lebensmittel'),
            for (final f in _local) FoodTile(f, onTap: () => _pick(f)),
          ],
          if (searching && online != null && online.isNotEmpty) ...[
            _header('Open Food Facts'),
            for (final f in online)
              FoodListTile(
                name: f.name.value,
                brand: f.brand.value,
                kcalPer100: f.kcal.value,
                proteinPer100: f.protein.value,
                isLiquid: f.isLiquid.value,
                onTap: () => _pickOnline(f),
              ),
          ],
          if (_error != null) ListTile(leading: const Icon(Icons.cloud_off), title: Text(_error!)),
          if (searching && !_loading && _local.isEmpty && (online?.isEmpty ?? false))
            const ListTile(
              leading: Icon(Icons.search_off),
              title: Text('Nichts gefunden.'),
              subtitle: Text('Anders schreiben, scannen oder das Lebensmittel selbst anlegen.'),
            ),
        ],
      ),
    );
  }
}
