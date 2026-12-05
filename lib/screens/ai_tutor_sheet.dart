import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../data/models.dart';
import '../services/firebase_service.dart';
import '../services/progress_service.dart';
import '../services/app_strings.dart';

class _ChatMsg {
  final bool isUser;
  final String text;
  final String? model;
  final bool isError;
  const _ChatMsg({required this.isUser, required this.text, this.model, this.isError = false});
}

class AiTutorSheet extends StatefulWidget {
  final QuestionItem question;
  final bool answered;
  final bool wasWrong;
  final int? wrongPickIdx;
  final VoidCallback onNoteSaved;
  final VoidCallback? onAiUsed;
  final bool embedded;

  const AiTutorSheet({
    super.key,
    required this.question,
    required this.answered,
    required this.wasWrong,
    this.wrongPickIdx,
    required this.onNoteSaved,
    this.onAiUsed,
    this.embedded = false,
  });

  @override
  State<AiTutorSheet> createState() => _AiTutorSheetState();
}

class _AiTutorSheetState extends State<AiTutorSheet> {
  static final Map<String, List<_ChatMsg>> _sessions = {};
  static const String _usageDateKey = 'imp2_ai_usage_date';
  static const String _usageMapKey = 'imp2_ai_usage_map';

  static const _models = [
    ('auto', '⚡ Auto (Best Free)'),
    ('my_api_key', '🔑 My API Key'),
    ('gemini-4-hydrogen', 'Gemini 4 Hydrogen (Flagship Free)'),
    ('gemini-3.8-flash', 'Gemini 3.8 Flash (High Reasoning Free)'),
    ('gemini-3.5-flash-lite', 'Gemini 3.5 Flash-Lite (Fast Free)'),
    ('gemini-3.6-flash', 'Gemini 3.6 Flash (Balanced Free)'),
    ('gemini-3.1-flash-lite', 'Gemini 3.1 Flash-Lite (Light Free)'),
    ('groq:openai/gpt-oss-120b', '⚡ Groq GPT-OSS 120B (Free)'),
    ('groq:qwen/qwen3.8-27b', '⚡ Groq Qwen 3.8 27B (Free)'),
    ('deepseek', 'DeepSeek V4.1 (Particle Free)'),
    ('openrouter/free', 'OpenRouter Free (Auto Router)'),
    ('glm-4.7-flash', 'Z.ai GLM-4.7-Flash (Free)'),
  ];
  static const _personas = [
    ('board', '🎯 Board Examiner', 'Act as a senior MRCP Part 2 / ABIM Board Examiner. Use crisp, high-yield structured sections.'),
    ('socratic', '🩺 Socratic Tutor', 'Act as a warm Socratic clinical tutor guiding the physician step-by-step.'),
    ('attending', '🏥 Attending Consultant', 'Act as an Internal Medicine Attending on ward rounds. Emphasize real-world management & guidelines.'),
    ('rapid', '⚡ 30-Sec Cram', 'Be ultra-concise: max 6 short bullet points with buzzwords, cutoffs, and 1st-line therapy.'),
  ];

  bool _showSettings = false;
  bool _busy = false;
  String? _keyStatus;
  late String _model;
  late String _lang;
  late String _persona;
  double _toolsHeight = 36.0;
  late double _zoom;
  Map<String, int> _usageCounts = {};
  final _keyCtrl = TextEditingController();
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  List<_ChatMsg> get _msgs => _sessions.putIfAbsent(widget.question.qId, () => []);

