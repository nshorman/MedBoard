import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../data/db_service.dart';
import 'firebase_service.dart';
import 'progress_service.dart';

class RankEntry {
  final String uid;
  final String displayName;
  final String mode;
  final bool optIn;
  final String examTrack; // 'p1' | 'p2'
  final String weekKey;
  final String monthKey;
  final int uniqueAns;
  final int specs;
  final int correctAll;
  final int correctMonth;
  final int correctWeek;
  final double pred;
  final double ci;
  final double rankScore;
  final int monthUniqueAns;
  final double predMonth;
  final double ciMonth;
  final double rankScoreMonth;

  const RankEntry({
    required this.uid,
    required this.displayName,
    required this.mode,
    required this.optIn,
    required this.examTrack,
    required this.weekKey,
    required this.monthKey,
    required this.uniqueAns,
    required this.specs,
    required this.correctAll,
    required this.correctMonth,
    required this.correctWeek,
    required this.pred,
    required this.ci,
    required this.rankScore,
    required this.monthUniqueAns,
    required this.predMonth,
    required this.ciMonth,
    required this.rankScoreMonth,
  });

  double predFor(String scorePeriod, String moNow) =>
      scorePeriod == 'month' ? (monthKey == moNow ? predMonth : 0.0) : pred;
  double ciFor(String scorePeriod, String moNow) =>
      scorePeriod == 'month' ? (monthKey == moNow ? ciMonth : 0.0) : ci;
  double rankScoreFor(String scorePeriod, String moNow) =>
      scorePeriod == 'month' ? (monthKey == moNow ? rankScoreMonth : -1.0) : rankScore;
  int correctFor(String period, String wkNow, String moNow) {
    if (period == 'week') return weekKey == wkNow ? correctWeek : 0;
    if (period == 'month') return monthKey == moNow ? correctMonth : 0;
    return correctAll;
  }

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'displayName': displayName,
        'mode': mode,
        'optIn': optIn,
        'examTrack': examTrack,
        'weekKey': weekKey,
        'monthKey': monthKey,
        'uniqueAns': uniqueAns,
        'specs': specs,
        'correctAll': correctAll,
        'correctMonth': correctMonth,
        'correctWeek': correctWeek,
        'pred': pred,
        'ci': ci,
        'rankScore': rankScore,
        'monthUniqueAns': monthUniqueAns,
        'predMonth': predMonth,
        'ciMonth': ciMonth,
        'rankScoreMonth': rankScoreMonth,
      };

  factory RankEntry.fromJson(Map<String, dynamic> m) => RankEntry(
        uid: (m['uid'] ?? '').toString(),
        displayName: (m['displayName'] ?? 'Dr. Peer').toString(),
        mode: (m['mode'] ?? 'anonymous').toString(),
        optIn: m['optIn'] == true,
        examTrack: (m['examTrack'] ?? 'p2').toString(),
        weekKey: (m['weekKey'] ?? '').toString(),
        monthKey: (m['monthKey'] ?? '').toString(),
        uniqueAns: (m['uniqueAns'] as num? ?? 0).toInt(),
        specs: (m['specs'] as num? ?? 0).toInt(),
        correctAll: (m['correctAll'] as num? ?? 0).toInt(),
        correctMonth: (m['correctMonth'] as num? ?? 0).toInt(),
        correctWeek: (m['correctWeek'] as num? ?? 0).toInt(),
        pred: (m['pred'] as num? ?? 0).toDouble(),
        ci: (m['ci'] as num? ?? 0).toDouble(),
        rankScore: (m['rankScore'] as num? ?? -1).toDouble(),
        monthUniqueAns: (m['monthUniqueAns'] as num? ?? 0).toInt(),
        predMonth: (m['predMonth'] as num? ?? 0).toDouble(),
        ciMonth: (m['ciMonth'] as num? ?? 0).toDouble(),
        rankScoreMonth: (m['rankScoreMonth'] as num? ?? -1).toDouble(),
      );
}

