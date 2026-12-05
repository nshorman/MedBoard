import 'dart:ui' show FontFeature;
import 'dart:collection';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../theme/app_themes.dart';
import '../data/db_service.dart';
import '../data/models.dart';

/// Renders rich clinical content (HTML lab tables, inline clinical images,
/// plain-text lab blocks, and optional red-underlined diagnostic clues).
class ClinicalContentView extends StatelessWidget {
  final String? html;
  final String plainText;
  final List<String> clues;
  final bool showClues;
  final double fontSize;
  final Color? textColor;
  final List<String> imgKeys;
  final void Function(Uint8List bytes)? onImageTap;

  const ClinicalContentView({
    super.key,
    this.html,
    this.plainText = '',
    this.clues = const [],
    this.showClues = false,
    this.fontSize = 14.5,
    this.textColor,
    this.imgKeys = const [],
    this.onImageTap,
  });

  static final RegExp _blockTokenRe = RegExp(
    r'(<table\b[^>]*>[\s\S]*?</table\s*>|<img\b[^>]*>)',
    caseSensitive: false,
  );
  static final RegExp _dataAssetRe = RegExp(
    r'''data-asset\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _srcAssetRe = RegExp(
    r'''src\s*=\s*["'](?:asset:)?([a-fA-F0-9]{16,64})["']''',
    caseSensitive: false,
  );
  static final RegExp _trRe = RegExp(r'<tr\b[^>]*>([\s\S]*?)</tr\s*>', caseSensitive: false);
  static final RegExp _cellRe = RegExp(r'<(t[hd])\b[^>]*>([\s\S]*?)</\1\s*>', caseSensitive: false);

  // Plain-text lab row patterns (used when HTML has no <table>).
  static final RegExp _colonLabRe = RegExp(
    r'^([A-Za-z][A-Za-z0-9\s\-\/\+\(\)µμ%²³⁺⁻₂₃₄]{1,42}):\s*([0-9<>≤≥\.\-\–\—\s\+\×x×^/a-zA-Zµμ%°]+?)(?:\s*\(([^)]{2,36})\))?$',
  );
  static final RegExp _spaceLabWithRefRe = RegExp(
    r'^([A-Za-z][A-Za-z0-9\s\-\/\+\(\)µμ%]{1,36}?)\s+([0-9<>≤≥][\d\.\-\–\—\s×x/a-zA-Zµμ%°]{1,24}?)\s+\(([^)]{2,36})\)$',
  );


  static final RegExp _tableSplitRe = RegExp(r'<table\b[^>]*>[\s\S]*?</table\s*>', caseSensitive: false);
  static final RegExp _strayLabRe = RegExp(
    r'^([A-Za-z][A-Za-z0-9\s\-\/\+\(\)µμ]{1,36}?)\s+([<>≤≥]?\d+(?:\.\d+)?(?:\s*[×x*]\s*10[\^⁰¹²³⁴⁵⁶⁷⁸⁹\d]*)?(?:\s*(?:g\s*/\s*d?l|mmol\s*/\s*l|µmol\s*/\s*l|umol\s*/\s*l|mg\s*/\s*d?l|u\s*/\s*l|iu\s*/\s*l|miu\s*/\s*l|pmol\s*/\s*l|ng\s*/\s*m?l|pg\s*/\s*m?l|fl|mmhg|kpa|%))(?:\s*\([^)]{1,24}\))?)$',
    caseSensitive: false,
  );
  static final RegExp _tdOnlyRe = RegExp(r'<td\b[^>]*>([\s\S]*?)</td\s*>', caseSensitive: false);
  static final RegExp _hdrKwRe = RegExp(r'\b(investigation|normal\s+value|reference|on\s+admission|parameter|result)\b', caseSensitive: false);

  static String _stripTagsPlain(String s) =>
      s.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  static int _tableColCount(String tbl) {
    var mx = 0;
    for (final tr in _trRe.allMatches(tbl)) {
      final c = _cellRe.allMatches(tr.group(1) ?? '').length;
      if (c > mx) mx = c;
    }
    return mx;
  }

  static bool _tableHasHeader(String tbl) {
    if (RegExp(r'<th\b', caseSensitive: false).hasMatch(tbl)) return true;
    final first = _trRe.firstMatch(tbl);
    if (first == null) return false;
    return _hdrKwRe.hasMatch(_stripTagsPlain(first.group(1) ?? ''));
  }

  static String _appendRowsToTable(String tbl, String extraRows) {
    final lower = tbl.toLowerCase();
    var idx = lower.lastIndexOf('</tbody>');
    if (idx != -1) return '${tbl.substring(0, idx)}$extraRows${tbl.substring(idx)}';
    idx = lower.lastIndexOf('</table>');
    if (idx != -1) return '${tbl.substring(0, idx)}$extraRows${tbl.substring(idx)}';
    return tbl;
  }

  /// Reconstructs PDF-fragmented lab tables (wrapped test names splitting 3-col tables,
  /// continuation tables without headers, stray lab lines, and fused 2-cell rows in 3-col tables).
  /// Strips Wikimedia Commons / Creative Commons / textbook figure-credit captions
  /// that could spoil diagnoses in stems or clutter clinical text.
  static String _escapeHtml(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

  static String sanitizeClinicalHtml(String input) {
    if (input.isEmpty) return input;
    return input
        .replaceAll(
          RegExp(
            r'\bBy\s+[^<\n]{2,80}\[(?:CC\s*BY[^\]]*|GFDL[^\]]*|Public\s*domain[^\]]*)\][^<\n]{0,160}(?:Wikimedia\s+Commons)?\.?',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(
          RegExp(r'Image\s+source\s*:\s*https?://commons\.wikimedia\.org[^\s<)]*', caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'File:[^\s<)]+\.(?:jpg|jpeg|png|gif|webp)', caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'FIGURE\s+[\d\w.-]+\s+[^<\n]{0,220}Reproduced\s+with\s+permission[^<\n]{0,220}\.?', caseSensitive: false),
          '',
        );
  }

  /// Public alias for unit testing the lab-table stitcher.
  /// Detects contiguous inline comma/semicolon-separated clinical lab panels (3+ lab values)
  /// inside plain text stems (when not already in a <table>) and converts ONLY the contiguous
  /// lab run into a clean HTML table — never matching English prose like "be 3" and never deleting
  /// narrative text between non-contiguous lab mentions!
  static final RegExp _inlineLabItemRe = RegExp(
    r'\b(?:(?:Hb|WBC|WCC|Plt|MCV|MCH|ESR|CRP|Na\+?|K\+?|BUN|Cr|eGFR|HbA1c|Ca2?\+?|PO4|Mg2?\+?|ALT|AST|ALP|GGT|INR|PT|APTT|BNP|NT-proBNP|TSH|FT4|FT3|ACTH|PTH|TIBC|LDH|pH|pCO2|PaCO2|pO2|PaO2|HCO3|BE)|(?:[Hh]aemoglobin|[Hh]emoglobin|[Nn]eutrophils?|[Ll]ymphocytes?|[Pp]latelets?|[Ss]odium|[Pp]otassium|[Uu]rea|[Cc]reatinine|[Gg]lucose|[Cc]alcium|[Cc]orrected calcium|[Pp]hosphate|[Mm]agnesium|[Bb]ilirubin|[Aa]lbumin|[Tt]otal protein|[Aa]mylase|[Ll]ipase|[Dd]-dimer|[Tt]roponin|[Ff]ree T4|[Ff]ree T3|[Cc]ortisol|[Ff]erritin|[Tt]ransferrin|[Ii]ron|[Vv]itamin B12|[Ff]olate|[Uu]rate|[Uu]ric acid|[Bb]icarbonate|[Ll]actate|[Bb]ase excess|[Oo]smolality|[Aa]nion gap))\s*[:=]?\s*([<>≤≥]?[-+±−–]?\d+(?:\.\d+)?(?:\s*[×xX]\s*10(?:\^?\d+|[⁰¹²³⁴⁵⁶⁷⁸⁹]+))?(?:\s*(?:g/d?L|mg/d?L|mmol/L|µmol/L|umol/L|U/L|IU/L|mIU/L|pmol/L|nmol/L|ng/m?L|pg/mL|fL|mm/hr?|kPa|mmHg|mEq/L|%|sec|s|mOsm/kg|/L|/µL|/mm3))?(?:\s*\([^)]{1,30}\))?)',
    caseSensitive: true,
  );

  static final RegExp _labSepRe = RegExp(r'^[\s,;/|·•–—-]+(?:and\s+)?$', caseSensitive: false);

  static String formatInlineLabsToHtmlTable(String input) {
    if (input.isEmpty || input.toLowerCase().contains('<table')) return input;
    final segs = input.split(RegExp(r'(?:\r?\n|<br\s*/?>|</p>\s*<p[^>]*>)', caseSensitive: false));
    bool changed = false;
    final out = <String>[];
    for (final seg in segs) {
      final matches = _inlineLabItemRe.allMatches(seg).toList();
      if (matches.length < 3) {
        out.add(seg);
        continue;
      }
      // Group matches into strictly contiguous runs (gap between matches contains ONLY separators)
      final runs = <List<RegExpMatch>>[];
      var curRun = <RegExpMatch>[matches.first];
      for (int i = 1; i < matches.length; i++) {
        final gap = seg.substring(matches[i - 1].end, matches[i].start);
        if (_labSepRe.hasMatch(gap)) {
          curRun.add(matches[i]);
        } else {
          runs.add(curRun);
          curRun = <RegExpMatch>[matches[i]];
        }
      }
      runs.add(curRun);

      final validRuns = runs.where((r) => r.length >= 3).toList();
      if (validRuns.isEmpty) {
        out.add(seg);
        continue;
      }
      changed = true;
      final buf = StringBuffer();
      int cursor = 0;
      for (final run in validRuns) {
        final before = seg.substring(cursor, run.first.start);
        if (before.isNotEmpty) buf.write(before);
        buf.write('<table><thead><tr><th>Investigation</th><th>Result</th></tr></thead><tbody>');
        for (final m in run) {
          final full = seg.substring(m.start, m.end).trim();
          final val = (m.group(1) ?? '').trim();
          final key = full.substring(0, full.length - val.length).replaceAll(RegExp(r'[:=\s]+$'), '').trim();
          if (key.isNotEmpty && val.isNotEmpty) {
            buf.write('<tr><td>${_escapeHtml(key)}</td><td>${_escapeHtml(val)}</td></tr>');
          }
        }
        buf.write('</tbody></table>');
        cursor = run.last.end;
      }
      if (cursor < seg.length) buf.write(seg.substring(cursor));
      out.add(buf.toString());
    }
    return changed ? out.join('\n') : input;
  }

  /// Public alias for unit testing the lab-table stitcher.
  static String stitchFragmentedLabTables(String input) => _stitchFragmentedLabTables(input);

  static String _stitchFragmentedLabTables(String input) {
    if (input.isEmpty) return input;
    if (!input.toLowerCase().contains('<table')) return formatInlineLabsToHtmlTable(input);
    var cur = input;
    for (var pass = 0; pass < 6; pass++) {
      final matches = _tableSplitRe.allMatches(cur).toList();
      if (matches.length < 2) break;
      final parts = <String>[];
      var pos = 0;
      for (final m in matches) {
        parts.add(cur.substring(pos, m.start));
        parts.add(m.group(0)!);
        pos = m.end;
      }
      parts.add(cur.substring(pos));

      var changed = false;
      final out = StringBuffer(parts[0]);
      var i = 1;
      while (i < parts.length) {
        final tbl = parts[i];
        if (i + 2 >= parts.length) {
          out.write(tbl);
          if (i + 1 < parts.length) out.write(parts[i + 1]);
          break;
        }
        final gap = parts[i + 1];
        final nxt = parts[i + 2];
        final gapTxt = _stripTagsPlain(gap);
        final c1 = _tableColCount(tbl);
        final c2 = _tableColCount(nxt);
        final nxtRows = _trRe.allMatches(nxt).toList();

        // Rule 1: 3-col table + short wrapped test name + 1-row 2-col numeric table (+ optional suffix)
        if (c1 == 3 &&
            c2 == 2 &&
            nxtRows.length == 1 &&
            gapTxt.length >= 2 &&
            gapTxt.length <= 45 &&
            !gapTxt.endsWith(':') &&
            !gapTxt.endsWith('.')) {
          final cells = _tdOnlyRe.allMatches(nxt).map((m) => m.group(1) ?? '').toList();
          if (cells.length == 2 && RegExp(r'^\s*[<>≤≥]?\d').hasMatch(_stripTagsPlain(cells[0]))) {
            var sufTxt = '';
            final after = (i + 3 < parts.length) ? parts[i + 3] : '';
            final ms = RegExp(r'^(\s*(?:<[^>]+>\s*)*)([^<]{1,36}?)(?=<br\b|</p>|<p\b|<table\b|$)', caseSensitive: false)
                .firstMatch(after);
            if (ms != null) {
              final cand = (ms.group(2) ?? '').trim();
              if (cand.isNotEmpty &&
                  cand.length <= 32 &&
                  !cand.endsWith(':') &&
                  !cand.endsWith('.') &&
                  !RegExp(r'^(which|what|the|her|his|a\s|an\s|on\s)', caseSensitive: false).hasMatch(cand)) {
                if (cand.startsWith('(') ||
                    RegExp(r'^[a-z]').hasMatch(cand) ||
                    RegExp(r'\([A-Z]{2,6}\)$').hasMatch(cand)) {
                  sufTxt = cand;
                  parts[i + 3] = after
                      .substring(ms.end)
                      .replaceFirst(RegExp(r'^\s*<br\s*/?>\s*', caseSensitive: false), '');
                }
              }
            }
            final fullName = sufTxt.isEmpty ? gapTxt : '$gapTxt $sufTxt';
            parts[i + 2] = _appendRowsToTable(tbl, '<tr><td>${_escapeHtml(fullName)}</td><td>${cells[0]}</td><td>${cells[1]}</td></tr>');
            changed = true;
            i += 2;
            continue;
          }
        }

        // Rule 2: Same-col continuation table (no header) with empty gap or single stray lab line
        if (c1 >= 2 && c1 == c2 && !_tableHasHeader(nxt)) {
          final nxtRowsHtml = nxtRows.map((m) => m.group(0)!).join();
          if (gapTxt.isEmpty) {
            parts[i + 2] = _appendRowsToTable(tbl, nxtRowsHtml);
            changed = true;
            i += 2;
            continue;
          }
          if (c1 == 2 && gapTxt.length <= 65) {
            final ml = _strayLabRe.firstMatch(gapTxt);
            if (ml != null) {
              parts[i + 2] = _appendRowsToTable(
                tbl,
                '<tr><td>${_escapeHtml(ml.group(1)!.trim())}</td><td>${_escapeHtml(ml.group(2)!.trim())}</td></tr>$nxtRowsHtml',
              );
              changed = true;
              i += 2;
              continue;
            }
          }
        }

        out.write(tbl);
        out.write(gap);
        i += 2;
      }
      if (i == parts.length - 1) out.write(parts[i]);
      cur = out.toString();
      if (!changed) break;
    }

    // Rule 3: Split fused 2-cell rows inside 3-col tables (e.g. "Haemoglobin (Hb) 140 g/l" | "135–175 g/l")
    cur = cur.replaceAllMapped(_tableSplitRe, (tm) {
      final tbl = tm.group(0)!;
      if (_tableColCount(tbl) != 3) return tbl;
      return tbl.replaceAllMapped(
        RegExp(r'<tr\b[^>]*>\s*<td\b[^>]*>([\s\S]*?)</td>\s*<td\b[^>]*>([\s\S]*?)</td>\s*</tr>', caseSensitive: false),
        (rm) {
          final c0 = rm.group(1) ?? '';
          final c1 = rm.group(2) ?? '';
          final ml = _strayLabRe.firstMatch(_stripTagsPlain(c0));
          return ml != null
              ? '<tr><td>${_escapeHtml(ml.group(1)!.trim())}</td><td>${_escapeHtml(ml.group(2)!.trim())}</td><td>$c1</td></tr>'
              : rm.group(0)!;
        },
      );
    });
    return cur;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final effectiveColor = textColor ?? cs.onSurface;
    final baseStyle = TextStyle(
      fontSize: fontSize,
      height: 1.52,
      color: effectiveColor,
    );

    final rawHtml = _stitchFragmentedLabTables(sanitizeClinicalHtml((html ?? '').trim()));
    final renderedImgKeys = <String>{};
    final blocks = <Widget>[];

    if (rawHtml.isNotEmpty) {
      final hasTable = RegExp(r'<table\b', caseSensitive: false).hasMatch(rawHtml);
      var cursor = 0;

      for (final match in _blockTokenRe.allMatches(rawHtml)) {
        if (match.start > cursor) {
          final chunk = rawHtml.substring(cursor, match.start);
          _appendHtmlTextBlocks(
            context,
            blocks,
            chunk,
            baseStyle,
            detectPlainLabs: !hasTable,
          );
        }

        final token = match.group(0)!;
        if (token.toLowerCase().startsWith('<table')) {
          final tableWidget = _buildHtmlTable(context, token, baseStyle);
          if (tableWidget != null) {
            blocks.add(Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: tableWidget,
            ));
          }
        } else {
          final attr = _dataAssetRe.firstMatch(token) ?? _srcAssetRe.firstMatch(token);
          final key = attr?.group(1)?.trim() ?? '';
          if (key.isNotEmpty) {
            renderedImgKeys.add(key);
            blocks.add(Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: _ClinicalAssetImage(
                assetKey: key,
                onImageTap: onImageTap,
              ),
            ));
          }
        }
        cursor = match.end;
      }

      if (cursor < rawHtml.length) {
        _appendHtmlTextBlocks(
          context,
          blocks,
          rawHtml.substring(cursor),
          baseStyle,
          detectPlainLabs: !hasTable,
        );
      }
    } else if (plainText.trim().isNotEmpty) {
      _appendPlainTextBlocks(context, blocks, sanitizeClinicalHtml(plainText).trim(), baseStyle);
    }

    // Append any extra imgKeys not already rendered inline in the HTML.
    final extraKeys = <String>[
      for (final k in imgKeys)
        if (k.trim().isNotEmpty && renderedImgKeys.add(k.trim())) k.trim(),
    ];
    if (extraKeys.isNotEmpty) {
      blocks.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: ClinicalImageGallery(
          extraKeys,
          onImageTap: onImageTap,
        ),
      ));
    }

    if (blocks.isEmpty) {
      return const SizedBox.shrink();
    }

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: blocks,
    ),
    );
  }

  void _appendHtmlTextBlocks(
    BuildContext context,
    List<Widget> out,
    String htmlChunk,
    TextStyle baseStyle, {
    required bool detectPlainLabs,
  }) {
    final cleaned = _htmlToFormattedText(htmlChunk);
    if (cleaned.isEmpty) return;

    if (detectPlainLabs) {
      _appendPlainTextBlocks(context, out, cleaned, baseStyle);
      return;
    }

    final paragraphs = cleaned.split(RegExp(r'\n{2,}'));
    for (final p in paragraphs) {
      final text = p.trim();
      if (text.isEmpty) continue;
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: _buildClueRichText(context, text, baseStyle),
      ));
    }
  }

  void _appendPlainTextBlocks(
    BuildContext context,
    List<Widget> out,
    String text,
    TextStyle baseStyle,
  ) {
    final lines = text.split('\n');
    final proseBuffer = <String>[];
    final labBuffer = <List<String>>[];

    void flushProse() {
      if (proseBuffer.isEmpty) return;
      final joined = proseBuffer.join('\n').trim();
      proseBuffer.clear();
      if (joined.isEmpty) return;
      for (final para in joined.split(RegExp(r'\n{2,}'))) {
        final trimmed = para.trim();
        if (trimmed.isEmpty) continue;
        out.add(Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _buildClueRichText(context, trimmed, baseStyle),
        ));
      }
    }

    void flushLabs() {
      if (labBuffer.isEmpty) return;
      if (labBuffer.length < 2) {
        // Single line is safer rendered as normal prose.
        for (final r in labBuffer) {
          proseBuffer.add(r.length == 3 && r[2].isNotEmpty
              ? '${r[0]}: ${r[1]} (${r[2]})'
              : '${r[0]}: ${r[1]}');
        }
        labBuffer.clear();
        return;
      }
      final hasRef = labBuffer.any((r) => r.length >= 3 && r[2].isNotEmpty);
      final rows = <List<String>>[
        hasRef
            ? const ['Investigation', 'Result', 'Reference']
            : const ['Parameter', 'Value'],
        for (final r in labBuffer)
          hasRef ? [r[0], r[1], r.length >= 3 ? r[2] : ''] : [r[0], r[1]],
      ];
      labBuffer.clear();
      out.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: _buildStyledTable(context, rows, hasHeader: true, baseStyle: baseStyle),
      ));
    }

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        flushLabs();
        proseBuffer.add('');
        continue;
      }
      if (line.startsWith('▸ ')) {
        flushLabs();
        flushProse();
        final cs = Theme.of(context).colorScheme;
        out.add(Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 3),
          child: Text(
            line,
            style: baseStyle.copyWith(
              fontWeight: FontWeight.w800,
              color: cs.primary,
            ),
          ),
        ));
        continue;
      }
      if (line.startsWith('📘')) {
        flushLabs();
        flushProse();
        final cs = Theme.of(context).colorScheme;
        out.add(Container(
          margin: const EdgeInsets.only(top: 10, bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: cs.primaryContainer.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(10),
            border: Border(left: BorderSide(color: cs.primary, width: 3)),
          ),
          child: Text(line, style: baseStyle.copyWith(height: 1.5)),
        ));
        continue;
      }
      final parsedLab = _tryParsePlainLabLine(line);
      if (parsedLab != null) {
        flushProse();
        labBuffer.add(parsedLab);
      } else {
        flushLabs();
        proseBuffer.add(line);
      }
    }
    flushLabs();
    flushProse();
  }

  List<String>? _tryParsePlainLabLine(String line) {
    if (line.length > 110 || line.endsWith('?')) return null;

    // Pattern 1: "Hemoglobin: 10.2 g/dL (12-16)" or "Na+: 138 mmol/L"
    final m1 = _colonLabRe.firstMatch(line);
    if (m1 != null) {
      final name = m1.group(1)!.trim();
      final val = m1.group(2)!.trim();
      final ref = (m1.group(3) ?? '').trim();
      if (RegExp(r'\d').hasMatch(val) && !_looksLikeProseLabel(name)) {
        return [name, val, ref];
      }
    }

    // Pattern 2: "Hemoglobin 10.2 g/dL (12-16)"
    final m2 = _spaceLabWithRefRe.firstMatch(line);
    if (m2 != null) {
      final name = m2.group(1)!.trim();
      final val = m2.group(2)!.trim();
      final ref = m2.group(3)!.trim();
      if (!_looksLikeProseLabel(name) && name.split(' ').length <= 5) {
        return [name, val, ref];
      }
    }

    return null;
  }

  static bool _looksLikeProseLabel(String name) {
    final lower = name.toLowerCase();
    return lower.startsWith('history') ||
        lower.startsWith('note') ||
        lower.startsWith('exam') ||
        lower.startsWith('option') ||
        lower.startsWith('question') ||
        lower.startsWith('step') ||
        lower.startsWith('pearl');
  }

  Widget? _buildHtmlTable(BuildContext context, String tableHtml, TextStyle baseStyle) {
    final parsedRows = <List<String>>[];
    var firstRowHasTh = false;

    final rowMatches = _trRe.allMatches(tableHtml).toList();
    for (var i = 0; i < rowMatches.length; i++) {
      final rowContent = rowMatches[i].group(1) ?? '';
      final cells = <String>[];
      for (final cm in _cellRe.allMatches(rowContent)) {
        final tag = cm.group(1)!.toLowerCase();
        if (i == 0 && tag == 'th') firstRowHasTh = true;
        final rawCell = cm.group(2) ?? '';
        cells.add(_htmlToCellText(rawCell));
      }
      if (cells.isNotEmpty) {
        parsedRows.add(cells);
      }
    }

    if (parsedRows.isEmpty) return null;

    var maxCols = 0;
    for (final r in parsedRows) {
      if (r.length > maxCols) maxCols = r.length;
    }
    if (maxCols == 0) return null;

    final normalized = <List<String>>[
      for (final r in parsedRows)
        if (r.length == maxCols)
          r
        else
          [...r, ...List<String>.filled(maxCols - r.length, '')],
    ];

    final hasHeader = firstRowHasTh ||
        (normalized.length > 1 && _looksLikeHeaderRow(normalized.first));

    return _buildStyledTable(
      context,
      normalized,
      hasHeader: hasHeader,
      baseStyle: baseStyle,
    );
  }

  static bool _looksLikeHeaderRow(List<String> row) {
    final nonEmpty = row.where((c) => c.trim().isNotEmpty).toList();
    if (nonEmpty.isEmpty) return false;
    if (nonEmpty.any((c) => RegExp(r'\d').hasMatch(c))) return false;
    const headerExact = {
      'investigation', 'investigations', 'test', 'tests', 'parameter', 'parameters',
      'analyte', 'laboratory', 'lab', 'result', 'results', 'value', 'values',
      'patient', 'normal', 'normal value', 'normal range', 'reference',
      'reference range', 'range', 'units', 'unit', 'finding', 'findings',
      'feature', 'condition', 'mechanism', 'on admission', 'admission',
    };
    return nonEmpty.any((c) => headerExact.contains(c.trim().toLowerCase()));
  }

  Widget _buildStyledTable(
    BuildContext context,
    List<List<String>> rows, {
    required bool hasHeader,
    required TextStyle baseStyle,
  }) {
    final cs = Theme.of(context).colorScheme;
    final colCount = rows.isEmpty ? 0 : rows.first.length;
    final cellFontSize = (fontSize - 1.2).clamp(11.5, 16.0);
    const tabNums = [FontFeature.tabularFigures()];
    final headerStyle = TextStyle(
      fontSize: cellFontSize,
      fontWeight: FontWeight.w800,
      color: cs.onPrimaryContainer,
      height: 1.32,
      fontFeatures: tabNums,
    );
    final bodyStyle = TextStyle(
      fontSize: cellFontSize,
      fontWeight: FontWeight.w500,
      color: baseStyle.color ?? cs.onSurface,
      height: 1.35,
      fontFeatures: tabNums,
    );

    Map<int, TableColumnWidth>? colWidths;
    if (colCount == 2) {
      colWidths = const {0: FlexColumnWidth(1.55), 1: FlexColumnWidth(1.25)};
    } else if (colCount == 3) {
      colWidths = const {0: FlexColumnWidth(1.85), 1: FlexColumnWidth(1.15), 2: FlexColumnWidth(1.30)};
    }

    Widget buildTableWidget({required bool wideScroll}) {
      return Table(
        columnWidths: wideScroll ? null : colWidths,
        defaultColumnWidth: wideScroll ? const IntrinsicColumnWidth() : const FlexColumnWidth(),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(
          horizontalInside: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.75), width: 1),
          verticalInside: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.55), width: 1),
        ),
        children: [
          for (var r = 0; r < rows.length; r++)
            TableRow(
              decoration: BoxDecoration(
                color: (hasHeader && r == 0)
                    ? cs.primaryContainer.withValues(alpha: 0.55)
                    : (r.isOdd ? cs.surface : cs.surfaceContainerHighest.withValues(alpha: 0.38)),
              ),
              children: [
                for (var c = 0; c < rows[r].length; c++)
                  ConstrainedBox(
                    constraints: wideScroll ? const BoxConstraints(minWidth: 78, maxWidth: 220) : const BoxConstraints(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                      child: _buildClueRichText(
                        context,
                        rows[r][c],
                        (hasHeader && r == 0)
                            ? headerStyle
                            : (c == 0 ? bodyStyle.copyWith(fontWeight: FontWeight.w600) : bodyStyle),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      );
    }

    final needsHorizontalScroll = colCount >= 4;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.outlineVariant, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: needsHorizontalScroll
          ? Scrollbar(
              thumbVisibility: true,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: buildTableWidget(wideScroll: true),
              ),
            )
          : buildTableWidget(wideScroll: false),
    );
  }

  Widget _buildClueRichText(BuildContext context, String text, TextStyle style) {
    if (!showClues || clues.isEmpty || text.isEmpty) {
      return Text(text, style: style);
    }

    final validClues = clues
        .map((c) => c.trim())
        .where((c) => c.length >= 2)
        .toSet()
        .toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    if (validClues.isEmpty) {
      return Text(text, style: style);
    }

    final pattern = validClues.map((c) {
      final esc = RegExp.escape(c);
      final startsWord = RegExp(r'^[A-Za-z0-9]').hasMatch(c);
      final endsWord = RegExp(r'[A-Za-z0-9]$').hasMatch(c);
      return '${startsWord ? r'(?<!\w)' : ''}$esc${endsWord ? r'(?!\w)' : ''}';
    }).join('|');
    final re = RegExp(pattern, caseSensitive: false);
    final matches = re.allMatches(text).toList();
    if (matches.isEmpty) {
      return Text(text, style: style);
    }

    final sem = Imp2SemanticColors.of(context);
    final clueStyle = style.copyWith(
      fontWeight: FontWeight.w700,
      backgroundColor: sem.clueBg,
      decoration: TextDecoration.underline,
      decorationColor: sem.clueUnderline,
      decorationThickness: 2.0,
    );

    final spans = <TextSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start < cursor) continue;
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      spans.add(TextSpan(
        text: text.substring(m.start, m.end),
        style: clueStyle,
      ));
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return Text.rich(
      TextSpan(style: style, children: spans),
    );
  }

  static String _htmlToCellText(String html) {
    var s = _convertSupSub(html);
    s = s
        .replaceAll(RegExp(r'<\s*br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    s = QuestionItem.decodeHtmlEntities(s);
    return s
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r' *\n *'), '\n')
        .trim();
  }

  static String _htmlToFormattedText(String html) {
    var s = html
        .replaceAll(RegExp(r'\[/?hint\]'), '')
        .replaceAllMapped(RegExp(r'\{\{[MC]:([\s\S]*?)\}\}'), (m) => m.group(1) ?? '');
    s = _convertSupSub(s);
    s = s
        .replaceAll(RegExp(r'<\s*br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</\s*(p|div|h[1-6]|blockquote)\s*>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<\s*li\b[^>]*>', caseSensitive: false), '\n• ')
        .replaceAll(RegExp(r'</\s*(li|ul|ol)\s*>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    s = QuestionItem.decodeHtmlEntities(s);
    return s
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r' *\n *'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  static const Map<String, String> _supMap = {
    '0': '⁰',
    '1': '¹',
    '2': '²',
    '3': '³',
    '4': '⁴',
    '5': '⁵',
    '6': '⁶',
    '7': '⁷',
    '8': '⁸',
    '9': '⁹',
    '+': '⁺',
    '-': '⁻',
    '–': '⁻',
    '−': '⁻',
  };

  static const Map<String, String> _subMap = {
    '0': '₀',
    '1': '₁',
    '2': '₂',
    '3': '₃',
    '4': '₄',
    '5': '₅',
    '6': '₆',
    '7': '₇',
    '8': '₈',
    '9': '₉',
    '+': '₊',
    '-': '₋',
  };

  static String _convertSupSub(String html) {
    var out = html.replaceAllMapped(
      RegExp(r'<sup\b[^>]*>([\s\S]*?)</sup\s*>', caseSensitive: false),
      (m) {
        final inner = (m.group(1) ?? '').replaceAll(RegExp(r'<[^>]+>'), '').trim();
        final buf = StringBuffer();
        for (var i = 0; i < inner.length; i++) {
          final ch = inner[i];
          buf.write(_supMap[ch] ?? ch);
        }
        return buf.toString();
      },
    );
    out = out.replaceAllMapped(
      RegExp(r'<sub\b[^>]*>([\s\S]*?)</sub\s*>', caseSensitive: false),
      (m) {
        final inner = (m.group(1) ?? '').replaceAll(RegExp(r'<[^>]+>'), '').trim();
        final buf = StringBuffer();
        for (var i = 0; i < inner.length; i++) {
          final ch = inner[i];
          buf.write(_subMap[ch] ?? ch);
        }
        return buf.toString();
      },
    );
    return out;
  }
}

/// Renders a clean vertical gallery of clinical images loaded from SQLite assets,
/// each supporting tap-to-zoom via a full-screen [InteractiveViewer] dialog.
class ClinicalImageGallery extends StatelessWidget {
  final List<String> imgKeys;
  final void Function(Uint8List bytes)? onImageTap;
  final double maxImageHeight;

  const ClinicalImageGallery(
    this.imgKeys, {
    super.key,
    this.onImageTap,
    this.maxImageHeight = 280,
  });

  @override
  Widget build(BuildContext context) {
    final unique = <String>[];
    final seen = <String>{};
    for (final k in imgKeys) {
      final trimmed = k.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        unique.add(trimmed);
      }
    }
    if (unique.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < unique.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == unique.length - 1 ? 0 : 8),
            child: _ClinicalAssetImage(
              assetKey: unique[i],
              maxHeight: maxImageHeight,
              onImageTap: onImageTap,
            ),
          ),
      ],
    );
  }
}