  String _todayStr() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    final ps = ProgressService.instance;
    final savedModel = ps.aiModel.trim();
    _model = _models.any((m) => m.$1 == savedModel) ? savedModel : 'auto';
    _lang = ps.aiLang;
    _persona = ps.aiPersona == 'cram' ? 'rapid' : ps.aiPersona;
    _zoom = ps.aiZoom;
    _keyCtrl.text = ps.aiKey;
    final hasProxy = ps.config.aiProxyUrl.trim().isNotEmpty;
    if (_keyCtrl.text.isEmpty && !hasProxy) _showSettings = true;
    _loadUsageCounts();
  }

  Future<void> _loadUsageCounts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final today = _todayStr();
      final savedDate = prefs.getString(_usageDateKey) ?? '';
      if (savedDate != today) {
        await prefs.setString(_usageDateKey, today);
        await prefs.setString(_usageMapKey, '{}');
        if (mounted) setState(() => _usageCounts = {});
        return;
      }
      final raw = prefs.getString(_usageMapKey) ?? '{}';
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final next = <String, int>{};
        decoded.forEach((k, v) {
          if (v is num) next[k.toString()] = v.toInt();
        });
        if (mounted) setState(() => _usageCounts = next);
      }
    } catch (_) {}
  }

  Future<void> _incrementUsage(String modelId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final today = _todayStr();
      final savedDate = prefs.getString(_usageDateKey) ?? '';
      final next = <String, int>{};
      if (savedDate == today) {
        final raw = prefs.getString(_usageMapKey) ?? '{}';
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is num) next[k.toString()] = v.toInt();
          });
        }
      }
      final normalized = _models.any((m) => m.$1 == modelId) ? modelId : 'auto';
      next[normalized] = (next[normalized] ?? 0) + 1;
      await prefs.setString(_usageDateKey, today);
      await prefs.setString(_usageMapKey, jsonEncode(next));
      if (mounted) setState(() => _usageCounts = next);
    } catch (_) {}
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _buildQuestionContext() {
    final q = widget.question;
    final opts = List.generate(q.options.length, (i) => '${String.fromCharCode(65 + i)}. ${q.options[i]}').join('\n');
    final buf = StringBuffer()
      ..writeln('Question Bank: ${q.bankName}')
      ..writeln('Chapter: ${q.chapter} | Topic: ${q.topic}')
      ..writeln('\nClinical Vignette:\n${q.stem}')
      ..writeln('\nOptions:\n$opts');
    if (widget.answered) {
      final correctList = q.correctMulti.isNotEmpty
          ? q.correctMulti
          : (q.correctIdx != null ? [q.correctIdx!] : <int>[]);
      final ansStr = correctList
          .where((i) => i >= 0 && i < q.options.length)
          .map((i) => '${String.fromCharCode(65 + i)}. ${q.options[i]}')
          .join(' ; ');
      buf.writeln('\nOfficial Correct Answer: $ansStr');
      if (widget.wasWrong && widget.wrongPickIdx != null && widget.wrongPickIdx! < q.options.length) {
        buf.writeln(
            'User Missed Pick: ${String.fromCharCode(65 + widget.wrongPickIdx!)}. ${widget.wrongPickIdx! >= 0 && widget.wrongPickIdx! < q.options.length ? q.options[widget.wrongPickIdx!] : ''}');
      }
      if (q.genExp.isNotEmpty) {
        buf.writeln('\nReference Explanation:\n${q.genExp.length > 900 ? q.genExp.substring(0, 900) : q.genExp}');
      }
    } else {
      buf.writeln('\nIMPORTANT: User has NOT answered yet. Do NOT reveal the final correct option letter.');
    }
    return buf.toString();
  }

  Map<String, dynamic>? _tryDecodeJsonMap(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return null;
  }

  Future<(String reply, String modelUsed)> _callGemini(String key, String sysPrompt, List<Map<String, dynamic>> contents) async {
    final gemList = ['gemini-4-hydrogen', 'gemini-3.8-flash', 'gemini-3.5-flash-lite', 'gemini-3.6-flash', 'gemini-3.1-flash-lite'];
    final tryList = gemList.contains(_model) ? [_model, ...gemList.where((m) => m != _model)] : gemList;
    String lastErr = '';
    for (final m in tryList) {
      final url = Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$m:generateContent');
      final body = <String, dynamic>{
        'system_instruction': {
          'parts': [
            {'text': sysPrompt}
          ]
        },
        'contents': contents,
        'generationConfig': (m.startsWith('gemini-4') || m.contains('3.8-flash') || m.contains('3.6-flash')) ? {'maxOutputTokens': 4096, 'thinkingConfig': {'thinkingLevel': 'low'}} : {'temperature': 0.3, 'maxOutputTokens': 2048},
      };
      final resp = await http
          .post(url, headers: {'Content-Type': 'application/json', 'x-goog-api-key': key}, body: jsonEncode(body))
          .timeout(Duration(seconds: m.startsWith('gemini-4') ? 50 : 32));
      final d = _tryDecodeJsonMap(resp.body) ?? <String, dynamic>{};
      if (resp.statusCode == 200) {
        final parts = (d['candidates']?[0]?['content']?['parts'] as List?) ?? const [];
        final reply = parts
            .whereType<Map>()
            .where((p) => p['thought'] != true)
            .map((p) => (p['text'] ?? '').toString())
            .join()
            .trim();
        if (reply.isNotEmpty) return (reply, m);
        lastErr = 'Empty reply';
        continue;
      }
      lastErr = (d['error']?['message'] ?? 'HTTP ${resp.statusCode}').toString();
      final canFallback = [404, 429, 500, 503].contains(resp.statusCode) ||
          RegExp(r'overloaded|not found|unavailable|deprecated|quota|RESOURCE_EXHAUSTED', caseSensitive: false).hasMatch(lastErr);
      if (!canFallback) throw Exception(lastErr);
    }
    throw Exception(lastErr.isEmpty ? 'Gemini API error' : lastErr);
  }

  String _normalizeActualModelId(String raw) {
    final low = raw.toLowerCase();
    for (final m in _models) {
      if (m.$1 != 'auto' && low.contains(m.$1.toLowerCase())) return m.$1;
    }
    if (low.contains('qwen3.8') || low.contains('qwen')) return 'groq:qwen/qwen3.8-27b';
    if (low.contains('gpt-oss') || low.contains('groq') || low.contains('llama-3')) return 'groq:openai/gpt-oss-120b';
    if (low.contains('deepseek')) return 'deepseek';
    if (low.contains('glm-')) return 'glm-4.7-flash';
    if (low.contains('openrouter') || low.contains('gemma') || low.contains(':free')) return 'openrouter/free';
    if (low.contains('4-hydrogen')) return 'gemini-4-hydrogen';
    if (low.contains('3.8-flash')) return 'gemini-3.8-flash';
    if (low.contains('3.6-flash')) return 'gemini-3.6-flash';
    if (low.contains('3.5-flash-lite')) return 'gemini-3.5-flash-lite';
    if (low.contains('3.1-flash-lite')) return 'gemini-3.1-flash-lite';
    return 'auto';
  }

  Future<(String reply, String modelUsed, String actualModelId)> _callProxy(String proxyUrl, String sysPrompt, List<Map<String, dynamic>> messages) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'X-IMP2-Client': 'imp2-android/8.42.0',
    };
    if (ProgressService.instance.session != null) {
      try {
        final fresh = await FirebaseService.instance.ensureFreshToken();
        if (fresh != null && fresh.idToken.isNotEmpty) {
          headers['Authorization'] = 'Bearer ${fresh.idToken}';
        }
      } catch (_) {}
    }
    late http.Response resp;
    final payload = jsonEncode({'system': sysPrompt, 'messages': messages, 'model': _model});
    final timeoutDur = Duration(seconds: _model == 'auto' ? 38 : 65);
    for (int attempt = 0; attempt < 2; attempt++) {
      final client = http.Client();
      try {
        final reqHeaders = Map<String, String>.from(headers);
        if (attempt > 0) reqHeaders['Connection'] = 'close';
        resp = await client
            .post(Uri.parse(proxyUrl), headers: reqHeaders, body: payload)
            .timeout(timeoutDur);
        break;
      } catch (err) {
        final msg = err.toString().toLowerCase();
        final isTransient = msg.contains('connection abort') ||
            msg.contains('connection reset') ||
            msg.contains('broken pipe') ||
            msg.contains('connection closed') ||
            msg.contains('socketexception') ||
            msg.contains('handshake');
        if (attempt == 0 && isTransient) {
          await Future.delayed(const Duration(milliseconds: 600));
          continue;
        }
        rethrow;
      } finally {
        client.close();
      }
    }
    final d = _tryDecodeJsonMap(resp.body) ?? <String, dynamic>{};
    if (resp.statusCode == 200) {
      final reply = (d['text'] ?? d['reply'] ?? '').toString().trim();
      final prov = (d['provider'] ?? 'MedBoard IM Cloud AI').toString();
      final actualRaw = (d['actualModel'] ?? prov).toString();
      final actualId = _normalizeActualModelId(actualRaw);
      if (reply.isNotEmpty) return (reply, prov, actualId);
    }
    throw Exception((d['error'] ?? 'Proxy HTTP ${resp.statusCode}').toString());
  }

  Future<void> _send(String prompt, {String? display}) async {
    if (_busy) return;
    final key = ProgressService.instance.aiKey;
    final proxyUrl = ProgressService.instance.config.aiProxyUrl.trim();
    if (_model == 'my_api_key' && key.isEmpty) {
      setState(() {
        _showSettings = true;
        _keyStatus = 'Enter & save your personal Gemini API key first.';
      });
      return;
    }
    if (key.isEmpty && proxyUrl.isEmpty) {
      setState(() {
        _showSettings = true;
        _keyStatus = 'Enter & save your free Gemini API key first.';
      });
      return;
    }
    widget.onAiUsed?.call();
    setState(() {
      _msgs.add(_ChatMsg(isUser: true, text: display ?? prompt));
      _busy = true;
    });
    _scrollToBottom();

    try {
      final pObj = _personas.firstWhere((p) => p.$1 == _persona, orElse: () => _personas.first);
      final langRule = _lang == 'en'
          ? 'LANGUAGE: Respond strictly in crisp Internal Medicine Board English.'
          : (_lang == 'ar_plus'
              ? 'MAXIMUM ARABIC EXPLANATION MODE (AR+): Explain EVERYTHING thoroughly in rich, crystal-clear ARABIC (90%+ Arabic prose, clinical reasoning, step-by-step logic, and memorable explanations). Keep ONLY essential disease names, drug names, and lab test names in English — write every connecting idea, mechanism, comparison, and clinical pearl in natural Arabic.'
              : 'STRICT LANGUAGE & MEDICAL TERMINOLOGY RULE (MANDATORY): Write ALL explanatory sentences, headings, clinical reasoning, and bullet points in clear, fluent ARABIC (العربية الفصحى الطبية). NEVER translate ANY medical term into Arabic — keep 100% of medical terms strictly in ENGLISH (all diseases, syndromes, anatomy, pathophysiology, signs/symptoms, lab tests, imaging findings, drug names/classes, procedures, scores, and guidelines). Example: write "يُعد Acute Coronary Syndrome حالة طارئة تستدعي Aspirin و Primary PCI" — NEVER write Arabic translations of medical terms even inside parentheses.');
      final sys = '${pObj.$3}\nBe concise, structured, and high-yield (avoid filler introductions).\n$langRule\n\nCase Context:\n${_buildQuestionContext()}';
      final recentMsgs = _msgs.length > 4 ? _msgs.sublist(_msgs.length - 4) : _msgs;
      final contents = <Map<String, dynamic>>[];
      for (final m in recentMsgs) {
        final role = m.isUser ? 'user' : 'model';
        final baseTxt = (m == recentMsgs.last && m.isUser) ? prompt : m.text;
        final arPrefix = _lang == 'en' ? '' : (_lang == 'ar_plus' ? '[وضع الشرح العربي المفصّل AR+: اشرح بتفصيل كامل وبنسبة 90%+ بالعربية الفصحى الواضحة مع إبقاء أسماء الأمراض والأدوية والفحوصات الأساسية فقط بالإنجليزية] ' : '[اشرح بالعربية الفصحى وأبقِ جميع المصطلحات الطبية والأمراض والأدوية والفحوصات بالإنجليزية تماماً دون ترجمة] ');
        final txt = (m == recentMsgs.last && m.isUser && arPrefix.isNotEmpty) ? '$arPrefix$baseTxt' : baseTxt;
        if (contents.isNotEmpty && contents.last['role'] == role) {
          contents.last['parts'][0]['text'] = '${contents.last['parts'][0]['text']}\n\n$txt';
        } else {
          contents.add({
            'role': role,
            'parts': [
              {'text': txt}
            ]
          });
        }
      }
      final usePersonalGemini = (_model == 'my_api_key') || (proxyUrl.isEmpty && key.isNotEmpty);
      late final String reply;
      late final String usedModel;
      late final String actualModelId;
      if (usePersonalGemini) {
        final gRes = await _callGemini(key, sys, contents);
        reply = gRes.$1;
        usedModel = _model == 'my_api_key' ? '🔑 My API Key · ${gRes.$2}' : gRes.$2;
        actualModelId = _model == 'my_api_key' ? 'my_api_key' : _normalizeActualModelId(gRes.$2);
      } else {
        final pRes = await _callProxy(
          proxyUrl,
          sys,
          recentMsgs
              .map((m) => {
                    'role': m.isUser ? 'user' : 'assistant',
                    'content': (m == recentMsgs.last && m.isUser)
                        ? (_lang == 'en' ? prompt : (_lang == 'ar_plus' ? '[وضع الشرح العربي المفصّل AR+: اشرح بتفصيل كامل وبنسبة 90%+ بالعربية الفصحى الواضحة مع إبقاء أسماء الأمراض والأدوية والفحوصات الأساسية فقط بالإنجليزية] $prompt' : '[اشرح بالعربية الفصحى وأبقِ جميع المصطلحات الطبية والأمراض والأدوية والفحوصات بالإنجليزية تماماً دون ترجمة] $prompt'))
                        : m.text,
                  })
              .toList(),
        );
        reply = pRes.$1;
        usedModel = pRes.$2;
        actualModelId = pRes.$3;
      }
      // Credit usage to the ACTUAL responding model (not requestedModel)!
      await _incrementUsage(actualModelId);
      if (!mounted) return;
      setState(() {
        _msgs.add(_ChatMsg(isUser: false, text: reply, model: usedModel));
        _busy = false;
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        final rawErr = e.toString();
        final lowErr = rawErr.toLowerCase();
        final friendlyErr = (lowErr.contains('connection abort') || lowErr.contains('connection reset') || lowErr.contains('socketexception') || lowErr.contains('failed host lookup'))
            ? '⚠️ Connection interrupted on mobile network — please tap the button again.\nانقطع الاتصال مؤقتاً على الشبكة — أعد المحاولة.'
            : '⚠️ Error: ${rawErr.replaceFirst('Exception: ', '')}';
        _msgs.add(_ChatMsg(isUser: false, text: friendlyErr, isError: true));
        _busy = false;
      });
      _scrollToBottom();
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showApiHelpDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.t('❓ How to Get a Free Gemini API Key', '❓ كيف تحصل على Gemini API مجاني'), textDirection: S.isAr ? TextDirection.rtl : TextDirection.ltr, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(
          child: Directionality(
            textDirection: S.isAr ? TextDirection.rtl : TextDirection.ltr,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(S.t('1. Open aistudio.google.com/apikey in your browser and sign in with Google.', '1. افتح المتصفح وادخل إلى: aistudio.google.com/apikey وسجّل الدخول بحساب Google.'), style: const TextStyle(height: 1.5)),
                const SizedBox(height: 8),
                Text(S.t('2. Tap Get API key → + Create API key (100% free, no credit card needed).', '2. اضغط Get API key ← ثم + Create API key (مجاني 100% بدون بطاقة بنكية).'), style: const TextStyle(height: 1.5)),
                const SizedBox(height: 8),
                Text(S.t('3. Copy the generated key (starts with AIza... or AQ...).', '3. انسخ المفتاح الناتج (يبدأ بـ AIza... أو AQ....).'), style: const TextStyle(height: 1.5)),
                const SizedBox(height: 8),
                Text(S.t('4. Paste it here and tap Save — it is stored locally on your device only.', '4. الصقه هنا واضغط حفظ — يُحفظ المفتاح على جهازك فقط.'), style: const TextStyle(height: 1.5)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(S.t('OK', 'حسناً'))),
        ],
      ),
    );
  }

  String _sanitizeAiText(String raw) {
    var t = raw.replaceAll('\r\n', '\n');
    t = t.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    t = t.replaceAll(RegExp(r'</?(b|strong|i|em|u|p|div|span)[^>]*>', caseSensitive: false), '');
    // Clean common medical LaTeX symbols so zero raw TeX gibberish appears
    const latexMap = {
      r'\geq': '≥',
      r'\ge': '≥',
      r'\leq': '≤',
      r'\le': '≤',
      r'\times': '×',
      r'\pm': '±',
      r'\uparrow': '↑',
      r'\downarrow': '↓',
      r'\rightarrow': '→',
      r'\leftarrow': '←',
      r'\approx': '≈',
      r'\neq': '≠',
      r'\mu': 'μ',
      r'\alpha': 'α',
      r'\beta': 'β',
      r'\gamma': 'γ',
      r'\delta': 'Δ',
      r'\degree': '°',
      r'^\circ': '°',
    };
    latexMap.forEach((k, v) => t = t.replaceAll(k, v));
    t = t.replaceAllMapped(RegExp(r'\$\$(.+?)\$\$', dotAll: true), (m) => m.group(1) ?? '');
    t = t.replaceAllMapped(RegExp(r'\$([^$\n]+)\$'), (m) => m.group(1) ?? '');
    t = t.replaceAllMapped(RegExp(r'\\text\{([^}]*)\}'), (m) => m.group(1) ?? '');
    t = t.replaceAllMapped(RegExp(r'\\mathrm\{([^}]*)\}'), (m) => m.group(1) ?? '');
    return t;
  }

  List<TextSpan> _parseInlineMarkdown(String line, TextStyle base) {
    final cleaned = line.replaceAll(RegExp(r'^>\s*'), '');
    final spans = <TextSpan>[];
    final rx = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|`(.+?)`|\*([^*\n]+?)\*');
    int last = 0;
    for (final m in rx.allMatches(cleaned)) {
      if (m.start > last) {
        spans.add(TextSpan(text: cleaned.substring(last, m.start).replaceAll('**', ''), style: base));
      }
      if (m.group(1) != null || m.group(2) != null) {
        spans.add(TextSpan(text: (m.group(1) ?? m.group(2))!, style: base.copyWith(fontWeight: FontWeight.w800)));
      } else if (m.group(3) != null) {
        spans.add(TextSpan(text: m.group(3), style: base.copyWith(fontFamily: 'monospace', fontWeight: FontWeight.w700)));
      } else if (m.group(4) != null) {
        spans.add(TextSpan(text: m.group(4), style: base.copyWith(fontStyle: FontStyle.italic)));
      }
      last = m.end;
    }
    if (last < cleaned.length) {
      spans.add(TextSpan(text: cleaned.substring(last).replaceAll('**', ''), style: base));
    }
    return spans;
  }

  Widget _buildMarkdownTable(List<String> tableLines, TextStyle baseStyle, ColorScheme cs) {
    final parsedRows = <List<String>>[];
    for (final tl in tableLines) {
      final inner = tl.trim().replaceAll(RegExp(r'^\|'), '').replaceAll(RegExp(r'\|$'), '');
      final cells = inner.split('|').map((c) => c.trim()).toList();
      final isSep = cells.every((c) => RegExp(r'^:?-{2,}:?$').hasMatch(c));
      if (!isSep && cells.isNotEmpty) parsedRows.add(cells);
    }
    if (parsedRows.isEmpty) return const SizedBox.shrink();
    final colCount = parsedRows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(color: cs.outlineVariant),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.symmetric(inside: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6))),
          children: List.generate(parsedRows.length, (rIdx) {
            final row = parsedRows[rIdx];
            final isHeader = rIdx == 0;
            return TableRow(
              decoration: isHeader ? BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.5)) : null,
              children: List.generate(colCount, (cIdx) {
                final cellTxt = cIdx < row.length ? row[cIdx] : '';
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 210),
                    child: Text.rich(
                      TextSpan(
                        children: _parseInlineMarkdown(
                          cellTxt,
                          baseStyle.copyWith(
                            fontSize: 12.2 * _zoom,
                            fontWeight: isHeader ? FontWeight.w800 : FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildFormattedMessage(String raw, ColorScheme cs) {
    final sanitized = _sanitizeAiText(raw);
    final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(sanitized);
    final baseStyle = TextStyle(fontSize: 13.8 * _zoom, height: 1.62, color: cs.onSurface);
    final lines = sanitized.split('\n');
    final widgets = <Widget>[];
    int idx = 0;
    while (idx < lines.length) {
      final trimmed = lines[idx].trim();
      if (trimmed.isEmpty) {
        widgets.add(const SizedBox(height: 5));
        idx++;
        continue;
      }
      // Markdown Table block
      if (trimmed.startsWith('|') && trimmed.contains('|')) {
        final tblLines = <String>[];
        while (idx < lines.length && lines[idx].trim().startsWith('|')) {
          tblLines.add(lines[idx].trim());
          idx++;
        }
        widgets.add(_buildMarkdownTable(tblLines, baseStyle, cs));
        continue;
      }
      if (RegExp(r'^[-*_]{3,}$').hasMatch(trimmed)) {
        widgets.add(const Padding(padding: EdgeInsets.symmetric(vertical: 4), child: Divider(height: 1)));
        idx++;
        continue;
      }
      final hMatch = RegExp(r'^(#{1,4})\s+(.*)$').firstMatch(trimmed);
      if (hMatch != null) {
        final lvl = hMatch.group(1)!.length;
        final hTxt = hMatch.group(2)!.replaceAll('**', '').replaceAll('#', '').trim();
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 7, bottom: 3),
          child: Text(
            hTxt,
            style: baseStyle.copyWith(
              fontSize: (lvl <= 2 ? 15.5 : 14.4) * _zoom,
              fontWeight: FontWeight.w800,
              color: cs.primary,
            ),
          ),
        ));
        idx++;
        continue;
      }
      final bMatch = RegExp(r'^([*\-•]|\d+\.)\s+(.*)$').firstMatch(trimmed);
      if (bMatch != null) {
        final bullet = (bMatch.group(1) == '*' || bMatch.group(1) == '-') ? '•' : bMatch.group(1)!;
        widgets.add(Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$bullet ', style: baseStyle.copyWith(fontWeight: FontWeight.w800, color: cs.primary)),
              Expanded(child: SelectableText.rich(TextSpan(children: _parseInlineMarkdown(bMatch.group(2)!, baseStyle)))),
            ],
          ),
        ));
        idx++;
        continue;
      }
      widgets.add(Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: SelectableText.rich(TextSpan(children: _parseInlineMarkdown(trimmed, baseStyle))),
      ));
      idx++;
    }
    return Directionality(
      textDirection: hasArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: widgets),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isEn = _lang == 'en';
    final quickPrompts = <(String label, String prompt)>[
      if (widget.answered && widget.wasWrong)
        (isEn ? '❌ Why Wrong?' : '❌ لماذا أخطأت؟', 'Explain clearly why my missed option was wrong compared to the correct answer and the exact exam trap.'),
      (isEn ? '🩺 Concept' : '🩺 اشرح الفكرة', 'Explain the core clinical concept, pathophysiology, and key diagnostic clues in this vignette.'),
      (isEn ? '⚖️ Compare' : '⚖️ مقارنة الخيارات', 'Compare all options concisely showing what clinical scenario would make each option correct.'),
      (isEn ? '🧪 Labs' : '🧪 المختبر', 'Interpret every abnormal lab, vital sign, or diagnostic test value in this vignette with board cutoffs.'),
      (isEn ? '📋 Tx' : '📋 العلاج', 'Outline the step-by-step 1st-line and 2nd-line management algorithm and red flags.'),
      (isEn ? '🎯 Follow-up' : '🎯 سؤال متابعة', 'Write 1 short board-style follow-up MCQ testing the next step or complication, with options A-E and hidden answer below.'),
      (isEn ? '🧠 Mnemonic' : '🧠 Mnemonic', 'Give 1 memorable mnemonic, classic board buzzwords, and the #1 exam trap for this topic.'),
      ('⚡ Pearls', 'Provide 3 to 5 ultra-high-yield board pearls as short bullets ready to save to my clinical notes.'),
    ];

    return SizedBox(
      height: widget.embedded ? double.infinity : MediaQuery.of(context).size.height * 0.88,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, widget.embedded ? 6 : 4, 12, widget.embedded ? 10 : MediaQuery.of(context).viewInsets.bottom + 10),
        child: Column(
          children: [
            // Top Toolbar
            Row(
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          S.t('🤖 AI Tutor', '🤖 المعلم الذكي AI'),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (ProgressService.instance.aiKey.isEmpty && ProgressService.instance.config.aiProxyUrl.trim().isNotEmpty) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(6)),
                          child: Text(S.t('⚡ Cloud', '⚡ سحابة'), style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: cs.onPrimaryContainer)),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          setState(() => _lang = 'en');
                          ProgressService.instance.setAiLang('en');
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                          decoration: BoxDecoration(
                            color: _lang == 'en' ? cs.primary : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text('EN', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _lang == 'en' ? cs.onPrimary : cs.onSurfaceVariant)),
                        ),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          setState(() => _lang = 'ar_en');
                          ProgressService.instance.setAiLang('ar_en');
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                          decoration: BoxDecoration(
                            color: _lang == 'ar_en' ? cs.primary : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text('AR', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _lang == 'ar_en' ? cs.onPrimary : cs.onSurfaceVariant)),
                        ),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          setState(() => _lang = 'ar_plus');
                          ProgressService.instance.setAiLang('ar_plus');
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                          decoration: BoxDecoration(
                            color: _lang == 'ar_plus' ? Colors.deepOrange.shade700 : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text('AR+', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _lang == 'ar_plus' ? Colors.white : cs.onSurfaceVariant)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  icon: Icon(Icons.settings, size: 19, color: _showSettings ? cs.primary : null),
                  tooltip: 'API Settings',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: () => setState(() => _showSettings = !_showSettings),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 19),
                  tooltip: 'Clear chat',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: () => setState(() => _msgs.clear()),
                ),
                if (!widget.embedded)
                  IconButton(
                    icon: const Icon(Icons.close, size: 19),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
              ],
            ),
            // Persona + Model Selectors (always 1-tap accessible)
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _personas.any((p) => p.$1 == _persona) ? _persona : 'board',
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                    items: _personas.map((p) => DropdownMenuItem(value: p.$1, child: Text(p.$2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)))).toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _persona = v);
                      ProgressService.instance.setAiPersona(v);
                    },
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _models.any((m) => m.$1 == _model) ? _model : 'auto',
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
                    items: _models.map((m) {
                      final cnt = _usageCounts[m.$1] ?? 0;
                      return DropdownMenuItem(
                        value: m.$1,
                        child: Text(
                          '${m.$2} · $cnt',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                      );
                    }).toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _model = v);
                      ProgressService.instance.setAiModel(v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Settings Panel
            if (_showSettings)
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(S.t('Gemini API Key (Saved locally & synced privately to your account)', 'مفتاح Gemini API (يُحفظ محلياً ويُزامن بخصوصية مع حسابك)'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                        IconButton(
                          icon: const Icon(Icons.help_outline, size: 20),
                          tooltip: S.t('How to get a free API key?', 'كيف تحصل على مفتاح API مجاني؟'),
                          onPressed: _showApiHelpDialog,
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    TextField(
                      controller: _keyCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(hintText: 'Paste Custom Gemini Key (AIza... / AQ...)', border: OutlineInputBorder(), isDense: true),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        FilledButton(
                          onPressed: () async {
                            await ProgressService.instance.setAiKey(_keyCtrl.text);
                          FirebaseService.instance.savePrivateAiKey(_keyCtrl.text);
                            setState(() {
                              _keyStatus = _keyCtrl.text.trim().isNotEmpty ? '✓ Key saved' : '✓ Cleared';
                              _showSettings = false;
                            });
                          },
                          child: Text(S.t('Save', 'حفظ'), style: const TextStyle(fontSize: 12)),
                        ),
                        const SizedBox(width: 8),
                        if (_keyStatus != null) Expanded(child: Text(_keyStatus!, style: TextStyle(fontSize: 11.5, color: cs.primary))),
                      ],
                    ),
                  ],
                ),
              ),
            // Quick Prompts (ultra-compact + vertically resizable drag box)
            Container(
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.65)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: _toolsHeight,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(6, 5, 6, 2),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: quickPrompts
                            .map((qp) => InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: _busy ? null : () => _send(qp.$2, display: qp.$1),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: cs.surface,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: cs.outlineVariant),
                                    ),
                                    child: Text(qp.$1, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
                                  ),
                                ))
                            .toList(),
                      ),
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragUpdate: (d) => setState(() => _toolsHeight = (_toolsHeight + d.delta.dy).clamp(32.0, 118.0)),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      alignment: Alignment.center,
                      child: Container(
                        width: 34,
                        height: 3.5,
                        decoration: BoxDecoration(color: cs.outlineVariant, borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            // Chat Header + Crisp A- / 100% / A+ Zoom Bar
            Row(
              children: [
                Text(isEn ? '💬 Clinical Chat' : '💬 المحادثة التفاعلية', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
                const Spacer(),
                Container(
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () {
                          setState(() => _zoom = (_zoom - 0.1).clamp(0.80, 1.60));
                          ProgressService.instance.setAiZoom(_zoom);
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          child: Text('A−', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          setState(() => _zoom = 1.0);
                          ProgressService.instance.setAiZoom(1.0);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                          child: Text('${(_zoom * 100).round()}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                        ),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () {
                          setState(() => _zoom = (_zoom + 0.1).clamp(0.80, 1.60));
                          ProgressService.instance.setAiZoom(_zoom);
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          child: Text('A+', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            // Chat Log
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: _msgs.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            isEn
                                ? 'Tap any Quick Prompt above or ask your own question below.'
                                : 'اضغط على أي أمر سريع بالأعلى أو اكتب سؤالك بالأسفل.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.all(10),
                        itemCount: _msgs.length + (_busy ? 1 : 0),
                        itemBuilder: (_, i) {
                          if (_busy && i == _msgs.length) {
                            return const Padding(
                              padding: EdgeInsets.all(12),
                              child: Row(children: [SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)), SizedBox(width: 8), Text('Thinking…')]),
                            );
                          }
                          final m = _msgs[i];
                          return Align(
                            alignment: m.isUser ? Alignment.centerRight : Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(10),
                              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.85),
                              decoration: BoxDecoration(
                                color: m.isUser ? cs.primaryContainer : cs.surfaceContainerHighest.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  m.isUser
                                      ? SelectableText(m.text, style: TextStyle(fontSize: 13.5 * _zoom, height: 1.5))
                                      : _buildFormattedMessage(m.text, cs),
                                  if (!m.isUser && !m.isError) ...[
                                    const SizedBox(height: 6),
                                    Wrap(
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      spacing: 4,
                                      children: [
                                        if (m.model != null && m.model!.isNotEmpty)
                                          Text(m.model!, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: cs.primary)),
                                        TextButton.icon(
                                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(text: m.text));
                                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.t('Copied to clipboard', 'تم النسخ إلى الحافظة'))));
                                          },
                                          icon: const Icon(Icons.copy, size: 14),
                                          label: Text(S.t('Copy', 'نسخ'), style: const TextStyle(fontSize: 11)),
                                        ),
                                        TextButton.icon(
                                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                          onPressed: () async {
                                            final ps = ProgressService.instance;
                                            final cur = ps.getNote(widget.question.qId);
                                            final next = cur.isEmpty ? m.text : '$cur\n\n--- AI Pearl ---\n${m.text}';
                                            await ps.saveNoteAndTags(widget.question, next, ps.getTags(widget.question.qId));
                                            FirebaseService.instance.syncProgress();
                                            widget.onNoteSaved();
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.t('✓ Saved to Clinical Note', '✓ تم الحفظ في الملاحظات السريرية'))));
                                            }
                                          },
                                          icon: const Icon(Icons.bookmark_add_outlined, size: 14),
                                          label: Text(S.t('+ Save to Note', '+ حفظ في الملاحظات'), style: const TextStyle(fontSize: 11)),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
            const SizedBox(height: 6),
            // Input Row
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    decoration: InputDecoration(
                      hintText: isEn ? 'Ask about this case…' : 'اسأل عن هذه الحالة…',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      isDense: true,
                    ),
                    onSubmitted: (v) {
                      if (v.trim().isEmpty) return;
                      _inputCtrl.clear();
                      _send(v.trim());
                    },
                  ),
                ),
                const SizedBox(width: 6),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () {
                          final v = _inputCtrl.text.trim();
                          if (v.isEmpty) return;
                          _inputCtrl.clear();
                          _send(v);
                        },
                  child: Text(isEn ? 'Send' : 'إرسال'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
