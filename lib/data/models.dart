import 'dart:convert';

class BankInfo {
  final String key;
  final String name;
  final int count;

  const BankInfo({required this.key, required this.name, required this.count});

  factory BankInfo.fromMap(Map<String, Object?> m) => BankInfo(
        key: m['key'] as String,
        name: m['name'] as String,
        count: (m['count'] as num).toInt(),
      );
}

/// Ultra-lightweight question metadata (no stem/options/HTML parsing).
/// Loading all 29,113 rows takes ~25 ms instead of ~3.5 s, eliminating UI lag.
class QuestionMeta {
  final int pk;
  final String qId;
  final String bankKey;
  final String bankName;
  final String chapter;
  final String topic;
  final String qtype;
  final int? correctIdx;
  final List<int> correctMulti;
  final bool missingAnswer;

  const QuestionMeta({
    required this.pk,
    required this.qId,
    required this.bankKey,
    required this.bankName,
    required this.chapter,
    required this.topic,
    required this.qtype,
    required this.correctIdx,
    required this.correctMulti,
    required this.missingAnswer,
  });

  bool isOptionCorrect(int idx) {
    if (missingAnswer) return true;
    if (correctMulti.isNotEmpty) return correctMulti.contains(idx);
    return idx == correctIdx;
  }

  factory QuestionMeta.fromMap(Map<String, Object?> m) => QuestionMeta(
        pk: (m['pk'] as num).toInt(),
        qId: m['q_id'] as String,
        bankKey: m['bank_key'] as String,
        bankName: m['bank_name'] as String,
        chapter: m['chapter'] as String,
        topic: m['topic'] as String,
        qtype: (m['qtype'] as String?) ?? 'Diagnosis',
        correctIdx: m['correct_idx'] == null ? null : (m['correct_idx'] as num).toInt(),
        correctMulti: QuestionItem.parseIntList(m['correct_multi_json']),
        missingAnswer: ((m['missing_answer'] as num?) ?? 0) == 1,
      );

  factory QuestionMeta.fromItem(QuestionItem q) => QuestionMeta(
        pk: q.pk,
        qId: q.qId,
        bankKey: q.bankKey,
        bankName: q.bankName,
        chapter: q.chapter,
        topic: q.topic,
        qtype: q.qtype,
        correctIdx: q.correctIdx,
        correctMulti: q.correctMulti,
        missingAnswer: q.missingAnswer,
      );
}

class QuestionItem {
  final int pk;
  final String qId;
  final String bankKey;
  final String bankName;
  final String chapter;
  final String topic;
  final String qtype;
  final String stem;
  final String stemHtml;
  final List<String> options;
  final int? correctIdx;
  final List<int> correctMulti;
  final List<String> optionExps;
  final List<String> expHtmls;
  final String genExp;
  final String genExpHtml;
  final List<String> smartHints;
  final List<String> clues;
  final List<String> imgs;
  final List<String> stemImgKeys;
  final List<String> expImgKeys;
  final bool missingAnswer;

  const QuestionItem({
    required this.pk,
    required this.qId,
    required this.bankKey,
    required this.bankName,
    required this.chapter,
    required this.topic,
    required this.qtype,
    required this.stem,
    this.stemHtml = '',
    required this.options,
    required this.correctIdx,
    required this.correctMulti,
    required this.optionExps,
    this.expHtmls = const [],
    required this.genExp,
    this.genExpHtml = '',
    required this.smartHints,
    required this.clues,
    required this.imgs,
    this.stemImgKeys = const [],
    this.expImgKeys = const [],
    required this.missingAnswer,
  });

  bool get isMtf => correctMulti.length > 1;

  bool isOptionCorrect(int idx) {
    if (missingAnswer) return true;
    if (correctMulti.isNotEmpty) return correctMulti.contains(idx);
    return idx == correctIdx;
  }

