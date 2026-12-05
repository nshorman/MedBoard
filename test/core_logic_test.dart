import 'package:flutter_test/flutter_test.dart';
import 'package:imp2_native/data/clinical_updates.dart';
import 'package:imp2_native/data/models.dart';
import 'package:imp2_native/widgets/clinical_content_view.dart';

void main() {
  group('ClinicalContentView.sanitizeClinicalHtml', () {
    test('strips Wikimedia CC BY spoiler credits and File tokens', () {
      const raw =
          'A 55-year-old man presents with dyspnea. By James Heilman, MD [CC BY-SA 4.0], via Wikimedia Commons. Image source: https://commons.wikimedia.org/wiki/File:Pneumothorax.jpg File:Pneumothorax_CXR.jpg';
      final cleaned = ClinicalContentView.sanitizeClinicalHtml(raw);
      expect(cleaned.contains('Wikimedia'), isFalse);
      expect(cleaned.contains('CC BY-SA'), isFalse);
      expect(cleaned.contains('Pneumothorax'), isFalse);
      expect(cleaned.contains('A 55-year-old man presents with dyspnea.'), isTrue);
    });

    test('strips reproduced-with-permission figure credits', () {
      const raw =
          'ECG shows ST elevation. FIGURE 12-4 Anterior STEMI. Reproduced with permission from Harrison\'s.';
      final cleaned = ClinicalContentView.sanitizeClinicalHtml(raw);
      expect(cleaned.contains('Reproduced with permission'), isFalse);
      expect(cleaned.contains('ECG shows ST elevation.'), isTrue);
    });
  });

  group('ClinicalContentView.stitchFragmentedLabTables', () {
    test('merges headerless continuation lab tables without breaking single tables', () {
      const html =
          '<table><tr><th>Investigation</th><th>Result</th><th>Normal</th></tr>'
          '<tr><td>Sodium</td><td>130 mmol/L</td><td>135-145</td></tr></table>'
          '<p>Potassium</p>'
          '<table><tr><td>5.8 mmol/L</td><td>3.5-5.0</td></tr></table>';
      final stitched = ClinicalContentView.stitchFragmentedLabTables(html);
      expect(RegExp(r'<table\b', caseSensitive: false).allMatches(stitched).length, 1);
      expect(stitched.contains('Potassium'), isTrue);
      expect(stitched.contains('5.8 mmol/L'), isTrue);
    });
  });

  group('ClinicalUpdates', () {
    test('provides non-destructive guideline pearls for audited questions', () {
      for (final qid in ['brig-710', 'brig-1220', 'brig-357', 'abim-8220', 'dav1k-14-44']) {
        final pearl = ClinicalUpdates.guidelinePearlFor(qid);
        expect(pearl, isNotNull, reason: 'Expected pearl for $qid');
        expect(pearl!.body.isNotEmpty, isTrue);
      }
      expect(ClinicalUpdates.guidelinePearlFor('unknown-id'), isNull);
    });

    test('repairs OCR typos on brig-357 without altering other questions', () {
      const typo = 'chronic renal insuiciency and atrial iibrillation indeinitely';
      final fixed = ClinicalUpdates.cleanOcr('brig-357', typo);
      expect(fixed, 'chronic renal insufficiency and atrial fibrillation indefinitely');
      expect(ClinicalUpdates.cleanOcr('other-1', typo), typo);
    });

    test('normalizeStemKey matches near-duplicate stems across punctuation/numbering', () {
      final a = ClinicalUpdates.normalizeStemKey('21- A 76-year-old woman seeks care for palpitations.');
      final b = ClinicalUpdates.normalizeStemKey('A 76-year-old woman seeks care for palpitations!');
      expect(a, equals(b));
    });
  });

  group('QuestionItem.decodeHtmlEntities', () {
    test('decodes common clinical HTML entities', () {
      expect(QuestionItem.decodeHtmlEntities('K&plus; &ge; 6.5 &mu;mol/L &amp; 38&deg;C'),
          contains('≥'));
      expect(QuestionItem.decodeHtmlEntities('5 &times; 10&sup3;'), contains('×'));
    });
  });
}
