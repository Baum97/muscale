import 'dart:io';

import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';

import 'ocr_prep.dart';

/// Liest ein Foto aus – alles auf dem Gerät, ohne Netz und ohne Google-Dienste.
abstract class PhotoReader {
  /// Strichcode im Foto (z. B. Rückseite der Packung) oder null.
  Future<String?> barcode(String path);

  /// Text auf dem Foto (Marke, Produktname) – kann leer oder fehlerhaft sein.
  Future<String> text(String path);
}

class LocalPhotoReader implements PhotoReader {
  static const _formats = Format.ean13 | Format.ean8 | Format.upca | Format.upce;

  @override
  Future<String?> barcode(String path) async {
    final code = await zx.readBarcodeImagePath(
      XFile(path),
      DecodeParams(format: _formats, tryHarder: true, tryRotate: true, maxSize: 1920),
    );
    final text = code.text;
    return code.isValid && text != null && text.isNotEmpty ? text : null;
  }

  @override
  Future<String> text(String path) async {
    final prepared = await prepareForOcr(path);
    try {
      return await TesseractOcr.extractText(
        prepared,
        config: const OCRConfig(
          language: 'deu',
          engine: OCREngine.tesseract,
          // Verpackungen: verstreute Schrift statt Fließtext.
          options: {TesseractConfig.pageSegMode: '11'},
        ),
      );
    } finally {
      if (prepared != path) File(prepared).delete().ignore();
    }
  }
}