class RankFetchResult {
  final List<RankEntry> rows;
  final String? error;
  const RankFetchResult(this.rows, [this.error]);
}

class RankService {
  static final RankService instance = RankService._();
  RankService._();

  static const String _projectId = 'imp2-5bd05';
  static const String _prefsKey = 'imp2_rank_prefs_v2';
  static const String _logKey = 'imp2_rank_log_v1';
  static const String _cacheKey = 'imp2_rank_cache_v2';
  static const String _lastRankKey = 'imp2_last_rank_num';

  // Defaults: Anonymous, Part 2 Exam, Correct Solved, All-Time!
  String mode = 'anonymous';
  String alias = '';
  String examTrack = 'p2'; // user's chosen exam ('p1' | 'p2')
  String viewTrack = 'p2'; // which leaderboard is being viewed ('p1' | 'p2')
  String sort = 'correct'; // 'correct' | 'score'
  String period = 'all'; // 'week' | 'month' | 'all'
  String scorePeriod = 'all'; // 'month' | 'all'
  int cachedRankNum = 0;

  bool _loaded = false;
  DateTime _lastQuestionRenderedAt = DateTime.now();
  int _syncCounter = 0;
  DateTime? _memCacheTs;
  List<RankEntry> _memCacheRows = const [];

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_prefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        final md = (m['mode'] ?? 'anonymous').toString();
        mode = ['anonymous', 'visible', 'private'].contains(md) ? md : 'anonymous';
        alias = (m['alias'] ?? '').toString().trim();
        final et = (m['examTrack'] ?? 'p2').toString();
        examTrack = (et == 'p1' || et == 'p2') ? et : 'p2';
        final vt = (m['viewTrack'] ?? examTrack).toString();
        viewTrack = (vt == 'p1' || vt == 'p2') ? vt : examTrack;
        final sr = (m['sort'] ?? 'correct').toString();
        sort = (sr == 'score' || sr == 'correct') ? sr : 'correct';
        final pr = (m['period'] ?? 'all').toString();
        period = ['week', 'month', 'all'].contains(pr) ? pr : 'all';
        final sp2 = (m['scorePeriod'] ?? 'all').toString();
        scorePeriod = (sp2 == 'month' || sp2 == 'all') ? sp2 : 'all';
      } catch (_) {}
    }
    cachedRankNum = sp.getInt(_lastRankKey) ?? 0;
    _loaded = true;
  }

  Future<void> savePrefs() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _prefsKey,
      jsonEncode({
        'mode': mode,
        'alias': alias.trim().substring(0, min(30, alias.trim().length)),
        'examTrack': examTrack,
        'viewTrack': viewTrack,
        'sort': sort,
        'period': period,
        'scorePeriod': scorePeriod,
      }),
    );
  }

  Future<void> setCachedRankNum(int num) async {
    cachedRankNum = num;
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_lastRankKey, num);
  }

  void markQuestionRendered() {
    _lastQuestionRenderedAt = DateTime.now();
  }

  static String isoWeekKey([DateTime? dt]) {
    final d = (dt ?? DateTime.now()).toUtc();
    final thu = d.add(Duration(days: 4 - d.weekday));
    final firstJan = DateTime.utc(thu.year, 1, 1);
    final wk = (((thu.difference(firstJan).inDays) / 7).floor()) + 1;
    return '${thu.year}-W${wk.toString().padLeft(2, '0')}';
  }

  static String monthKey([DateTime? dt]) {
    final d = (dt ?? DateTime.now()).toUtc();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}';
  }

  static String peerCodeForSeed(String seed) {
    int h = 2166136261.toSigned(32);
    for (final c in seed.codeUnits) {
      h = (h ^ c).toSigned(32);
      h = (h * 16777619).toSigned(32);
    }
    return 'Dr. Peer #${1000 + (h.abs() % 9000)}';
  }

  String get anonDisplayName {
    final sess = ProgressService.instance.session;
    return peerCodeForSeed(sess?.uid ?? sess?.username ?? 'medboard');
  }

  String get displayName {
    if (mode == 'visible') {
      final a = alias.trim();
      if (a.length >= 2) return a.length > 30 ? a.substring(0, 30) : a;
      final u = ProgressService.instance.session?.username;
      if (u != null && u.isNotEmpty) return 'Dr. ${u.length > 22 ? u.substring(0, 22) : u}';
    }
    return anonDisplayName;
  }

  Future<void> recordAnswer(String bankKey, String qId, bool isRight) async {
    if (DateTime.now().difference(_lastQuestionRenderedAt).inMilliseconds < 6000) return;
    final sp = await SharedPreferences.getInstance();
    Map<String, dynamic> log = {};
    try {
      final raw = sp.getString(_logKey);
      if (raw != null && raw.isNotEmpty) log = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {}
    final k = '$bankKey::$qId';
    if (!log.containsKey(k)) {
      log[k] = {
        'ts': DateTime.now().millisecondsSinceEpoch,
        'wk': isoWeekKey(),
        'mo': monthKey(),
        'r': isRight ? 1 : 0,
      };
      await sp.setString(_logKey, jsonEncode(log));
    }
    _syncCounter++;
    if (_syncCounter >= 5) {
      _syncCounter = 0;
      syncMyRankToCloud();
    }
  }

  Future<RankEntry> computeMyEntry() async {
    await ensureLoaded();
    final ps = ProgressService.instance;
    final uid = ps.session?.uid ?? 'local';
    final wkNow = isoWeekKey();
    final moNow = monthKey();

    Map<String, dynamic> log = {};
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_logKey);
      if (raw != null && raw.isNotEmpty) log = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {}

    final metas = await DbService.instance.getQuestionMetas();
    int uAns = 0, rawC = 0, allC = 0, moC = 0, wkC = 0, moU = 0, moRawC = 0;
    final specs = <String>{};

    for (final q in metas) {
      if (q.missingAnswer) continue;
      final a = ps.getAnswerByKeys(q.bankKey, q.qId);
      final wt = ps.getWrongTriesByKeys(q.bankKey, q.qId).isNotEmpty;
      if (a == null && !wt) continue;
      uAns++;
      specs.add(q.chapter);
      final firstRight = !wt && a != null && q.isOptionCorrect(a);
      if (firstRight) {
        rawC++;
        allC++;
      }
      final lg = log['${q.bankKey}::${q.qId}'] as Map<String, dynamic>?;
      if (lg != null) {
        if (lg['mo'] == moNow) {
          moU++;
          if (lg['r'] == 1) {
            moRawC++;
            moC++;
          }
        }
        if (lg['wk'] == wkNow && lg['r'] == 1) wkC++;
      }
    }

    final cAll = min(allC, uAns);
    final cMo = min(moC, cAll);
    final cWk = min(wkC, cAll);
    final mU = min(moU, uAns);

    (double pred, double ci, double rScore) calc(int n, int c, int minN, int minSp, int sp) {
      if (n <= 0) return (0.0, 0.0, -1.0);
      final pHat = (c + 13.5) / (n + 25.0);
      final pred = (pHat * 1000.0).round() / 10.0;
      final se = sqrt(pHat * (1.0 - pHat) / (n + 25.0)) * 100.0;
      final ci = (max(1.8, 1.64 * se) * 10.0).round() / 10.0;
      final eligible = n >= minN && sp >= minSp;
      final rScore = eligible ? (max(0.0, pred - ci) * 10.0).round() / 10.0 : -1.0;
      return (pred, ci, rScore);
    }

    final allR = calc(uAns, rawC, 100, 5, specs.length);
    final moR = calc(mU, moRawC, 30, 1, specs.length);

    return RankEntry(
      uid: uid,
      displayName: mode == 'private' ? 'Private' : displayName,
      mode: mode,
      optIn: mode != 'private',
      examTrack: examTrack,
      weekKey: wkNow,
      monthKey: moNow,
      uniqueAns: uAns,
      specs: specs.length,
      correctAll: cAll,
      correctMonth: cMo,
      correctWeek: cWk,
      pred: allR.$1,
      ci: allR.$2,
      rankScore: allR.$3,
      monthUniqueAns: mU,
      predMonth: moR.$1,
      ciMonth: moR.$2,
      rankScoreMonth: moR.$3,
    );
  }

  static Map<String, dynamic> _fsVal(dynamic v) {
    if (v is bool) return {'booleanValue': v};
    if (v is int) return {'integerValue': '$v'};
    if (v is double) return {'doubleValue': v};
    return {'stringValue': v.toString()};
  }

  static RankEntry _fromFsFields(String uid, Map<String, dynamic> f) {
    String s(String k, String def) => (f[k]?['stringValue'] ?? def).toString();
    bool b(String k, bool def) => f[k]?['booleanValue'] is bool ? f[k]['booleanValue'] as bool : def;
    int i(String k, int def) {
      final m = f[k];
      if (m == null) return def;
      if (m['integerValue'] != null) return int.tryParse(m['integerValue'].toString()) ?? def;
      if (m['doubleValue'] != null) return (m['doubleValue'] as num).toInt();
      return def;
    }
    double d(String k, double def) {
      final m = f[k];
      if (m == null) return def;
      if (m['doubleValue'] != null) return (m['doubleValue'] as num).toDouble();
      if (m['integerValue'] != null) return double.tryParse(m['integerValue'].toString()) ?? def;
      return def;
    }

    final hasU = f.containsKey('uniqueAns');
    final uAns = hasU ? i('uniqueAns', 0) : (i('p1UniqueAns', 0) + i('p2UniqueAns', 0));
    final cAll = hasU ? i('correctAll', 0) : (i('p1CorrectAll', 0) + i('p2CorrectAll', 0));
    final cMo = hasU ? i('correctMonth', 0) : (i('p1CorrectMonth', 0) + i('p2CorrectMonth', 0));
    final cWk = hasU ? i('correctWeek', 0) : (i('p1CorrectWeek', 0) + i('p2CorrectWeek', 0));
    final pred = hasU ? d('pred', 0) : (d('p2Pred', 0) > 0 ? d('p2Pred', 0) : d('p1Pred', 0));
    final ci = hasU ? d('ci', 0) : (d('p2Ci', 0) > 0 ? d('p2Ci', 0) : d('p1Ci', 0));
    final rSc = hasU ? d('rankScore', -1) : (d('p2RankScore', -1) >= 0 ? d('p2RankScore', -1) : d('p1RankScore', -1));

    return RankEntry(
      uid: uid,
      displayName: s('displayName', 'Dr. Peer'),
      mode: s('mode', 'anonymous'),
      optIn: b('optIn', false),
      examTrack: s('examTrack', 'p2'),
      weekKey: s('weekKey', ''),
      monthKey: s('monthKey', ''),
      uniqueAns: uAns,
      specs: hasU ? i('specs', 0) : max(i('p1Specs', 0), i('p2Specs', 0)),
      correctAll: cAll,
      correctMonth: cMo,
      correctWeek: cWk,
      pred: pred,
      ci: ci,
      rankScore: rSc,
      monthUniqueAns: i('monthUniqueAns', 0),
      predMonth: d('predMonth', 0),
      ciMonth: d('ciMonth', 0),
      rankScoreMonth: d('rankScoreMonth', -1),
    );
  }

  String? lastSyncError;

  Future<bool> syncMyRankToCloud() async {
    lastSyncError = null;
    try {
      final fresh = await FirebaseService.instance.ensureFreshToken();
      if (fresh == null || fresh.uid.isEmpty || fresh.idToken.isEmpty) {
        lastSyncError = 'Please sign in to sync your Rank.';
        return false;
      }
      final me = await computeMyEntry();
      var dn = me.displayName.trim();
      if (dn.length > 30) dn = dn.substring(0, 30);
      if (dn.length < 2) dn = 'Dr. Peer';
      final uAns = me.uniqueAns.clamp(0, 35000);
      final spCnt = me.specs.clamp(0, 18);
      final cAll = me.correctAll.clamp(0, uAns);
      final cMo = me.correctMonth.clamp(0, cAll);
      final cWk = me.correctWeek.clamp(0, cAll);
      final mU = me.monthUniqueAns.clamp(0, uAns);
      final rSc = (uAns >= 100 && spCnt >= 5 && me.rankScore >= 0) ? me.rankScore.clamp(0.0, 100.0) : -1.0;
      final rScMo = (mU >= 30 && me.rankScoreMonth >= 0) ? me.rankScoreMonth.clamp(0.0, 100.0) : -1.0;

      final uri = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/leaderboard/${fresh.uid}',
      );
      final body = jsonEncode({
        'fields': {
          'displayName': _fsVal(dn),
          'mode': _fsVal(['anonymous', 'visible', 'private'].contains(me.mode) ? me.mode : 'anonymous'),
          'optIn': _fsVal(me.optIn),
          'examTrack': _fsVal(me.examTrack == 'p1' ? 'p1' : 'p2'),
          'weekKey': _fsVal(me.weekKey),
          'monthKey': _fsVal(me.monthKey),
          'uniqueAns': _fsVal(uAns),
          'specs': _fsVal(spCnt),
          'correctAll': _fsVal(cAll),
          'correctMonth': _fsVal(cMo),
          'correctWeek': _fsVal(cWk),
          'pred': _fsVal(me.pred.clamp(0.0, 100.0)),
          'ci': _fsVal(me.ci.clamp(0.0, 50.0)),
          'rankScore': _fsVal(rSc),
          'monthUniqueAns': _fsVal(mU),
          'predMonth': _fsVal(me.predMonth.clamp(0.0, 100.0)),
          'ciMonth': _fsVal(me.ciMonth.clamp(0.0, 50.0)),
          'rankScoreMonth': _fsVal(rScMo),
          'updatedAt': _fsVal(DateTime.now().millisecondsSinceEpoch),
        },
      });
      final resp = await http
          .patch(uri, headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${fresh.idToken}'}, body: body)
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        _memCacheTs = null;
        return true;
      }
      lastSyncError = 'HTTP ${resp.statusCode}';
      return false;
    } catch (e) {
      lastSyncError = '$e';
      return false;
    }
  }

  DateTime? _lastAutoBackfillAt;

  Future<bool> autoBackfillIfAdmin() async {
    if (!FirebaseService.instance.isAdmin) return false;
    final now = DateTime.now();
    if (_lastAutoBackfillAt != null && now.difference(_lastAutoBackfillAt!).inMinutes < 10) {
      return false;
    }
    _lastAutoBackfillAt = now;
    final res = await adminBackfillLegacyUsers();
    return res.contains("Seeded") && !res.contains("Seeded 0");
  }

  Future<String> adminBackfillLegacyUsers() async {
    try {
      final fresh = await FirebaseService.instance.ensureFreshToken();
      if (fresh == null || fresh.idToken.isEmpty) return 'Not signed in';
      final headers = {'Content-Type': 'application/json', 'Authorization': 'Bearer ${fresh.idToken}'};
      const base = 'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents';
      const mask = 'mask.fieldPaths=username&mask.fieldPaths=answeredCount&mask.fieldPaths=correctCount&mask.fieldPaths=wrongCount&mask.fieldPaths=active';

      final docs = <dynamic>[];
      String pt = '';
      for (int pg = 0; pg < 10; pg++) {
        final u = pt.isEmpty ? '$base/users?pageSize=200&$mask' : '$base/users?pageSize=200&$mask&pageToken=${Uri.encodeComponent(pt)}';
        final rU = await http.get(Uri.parse(u), headers: headers).timeout(const Duration(seconds: 15));
        if (rU.statusCode != 200) return 'Admin read failed (HTTP ${rU.statusCode})';
        final dU = jsonDecode(rU.body) as Map<String, dynamic>;
        docs.addAll((dU['documents'] as List?) ?? const []);
        pt = (dU['nextPageToken'] ?? '').toString();
        if (pt.isEmpty) break;
      }

      final existing = <String>{};
      pt = '';
      for (int pg = 0; pg < 10; pg++) {
        final l = pt.isEmpty ? '$base/leaderboard?pageSize=200&mask.fieldPaths=optIn' : '$base/leaderboard?pageSize=200&mask.fieldPaths=optIn&pageToken=${Uri.encodeComponent(pt)}';
        final rL = await http.get(Uri.parse(l), headers: headers).timeout(const Duration(seconds: 15));
        if (rL.statusCode != 200) break;
        final dL = jsonDecode(rL.body) as Map<String, dynamic>;
        for (final x in ((dL['documents'] as List?) ?? const [])) {
          existing.add(x['name'].toString().split('/').last);
        }
        pt = (dL['nextPageToken'] ?? '').toString();
        if (pt.isEmpty) break;
      }

      int seeded = 0, skipped = 0;
      final wkNow = isoWeekKey(), moNow = monthKey();
      for (final doc in docs) {
        final uid = doc['name'].toString().split('/').last;
        if (existing.contains(uid)) {
          skipped++;
          continue;
        }
        final f = (doc['fields'] as Map<String, dynamic>?) ?? const {};
        final uAns = (int.tryParse(f['answeredCount']?['integerValue']?.toString() ?? '0') ?? 0).clamp(0, 35000);
        if (uAns <= 0) {
          skipped++;
          continue;
        }
        final rawC = int.tryParse(f['correctCount']?['integerValue']?.toString() ?? '0') ?? 0;
        final rawW = int.tryParse(f['wrongCount']?['integerValue']?.toString() ?? '0') ?? 0;
        final cAll = (rawC > 0 ? rawC : (rawW > 0 ? max(0, uAns - rawW) : (uAns * 0.65).round())).clamp(0, uAns);
        final spCnt = (uAns >= 100 ? 6 : min(5, (uAns / 15).ceil())).clamp(0, 18);
        final pHat = (cAll + 13.5) / (uAns + 25.0);
        final pred = (pHat * 1000.0).round() / 10.0;
        final ci = (max(1.8, 1.64 * sqrt(pHat * (1.0 - pHat) / (uAns + 25.0)) * 100.0) * 10.0).round() / 10.0;
        final rScore = (uAns >= 100 && spCnt >= 5) ? (max(0.0, pred - ci) * 10.0).round() / 10.0 : -1.0;
        final body = jsonEncode({
          'fields': {
            'displayName': _fsVal(peerCodeForSeed(uid)),
            'mode': _fsVal('anonymous'),
            'optIn': _fsVal(true),
            'examTrack': _fsVal('p2'),
            'weekKey': _fsVal(wkNow),
            'monthKey': _fsVal(moNow),
            'uniqueAns': _fsVal(uAns),
            'specs': _fsVal(spCnt),
            'correctAll': _fsVal(cAll),
            'correctMonth': _fsVal(0),
            'correctWeek': _fsVal(0),
            'pred': _fsVal(pred),
            'ci': _fsVal(ci),
            'rankScore': _fsVal(rScore),
            'monthUniqueAns': _fsVal(0),
            'predMonth': _fsVal(0.0),
            'ciMonth': _fsVal(0.0),
            'rankScoreMonth': _fsVal(-1.0),
            'updatedAt': _fsVal(DateTime.now().millisecondsSinceEpoch),
          },
        });
        final rp = await http.patch(Uri.parse('$base/leaderboard/$uid'), headers: headers, body: body).timeout(const Duration(seconds: 10));
        if (rp.statusCode >= 200 && rp.statusCode < 300) seeded++;
      }
      _memCacheTs = null;
      return '✓ Seeded $seeded existing users ($skipped skipped)';
    } catch (e) {
      return 'Error: $e';
    }
  }

  Future<RankFetchResult> fetchLeaderboard({bool force = false}) async {
    await ensureLoaded();
    final now = DateTime.now();
    if (!force && _memCacheTs != null && now.difference(_memCacheTs!).inMinutes < 5) {
      return RankFetchResult(_memCacheRows);
    }
    if (!force) {
      try {
        final sp = await SharedPreferences.getInstance();
        final raw = sp.getString(_cacheKey);
        if (raw != null && raw.isNotEmpty) {
          final m = jsonDecode(raw) as Map<String, dynamic>;
          final ts = DateTime.fromMillisecondsSinceEpoch((m['ts'] as num).toInt());
          if (now.difference(ts).inMinutes < 5) {
            final rows = (m['rows'] as List).map((e) => RankEntry.fromJson(e as Map<String, dynamic>)).toList();
            _memCacheTs = ts;
            _memCacheRows = rows;
            return RankFetchResult(rows);
          }
        }
      } catch (_) {}
    }

    try {
      final fresh = await FirebaseService.instance.ensureFreshToken();
      if (fresh == null || fresh.uid.isEmpty || fresh.idToken.isEmpty) {
        return const RankFetchResult([], 'not_signed_in');
      }
      final uri = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents:runQuery',
      );
      final body = jsonEncode({
        'structuredQuery': {
          'from': [
            {'collectionId': 'leaderboard'}
          ],
          'where': {
            'fieldFilter': {
              'field': {'fieldPath': 'optIn'},
              'op': 'EQUAL',
              'value': {'booleanValue': true},
            }
          },
          'limit': 200,
        },
      });
      final resp = await http
          .post(uri, headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${fresh.idToken}'}, body: body)
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode == 403) return const RankFetchResult([], 'rules_required');
      if (resp.statusCode < 200 || resp.statusCode >= 300) return const RankFetchResult([], 'network');
      final arr = jsonDecode(resp.body);
      final rows = <RankEntry>[];
      if (arr is List) {
        for (final item in arr) {
          if (item is Map && item['document'] is Map) {
            final doc = item['document'] as Map<String, dynamic>;
            final uid = (doc['name'] ?? '').toString().split('/').last;
            final fields = (doc['fields'] as Map<String, dynamic>?) ?? const {};
            final entry = _fromFsFields(uid, fields);
            if (entry.optIn) rows.add(entry);
          }
        }
      }
      _memCacheTs = now;
      _memCacheRows = rows;
      try {
        final sp = await SharedPreferences.getInstance();
        await sp.setString(_cacheKey, jsonEncode({'ts': now.millisecondsSinceEpoch, 'rows': rows.map((e) => e.toJson()).toList()}));
      } catch (_) {}
      return RankFetchResult(rows);
    } catch (_) {
      return const RankFetchResult([], 'network');
    }
  }

  List<RankEntry> sortRows(List<RankEntry> rows, String wkNow, String moNow) {
    final trackRows = rows.where((r) => r.examTrack == viewTrack).toList();
    if (sort == 'score') {
      final list = trackRows.where((r) => r.rankScoreFor(scorePeriod, moNow) >= 0).toList();
      list.sort((a, b) {
        final d = b.rankScoreFor(scorePeriod, moNow).compareTo(a.rankScoreFor(scorePeriod, moNow));
        return d != 0 ? d : b.uniqueAns.compareTo(a.uniqueAns);
      });
      return list;
    } else {
      final list = trackRows.where((r) => r.correctFor(period, wkNow, moNow) > 0).toList();
      list.sort((a, b) {
        final d = b.correctFor(period, wkNow, moNow).compareTo(a.correctFor(period, wkNow, moNow));
        return d != 0 ? d : b.pred.compareTo(a.pred);
      });
      return list;
    }
  }
}
