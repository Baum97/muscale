// Freitext wie „Kelloggs Chocos 20g, 200 ml Milch, 2 Eier“ in einzelne Posten zerlegen.

enum AmountUnit {
  /// Gramm bzw. bei Getränken Milliliter – die Einheit des Lebensmittels.
  base,
  gram,
  milliliter,

  /// Stück/Portionen – Umrechnung über die Portionsgröße des Lebensmittels.
  piece,
}

class FoodTextItem {
  const FoodTextItem(this.query, this.amount, this.unit);

  /// Was gesucht wird, ohne Mengenangabe.
  final String query;

  /// null = keine Menge angegeben.
  final double? amount;
  final AmountUnit unit;

  @override
  bool operator ==(Object other) =>
      other is FoodTextItem && other.query == query && other.amount == amount && other.unit == unit;

  @override
  int get hashCode => Object.hash(query, amount, unit);

  @override
  String toString() => 'FoodTextItem($query, $amount, $unit)';
}

// Komma trennt Posten – außer als Dezimalkomma („0,2 l“).
final _separators = RegExp(r'\s*(?:(?<!\d),|,(?!\d)|[;\n+]|\s+und\s+)\s*', caseSensitive: false);
final _amountWithUnit = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(kg|kilo|g|gr|gramm|ml|cl|l|liter|stück|stk|x|portionen|portion|scheiben|scheibe)(?![\p{L}\d])',
  caseSensitive: false,
  unicode: true,
);
final _bareNumber = RegExp(r'(?<![\p{L}\d])(\d+(?:[.,]\d+)?)(?![\p{L}\d])', unicode: true);

List<FoodTextItem> parseFoodText(String text) => [for (final part in text.split(_separators)) ?_parseItem(part)];

FoodTextItem? _parseItem(String raw) {
  var rest = raw.trim();
  if (rest.isEmpty) return null;
  double? amount;
  var unit = AmountUnit.base;

  final withUnit = _amountWithUnit.firstMatch(rest);
  if (withUnit != null) {
    final value = double.parse(withUnit.group(1)!.replaceAll(',', '.'));
    (amount, unit) = switch (withUnit.group(2)!.toLowerCase()) {
      'kg' || 'kilo' => (value * 1000, AmountUnit.gram),
      'g' || 'gr' || 'gramm' => (value, AmountUnit.gram),
      'ml' => (value, AmountUnit.milliliter),
      'cl' => (value * 10, AmountUnit.milliliter),
      'l' || 'liter' => (value * 1000, AmountUnit.milliliter),
      _ => (value, AmountUnit.piece),
    };
    rest = rest.replaceRange(withUnit.start, withUnit.end, ' ');
  } else if (_bareNumber.firstMatch(rest) case final bare?) {
    final value = double.parse(bare.group(1)!.replaceAll(',', '.'));
    // „2 Eier“: kleine Zahl vorne = Stück. „Chocos 20“: sonst Gramm bzw. ml.
    final leading = rest.substring(0, bare.start).trim().isEmpty;
    unit = leading && value <= 10 ? AmountUnit.piece : AmountUnit.base;
    amount = value;
    rest = rest.replaceRange(bare.start, bare.end, ' ');
  }

  final query = rest.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (query.isEmpty || !RegExp(r'\p{L}', unicode: true).hasMatch(query)) return null;
  return FoodTextItem(query, amount == null || amount <= 0 ? null : amount, unit);
}

/// Vergleichsform: klein, ohne Akzente/Apostrophe; ä→a usw. (beide Seiten gleich behandelt).
String normalizeForMatch(String s) {
  const map = {'ä': 'a', 'ö': 'o', 'ü': 'u', 'ß': 'ss', 'é': 'e', 'è': 'e', 'á': 'a', 'à': 'a', 'ç': 'c'};
  final lower = s.toLowerCase();
  final b = StringBuffer();
  for (final ch in lower.split('')) {
    b.write(map[ch] ?? ch);
  }
  return b.toString().replaceAll(RegExp(r"['’`´]"), '');
}

List<String> matchTokens(String s) =>
    normalizeForMatch(s).split(RegExp(r'[^a-z0-9]+')).where((t) => t.length >= 2).toList();

bool _tokenMatches(String query, String candidate) {
  if (query.length < 3 || candidate.length < 3) return query == candidate;
  if (candidate.startsWith(query) || query.startsWith(candidate)) return true;
  return query.length >= 5 && _editDistanceAtMostOne(query, candidate);
}

