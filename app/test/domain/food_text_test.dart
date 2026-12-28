import 'package:flutter_test/flutter_test.dart';
import 'package:muscale/domain/food_text.dart';

void main() {
  group('Text zerlegen', () {
    test('Produkt mit Gramm', () {
      expect(parseFoodText('Kelloggs Chocos 20g'), [const FoodTextItem('Kelloggs Chocos', 20, AmountUnit.gram)]);
    });
    test('mehrere Posten, Einheiten umgerechnet', () {
      expect(parseFoodText('chocos 20 g, 0,2 l Milch und 2 Eier\nKäse 1,5 kg'), const [
        FoodTextItem('chocos', 20, AmountUnit.gram),
        FoodTextItem('Milch', 200, AmountUnit.milliliter),
        FoodTextItem('Eier', 2, AmountUnit.piece),
        FoodTextItem('Käse', 1500, AmountUnit.gram),
      ]);
    });
    test('Zahl ohne Einheit hinten = Grundeinheit, Stück-Angaben', () {
      expect(parseFoodText('skyr 150'), [const FoodTextItem('skyr', 150, AmountUnit.base)]);
      expect(parseFoodText('3 Scheiben Toast'), [const FoodTextItem('Toast', 3, AmountUnit.piece)]);
      expect(parseFoodText('Whey 1 Portion'), [const FoodTextItem('Whey', 1, AmountUnit.piece)]);
    });
    test('Zahlen im Namen bleiben, wenn eine Einheit da ist', () {
      expect(parseFoodText('Milch 1,5% 250ml').single.amount, 250);
    });
    test('ohne Menge und Leeres', () {
      expect(parseFoodText('Banane'), [const FoodTextItem('Banane', null, AmountUnit.base)]);
      expect(parseFoodText(' , 20g ,'), isEmpty);
    });
  });

  group('Treffer bewerten', () {
    test('Marke mit Apostroph und Tippfehler', () {
      expect(matchScore('kelloggs chocos', 'Chocos', "Kellogg's"), greaterThan(0.9));
      expect(matchScore('choccos', 'Chocos', null), greaterThan(0.9));
    });
    test('Umlaute und fremde Produkte', () {
      expect(matchScore('hahnchen', 'Hähnchenbrustfilet', null), greaterThan(0.9));
      expect(matchScore('kelloggs chocos', 'Corn Flakes', "Kellogg's"), lessThan(0.6));
      expect(matchScore('skyr', 'Haferflocken', 'Kölln'), 0);
    });
    test('kürzerer Name gewinnt bei gleicher Abdeckung', () {
      expect(matchScore('skyr', 'Skyr', 'Arla'), greaterThan(matchScore('skyr', 'Skyr Vanille mit Stückchen', 'Arla')));
    });
  });

  group('Verpackungstext', () {
    const front = "Kellogg's\nCHOCOS\nmit Vollkorn | 375g\nl1| ¦ Weizen Schoko";
    test('markante Wörter, ohne Füllwörter und Fetzen', () {
      final tokens = ocrTokens(front);
      expect(tokens, ['kelloggs', 'chocos', 'vollkorn', 'schoko']);
      expect(ocrQuery(tokens), 'kelloggs chocos');
    });
    test('bekanntes Produkt auf dem Foto wiederfinden', () {
      final tokens = ocrTokens(front);
      expect(ocrMatchScore(tokens, 'Chocos', "Kellogg's"), 1);
      expect(ocrMatchScore(tokens, 'Corn Flakes', "Kellogg's"), 0);
      // Logo nicht gelesen, Name nur teilweise („HOCOS“): reicht trotzdem.
      expect(ocrMatchScore(ocrTokens('it Vollkorn HOCOS'), 'Chocos', "Kellogg's"), greaterThanOrEqualTo(0.8));
      expect(ocrMatchScore(tokens, 'Skyr', 'Arla'), 0);
    });
  });
}
