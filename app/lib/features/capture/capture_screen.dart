import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zxing/flutter_zxing.dart';

import '../../data/database.dart';
import '../../domain/food_text.dart';
import '../../widgets/format.dart';
import 'plate.dart';
import 'text_entry.dart';

/// Serienmodus: Teller wiegen → Foto → Menge → nächstes. Die Kamera bleibt offen.
/// Fotos der Barcode-Seite werden sicher erkannt, Vorderseiten über die Schrift. Ein Barcode im Sucher wird auch
/// ohne Foto übernommen. Alles läuft auf dem Gerät; die Fotos werden nach dem Eintragen gelöscht.
class CaptureScreen extends ConsumerStatefulWidget {
  const CaptureScreen({super.key, required this.day, required this.meal});
  final String day;
  final Meal meal;

  @override
  ConsumerState<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends ConsumerState<CaptureScreen> {
  static const _formats = Format.ean13 | Format.ean8 | Format.upca | Format.upce;

  late final PlateController _plate = PlateController(ref.read(foodMatcherProvider), ref.read(photoReaderProvider));
  final _amount = TextEditingController();
  final _amountFocus = FocusNode();
  CameraController? _camera;
  bool _shooting = false;
  String? _lastBarcode;
  DateTime _lastBarcodeAt = DateTime(2000);

  /// Posten, der noch auf seine Menge wartet (Foto gemacht, bevor eine Menge eingetippt war).
  PlateItem? _awaitingAmount;

  @override
  void dispose() {
    _plate.dispose();
    _amount.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  /// Eingetippte Menge: „20“, „20 g“, „0,3 l“ oder „2 Stück“.
  (double?, AmountUnit) _typedAmount() {
    final text = _amount.text.trim();
    if (text.isEmpty) return (null, AmountUnit.base);
    final item = parseFoodText('x $text').firstOrNull;
    if (item?.amount != null) return (item!.amount, item.unit);
    return (parseNumber(text), AmountUnit.base);
  }

  void _afterCapture(PlateItem item) {
    HapticFeedback.mediumImpact();
    final (amount, unit) = _typedAmount();
    if (amount != null) {
      _plate.setAmount(item, amount, unit: unit);
      _amount.clear();
      _awaitingAmount = null;
    } else {
      // Menge danach eintippen: Feld öffnen, Enter weist sie diesem Posten zu.
      _awaitingAmount = item;
      _amountFocus.requestFocus();
    }
    setState(() {});
  }

  void _submitAmount() {
    final item = _awaitingAmount;
    if (item == null) {
      // Menge vorab für das nächste Foto – Tastatur zu, damit der Sucher frei ist.
      _amountFocus.unfocus();
      return;
    }
    final (amount, unit) = _typedAmount();
    if (amount != null) _plate.setAmount(item, amount, unit: unit);
    _amount.clear();
    _awaitingAmount = null;
    _amountFocus.unfocus();
    setState(() {});
  }

  Future<void> _shoot() async {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized || _shooting) return;
    setState(() => _shooting = true);
    try {
      final file = await camera.takePicture();
      if (!mounted) {
        File(file.path).delete().ignore();
        return;
      }
      _afterCapture(_plate.addPhoto(file.path));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Foto fehlgeschlagen: $e')));
      }
    } finally {
      if (mounted) setState(() => _shooting = false);
    }
  }

  void _onScan(Code code) {
    final text = code.text;
    if (!code.isValid || text == null || text.isEmpty) return;
    // Derselbe Barcode bleibt meist ein paar Sekunden im Bild – nur einmal übernehmen.
    final now = DateTime.now();
    if (text == _lastBarcode && now.difference(_lastBarcodeAt) < const Duration(seconds: 5)) return;
    _lastBarcode = text;
    _lastBarcodeAt = now;
    _afterCapture(_plate.addBarcode(text));
  }

  Future<void> _done() async {
    if (_awaitingAmount != null) _submitAmount();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlateScreen(controller: _plate, day: widget.day, meal: widget.meal),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: _plate,
      builder: (context, _) {
        final items = _plate.items;
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: const Text('Fotografieren'),
            actions: [
              IconButton(
                tooltip: 'Eintippen',
                icon: const Icon(Icons.keyboard_alt_outlined),
                onPressed: () async {
                  final typed = await askFoodText(context);
                  typed.forEach(_plate.addText);
                },
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton(
                  onPressed: items.isEmpty ? null : _done,
                  child: Text(items.isEmpty ? 'Fertig' : 'Fertig (${items.length})'),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ReaderWidget(
                      onScan: _onScan,
                      onControllerCreated: (c, _) => _camera = c,
                      codeFormat: _formats,
                      showGallery: false,
                      showToggleCamera: false,
                      showScannerOverlay: false,
                      cropPercent: 0.9,
                      scanDelay: const Duration(milliseconds: 400),
                      // Fürs Lesen der Schrift auf Vorderseiten etwas mehr Auflösung als beim reinen Scannen.
                      resolution: ResolutionPreset.high,
                    ),
                    const Positioned(
                      left: 24,
                      right: 24,
                      top: 16,
                      child: Text(
                        'Packung fotografieren – Barcode-Seite klappt am sichersten',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white, fontSize: 15, shadows: [Shadow(blurRadius: 8)]),
                      ),
                    ),
                  ],
                ),
              ),
              Material(
                color: scheme.surface,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (items.isNotEmpty)
                          SizedBox(
                            height: 44,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              reverse: true,
                              itemCount: items.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 8),
                              itemBuilder: (context, i) => _ItemChip(item: items[items.length - 1 - i]),
                            ),
                          ),
                        if (items.isNotEmpty) const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _amount,
                                focusNode: _amountFocus,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _submitAmount(),
                                decoration: InputDecoration(
                                  labelText: _awaitingAmount != null ? 'Menge fürs letzte Foto' : 'Menge (optional)',
                                  hintText: 'z. B. 20',
                                  suffixText: 'g',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox.square(
                              dimension: 64,
                              child: FilledButton(
                                style: FilledButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero),
                                onPressed: _shooting ? null : _shoot,
                                child: const Icon(Icons.photo_camera_rounded, size: 30, semanticLabel: 'Foto'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ItemChip extends StatelessWidget {
  const _ItemChip({required this.item});
  final PlateItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = item.choice;
    final grams = item.grams;
    return Container(
      padding: const EdgeInsets.only(right: 12),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
            child: SizedBox.square(
              dimension: 44,
              child: item.photoPath != null
                  ? Image.file(File(item.photoPath!), fit: BoxFit.cover, cacheWidth: 132)
                  : Icon(Icons.qr_code_2_rounded, color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 8),
          if (item.busy) const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)),
          if (item.busy) const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Text(
              [
                item.busy ? 'Erkenne …' : (c?.name ?? 'Nicht erkannt'),
                if (grams != null && item.amount != null) '${number(grams)} ${(c?.isLiquid ?? false) ? 'ml' : 'g'}',
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(color: !item.busy && c == null ? scheme.error : null),
            ),
          ),
        ],
      ),
    );
  }
}
