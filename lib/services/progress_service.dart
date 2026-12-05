import 'dart:async';
import 'dart:convert';
import 'pomodoro_service.dart';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/models.dart';

class ProgressService {
  static final ProgressService instance = ProgressService._();
  ProgressService._();

  static const String _baseStateKey = 'mrcp-study-library-progress-v1';
  static const String _authKey = 'imp2-firebase-auth-v1';
  static const String _cfgKey = 'imp2-remote-config-v1';
  static const String _trialKey = 'imp2-trial-qids-v1';
  static const String _devIdKey = 'imp2-device-id-v1';
  static const String _themeKey = 'imp2-theme-mode-v1';
  static const String _expModeKey = 'imp2-exp-mode-v1';
  static const String _aiKeyStore = 'imp2-gemini-key-v1';
  static const String _aiModelStore = 'imp2-gemini-model-v1';
  static const String _aiLangStore = 'imp2-gemini-lang-v1';
  static const String _aiPersonaStore = 'imp2-gemini-persona-v1';
  static const String _aiZoomStore = 'imp2-ai-zoom-v1';
  static const String _aiUsageDateKey = 'ai_usage_date';
  static const String _aiUsageCountsKey = 'ai_usage_counts';
  static const String _difficultyModeKey = 'imp2-difficulty-mode-v1';
  static const String _covModeKey = 'imp2-cov-mode-v1';
  static const String _communityStatsKey = 'imp2-community-stats-v1';
  static const String appVersion = '8.42.0+68';

  late SharedPreferences _prefs;
  Map<String, dynamic> state = _emptyState();
  AuthSession? session;
  SiteConfig config = const SiteConfig();
  bool trialHardLocked = false;
  Map<String, dynamic> _communityStatsCache = <String, dynamic>{};

  static Map<String, dynamic> _emptyState() => {
        'version': 1,
        'answers': <String, dynamic>{},
        'wrongTries': <String, dynamic>{},
        'ratings': <String, dynamic>{},
        'notes': <String, dynamic>{},
        'noteMeta': <String, dynamic>{},
        'deletedNotes': <String, dynamic>{},
        'createdExams': <dynamic>[],
      'deletedExamIds': <String, dynamic>{},
        'srs': <String, dynamic>{},
        'aids': <String, dynamic>{},
        'communityStats': <String, dynamic>{},
        'updatedAt': 0,
      };

  Future<void>? _initFuture;
  Timer? _saveDebounce;

  Future<void> init() {
    return _initFuture ??= _initInternal().catchError((Object e) {
      _initFuture = null;
      throw e;
    });
  }

  Future<void> _initInternal() async {
    _prefs = await SharedPreferences.getInstance();
    _loadSession();
    _loadConfig();
    _loadCommunityStatsFromPrefs();
    loadState();
  }

  String get _activeStateKey => session != null ? '$_baseStateKey::${session!.uid}' : _baseStateKey;

  void _loadSession() {
    final raw = _prefs.getString(_authKey);
    if (raw == null || raw.isEmpty) {
      session = null;
      return;
    }
    try {
      session = AuthSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      session = null;
    }
  }

  Future<void> saveSession(AuthSession? s) async {
    session = s;
    if (s == null) {
      await _prefs.remove(_authKey);
    } else {
      await _prefs.setString(_authKey, jsonEncode(s.toJson()));
    }
  }

  void _loadConfig() {
    final raw = _prefs.getString(_cfgKey);
    if (raw == null || raw.isEmpty) return;
    try {
      config = SiteConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {}
  }

  Future<void> saveConfig(SiteConfig c) async {
    config = c;
    await _prefs.setString(_cfgKey, jsonEncode(c.toJson()));
  }

  void _loadCommunityStatsFromPrefs() {
    final raw = _prefs.getString(_communityStatsKey);
    if (raw == null || raw.isEmpty) {
      _communityStatsCache = <String, dynamic>{};
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _communityStatsCache = Map<String, dynamic>.from(decoded);
        return;
      }
    } catch (_) {}
    _communityStatsCache = <String, dynamic>{};
  }

  void loadState() {
    final raw = _prefs.getString(_activeStateKey);
    if (raw == null || raw.isEmpty) {
      state = _emptyState();
      return;
    }
    try {
      final parsed = jsonDecode(raw) as Map<String, dynamic>;
      if (parsed['version'] == 1) {
        parsed['answers'] ??= <String, dynamic>{};
        parsed['wrongTries'] ??= <String, dynamic>{};
        parsed['ratings'] ??= <String, dynamic>{};
        parsed['notes'] ??= <String, dynamic>{};
        parsed['noteMeta'] ??= <String, dynamic>{};
        parsed['deletedNotes'] ??= <String, dynamic>{};
        parsed['createdExams'] ??= <dynamic>[];
      parsed['deletedExamIds'] ??= <String, dynamic>{};
        parsed['srs'] ??= <String, dynamic>{};
        parsed['aids'] ??= <String, dynamic>{};
        parsed['communityStats'] ??= <String, dynamic>{};
        state = parsed;
        return;
      }
    } catch (_) {}
    state = _emptyState();
  }