  static final RegExp _imgTagRe = RegExp(r'<img\b[^>]*>', caseSensitive: false);
  static final RegExp _dataAssetRe = RegExp(
    r'''data-asset\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _srcAssetRe = RegExp(
    r'''src\s*=\s*["'](?:asset:)?([a-fA-F0-9]{16,64})["']''',
    caseSensitive: false,
  );

  // Image attribution / copyright credit patterns found in Q-bank stems.
  static final RegExp _wikimediaByCreditRe = RegExp(
    r'\bBy\s+[^\[\n<]{2,160}\[[^\]]*(?:CC\s*BY|CC0|GFDL|Public\s+domain|creativecommons)[^\]]*\],?\s*(?:via|from)\s+Wikimedia\s+Commons\.?',
    caseSensitive: false,
  );
  static final RegExp _wikiCourtesyRe = RegExp(
    r'[^.\n<>]*courtesy\s+of\s+Wiki(?:media)?\s+Commons(?:\s*\[[^\]]*\])?\.?',
    caseSensitive: false,
  );
  static final RegExp _imageCourtesyRe = RegExp(
    r'\bImage\s+courtesy\s+of\s+[^.\n<>]{2,120}\.?',
    caseSensitive: false,
  );
  static final RegExp _imageSourceWikiRe = RegExp(
    r'\bImage\s+source\s*:\s*https?://commons\.wikimedia\.org[^\s<)]*(?:\s*\(https?://commons\.wikimedia\.org[^)<]*\))?',
    caseSensitive: false,
  );
  static final RegExp _bareWikiUrlRe = RegExp(
    r'https?://commons\.wikimedia\.org[^\s<)]*',
    caseSensitive: false,
  );
  static final RegExp _figureReproducedRe = RegExp(
    r'(?:SECTION\s+[IVX]+\s+QUESTIONS\s+)?(?:[IVX]+\s+QUESTIONS\s+)?FIGURE\s+[A-Z0-9\-]+(?:\s*\([A-Z]\))?\s+(?:Reproduced\s+with\s+permission\s+from|From)\s+[^<\n]*?(?:(?:19|20)\d{2}(?:,\s*Fig\.\s*[\w\-]+)?|All\s+rights\s+reserved)\.?\)?',
    caseSensitive: false,
  );
  static final RegExp _copyrightMcGrawRe = RegExp(
    r'Copyright\s*(?:©|\(c\))\s*(?:(?:19|20)\d{2}\s*)?(?:by\s+)?The\s+McGraw[- ]?Hill[^<\n]*?(?:All\s+rights\s+reserved|Fig\.\s*[\w\-]+|Companies,\s*Inc\.)\.?\)?',
    caseSensitive: false,
  );

  /// Extracts all image asset keys from `<img ...>` tags in an HTML string.
  static List<String> extractAssetKeys(String html) {
    if (html.isEmpty || !html.contains('<img') && !html.contains('<IMG')) {
      return const [];
    }
    final seen = <String>{};
    final keys = <String>[];
    for (final m in _imgTagRe.allMatches(html)) {
      final tag = m.group(0)!;
      final attr = _dataAssetRe.firstMatch(tag) ?? _srcAssetRe.firstMatch(tag);
      final key = attr?.group(1)?.trim() ?? '';
      if (key.isNotEmpty && seen.add(key)) {
        keys.add(key);
      }
    }
    return keys;
  }

  /// Strips Wikimedia Commons, CC BY-SA, GFDL, Figure permission, and McGraw-Hill
  /// copyright credit captions cleanly without truncating clinical content.
  static String stripImageCredits(String input) {
    if (input.isEmpty) return input;
    var out = input;
    out = out.replaceAll(_wikimediaByCreditRe, ' ');
    out = out.replaceAll(_wikiCourtesyRe, ' ');
    out = out.replaceAll(_imageCourtesyRe, ' ');
    out = out.replaceAll(_imageSourceWikiRe, ' ');
    out = out.replaceAll(_bareWikiUrlRe, ' ');
    out = out.replaceAll(_figureReproducedRe, ' ');
    out = out.replaceAll(_copyrightMcGrawRe, ' ');
    out = out
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        .replaceAll(RegExp(r' *\n *'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return out;
  }

  static List<String> _dedupeMerge(Iterable<Iterable<String>> lists) {
    final seen = <String>{};
    final out = <String>[];
    for (final list in lists) {
      for (final item in list) {
        final trimmed = item.trim();
        if (trimmed.isNotEmpty && seen.add(trimmed)) {
          out.add(trimmed);
        }
      }
    }
    return out;
  }

  static List<String> _rawStrList(Object? raw) {
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw as String);
      if (decoded is List) {
        return decoded.map((e) => e?.toString() ?? '').toList();
      }
    } catch (_) {}
    return const [];
  }

  static List<String> _strList(Object? raw, {bool preserveLines = false}) {
    return _rawStrList(raw)
        .map((e) => _cleanMarkup(e, preserveLines: preserveLines))
        .toList();
  }

  static List<String> _mergeExpLists(Object? rawPlain, Object? rawHtml) {
    final plain = _rawStrList(rawPlain);
    final html = _rawStrList(rawHtml);
    final len = plain.length > html.length ? plain.length : html.length;
    if (len == 0) return const [];
    return List<String>.generate(len, (i) {
      final p = i < plain.length ? _cleanMarkup(plain[i], preserveLines: true) : '';
      if (p.isNotEmpty) return p;
      return i < html.length ? _cleanMarkup(html[i], preserveLines: true) : '';
    });
  }

  static List<int> parseIntList(Object? raw) {
    if (raw == null) return const [];
    final s = raw.toString();
    if (s.isEmpty || s == '[]') return const [];
    try {
      final decoded = jsonDecode(s);
      if (decoded is List) {
        return decoded.whereType<num>().map((e) => e.toInt()).toList();
      }
    } catch (_) {}
    return const [];
  }

  static String decodeHtmlEntities(String s) {
    if (!s.contains('&')) return s;
    var out = s
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&rsquo;', '’')
        .replaceAll('&lsquo;', '‘')
        .replaceAll('&rdquo;', '”')
        .replaceAll('&ldquo;', '“')
        .replaceAll('&ndash;', '–')
        .replaceAll('&mdash;', '—')
        .replaceAll('&hellip;', '…')
        .replaceAll('&micro;', 'µ')
        .replaceAll('&mu;', 'µ')
        .replaceAll('&ge;', '≥')
        .replaceAll('&le;', '≤')
        .replaceAll('&ne;', '≠')
        .replaceAll('&asymp;', '≈')
        .replaceAll('&times;', '×')
        .replaceAll('&plus;', '+')
        .replaceAll('&minus;', '−')
        .replaceAll('&plusmn;', '±')
        .replaceAll('&deg;', '°')
        .replaceAll('&sup1;', '¹')
        .replaceAll('&sup2;', '²')
        .replaceAll('&sup3;', '³')
        .replaceAll('&frac12;', '½')
        .replaceAll('&frac14;', '¼')
        .replaceAll('&frac34;', '¾')
        .replaceAll('&rarr;', '→')
        .replaceAll('&larr;', '←')
        .replaceAll('&uarr;', '↑')
        .replaceAll('&darr;', '↓')
        .replaceAll('&bull;', '•')
        .replaceAll('&reg;', '®')
        .replaceAll('&trade;', '™')
        .replaceAll('&alpha;', 'α')
        .replaceAll('&beta;', 'β')
        .replaceAll('&gamma;', 'γ')
        .replaceAll('&delta;', 'δ')
        .replaceAll('&Delta;', 'Δ')
        .replaceAll('&kappa;', 'κ')
        .replaceAll('&lambda;', 'λ')
        .replaceAll('&sigma;', 'σ')
        .replaceAll('&omega;', 'ω')
        .replaceAll('&Omega;', 'Ω');
    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '');
      return (code != null && code > 0 && code <= 0x10FFFF) ? String.fromCharCode(code) : m.group(0)!;
    });
    out = out.replaceAllMapped(RegExp(r'&#[xX]([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '', radix: 16);
      return (code != null && code > 0 && code <= 0x10FFFF) ? String.fromCharCode(code) : m.group(0)!;
    });
    return out.replaceAll('&amp;', '&');
  }

  static String _cleanMarkup(String s, {bool preserveLines = false}) {
    if (s.isEmpty) return '';
    var out = s
        .replaceAll(RegExp(r'\[/?hint\]'), '')
        .replaceAllMapped(RegExp(r'\{\{[MC]:([\s\S]*?)\}\}'), (m) => m.group(1) ?? '');
    if (preserveLines) {
      out = out
          .replaceAll(RegExp(r'<\s*br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</\s*(p|div|tr|h[1-6]|blockquote)\s*>', caseSensitive: false), '\n\n')
          .replaceAll(RegExp(r'<\s*li\b[^>]*>', caseSensitive: false), '\n• ')
          .replaceAll(RegExp(r'</\s*(li|ul|ol)\s*>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</\s*t[dh]\s*>', caseSensitive: false), '  ')
          .replaceAll(RegExp(r'<[^>]+>'), '');
      out = decodeHtmlEntities(out);
      out = out
          .replaceAll('\r\n', '\n')
          .replaceAll(RegExp(r'[ \t]+'), ' ')
          .replaceAll(RegExp(r' *\n *'), '\n')
          .replaceAll(RegExp(r'\n{3,}'), '\n\n')
          .trim();
      return out;
    }
    out = out.replaceAll(RegExp(r'<[^>]+>'), ' ');
    out = decodeHtmlEntities(out);
    return out.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  factory QuestionItem.fromMap(Map<String, Object?> m) {
    final rawStem = (m['stem'] as String?) ?? '';
    final rawStemHtml = (m['stem_html'] as String?) ?? '';
    final rawGenExpHtml = (m['gen_exp_html'] as String?) ?? '';
    final rawExpHtmls = _rawStrList(m['exp_html_json']);

    final cleanStemHtml = stripImageCredits(rawStemHtml);
    final cleanStem = rawStem.trim().isNotEmpty
        ? decodeHtmlEntities(stripImageCredits(rawStem))
        : _cleanMarkup(cleanStemHtml, preserveLines: true);

    final plainGen = _cleanMarkup((m['gen_exp'] as String?) ?? '', preserveLines: true);
    final htmlGen = _cleanMarkup(rawGenExpHtml, preserveLines: true);

    final imgsJsonKeys = _strList(m['imgs_json']).where((e) => e.isNotEmpty).toList();
    final stemInlineKeys = extractAssetKeys(rawStemHtml);
    final genExpInlineKeys = extractAssetKeys(rawGenExpHtml);
    final expListInlineKeys = <String>[
      for (final h in rawExpHtmls) ...extractAssetKeys(h),
    ];

    final stemImgKeys = _dedupeMerge([imgsJsonKeys, stemInlineKeys]);
    final expImgKeys = _dedupeMerge([genExpInlineKeys, expListInlineKeys]);
    final allImgs = _dedupeMerge([stemImgKeys, expImgKeys]);

    return QuestionItem(
      pk: (m['pk'] as num).toInt(),
      qId: m['q_id'] as String,
      bankKey: m['bank_key'] as String,
      bankName: m['bank_name'] as String,
      chapter: m['chapter'] as String,
      topic: m['topic'] as String,
      qtype: (m['qtype'] as String?) ?? 'Diagnosis',
      stem: cleanStem,
      stemHtml: cleanStemHtml,
      options: () {
        final plainOpts = _strList(m['options_json']);
        return plainOpts.isNotEmpty ? plainOpts : _strList(m['options_html_json']);
      }(),
      correctIdx: m['correct_idx'] == null ? null : (m['correct_idx'] as num).toInt(),
      correctMulti: parseIntList(m['correct_multi_json']),
      optionExps: () {
        final merged = _mergeExpLists(m['exp_json'], m['exp_html_json']);
        final plainOpts = _strList(m['options_json']);
        final optCount = plainOpts.isNotEmpty ? plainOpts.length : _strList(m['options_html_json']).length;
        return (optCount > 0 && merged.length > optCount) ? merged.sublist(0, optCount) : merged;
      }(),
      expHtmls: rawExpHtmls,
      genExp: plainGen.isNotEmpty ? plainGen : htmlGen,
      genExpHtml: rawGenExpHtml,
      smartHints: _strList(m['smart_hints_json']).where((e) => e.isNotEmpty).toList(),
      clues: _strList(m['clues_json']).where((e) => e.isNotEmpty).toList(),
      imgs: allImgs,
      stemImgKeys: stemImgKeys,
      expImgKeys: expImgKeys,
      missingAnswer: ((m['missing_answer'] as num?) ?? 0) == 1,
    );
  }
}

