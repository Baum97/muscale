import 'dart:io';
import 'dart:isolate';

import 'package:image/image.dart' as img;

/// Bereitet ein Kamerafoto für die Texterkennung auf: gedreht wie aufgenommen, verkleinert, Graustufen, volle
/// Kontrastspanne. Tesseract liest farbige Verpackungsschrift so deutlich besser. Läuft in einem eigenen Isolate,
/// damit die Kamera flüssig bleibt. Liefert den Pfad der aufbereiteten Datei (neben dem Original).
Future<String> prepareForOcr(String path, {int maxSide = 1600}) =>
    Isolate.run(() => prepareForOcrSync(path, maxSide: maxSide));

String prepareForOcrSync(String path, {int maxSide = 1600}) {
  final decoded = img.decodeImage(File(path).readAsBytesSync());
  if (decoded == null) return path;
  var image = img.bakeOrientation(decoded);
  final longest = image.width > image.height ? image.width : image.height;
  if (longest > maxSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: maxSide, interpolation: img.Interpolation.average)
        : img.copyResize(image, height: maxSide, interpolation: img.Interpolation.average);
  }
  image = img.normalize(img.grayscale(image), min: 0, max: 255);
  final out = '${path.replaceFirst(RegExp(r'\.\w+$'), '')}_ocr.png';
  File(out).writeAsBytesSync(img.encodePng(image, level: 1));
  return out;
}