  /// Deterministic per-key merge (never wipes offline answers, notes, ratings, SRS, aids, or exams).
  void mergeCloudState(Map<String, dynamic> remote) {
    state['answers'] ??= <String, dynamic>{};
    state['wrongTries'] ??= <String, dynamic>{};
    state['ratings'] ??= <String, dynamic>{};
    state['notes'] ??= <String, dynamic>{};
    state['noteMeta'] ??= <String, dynamic>{};
    state['deletedNotes'] ??= <String, dynamic>{};
    state['createdExams'] ??= <dynamic>[];
    state['deletedExamIds'] ??= <String, dynamic>{};
    state['srs'] ??= <String, dynamic>{};
    state['aids'] ??= <String, dynamic>{};
    state['communityStats'] ??= <String, dynamic>{};
    final rPomo = remote['pomo'];
    if (rPomo is Map) {
      final rPomoMap = Map<String, dynamic>.from(rPomo);
      PomodoroService.instance.mergeFromCloud(rPomoMap);
      state['pomo'] = PomodoroService.instance.toSyncMap();
    }

    final rAns = remote['answers'];
    if (rAns is Map) {
      final lAns = state['answers'] as Map<String, dynamic>;
      for (final b in rAns.entries) {
        if (b.value is Map) {
          lAns[b.key.toString()] ??= <String, dynamic>{};
          final lb = lAns[b.key.toString()] as Map<String, dynamic>;
          for (final q in (b.value as Map).entries) {
            lb.putIfAbsent(q.key.toString(), () => q.value);
          }
        }
      }
    }

    final rWt = remote['wrongTries'];
    if (rWt is Map) {
      final lWt = state['wrongTries'] as Map<String, dynamic>;
      for (final b in rWt.entries) {
        if (b.value is Map) {
          lWt[b.key.toString()] ??= <String, dynamic>{};
          final lb = lWt[b.key.toString()] as Map<String, dynamic>;
          for (final q in (b.value as Map).entries) {
            if (q.value is List) {
              final cur = (lb[q.key.toString()] as List?)?.whereType<num>().map((e) => e.toInt()).toSet() ?? <int>{};
              cur.addAll((q.value as List).whereType<num>().map((e) => e.toInt()));
              lb[q.key.toString()] = cur.toList();
            }
          }
        }
      }
    }

    final lDel = state['deletedNotes'] as Map<String, dynamic>;
    final rDel = remote['deletedNotes'];
    if (rDel is Map) {
      for (final e in rDel.entries) {
        final k = e.key.toString();
        final rTs = (e.value as num?)?.toInt() ?? 0;
        final lTs = (lDel[k] as num?)?.toInt() ?? 0;
        if (rTs > lTs) lDel[k] = rTs;
      }
    }

    final lNotes = state['notes'] as Map<String, dynamic>;
    final lMeta = state['noteMeta'] as Map<String, dynamic>;
    final rMetaMap = remote['noteMeta'] is Map ? (remote['noteMeta'] as Map) : const {};

    // Purge any local note whose timestamp is older than a merged tombstone
    for (final e in lDel.entries) {
      final k = e.key.toString();
      final delTs = (e.value as num?)?.toInt() ?? 0;
      final localMetaTs = (lMeta[k] is Map ? (lMeta[k]['ts'] as num?)?.toInt() : 0) ?? 0;
      if (delTs > localMetaTs) {
        lNotes.remove(k);
        lMeta.remove(k);
      }
    }

    final rNotes = remote['notes'];
    if (rNotes is Map) {
      for (final e in rNotes.entries) {
        final k = e.key.toString();
        final v = e.value.toString();
        final delTs = (lDel[k] as num?)?.toInt() ?? 0;
        final rTs = (rMetaMap[k] is Map ? (rMetaMap[k]['ts'] as num?)?.toInt() : 0) ?? 0;
        if (delTs > rTs) continue;
        if (v.trim().isNotEmpty && (lNotes[k]?.toString().trim().isEmpty ?? true)) {
          lNotes[k] = v;
        }
      }
    }

    final rMeta = remote['noteMeta'];
    if (rMeta is Map) {
      for (final e in rMeta.entries) {
        final k = e.key.toString();
        final delTs = (lDel[k] as num?)?.toInt() ?? 0;
        final rTs = (e.value is Map ? (e.value['ts'] as num?)?.toInt() : 0) ?? 0;
        if (delTs > rTs) continue;
        lMeta.putIfAbsent(k, () => e.value);
      }
    }

    final rRat = remote['ratings'];
    if (rRat is Map) {
      final lRat = state['ratings'] as Map<String, dynamic>;
      for (final e in rRat.entries) {
        lRat.putIfAbsent(e.key.toString(), () => e.value);
      }
    }

    final rSrs = remote['srs'];
    if (rSrs is Map) {
      final lSrs = state['srs'] as Map<String, dynamic>;
      for (final e in rSrs.entries) {
        if (e.value is Map) {
          final k = e.key.toString();
          final cur = lSrs[k];
          if (cur is! Map || (((e.value as Map)['dueAt'] as num?) ?? 0) > ((cur['dueAt'] as num?) ?? 0)) {
            lSrs[k] = e.value;
          }
        }
      }
    }

    final rAids = remote['aids'];
    if (rAids is Map) {
      final lAids = state['aids'] as Map<String, dynamic>;
      void mergeAidEntry(String flatKey, Map rv) {
        final cur = lAids[flatKey] is Map ? Map<String, dynamic>.from(lAids[flatKey] as Map) : <String, dynamic>{};
        final clues = (cur['clues'] == true) || (rv['clues'] == true);
        final hints = (cur['hints'] == true) || (rv['hints'] == true);
        final ai = (cur['ai'] == true) || (rv['ai'] == true);
        if (clues || hints || ai) {
          lAids[flatKey] = {'clues': clues, 'hints': hints, 'ai': ai};
        }
      }
      for (final e in rAids.entries) {
        if (e.value is Map) {
          final k = e.key.toString();
          final rv = e.value as Map;
          if (k.contains('::') || rv.containsKey('clues') || rv.containsKey('hints') || rv.containsKey('ai')) {
            mergeAidEntry(k, rv);
          } else {
            // Web nested schema: aids[bankKey][qId] -> normalize to flat 'bankKey::qId'
            for (final sub in rv.entries) {
              if (sub.value is Map) {
                mergeAidEntry('$k::${sub.key}', sub.value as Map);
              }
            }
          }
        }
      }
    }

    final rComm = remote['communityStats'];
    if (rComm is Map) {
      final lComm = state['communityStats'] as Map<String, dynamic>;
      for (final e in rComm.entries) {
        lComm.putIfAbsent(e.key.toString(), () => e.value);
      }
    }

    // Merge deletedExamIds tombstones (newest deletion timestamp wins)
    final mergedDelExams = <String, int>{};
    final lDelExams = state['deletedExamIds'];
    if (lDelExams is Map) {
      for (final e in lDelExams.entries) {
        final ts = (e.value as num?)?.toInt() ?? 0;
        if (ts > 0) mergedDelExams[e.key.toString()] = ts;
      }
    }
    final rDelExams = remote['deletedExamIds'];
    if (rDelExams is Map) {
      for (final e in rDelExams.entries) {
        final k = e.key.toString();
        final ts = (e.value as num?)?.toInt() ?? 0;
        if (ts > (mergedDelExams[k] ?? 0)) mergedDelExams[k] = ts;
      }
    }
    state['deletedExamIds'] = mergedDelExams;

    // CRDT Last-Write-Wins + Tombstone merge for createdExams (deleted exams NEVER resurrect!)
    final rExams = remote['createdExams'];
    final lExamsRaw = (state['createdExams'] is List) ? (state['createdExams'] as List) : const [];
    final byId = <String, Map<String, dynamic>>{};
    final orderIds = <String>[];

    void ingestExam(dynamic raw) {
      if (raw is! Map) return;
      final m = Map<String, dynamic>.from(raw);
      final id = m['id']?.toString() ?? '';
      if (id.isEmpty) return;
      final exTs = (m['updatedAt'] as num?)?.toInt() ?? 0;
      final delTs = mergedDelExams[id] ?? 0;
      if (delTs > 0 && delTs >= exTs) return; // Tombstoned -> keep deleted!
      final prev = byId[id];
      if (prev == null) {
        byId[id] = m;
        orderIds.add(id);
      } else {
        final prevTs = (prev['updatedAt'] as num?)?.toInt() ?? 0;
        if (exTs > prevTs) {
          byId[id] = m;
        }
      }
    }

    for (final ex in lExamsRaw) {
      ingestExam(ex);
    }
    if (rExams is List) {
      for (final ex in rExams) {
        ingestExam(ex);
      }
    }
    final mergedExams = orderIds.map((id) => byId[id]!).toList();
    state['createdExams'] = mergedExams.length > 20 ? mergedExams.sublist(mergedExams.length - 20) : mergedExams;

    final rTs = (remote['updatedAt'] as num?)?.toInt() ?? 0;
    final lTs = (state['updatedAt'] as num?)?.toInt() ?? 0;
    state['updatedAt'] = rTs > lTs ? rTs : lTs;
  }

