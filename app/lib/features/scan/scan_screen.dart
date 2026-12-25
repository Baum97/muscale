import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_zxing/flutter_zxing.dart';

/// Kamera-Scanner für Produkt-Barcodes (zxing-cpp, ohne Google-Dienste). Gibt den Barcode zurück.
/// Taschenlampe unten links; ist der Code beschädigt, lässt sich die Nummer eintippen.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  static const _formats = Format.ean13 | Format.ean8 | Format.upca | Format.upce;
  bool _done = false;

  void _finish(String code) {
    if (_done) return;
    _done = true;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(code);
  }

  void _onScan(Code code) {
    final text = code.text;
    if (!code.isValid || text == null || text.isEmpty) return;
    _finish(text);
  }

  Future<void> _typeIn() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Barcode eintippen'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(14)],
          decoration: const InputDecoration(hintText: 'Die Ziffern unter den Strichen'),
          onSubmitted: (t) => Navigator.pop(context, t),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Suchen')),
        ],
      ),
    );
    controller.dispose();
    if (code != null && code.length >= 8 && mounted) _finish(code);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Barcode scannen'),
        actions: [
          IconButton(tooltip: 'Nummer eintippen', icon: const Icon(Icons.keyboard_outlined), onPressed: _typeIn),
        ],
      ),
      body: Stack(
        children: [
          ReaderWidget(
            onScan: _onScan,
            codeFormat: _formats,
            showGallery: false,
            showToggleCamera: false,
            scanDelay: const Duration(milliseconds: 300),
            // Für Strichcodes reicht 720p: weniger Rechenlast pro Bild, schneller und sparsamer als „high“.
            resolution: ResolutionPreset.medium,
          ),
          const Positioned(
            left: 24,
            right: 24,
            top: 24,
            child: Text(
              'Barcode in den Rahmen halten',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 16, shadows: [Shadow(blurRadius: 8)]),
            ),
          ),
        ],
      ),
    );
  }
}