/// Opens a full-screen pinch-to-zoom dialog for a clinical image.
void showClinicalImageZoomDialog(BuildContext context, Uint8List bytes) {
  showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (ctx) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 5.0,
              child: Center(
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: SafeArea(
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ClinicalAssetImage extends StatefulWidget {
  final String assetKey;
  final double maxHeight;
  final void Function(Uint8List bytes)? onImageTap;

  const _ClinicalAssetImage({
    required this.assetKey,
    this.maxHeight = 300,
    this.onImageTap,
  });

  @override
  State<_ClinicalAssetImage> createState() => _ClinicalAssetImageState();
}

class _ClinicalAssetImageState extends State<_ClinicalAssetImage> {
  static const int _maxMemCache = 40;
  static final LinkedHashMap<String, Uint8List> _memCache = LinkedHashMap();

  late Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _future = _loadBytes(widget.assetKey);
  }

  @override
  void didUpdateWidget(covariant _ClinicalAssetImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assetKey != widget.assetKey) {
      _future = _loadBytes(widget.assetKey);
    }
  }

  static Future<Uint8List?> _loadBytes(String key) async {
    final cached = _memCache[key];
    if (cached != null) return cached;
    final bytes = await DbService.instance.getAssetBytes(key);
    if (bytes != null && bytes.isNotEmpty) {
      _memCache.remove(key);
      _memCache[key] = bytes;
      while (_memCache.length > _maxMemCache) {
        _memCache.remove(_memCache.keys.first);
      }
    }
    return bytes;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cached = _memCache[widget.assetKey];
    if (cached != null) {
      return _buildCard(context, cs, cached);
    }

    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            height: 140,
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.6)),
            ),
            alignment: Alignment.center,
            child: const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.8)),
            ),
            child: Row(
              children: [
                Icon(Icons.broken_image_outlined, size: 18, color: cs.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Clinical image unavailable in offline archive (${widget.assetKey})',
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return _buildCard(context, cs, bytes);
      },
    );
  }

  Widget _buildCard(BuildContext context, ColorScheme cs, Uint8List bytes) {
    return Material(
      color: cs.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (widget.onImageTap != null) {
            widget.onImageTap!(bytes);
          } else {
            showClinicalImageZoomDialog(context, bytes);
          }
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: cs.outlineVariant, width: 1),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: widget.maxHeight),
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
              Positioned(
                right: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.zoom_in, size: 14, color: Colors.white),
                      SizedBox(width: 3),
                      Text(
                        'Zoom',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