class AuthSession {
  final String uid;
  final String username;
  final String email;
  String idToken;
  String refreshToken;
  int expiresAt;

  AuthSession({
    required this.uid,
    required this.username,
    required this.email,
    required this.idToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'username': username,
        'email': email,
        'idToken': idToken,
        'refreshToken': refreshToken,
        'expiresAt': expiresAt,
      };

  factory AuthSession.fromJson(Map<String, dynamic> m) => AuthSession(
        uid: (m['uid'] ?? '').toString(),
        username: (m['username'] ?? '').toString(),
        email: (m['email'] ?? '').toString(),
        idToken: (m['idToken'] ?? '').toString(),
        refreshToken: (m['refreshToken'] ?? '').toString(),
        expiresAt: (m['expiresAt'] as num?)?.toInt() ?? 0,
      );
}

class SiteConfig {
  final bool trialEnabled;
  final int trialLimit;
  final bool allowSignups;
  final bool requireApproval;
  final int maxDevices;
  final bool maintenanceMode;
  final String maintenanceMsg;
  final String announcementText;
  final String announcementType;
  final String supportNote;
  final String aiProxyUrl;
  final bool enableAI;
  final bool enableExam;
  final bool enableAnalytics;
  final bool enableSearch;

  const SiteConfig({
    this.trialEnabled = true,
    this.trialLimit = 20,
    this.allowSignups = true,
    this.requireApproval = false,
    this.maxDevices = 3,
    this.maintenanceMode = false,
    this.maintenanceMsg = '',
    this.announcementText = '',
    this.announcementType = 'info',
    this.supportNote = '',
    this.aiProxyUrl = 'https://holy-boat-be37.n-shorman.workers.dev',
    this.enableAI = true,
    this.enableExam = true,
    this.enableAnalytics = true,
    this.enableSearch = true,
  });

