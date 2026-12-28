import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../domain/food_text.dart';
import 'capture_screen.dart';
import 'plate.dart';

/// Eingabefeld für „Kelloggs Chocos 20g, 200 ml Milch“. Liefert die erkannten Posten (leer = abgebrochen).
Future<List<FoodTextItem>> askFoodText(BuildContext context) async {
  final text = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => const _TextSheet(),
  );
  return text == null ? const [] : parseFoodText(text);
}

/// Serienmodus mit Kamera öffnen.
Future<void> openCapture(BuildContext context, {required String day, required Meal meal}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => CaptureScreen(day: day, meal: meal),
  ),
);

/// Text eintippen → Prüfliste → eintragen.
Future<void> openTextEntry(BuildContext context, WidgetRef ref, {required String day, required Meal meal}) async {
  final items = await askFoodText(context);
  if (items.isEmpty || !context.mounted) return;
  final plate = PlateController(ref.read(foodMatcherProvider), ref.read(photoReaderProvider));
  items.forEach(plate.addText);
  try {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlateScreen(controller: plate, day: day, meal: meal),
      ),
    );
  } finally {
    plate.dispose();
  }
}

class _TextSheet extends StatefulWidget {
  const _TextSheet();

  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    if (parseFoodText(_text.text).isNotEmpty) Navigator.pop(context, _text.text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = parseFoodText(_text.text).length;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Was hast du gegessen?', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Mehrere Sachen mit Komma oder neuer Zeile trennen. Ohne Menge wird eine Portion bzw. 100 g angenommen.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            autofocus: true,
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Kelloggs Chocos 20g, 200 ml Milch, 2 Eier'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: count == 0 ? null : _submit,
            icon: const Icon(Icons.arrow_forward_rounded),
            label: Text(count <= 1 ? 'Weiter' : '$count Posten prüfen'),
          ),
        ],
      ),
    );
  }
}