bool _editDistanceAtMostOne(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  var i = 0, j = 0, edits = 0;
  while (i < a.length && j < b.length) {
    if (a[i] == b[j]) {
      i++;
      j++;
      continue;
    }
    if (++edits > 1) return false;
    if (a.length > b.length) {
      i++;
    } else if (b.length > a.length) {
      j++;
    } else {
      i++;
      j++;
    }
  }
  return edits + (a.length - i) + (b.length - j) <= 1;
}

/// Wie gut passt ein Lebensmittel (Name + Marke) zur Suche: Anteil der Suchwörter, die vorkommen (0–1),
/// leicht abgewertet, je mehr fremde Wörter der Name hat.
double matchScore(String query, String name, String? brand) {
  final q = matchTokens(query);
  if (q.isEmpty) return 0;
  final c = [...matchTokens(name), ...matchTokens(brand ?? '')];
  if (c.isEmpty) return 0;
  final hits = q.where((t) => c.any((x) => _tokenMatches(t, x))).length;
  if (hits == 0) return 0;
  final coverage = hits / q.length;
  final extra = (c.length - hits).clamp(0, 10);
  return coverage - extra * 0.02;
}

// Wörter von Verpackungen, die nichts über das Produkt sagen.
const _ocrStopwords = {
  'zutaten',
  'nahrwerte',
  'nahrwertangaben',
  'durchschnittliche',
  'energie',
  'kcal',
  'kj',
  'brennwert',
  'fett',
  'davon',
  'gesattigte',
  'fettsauren',
  'kohlenhydrate',
  'zucker',
  'ballaststoffe',
  'eiweiss',
  'protein',
  'salz',
  'pro',
  'je',
  'portion',
  'portionen',
  'inhalt',
  'gewicht',
  'netto',
  'mindestens',
  'haltbar',
  'bis',
  'enthalt',
  'enthalten',
  'kann',
  'spuren',
  'von',
  'und',
  'oder',
  'mit',
  'ohne',
  'aus',
  'der',
  'die',
  'das',
  'den',
  'dem',
  'ein',
  'eine',
  'fur',
  'bei',
  'nach',
  'zum',
  'zur',
  'kuhl',
  'trocken',
  'lagern',
  'vitamin',
  'vitamine',
  'hergestellt',
  'gmbh',
  'www',
  'com',
  'de',
  'nutrition',
  'ingredients',
  'energy',
  'fat',
  'sugar',
  'salt',
  'weizen',
  'zubereitung',
  'tipp',
  'neu',
  'new',
  'original',
  'classic',
  'packung',
  'verpackt',
  'schutzatmosphare',
};

/// Wörter aus erkanntem Verpackungstext, die ein Produkt beschreiben können (Marke, Sorte), in Lesereihenfolge.
List<String> ocrTokens(String text) {
  final seen = <String>{};
  final result = <String>[];
  for (final raw in text.split(RegExp(r'\s+'))) {
    final letters = raw.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');
    // Ausgefranste OCR-Fetzen („l1|“) aussortieren: genug Buchstaben, überwiegend Buchstaben.
    if (letters.length < 3 || letters.length < raw.length * 0.6) continue;
    final t = normalizeForMatch(letters);
    if (_ocrStopwords.contains(t) || !seen.add(t)) continue;
    result.add(t);
  }
  return result;
}

/// Suchtext fürs Netz aus den ersten zwei markanten Wörtern (meist Marke und Produkt; mehr Wörter finden online oft nichts).
String ocrQuery(List<String> tokens) => tokens.where((t) => t.length >= 4).take(2).join(' ');

/// Umgekehrt: Steht ein bekanntes Lebensmittel auf dem Foto? (0–1) Der Produktname zählt am meisten – Logos wie
/// die Marke liest die Texterkennung oft nicht; die Marke gibt nur einen Bonus.
double ocrMatchScore(List<String> ocr, String name, String? brand) {
  if (ocr.isEmpty) return 0;
  bool seen(String w) => ocr.any((o) => _tokenMatches(w, o));
  final nameWords = matchTokens(name).where((t) => t.length >= 3).toList();
  final hits = nameWords.where(seen).toList();
  // Mindestens ein längeres Wort des Namens muss passen, sonst zählen Zufallstreffer wie „mit“.
  if (!hits.any((w) => w.length >= 4)) return 0;
  final brandWords = matchTokens(brand ?? '').where((t) => t.length >= 3).toList();
  final brandHit = brandWords.isEmpty || brandWords.any(seen);
  return 0.8 * hits.length / nameWords.length + (brandHit ? 0.2 : 0);
}