  Map<String, dynamic> toJson() => {
        'trialEnabled': trialEnabled,
        'trialLimit': trialLimit,
        'allowSignups': allowSignups,
        'requireApproval': requireApproval,
        'maxDevices': maxDevices,
        'maintenanceMode': maintenanceMode,
        'maintenanceMsg': maintenanceMsg,
        'announcementText': announcementText,
        'announcementType': announcementType,
        'supportNote': supportNote,
        'aiProxyUrl': aiProxyUrl,
        'enableAI': enableAI,
        'enableExam': enableExam,
        'enableAnalytics': enableAnalytics,
        'enableSearch': enableSearch,
      };

  factory SiteConfig.fromJson(Map<String, dynamic> m) => SiteConfig(
        trialEnabled: m['trialEnabled'] != false,
        trialLimit: (m['trialLimit'] as num?)?.toInt() ?? 20,
        allowSignups: m['allowSignups'] != false,
        requireApproval: m['requireApproval'] == true,
        maxDevices: (m['maxDevices'] as num?)?.toInt() ?? 3,
        maintenanceMode: m['maintenanceMode'] == true,
        maintenanceMsg: (m['maintenanceMsg'] ?? '').toString(),
        announcementText: (m['announcementText'] ?? '').toString(),
        announcementType: (m['announcementType'] ?? 'info').toString(),
        supportNote: (m['supportNote'] ?? '').toString(),
        aiProxyUrl: (m['aiProxyUrl'] ?? '').toString().trim().isNotEmpty
            ? (m['aiProxyUrl'] ?? '').toString().trim()
            : 'https://holy-boat-be37.n-shorman.workers.dev',
        enableAI: m['enableAI'] != false,
        enableExam: m['enableExam'] != false,
        enableAnalytics: m['enableAnalytics'] != false,
        enableSearch: m['enableSearch'] != false,
      );
}