  Future<void> saveState({bool bumpTimestamp = true, bool immediate = false}) async {
    if (bumpTimestamp) {
      state['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
    }
    if (immediate) {
      _saveDebounce?.cancel();
      await _prefs.setString(_activeStateKey, jsonEncode(state));
      return;
    }
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 350), () {
      _prefs.setString(_activeStateKey, jsonEncode(state));
    });
  }

  Future<void> flushStateNow() async {
    if (_saveDebounce?.isActive == true) {
      _saveDebounce?.cancel();
      await _prefs.setString(_activeStateKey, jsonEncode(state));
    }
  }

  String getDeviceId() {
    var id = _prefs.getString(_devIdKey);
    if (id == null || id.isEmpty) {
      final r = Random();
      id = 'dev_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}_${r.nextInt(999999).toRadixString(36)}';
      _prefs.setString(_devIdKey, id);
    }
    return id;
  }

  // --- Theme & Concise/Full ---
  String get appLang => _prefs.getString('imp2_app_lang') ?? 'en';
  Future<void> setAppLang(String v) => _prefs.setString('imp2_app_lang', v == 'ar' ? 'ar' : 'en');

  double get textScale => (_prefs.getDouble('imp2_text_scale') ?? 1.05).clamp(0.85, 1.45);
  Future<void> setTextScale(double v) => _prefs.setDouble('imp2_text_scale', v.clamp(0.85, 1.45));

  int get savedThemeIndex => _prefs.getInt(_themeKey) ?? 2;
  Future<void> setSavedThemeIndex(int i) => _prefs.setInt(_themeKey, i);

  bool get isConciseMode => (_prefs.getString(_expModeKey) ?? 'concise') != 'full';
  Future<void> setConciseMode(bool c) => _prefs.setString(_expModeKey, c ? 'concise' : 'full');

  // --- AI Tutor Local Settings ---
  String get aiKey => (_prefs.getString(_aiKeyStore) ?? '').trim();
  Future<void> setAiKey(String k) => k.trim().isEmpty ? _prefs.remove(_aiKeyStore) : _prefs.setString(_aiKeyStore, k.trim());

  String get aiModel {
    const valid = ['auto', 'my_api_key', 'gemini-4-hydrogen', 'gemini-3.8-flash', 'gemini-3.5-flash-lite', 'gemini-3.6-flash', 'gemini-3.1-flash-lite', 'groq:openai/gpt-oss-120b', 'groq:qwen/qwen3.8-27b', 'groq', 'deepseek', 'openrouter/free', 'glm-4.7-flash'];
    final m = _prefs.getString(_aiModelStore) ?? 'auto';
    return valid.contains(m) ? m : 'auto';
  }

  Future<void> setAiModel(String m) => _prefs.setString(_aiModelStore, m);

  String get aiLang {
    final v = _prefs.getString(_aiLangStore);
    return (v == 'ar_en' || v == 'ar_plus') ? v! : 'en';
  }

  Future<void> setAiLang(String v) => _prefs.setString(_aiLangStore, (v == 'ar_en' || v == 'ar_plus') ? v : 'en');

  String get aiPersona => _prefs.getString(_aiPersonaStore) ?? 'board';
  Future<void> setAiPersona(String p) => _prefs.setString(_aiPersonaStore, p);

  double get aiZoom => (_prefs.getDouble(_aiZoomStore) ?? 1.0).clamp(0.80, 1.60);
  Future<void> setAiZoom(double z) => _prefs.setDouble(_aiZoomStore, z.clamp(0.80, 1.60));

  // --- Daily AI Model Usage Counter ---
  String _todayDateStr() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Map<String, int> _readTodayAiUsageCounts({bool persistResetIfNeeded = false}) {
    final today = _todayDateStr();
    final storedDate = _prefs.getString(_aiUsageDateKey);
    if (storedDate != today) {
      if (persistResetIfNeeded) {
        _prefs.setString(_aiUsageDateKey, today);
        _prefs.setString(_aiUsageCountsKey, '{}');
      }
      return <String, int>{};
    }
    final raw = _prefs.getString(_aiUsageCountsKey);
    if (raw == null || raw.isEmpty) return <String, int>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final out = <String, int>{};
        for (final e in decoded.entries) {
          if (e.value is num) {
            out[e.key.toString()] = (e.value as num).toInt();
          }
        }
        return out;
      }
    } catch (_) {}
    return <String, int>{};
  }

  int getAiModelUsageToday(String modelKey) {
    final counts = _readTodayAiUsageCounts(persistResetIfNeeded: true);
    return counts[modelKey] ?? 0;
  }

  Map<String, int> getAllAiModelUsageToday() {
    return _readTodayAiUsageCounts(persistResetIfNeeded: true);
  }

  Future<void> incrementAiModelUsage(String modelKey) async {
    final today = _todayDateStr();
    final storedDate = _prefs.getString(_aiUsageDateKey);
    final counts = storedDate == today ? _readTodayAiUsageCounts() : <String, int>{};
    counts[modelKey] = (counts[modelKey] ?? 0) + 1;
    await _prefs.setString(_aiUsageDateKey, today);
    await _prefs.setString(_aiUsageCountsKey, jsonEncode(counts));
  }

  // --- Aids Telemetry & Difficulty Penalty Points ---
  String _normalizeAidType(String aidType) {
    final lower = aidType.trim().toLowerCase();
    if (lower == 'clue' || lower == 'clues') return 'clues';
    if (lower == 'hint' || lower == 'hints') return 'hints';
    return 'ai';
  }

  Future<void> recordAidUsed(QuestionItem q, String aidType) async {
    final norm = _normalizeAidType(aidType);
    state['aids'] ??= <String, dynamic>{};
    final aids = state['aids'] as Map<String, dynamic>;
    final key = '${q.bankKey}::${q.qId}';
    final cur = aids[key] is Map ? Map<String, dynamic>.from(aids[key] as Map) : <String, dynamic>{};
    final prevClues = cur['clues'] == true;
    final prevHints = cur['hints'] == true;
    final prevAi = cur['ai'] == true;
    final nextClues = prevClues || norm == 'clues';
    final nextHints = prevHints || norm == 'hints';
    final nextAi = prevAi || norm == 'ai';
    if (prevClues == nextClues && prevHints == nextHints && prevAi == nextAi && aids.containsKey(key)) {
      return;
    }
    aids[key] = {'clues': nextClues, 'hints': nextHints, 'ai': nextAi};
    await saveState();
  }

  Map<String, bool> getAidsUsed(String bankKey, String qId) {
    final aids = state['aids'];
    if (aids is Map) {
      final entry = aids['$bankKey::$qId'];
      if (entry is Map) {
        return {
          'clues': entry['clues'] == true,
          'hints': entry['hints'] == true,
          'ai': entry['ai'] == true,
        };
      }
    }
    return const {'clues': false, 'hints': false, 'ai': false};
  }

  bool usedAnyAid(String bankKey, String qId) {
    final a = getAidsUsed(bankKey, qId);
    return (a['clues'] == true) || (a['hints'] == true) || (a['ai'] == true);
  }

  double getAidPoints(String bankKey, String qId) {
    final a = getAidsUsed(bankKey, qId);
    double pts = 0.0;
    if (a['clues'] == true) pts += 1.0;
    if (a['hints'] == true) pts += 1.5;
    if (a['ai'] == true) pts += 2.0;
    return pts;
  }

  // --- Smart 5-Star Difficulty Engine (3 Selectable Modes) ---
  String get coverageMode => (_prefs.getString(_covModeKey) == 'full') ? 'full' : 'core';

  Future<void> setCoverageMode(String mode) async {
    await _prefs.setString(_covModeKey, mode == 'full' ? 'full' : 'core');
  }

  String get difficultyMode {
    const valid = ['personal', 'community', 'smart'];
    final m = _prefs.getString(_difficultyModeKey) ?? 'smart';
    return valid.contains(m) ? m : 'smart';
  }

  Future<void> setDifficultyMode(String mode) async {
    const valid = ['personal', 'community', 'smart'];
    final normalized = valid.contains(mode) ? mode : 'smart';
    await _prefs.setString(_difficultyModeKey, normalized);
  }

  Map<String, dynamic> get communityStats => _communityStatsCache;

  Future<void> setCommunityStats(Map<String, dynamic> stats) async {
    _communityStatsCache = Map<String, dynamic>.from(stats);
    state.remove('communityStats');
    await _prefs.setString(_communityStatsKey, jsonEncode(_communityStatsCache));
  }

  double? _extractCommunityDifficultyScore(QuestionItem q) {
    final stats = communityStats;
    final raw = stats['${q.bankKey}::${q.qId}'] ?? stats[q.qId];
    if (raw == null) return null;
    if (raw is num) {
      return raw.toDouble().clamp(1.0, 5.0);
    }
    if (raw is Map) {
      double? ratingScore;
      final r = raw['avgRating'] ?? raw['rating'] ?? raw['stars'];
      if (r is num && r > 0) {
        ratingScore = r.toDouble().clamp(1.0, 5.0);
      }
      double? accScore;
      final accRaw = raw['accuracy'] ?? raw['correctPct'] ?? raw['correctRate'];
      if (accRaw is num) {
        final acc = accRaw.toDouble() <= 1.0 ? accRaw.toDouble().clamp(0.0, 1.0) : (accRaw.toDouble() / 100.0).clamp(0.0, 1.0);
        accScore = (5.0 - 4.0 * acc).clamp(1.0, 5.0);
      } else {
        final wrRaw = raw['wrongRate'] ?? raw['wrongPct'];
        if (wrRaw is num) {
          final wr = wrRaw.toDouble() <= 1.0 ? wrRaw.toDouble().clamp(0.0, 1.0) : (wrRaw.toDouble() / 100.0).clamp(0.0, 1.0);
          accScore = (1.0 + 4.0 * wr).clamp(1.0, 5.0);
        }
      }
      if (ratingScore != null && accScore != null) {
        return (ratingScore * 0.55 + accScore * 0.45).clamp(1.0, 5.0);
      }
      return ratingScore ?? accScore;
    }
    return null;
  }

  double _complexityBaseline(QuestionItem q) {
    double score = 1.8;
    if (q.stem.length > 600) {
      score += 0.6;
    } else if (q.stem.length > 350) {
      score += 0.3;
    }
    if (q.isMtf) score += 0.55;
    if (q.imgs.isNotEmpty) score += 0.35;
    if (q.options.length >= 6) score += 0.25;
    if (q.smartHints.length >= 2) score += 0.15;
    return score.clamp(1.0, 4.0);
  }

  int getCommunityDifficultyStars(QuestionItem q) {
    final comm = _extractCommunityDifficultyScore(q);
    if (comm != null) return comm.round().clamp(1, 5);
    final wrongCount = getWrongTries(q).length;
    final aidPts = getAidPoints(q.bankKey, q.qId);
    final baseline = _complexityBaseline(q) + (wrongCount * 0.35) + (aidPts * 0.20);
    return baseline.round().clamp(1, 5);
  }

  int getSmartDifficultyStars(QuestionItem q) {
    final wrongTries = getWrongTries(q).length;
    final ans = getAnswer(q);
    final isCurrentlyWrong = ans != null && !q.isOptionCorrect(ans);
    final effectiveWrongs = wrongTries > 0 ? wrongTries : (isCurrentlyWrong ? 1 : 0);
    final aidPts = getAidPoints(q.bankKey, q.qId);
    final personal = getRating(q.qId);
    final comm = _extractCommunityDifficultyScore(q);
    final baseline = comm ?? _complexityBaseline(q);

    final hasUserSignals = effectiveWrongs > 0 || aidPts > 0 || personal > 0 || ans != null;
    if (!hasUserSignals) {
      return baseline.round().clamp(1, 5);
    }

    // Core penalty formula: wrong attempts (+1.2 each) + aid points (clues +1.0, hints +1.5, ai +2.0)
    double signalScore = 1.0 + (effectiveWrongs * 1.2) + aidPts;

    // Subtle question complexity adjustment when user has attempted
    if (q.isMtf) signalScore += 0.25;
    if (q.imgs.isNotEmpty) signalScore += 0.15;
    if (q.stem.length > 550) signalScore += 0.20;

    // Blend with personal rating when rated
    if (personal > 0) {
      if (effectiveWrongs == 0 && aidPts == 0) {
        signalScore = (personal * 0.75) + (baseline * 0.25);
      } else {
        signalScore = (signalScore * 0.65) + (personal * 0.35);
      }
    } else if (comm != null) {
      signalScore = (signalScore * 0.75) + (comm * 0.25);
    } else if (effectiveWrongs == 0 && aidPts == 0 && ans != null) {
      // Answered correctly without aids or misses: light blend with complexity baseline
      signalScore = (1.0 * 0.65) + (baseline * 0.35);
    }

    return signalScore.round().clamp(1, 5);
  }

  int getActiveDifficultyStars(QuestionItem q) {
    switch (difficultyMode) {
      case 'personal':
        return getRating(q.qId);
      case 'community':
        return getCommunityDifficultyStars(q);
      case 'smart':
      default:
        return getSmartDifficultyStars(q);
    }
  }

  // --- Answers, Wrong Tries, Ratings, Notes ---
  int? getAnswerByKeys(String bankKey, String qId) {
    final bankMap = state['answers']?[bankKey];
    if (bankMap is Map && bankMap[qId] is num) {
      return (bankMap[qId] as num).toInt();
    }
    return null;
  }

  List<int> getWrongTriesByKeys(String bankKey, String qId) {
    final bankMap = state['wrongTries']?[bankKey];
    if (bankMap is Map && bankMap[qId] is List) {
      return (bankMap[qId] as List).whereType<num>().map((e) => e.toInt()).toList();
    }
    return const [];
  }

  bool isMetaWrong(QuestionMeta q) {
    if (q.missingAnswer) return false;
    if (getWrongTriesByKeys(q.bankKey, q.qId).isNotEmpty) return true;
    final a = getAnswerByKeys(q.bankKey, q.qId);
    return a != null && !q.isOptionCorrect(a);
  }

  int? getAnswer(QuestionItem q) {
    final bankMap = state['answers']?[q.bankKey];
    if (bankMap is Map && bankMap[q.qId] is num) {
      return (bankMap[q.qId] as num).toInt();
    }
    return null;
  }

  List<int> getWrongTries(QuestionItem q) {
    final bankMap = state['wrongTries']?[q.bankKey];
    if (bankMap is Map && bankMap[q.qId] is List) {
      return (bankMap[q.qId] as List).whereType<num>().map((e) => e.toInt()).toList();
    }
    return const [];
  }

  bool isQuestionWrong(QuestionItem q) {
    if (q.missingAnswer) return false;
    if (getWrongTries(q).isNotEmpty) return true;
    final a = getAnswer(q);
    return a != null && !q.isOptionCorrect(a);
  }

  /// Lightweight Leitner / SM-2 Spaced Repetition scheduling (1d -> 3d -> 7d -> 14d -> 30d).
  void _updateSrs(String bankKey, String qId, {required bool correct}) {
    state['srs'] ??= <String, dynamic>{};
    final srs = state['srs'] as Map<String, dynamic>;
    final key = '$bankKey::$qId';
    final prev = srs[key] is Map ? Map<String, dynamic>.from(srs[key] as Map) : <String, dynamic>{};
    int reps = (prev['reps'] as num?)?.toInt() ?? 0;
    const intervals = [1, 3, 7, 14, 30];
    int days;
    if (correct) {
      days = intervals[reps.clamp(0, intervals.length - 1)];
      reps = (reps + 1).clamp(0, intervals.length);
    } else {
      reps = 0;
      days = 1;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final dueAt = nowMs + days * 86400000;
    srs[key] = {'reps': reps, 'interval': days, 'dueAt': dueAt, 'lastReview': nowMs};
  }

  List<String> getDueSrsQuestionIds() {
    final srs = state['srs'];
    if (srs is! Map) return const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    final due = <(String qId, int dueAt)>[];
    for (final e in srs.entries) {
      if (e.value is Map) {
        final d = ((e.value as Map)['dueAt'] as num?)?.toInt() ?? 0;
        if (d > 0 && d <= now) {
          final parts = e.key.toString().split('::');
          if (parts.length == 2) due.add((parts[1], d));
        }
      }
    }
    due.sort((a, b) => a.$2.compareTo(b.$2));
    return due.map((e) => e.$1).toList();
  }

  Future<void> recordCorrect(QuestionItem q, int idx, {bool clearWrong = false}) async {
    final answers = state['answers'] as Map<String, dynamic>;
    answers[q.bankKey] ??= <String, dynamic>{};
    (answers[q.bankKey] as Map<String, dynamic>)[q.qId] = idx;
    if (clearWrong) {
      (state['wrongTries']?[q.bankKey] as Map?)?.remove(q.qId);
    }
    _updateSrs(q.bankKey, q.qId, correct: true);
    await saveState();
  }

  Future<void> recordWrong(QuestionItem q, int idx) async {
    final wt = state['wrongTries'] as Map<String, dynamic>;
    wt[q.bankKey] ??= <String, dynamic>{};
    final bankMap = wt[q.bankKey] as Map<String, dynamic>;
    final list = (bankMap[q.qId] as List?)?.whereType<num>().map((e) => e.toInt()).toList() ?? <int>[];
    if (!list.contains(idx)) list.add(idx);
    bankMap[q.qId] = list;
    _updateSrs(q.bankKey, q.qId, correct: false);
    await saveState();
  }

  Future<void> resolveWrong(QuestionItem q) async {
    (state['wrongTries']?[q.bankKey] as Map?)?.remove(q.qId);
    await saveState();
  }

  Future<void> resetQuestion(QuestionItem q) async {
    (state['answers']?[q.bankKey] as Map?)?.remove(q.qId);
    (state['wrongTries']?[q.bankKey] as Map?)?.remove(q.qId);
    (state['aids'] as Map?)?.remove('${q.bankKey}::${q.qId}');
    (state['srs'] as Map?)?.remove('${q.bankKey}::${q.qId}');
    await saveState();
  }

  int getRating(String qId) => ((state['ratings']?[qId]?['r']) as num?)?.toInt() ?? 0;

  Future<void> setRating(QuestionItem q, int stars) async {
    final ratings = state['ratings'] as Map<String, dynamic>;
    if (stars <= 0) {
      ratings.remove(q.qId);
    } else {
      ratings[q.qId] = {
        'r': stars,
        'm': q.chapter,
        't': q.topic,
        'b': q.bankKey,
        'bn': q.bankName,
        'p': q.stem.length > 120 ? q.stem.substring(0, 120) : q.stem,
        'ts': DateTime.now().millisecondsSinceEpoch,
      };
    }
    await saveState();
  }

  String getNote(String qId) => (state['notes']?[qId] ?? '').toString();

  List<String> getTags(String qId) {
    final t = state['noteMeta']?[qId]?['tags'];
    return t is List ? t.map((e) => e.toString()).toList() : const [];
  }

  Future<void> setNote(QuestionItem q, String note) => saveNoteAndTags(q, note, getTags(q.qId));

  Future<void> deleteNote(String qId) async {
    final notes = state['notes'] as Map<String, dynamic>;
    final meta = state['noteMeta'] as Map<String, dynamic>;
    final del = (state['deletedNotes'] ??= <String, dynamic>{}) as Map<String, dynamic>;
    notes.remove(qId);
    meta.remove(qId);
    del[qId] = DateTime.now().millisecondsSinceEpoch;
    await saveState();
    await flushStateNow();
  }

  Future<void> saveNoteAndTags(QuestionItem q, String note, List<String> tags) async {
    final notes = state['notes'] as Map<String, dynamic>;
    final meta = state['noteMeta'] as Map<String, dynamic>;
    final del = (state['deletedNotes'] ??= <String, dynamic>{}) as Map<String, dynamic>;
    if (note.trim().isNotEmpty) {
      notes[q.qId] = note;
    } else {
      notes.remove(q.qId);
    }
    if (note.trim().isNotEmpty || tags.isNotEmpty) {
      del.remove(q.qId);
      meta[q.qId] = {
        'm': q.chapter,
        't': q.topic,
        'b': q.bankKey,
        'bn': q.bankName,
        'p': q.stem.length > 120 ? q.stem.substring(0, 120) : q.stem,
        'tags': tags,
        'ts': DateTime.now().millisecondsSinceEpoch,
      };
    } else {
      meta.remove(q.qId);
      del[q.qId] = DateTime.now().millisecondsSinceEpoch;
    }
    await saveState();
  }

  // --- O(1) Cached Status Index for zero-lag filtering across 29,113 questions ---
  int _statusIdxStamp = -1;
  Set<String> _idxAttempted = const {};
  Set<String> _idxWrong = const {};
  Set<String> _idxAided = const {};
  Map<String, int> _idxStarred = const {};
  Set<String> _idxNoted = const {};

  void _ensureStatusIndex() {
    final stamp = (state['updatedAt'] as num?)?.toInt() ?? 0;
    if (_statusIdxStamp == stamp) return;
    _statusIdxStamp = stamp;

    final attempted = <String>{};
    final wrong = <String>{};
    final aided = <String>{};
    final starred = <String, int>{};
    final noted = <String>{};

    final ansMap = state['answers'];
    if (ansMap is Map) {
      for (final b in ansMap.entries) {
        if (b.value is Map) {
          final bk = b.key.toString();
          for (final qk in (b.value as Map).keys) {
            attempted.add('$bk::$qk');
          }
        }
      }
    }
    final wtMap = state['wrongTries'];
    if (wtMap is Map) {
      for (final b in wtMap.entries) {
        if (b.value is Map) {
          final bk = b.key.toString();
          for (final e in (b.value as Map).entries) {
            if (e.value is List && (e.value as List).isNotEmpty) {
              final k = '$bk::${e.key}';
              attempted.add(k);
              wrong.add(k);
            }
          }
        }
      }
    }
    final aidsMap = state['aids'];
    if (aidsMap is Map) {
      for (final e in aidsMap.entries) {
        if (e.value is Map) {
          final m = e.value as Map;
          if (m['clues'] == true || m['hints'] == true || m['ai'] == true) {
            aided.add(e.key.toString());
          }
        }
      }
    }
    final ratingsMap = state['ratings'];
    if (ratingsMap is Map) {
      for (final e in ratingsMap.entries) {
        final v = e.value;
        final r = v is Map ? ((v['r'] as num?)?.toInt() ?? 0) : ((v as num?)?.toInt() ?? 0);
        if (r > 0) starred[e.key.toString()] = r;
      }
    }
    final notesMap = state['notes'];
    if (notesMap is Map) {
      for (final e in notesMap.entries) {
        if (e.value != null && e.value.toString().trim().isNotEmpty) {
          noted.add(e.key.toString());
        }
      }
    }

    _idxAttempted = attempted;
    _idxWrong = wrong;
    _idxAided = aided;
    _idxStarred = starred;
    _idxNoted = noted;
  }

  /// Unified O(1) status filter matching across Exam Setup, Filter Sheet, and Search Sheet.
  bool matchesStatusKeys(String bankKey, String qId, String status, {int starRating = 0}) {
    if (status == 'all') return true;
    _ensureStatusIndex();
    switch (status) {
      case 'unanswered':
        if (_idxAttempted.isEmpty) return true;
        return !_idxAttempted.contains('$bankKey::$qId');
      case 'wrong':
        if (_idxWrong.isEmpty) return false;
        return _idxWrong.contains('$bankKey::$qId');
      case 'used_aids':
        if (_idxAided.isEmpty) return false;
        return _idxAided.contains('$bankKey::$qId');
      case 'starred':
        if (_idxStarred.isEmpty) return false;
        final r = _idxStarred[qId] ?? 0;
        return starRating > 0 ? r == starRating : r > 0;
      case 'notes':
        if (_idxNoted.isEmpty) return false;
        return _idxNoted.contains(qId);
      default:
        return true;
    }
  }

  bool matchesStatusFilter(QuestionMeta q, String status, {int starRating = 0}) {
    if (status == 'all') return true;
    _ensureStatusIndex();
    switch (status) {
      case 'unanswered':
        if (_idxAttempted.isEmpty) return true;
        return !_idxAttempted.contains('${q.bankKey}::${q.qId}');
      case 'wrong':
        if (_idxWrong.isEmpty) return false;
        return _idxWrong.contains('${q.bankKey}::${q.qId}');
      case 'used_aids':
        if (_idxAided.isEmpty) return false;
        return _idxAided.contains('${q.bankKey}::${q.qId}');
      case 'starred':
        if (_idxStarred.isEmpty) return false;
        final r = _idxStarred[q.qId] ?? 0;
        return starRating > 0 ? r == starRating : r > 0;
      case 'notes':
        if (_idxNoted.isEmpty) return false;
        return _idxNoted.contains(q.qId);
      default:
        return true;
    }
  }

  /// All saved exams (both in-progress and completed), newest first.
  List<Map<String, dynamic>> get savedExams {
    final raw = state['createdExams'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList()
        .reversed
        .toList();
  }

  Future<String> upsertSavedExam(Map<String, dynamic> examData) async {
    state['createdExams'] ??= <dynamic>[];
    final now = DateTime.now().millisecondsSinceEpoch;
    final list = state['createdExams'] as List;
    final id = (examData['id']?.toString().isNotEmpty == true)
        ? examData['id'].toString()
        : 'ex_$now';
    final entry = Map<String, dynamic>.from(examData)
      ..['id'] = id
      ..['updatedAt'] = now;
    if (state['deletedExamIds'] is Map) {
      (state['deletedExamIds'] as Map).remove(id);
    }
    final idx = list.indexWhere((e) => e is Map && e['id']?.toString() == id);
    if (idx >= 0) {
      final merged = Map<String, dynamic>.from(list[idx] as Map)..addAll(entry);
      list[idx] = merged;
    } else {
      list.add(entry);
    }
    if (list.length > 20) {
      state['createdExams'] = list.sublist(list.length - 20);
    }
    await saveState();
    return id;
  }

  Future<void> deleteSavedExam(String id) async {
    final raw = state['createdExams'];
    if (raw is List) {
      state['createdExams'] = raw.where((e) => !(e is Map && e['id']?.toString() == id)).toList();
    }
    final delMap = (state['deletedExamIds'] is Map)
        ? Map<String, dynamic>.from(state['deletedExamIds'] as Map)
        : <String, dynamic>{};
    delMap[id] = DateTime.now().millisecondsSinceEpoch;
    // Keep at most 120 recent tombstones
    if (delMap.length > 120) {
      final sorted = delMap.entries.toList()
        ..sort((a, b) => ((b.value as num?)?.toInt() ?? 0).compareTo(((a.value as num?)?.toInt() ?? 0)));
      state['deletedExamIds'] = Map<String, dynamic>.fromEntries(sorted.take(120));
    } else {
      state['deletedExamIds'] = delMap;
    }
    await saveState(immediate: true);
  }

  Future<void> renameSavedExam(String id, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    final raw = state['createdExams'];
    if (raw is! List) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    bool changed = false;
    for (final item in raw) {
      if (item is Map && item['id']?.toString() == id) {
        item['title'] = trimmed.length > 90 ? trimmed.substring(0, 90) : trimmed;
        item['updatedAt'] = now;
        changed = true;
      }
    }
    if (changed) await saveState(immediate: true);
  }

  // --- Completed Exams History ---
  List<Map<String, dynamic>> get completedExams {
    final raw = state['createdExams'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((e) => e['lastScore'] is num)
        .toList();
  }

  Future<void> saveCompletedExam({
    required String title,
    required String mode,
    required int mins,
    required int scorePct,
    required int totalQs,
    List<Map<String, String>>? qRefs,
  }) async {
    state['createdExams'] ??= <dynamic>[];
    final list = state['createdExams'] as List;
    list.add({
      'id': 'ex_${DateTime.now().millisecondsSinceEpoch}',
      'title': title,
      'date': DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' '),
      'mins': mins,
      'mode': mode,
      'completed': true,
      'lastScore': scorePct,
      'totalQs': totalQs,
      if (qRefs != null && qRefs.isNotEmpty) 'qRefs': qRefs,
    });
    if (list.length > 20) {
      state['createdExams'] = list.sublist(list.length - 20);
    }
    await saveState();
  }

  // --- Professional Backup & Granular Reset ---
  Map<String, int> getProgressSummaryStats() {
    int answered = 0;
    final ans = state['answers'];
    if (ans is Map) {
      for (final bm in ans.values) {
        if (bm is Map) answered += bm.length;
      }
    }

    int wrong = 0;
    final wt = state['wrongTries'];
    if (wt is Map) {
      for (final bm in wt.values) {
        if (bm is Map) {
          for (final v in bm.values) {
            if (v is List && v.isNotEmpty) wrong++;
          }
        }
      }
    }

    int notesCount = 0;
    final notes = state['notes'];
    if (notes is Map) {
      for (final v in notes.values) {
        if (v.toString().trim().isNotEmpty) notesCount++;
      }
    }

    int ratingsCount = 0;
    final ratings = state['ratings'];
    if (ratings is Map) {
      for (final v in ratings.values) {
        final r = v is Map ? v['r'] : v;
        if (r is num && r > 0) ratingsCount++;
      }
    }

    int aidedCount = 0;
    final aids = state['aids'];
    if (aids is Map) {
      for (final v in aids.values) {
        if (v is Map && (v['clues'] == true || v['hints'] == true || v['ai'] == true)) {
          aidedCount++;
        }
      }
    }

    return {
      'answered': answered,
      'wrong': wrong,
      'notes': notesCount,
      'ratings': ratingsCount,
      'exams': completedExams.length,
      'aided': aidedCount,
    };
  }

  String exportFullBackupJson() {
    final payload = <String, dynamic>{
      'app': 'MedBoard IM',
      'appVersion': appVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'version': 1,
      'stats': getProgressSummaryStats(),
      'state': state,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<String?> importBackupJson(String rawJson, {required bool merge}) async {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      return 'Backup JSON is empty.';
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (e) {
      return 'Invalid JSON format: $e';
    }
    if (decoded is! Map) {
      return 'Backup JSON must be a JSON object.';
    }

    Map<String, dynamic> targetState;
    if (decoded['state'] is Map) {
      targetState = Map<String, dynamic>.from(decoded['state'] as Map);
    } else {
      targetState = Map<String, dynamic>.from(decoded);
    }

    if (targetState['version'] != 1) {
      return 'Unsupported or missing backup schema version (expected version == 1).';
    }

    if (merge) {
      mergeCloudState(targetState);
    } else {
      final fresh = _emptyState();
      fresh['answers'] = targetState['answers'] is Map ? Map<String, dynamic>.from(targetState['answers'] as Map) : <String, dynamic>{};
      fresh['wrongTries'] = targetState['wrongTries'] is Map ? Map<String, dynamic>.from(targetState['wrongTries'] as Map) : <String, dynamic>{};
      fresh['ratings'] = targetState['ratings'] is Map ? Map<String, dynamic>.from(targetState['ratings'] as Map) : <String, dynamic>{};
      fresh['notes'] = targetState['notes'] is Map ? Map<String, dynamic>.from(targetState['notes'] as Map) : <String, dynamic>{};
      fresh['noteMeta'] = targetState['noteMeta'] is Map ? Map<String, dynamic>.from(targetState['noteMeta'] as Map) : <String, dynamic>{};
      fresh['createdExams'] = targetState['createdExams'] is List ? List<dynamic>.from(targetState['createdExams'] as List) : <dynamic>[];
      fresh['srs'] = targetState['srs'] is Map ? Map<String, dynamic>.from(targetState['srs'] as Map) : <String, dynamic>{};
      fresh['aids'] = targetState['aids'] is Map ? Map<String, dynamic>.from(targetState['aids'] as Map) : <String, dynamic>{};
      fresh['communityStats'] = targetState['communityStats'] is Map ? Map<String, dynamic>.from(targetState['communityStats'] as Map) : <String, dynamic>{};
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      fresh['updatedAt'] = nowMs;
      fresh['resetAt'] = nowMs;
      state = fresh;
    }

    await saveState();
    return null;
  }

  int _resetQuestionsForBanks(List<String> bankKeys, Set<String> qIdSet) {
    if (qIdSet.isEmpty) return 0;
    final affected = <String>{};
    final ans = state['answers'];
    final wt = state['wrongTries'];
    final srs = state['srs'];
    final aids = state['aids'];

    final targetBanks = bankKeys.isNotEmpty
        ? bankKeys.toSet()
        : <String>{
            if (ans is Map) ...ans.keys.map((e) => e.toString()),
            if (wt is Map) ...wt.keys.map((e) => e.toString()),
          };

    for (final bk in targetBanks) {
      if (ans is Map && ans[bk] is Map) {
        final bm = ans[bk] as Map;
        for (final qid in qIdSet) {
          if (bm.containsKey(qid)) {
            bm.remove(qid);
            affected.add('$bk::$qid');
          }
        }
      }
      if (wt is Map && wt[bk] is Map) {
        final bm = wt[bk] as Map;
        for (final qid in qIdSet) {
          if (bm.containsKey(qid)) {
            bm.remove(qid);
            affected.add('$bk::$qid');
          }
        }
      }
      if (srs is Map) {
        for (final qid in qIdSet) {
          final k = '$bk::$qid';
          if (srs.containsKey(k)) {
            srs.remove(k);
            affected.add(k);
          }
        }
      }
      if (aids is Map) {
        for (final qid in qIdSet) {
          final k = '$bk::$qid';
          if (aids.containsKey(k)) {
            aids.remove(k);
            affected.add(k);
          }
        }
      }
    }

    // If bankKeys was empty, also catch any srs/aids entries whose qId matches
    if (bankKeys.isEmpty) {
      if (srs is Map) {
        final toDrop = srs.keys.where((k) {
          final parts = k.toString().split('::');
          return parts.length == 2 && qIdSet.contains(parts[1]);
        }).toList();
        for (final k in toDrop) {
          srs.remove(k);
          affected.add(k.toString());
        }
      }
      if (aids is Map) {
        final toDrop = aids.keys.where((k) {
          final parts = k.toString().split('::');
          return parts.length == 2 && qIdSet.contains(parts[1]);
        }).toList();
        for (final k in toDrop) {
          aids.remove(k);
          affected.add(k.toString());
        }
      }
    }

    return affected.length;
  }

  Future<int> resetTopic(List<String> bankKeys, List<String> qIds) async {
    final count = _resetQuestionsForBanks(bankKeys, qIds.toSet());
    if (count > 0) {
      state['resetAt'] = DateTime.now().millisecondsSinceEpoch;
      await saveState(immediate: true);
    }
    return count;
  }

  Future<int> resetChapter(List<String> bankKeys, List<String> qIds) async {
    final count = _resetQuestionsForBanks(bankKeys, qIds.toSet());
    if (count > 0) {
      state['resetAt'] = DateTime.now().millisecondsSinceEpoch;
      await saveState(immediate: true);
    }
    return count;
  }

  Future<int> resetBanks(List<String> bankKeys) async {
    final affected = <String>{};
    final ans = state['answers'];
    final wt = state['wrongTries'];
    final srs = state['srs'];
    final aids = state['aids'];

    final targetBanks = bankKeys.isNotEmpty
        ? bankKeys.toSet()
        : <String>{
            if (ans is Map) ...ans.keys.map((e) => e.toString()),
            if (wt is Map) ...wt.keys.map((e) => e.toString()),
          };

    for (final bk in targetBanks) {
      if (ans is Map && ans[bk] is Map) {
        for (final qid in (ans[bk] as Map).keys) {
          affected.add('$bk::$qid');
        }
        ans.remove(bk);
      }
      if (wt is Map && wt[bk] is Map) {
        for (final qid in (wt[bk] as Map).keys) {
          affected.add('$bk::$qid');
        }
        wt.remove(bk);
      }
    }

    if (srs is Map) {
      final toDrop = srs.keys.where((k) {
        if (bankKeys.isEmpty) return true;
        final parts = k.toString().split('::');
        return parts.length == 2 && targetBanks.contains(parts[0]);
      }).toList();
      for (final k in toDrop) {
        srs.remove(k);
        affected.add(k.toString());
      }
    }

    if (aids is Map) {
      final toDrop = aids.keys.where((k) {
        if (bankKeys.isEmpty) return true;
        final parts = k.toString().split('::');
        return parts.length == 2 && targetBanks.contains(parts[0]);
      }).toList();
      for (final k in toDrop) {
        aids.remove(k);
        affected.add(k.toString());
      }
    }

    if (affected.isNotEmpty) {
      state['resetAt'] = DateTime.now().millisecondsSinceEpoch;
      await saveState(immediate: true);
    }
    return affected.length;
  }

  Future<void> resetAllProgress() async {
    state = _emptyState();
    state['resetAt'] = DateTime.now().millisecondsSinceEpoch;
    await saveState(immediate: true);
  }

  // --- 20-Question Free Trial Gate ---
  Set<String> getTrialSet() {
    final list = _prefs.getStringList(_trialKey) ?? <String>[];
    return list.toSet();
  }

  int get trialCount => getTrialSet().length;

  bool get isTrialLocked {
    if (session != null || !config.trialEnabled) return false;
    if (config.trialLimit <= 0) return true;
    return trialHardLocked && trialCount >= config.trialLimit;
  }

  Future<bool> recordTrialQuestion(QuestionItem q) async {
    if (session != null || !config.trialEnabled) {
      trialHardLocked = false;
      return false;
    }
    if (config.trialLimit <= 0) {
      trialHardLocked = true;
      return true;
    }
    final key = '${q.bankKey}::${q.qId}';
    final set = getTrialSet();
    if (set.contains(key)) return false;
    if (set.length >= config.trialLimit) {
      trialHardLocked = true;
      return true;
    }
    set.add(key);
    await _prefs.setStringList(_trialKey, set.toList());
    return false;
  }

  /// Schedules a short-interval (1-day) FSRS review for a question answered correctly by guessing,
  /// without altering the user's accuracy score.
  Future<void> markLuckyGuess(QuestionItem q) async {
    final srs = (state['srs'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    state['srs'] = srs;
    final key = '${q.bankKey}::${q.qId}';
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    srs[key] = {
      'reps': 1,
      'interval': 1,
      'dueAt': nowMs + 86400000,
      'lastReview': nowMs,
    };
    state['updatedAt'] = nowMs;
    await save();
  }
}
