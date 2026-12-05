import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/db_service.dart';
import '../data/models.dart';
import '../data/clinical_updates.dart';
import '../services/firebase_service.dart';
import '../services/app_strings.dart';
import '../services/habits_service.dart';
import '../services/pomodoro_service.dart';
import '../services/progress_service.dart';
import '../services/readiness_service.dart';
import '../services/rank_service.dart';
import '../theme/app_themes.dart';
import '../widgets/auth_dialog.dart';
import '../widgets/report_dialog.dart';
import '../widgets/support_dialog.dart';
import 'admin_screen.dart';
import 'ai_tutor_sheet.dart';
import 'analytics_screen.dart';
import 'exam_setup_sheet.dart';
import 'help_manual_screen.dart';
import 'habits_screen.dart';
import 'lab_values_sheet.dart';
import 'pomodoro_screen.dart';
import 'review_hubs_screen.dart';
import 'study_gate_screen.dart';
import 'backup_reset_screen.dart';
import 'group_exam_dialog.dart';
import '../widgets/clinical_content_view.dart';
import '../widgets/collapsible_nav_strip.dart';
import '../widgets/floating_pomodoro_overlay.dart';

part 'home_filter_sheet.dart';
part 'home_fts_search.dart';

class HomeScreen extends StatefulWidget {
  final AppThemeMode themeMode;
  final ValueChanged<AppThemeMode> onThemeChanged;

  const HomeScreen({super.key, required this.themeMode, required this.onThemeChanged});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  ReadinessReport? _readiness;
  Timer? _readinessDebounce;

  Future<void> _refreshReadiness({bool force = false}) async {
    try {
      final r = await ReadinessService.instance.compute(forceRefresh: force);
      if (mounted) setState(() => _readiness = r);
    } catch (_) {}
  }

  void _scheduleReadinessRefresh() {
    ReadinessService.instance.invalidate();
    _readinessDebounce?.cancel();
    _readinessDebounce = Timer(const Duration(milliseconds: 600), () {
      _refreshReadiness(force: true);
    });
  }

  bool _loading = true;
  String _loadingMsg = 'Preparing 29,113 medical questions…';
  List<BankInfo> _banks = [];
  List<String> _selectedBanks = [];
  String? _selectedChapter;
  String? _selectedTopic;
  Set<String> _selectedChapters = {};
  Set<String> _selectedTopics = {};
  String _statusFilter = 'all';
  int _starRating = 0;
  bool _hideDuplicates = false;

  /// Lightweight metadata list (29,113 rows load in ~25 ms, zero UI lag).
  List<QuestionMeta> _metas = [];
  QuestionItem? _currentQ;
  int _index = 0;

  bool _concise = true;
  bool _focusMode = false;
  String? _activeGroupExamCode;
  bool _tabletShowSidePane = true;
  int _tabletSideTab = 0; // 0=Breakdown, 1=AI Tutor, 2=Notes
  double _rightPaneFraction = 0.44;
  bool _rightPaneHidden = false;
  bool _showClues = false;
  bool _recallMode = false;
  bool _recallRevealed = false;
  final ValueNotifier<int> _recallSecsN = ValueNotifier<int>(0);
  Timer? _recallTimer;

  int get _effectiveStreakDays {
    final h = HabitsService.instance.streakDays;
    final p = PomodoroService.instance.dayStreak;
    return p > h ? p : h;
  }

  bool get _effectiveRecallMode {
    if (_recallMode) return true;
    final q = _currentQ;
    if (q == null || _examActive) return false;
    return _statusFilter == 'wrong' || ProgressService.instance.getWrongTries(q).isNotEmpty;
  }

  void _resetRecallGate() {
    _recallTimer?.cancel();
    _recallTimer = null;
    if (!_effectiveRecallMode || _examActive) {
      _recallRevealed = true;
      _recallSecsN.value = 0;
      return;
    }
    _recallRevealed = false;
    _recallSecsN.value = 8;
    _recallTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_recallSecsN.value <= 1) {
        t.cancel();
        _recallTimer = null;
        _recallSecsN.value = 0;
        setState(() => _recallRevealed = true);
      } else {
        _recallSecsN.value = _recallSecsN.value - 1;
      }
    });
  }
  double _textScale = ProgressService.instance.textScale;
  int _hintStep = 0;
  final _noteCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  // --- Timed Exam Runtime State ---
  bool _examActive = false;
  bool _examStrict = true;
  bool _examPaused = false;
  bool _finishingExam = false;
  bool _examReviewUnlocked = false;
  String? _activeExamId;
  String _examTitle = '';
  int _examTotalMins = 60;
  int _examRemSec = 0;
  Timer? _examTimer;
  DateTime? _examQEnterAt;
  final Map<String, int> _examStrictPicks = {};
  final Map<String, Set<int>> _examStrictMultiPicks = {};
  final Map<String, Set<int>> _tutorMultiPicks = {};
  final Map<String, Set<int>> _crossedOut = {};
  Timer? _noteSyncDebounce;
  final ValueNotifier<int> _examRemSecNotifier = ValueNotifier<int>(0);
  final Set<String> _examFlags = {};
  final Map<String, int> _examQSec = {};
  bool _examFreshReset = false;
  final Set<String> _examSessionAnswered = {};
  List<ExamReportRow> _lastReportRows = [];

  static const _pearlTags = [
    ('hy', '⚡ High-Yield'),
    ('gl', '🩺 Guideline'),
    ('rx', '💊 Drug/Dose'),
    ('lab', '🧪 Lab/Cutoff'),
    ('trap', '⚠️ Exam Trap'),
    ('new', '🆕 New To Me'),
  ];

  @override
  void initState() {
    super.initState();
    RankService.instance.ensureLoaded().then((_) { if (mounted) setState(() {}); });
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    _recallSecsN.dispose();
    _recallTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _examTimer?.cancel();
    _noteSyncDebounce?.cancel();
    _readinessDebounce?.cancel();
    _examRemSecNotifier.dispose();
    ProgressService.instance.flushStateNow();
    _noteCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _mKey(QuestionMeta m) => '${m.bankKey}::${m.qId}';
  String _qKey(QuestionItem q) => '${q.bankKey}::${q.qId}';


  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      PomodoroService.instance.handleAppLifecycle(false);
      FirebaseService.instance.syncProgress();
      HabitsService.instance.syncPendingNativeAnswers().then((n) {
        if (n > 0 && mounted) setState(() {});
      });
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) {
      if (_examActive && _activeExamId != null) {
        _flushExamQTime();
        _persistActiveExamState();
      }
      ProgressService.instance.flushStateNow();
      PomodoroService.instance.handleAppLifecycle(true);
    }
  }

  Future<void> _boot() async {
    await ProgressService.instance.init();
    await HabitsService.instance.init();
    await HabitsService.instance.syncPendingNativeAnswers();
    _concise = ProgressService.instance.isConciseMode;
    await DbService.instance.init();
    _banks = await DbService.instance.getBanks();
    await _loadQuestions();
    _refreshReadiness();
    HabitsService.instance.scheduleNativeSync(delay: const Duration(seconds: 3));
    HabitsService.instance.setNativeActionListener(_handleNativeAction);
    final launchAct = await HabitsService.instance.getLaunchAction();
    if (launchAct != null) {
      _handleNativeAction(launchAct);
    }
    FirebaseService.instance.fetchRemoteConfig().then((_) async {
      final kickMsg = await FirebaseService.instance.syncProgress();
      _refreshReadiness(force: true);
      if (FirebaseService.instance.isAdmin) {
        await FirebaseService.instance.refreshPendingUsersCount();
      }
      if (!mounted) return;
      setState(() {});
      if (kickMsg != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(kickMsg)));
      }
      if (ProgressService.instance.isTrialLocked) {
        _openAuth(mandatory: true);
      }
    });
  }

  Future<void> _handleNativeAction(Map<String, String> payload) async {
    final act = payload['action'] ?? '';
    final qId = payload['qId'] ?? '';
    final bankKey = payload['bankKey'] ?? '';
    QuestionItem? q;
    if (qId.isNotEmpty) {
      q = await DbService.instance.getQuestionById(qId, bankKey: bankKey.isEmpty ? null : bankKey);
    }
    q ??= await HabitsService.instance.pickQuestionForSource(
      source: act == 'gate'
          ? HabitsService.instance.gateSource
          : (act == 'morning' ? HabitsService.instance.morningSource : HabitsService.instance.widgetSource),
      bankKey: act == 'gate'
          ? HabitsService.instance.gateBank
          : (act == 'morning' ? HabitsService.instance.morningBank : HabitsService.instance.widgetBank),
      chapter: act == 'gate'
          ? HabitsService.instance.gateChapter
          : (act == 'morning' ? HabitsService.instance.morningChapter : HabitsService.instance.widgetChapter),
    );
    if (q == null || !mounted) return;
    if (act == 'gate') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => StudyGateScreen(question: q!, onOpenInWorkspace: (fullQ) => _loadCustomPool([fullQ], isExam: false))));
    } else {
      _loadCustomPool([q], isExam: false);
    }
  }

  void _prefetchNeighbors(int idx) {
    if (idx + 1 < _metas.length) {
      DbService.instance.getQuestionByPk(_metas[idx + 1].pk);
    }
    if (idx - 1 >= 0) {
      DbService.instance.getQuestionByPk(_metas[idx - 1].pk);
    }
  }

  Future<void> _loadQuestions({String? jumpQId}) async {
    RankService.instance.markQuestionRendered();
    _stopExamTimer();
    setState(() {
      _loading = true;
      _loadingMsg = 'Loading questions…';
      _examReviewUnlocked = false;
      _lastReportRows = [];
      _examFlags.clear();
      _examStrictPicks.clear();
    _examStrictMultiPicks.clear();
    });
    final metas = await DbService.instance.getQuestionMetas(
      bankKeys: _selectedBanks,
      chapter: _selectedChapter,
      topic: _selectedTopic,
      deduplicate: _hideDuplicates,
    );
    int targetIdx = 0;
    if (jumpQId != null) {
      final f = metas.indexWhere((m) => m.qId == jumpQId);
      if (f >= 0) targetIdx = f;
    }
    QuestionItem? firstQ;
    if (metas.isNotEmpty) {
      firstQ = await DbService.instance.getQuestionByPk(metas[targetIdx].pk);
    }
    if (!mounted) return;
    setState(() {
      _metas = metas;
      _index = targetIdx;
      _currentQ = firstQ;
      _hintStep = 0;
      _resetRecallGate();
      _loading = false;
    });
    if (firstQ != null) {
      _prefetchNeighbors(targetIdx);
      _syncNoteEditor();
      await _checkTrialForCurrent();
    }
  }

  /// Instant lazy pool loader (<5 ms even for 29,113 filtered questions): hydrates only 1 question + neighbors.
  Future<void> _loadMetaPool(List<QuestionMeta> metas, {int initialIndex = 0}) async {
    if (metas.isEmpty) return;
    RankService.instance.markQuestionRendered();
    _stopExamTimer();
    final safeIdx = initialIndex.clamp(0, metas.length - 1);
    final firstQ = await DbService.instance.getQuestionByPk(metas[safeIdx].pk);
    if (!mounted) return;
    setState(() {
      _examReviewUnlocked = false;
      _lastReportRows = [];
      _examFlags.clear();
      _examStrictPicks.clear();
      _examStrictMultiPicks.clear();
      _metas = metas;
      _index = safeIdx;
      _currentQ = firstQ;
      _hintStep = 0;
      _resetRecallGate();
      _loading = false;
    });
    _prefetchNeighbors(safeIdx);
    _syncNoteEditor();
    await _checkTrialForCurrent();
  }

  void _loadCustomPool(List<QuestionItem> pool, {bool isExam = false, int initialIndex = 0}) {
    if (pool.isEmpty) return;
    RankService.instance.markQuestionRendered();
    if (!isExam) {
      _stopExamTimer();
      _examReviewUnlocked = false;
      _lastReportRows = [];
      _examFlags.clear();
      _examStrictPicks.clear();
    _examStrictMultiPicks.clear();
    }
    for (final q in pool) {
      DbService.instance.cacheQuestion(q);
    }
    final safeIdx = initialIndex.clamp(0, pool.length - 1);
    setState(() {
      _metas = pool.map(QuestionMeta.fromItem).toList();
      _index = safeIdx;
      _currentQ = pool[safeIdx];
      _hintStep = 0;
      _resetRecallGate();
      _loading = false;
    });
    _prefetchNeighbors(safeIdx);
    _syncNoteEditor();
    if (!isExam) _checkTrialForCurrent();
  }

  void _syncNoteEditor() {
    if (_currentQ == null) return;
    _noteCtrl.text = ProgressService.instance.getNote(_currentQ!.qId);
  }

  Future<bool> _checkTrialForCurrent() async {
    if (_currentQ == null) return false;
    final locked = await ProgressService.instance.recordTrialQuestion(_currentQ!);
    if (locked && mounted) {
      _openAuth(mandatory: true);
    }
    if (mounted) setState(() {});
    return locked;
  }

  void _flushExamQTime() {
    if (!_examActive || _examPaused || _metas.isEmpty || _examQEnterAt == null) return;
    final k = _mKey(_metas[_index]);
    final elapsed = DateTime.now().difference(_examQEnterAt!).inSeconds;
    if (elapsed > 0) _examQSec[k] = (_examQSec[k] ?? 0) + elapsed;
    _examQEnterAt = DateTime.now();
  }

  void _stopExamTimer({bool saveSnapshot = true}) {
    if (saveSnapshot && _examActive && _activeExamId != null && !_finishingExam) {
      _flushExamQTime();
      _persistActiveExamState();
    }
    _examTimer?.cancel();
    _examTimer = null;
    _examActive = false;
    _examPaused = false;
    _finishingExam = false;
    _examQEnterAt = null;
  }

  void _openGroupExamDialog({ExamConfigResult? prebuiltConfig, bool initialJoinTab = false}) {
    if (ProgressService.instance.session == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(S.t('Please sign in first to create or join a Group Exam.', 'يرجى تسجيل الدخول أولاً لإنشاء أو الانضمام لامتحان جماعي.')),
        ),
      );
      _openAuth(mandatory: false);
      return;
    }
    if (ProgressService.instance.isTrialLocked) {
      _openAuth(mandatory: true);
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => GroupExamDialog(
        banks: _banks,
        currentBankKeys: _selectedBanks,
        prebuiltConfig: prebuiltConfig,
        initialJoinTab: initialJoinTab,
        onLaunchGroupExam: (data) {
          _activeGroupExamCode = data.code;
          _startTimedExam(ExamConfigResult(
            title: '${data.title} [${data.code}]',
            questions: data.questions,
            minutes: data.minutes,
            strictMode: data.mode == 'strict',
          ));
        },
      ),
    );
  }

  void _persistActiveExamState() {
    if (_activeExamId == null || !_examActive) return;
    ProgressService.instance.upsertSavedExam({
      'id': _activeExamId!,
      'remainingSec': _examRemSec,
      'index': _index,
      'picks': Map<String, int>.from(_examStrictPicks),
      'multiPicks': _examStrictMultiPicks.map((k, v) => MapEntry(k, v.toList())),
      'flags': _examFlags.toList(),
      'qSec': Map<String, int>.from(_examQSec),
      'freshReset': _examFreshReset,
      'sessionAnswered': _examSessionAnswered.toList(),
    });
  }

  void _restoreSavedExamCollections(Map<String, dynamic> resumed) {
    final rawPicks = resumed['picks'];
    if (rawPicks is Map) {
      for (final e in rawPicks.entries) {
        final v = (e.value as num?)?.toInt();
        if (v != null) _examStrictPicks[e.key.toString()] = v;
      }
    }
    final rawMulti = resumed['multiPicks'];
    if (rawMulti is Map) {
      for (final e in rawMulti.entries) {
        if (e.value is List) {
          _examStrictMultiPicks[e.key.toString()] = (e.value as List)
              .map((x) => (x as num?)?.toInt())
              .whereType<int>()
              .toSet();
        }
      }
    }
    final rawFlags = resumed['flags'];
    if (rawFlags is List) {
      for (final f in rawFlags) {
        if (f != null && f.toString().isNotEmpty) _examFlags.add(f.toString());
      }
    }
    final rawQSec = resumed['qSec'];
    if (rawQSec is Map) {
      for (final e in rawQSec.entries) {
        final v = (e.value as num?)?.toInt();
        if (v != null) _examQSec[e.key.toString()] = v;
      }
    }
    _examFreshReset = resumed['freshReset'] == true;
    final rawSess = resumed['sessionAnswered'];
    if (rawSess is List) {
      for (final s in rawSess) {
        if (s != null && s.toString().isNotEmpty) _examSessionAnswered.add(s.toString());
      }
    }
  }

  void _startTimedExam(ExamConfigResult cfg) {
    final sameReset = cfg.resetFromScratch && _activeExamId != null && _activeExamId == cfg.resumedExam?['id']?.toString();
    _stopExamTimer(saveSnapshot: !sameReset);
    _examStrictPicks.clear();
    _examStrictMultiPicks.clear();
    _examFlags.clear();
    _examQSec.clear();
    _examSessionAnswered.clear();
    _examFreshReset = cfg.resetFromScratch;
    _lastReportRows = [];
    _examTitle = cfg.title;
    _examTotalMins = cfg.minutes;
    _examStrict = cfg.strictMode;
    _finishingExam = false;

    final resumed = cfg.resumedExam;
    final isReset = cfg.resetFromScratch;
    final isCompletedReview = !isReset && resumed != null && resumed['completed'] == true;
    final savedIdx = (!isReset && resumed != null)
        ? ((resumed['index'] as num?)?.toInt() ?? 0).clamp(0, cfg.questions.isEmpty ? 0 : cfg.questions.length - 1)
        : 0;

    if (isCompletedReview) {
      _activeExamId = resumed['id']?.toString();
      _examActive = false;
      _examPaused = false;
      _examReviewUnlocked = true;
      _examRemSec = 0;
      _loadCustomPool(cfg.questions, isExam: false, initialIndex: savedIdx);
      _restoreSavedExamCollections(resumed);
      setState(() {});
      return;
    }

    final savedRem = (!isReset && resumed != null) ? (resumed['remainingSec'] as num?)?.toInt() : null;
    _examRemSec = (savedRem != null && savedRem > 0) ? savedRem : (cfg.minutes * 60);
    _examActive = true;
    _examPaused = false;
    _examReviewUnlocked = false;
    _loadCustomPool(cfg.questions, isExam: true, initialIndex: savedIdx);
    if (!isReset && resumed != null) {
      _restoreSavedExamCollections(resumed);
      setState(() {});
    }
    _examQEnterAt = DateTime.now();

    final examId = (resumed != null && (resumed['id']?.toString().isNotEmpty == true))
        ? resumed['id'].toString()
        : 'ex_${DateTime.now().millisecondsSinceEpoch}';
    _activeExamId = examId;
    ProgressService.instance.upsertSavedExam({
      'id': examId,
      'title': cfg.title,
      'date': isReset
          ? DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ')
          : (resumed?['date']?.toString() ?? DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' ')),
      'mins': cfg.minutes,
      'mode': cfg.strictMode ? 'strict' : 'tutor',
      'completed': false,
      'lastScore': null,
      'remainingSec': _examRemSec,
      'index': savedIdx,
      'totalQs': cfg.questions.length,
      'picks': Map<String, int>.from(_examStrictPicks),
      'multiPicks': _examStrictMultiPicks.map((k, v) => MapEntry(k, v.toList())),
      'flags': _examFlags.toList(),
      'qSec': Map<String, int>.from(_examQSec),
      'freshReset': _examFreshReset,
      'sessionAnswered': _examSessionAnswered.toList(),
      'qRefs': cfg.questions.map((q) => {'b': q.bankKey, 'm': q.chapter, 'id': q.qId}).toList(),
    });

    _examRemSecNotifier.value = _examRemSec;
    _examTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        _examTimer?.cancel();
        return;
      }
      if (!_examActive || _examPaused) return;
      if (_examRemSec > 0) {
        _examRemSec--;
        _examRemSecNotifier.value = _examRemSec;
        if (_examRemSec > 0 && _examRemSec % 15 == 0 && _activeExamId != null) {
          _persistActiveExamState();
        }
      }
      if (_examRemSec <= 0) {
        _finishExam(autoSubmitted: true);
      }
    });
  }

  Future<void> _finishExam({bool autoSubmitted = false}) async {
    if (_finishingExam || !_examActive) return;
    _finishingExam = true;
    try {
      _flushExamQTime();
      if (!autoSubmitted && _examActive) {
        final prevPaused = _examPaused;
        _examPaused = true; // Pause countdown while confirmation dialog is open
        int unans = 0, flg = 0;
        final ps = ProgressService.instance;
        for (final m in _metas) {
          final k = _mKey(m);
          if (_examFlags.contains(k)) flg++;
          final hasA = _examStrict
              ? (_examStrictPicks.containsKey(k) || (_examStrictMultiPicks[k]?.isNotEmpty ?? false))
              : (ps.getAnswerByKeys(m.bankKey, m.qId) != null || ps.getWrongTriesByKeys(m.bankKey, m.qId).isNotEmpty);
          if (!hasA) unans++;
        }
        if (unans > 0 || flg > 0) {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(S.t('Finish & Grade Exam?', 'إنهاء وتصحيح الاختبار؟')),
              content: Text(S.t(
                'You still have $unans unanswered and $flg flagged question(s). Finish now?',
                'لديك $unans سؤالاً غير محلول و $flg سؤالاً معلّماً. هل تريد الإنهاء الآن؟',
              )),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(S.t('Continue', 'متابعة'))),
                FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(S.t('Finish Exam', 'إنهاء الاختبار'))),
              ],
            ),
          );
          if (ok != true) {
            _examPaused = prevPaused;
            if (!_examPaused) _examQEnterAt = DateTime.now();
            return;
          }
        }
      }

      final ps = ProgressService.instance;
      final wasStrict = _examStrict;
      _examTimer?.cancel();
      _examTimer = null;
      if (mounted) {
        setState(() {
          _examActive = false;
          _examPaused = false;
        });
      } else {
        _examActive = false;
        _examPaused = false;
      }

      // Preserve exact shuffled exam order (getQuestionsByPks returns ORDER BY pk ASC)
      final rawQs = await DbService.instance.getQuestionsByPks(_metas.map((m) => m.pk).toList());
      final byPk = {for (final q in rawQs) q.pk: q};
      final fullQs = _metas.map((m) => byPk[m.pk]).whereType<QuestionItem>().toList();

      final rows = <ExamReportRow>[];
      int gradable = 0, correct = 0;
      for (int i = 0; i < fullQs.length; i++) {
        final q = fullQs[i];
        final k = _qKey(q);
        String status = 'unanswered';
        if (wasStrict) {
          if (q.correctMulti.length > 1) {
            final picks = _examStrictMultiPicks[k];
            if (picks != null && picks.isNotEmpty) {
              final expected = q.correctMulti.toSet();
              final isRight = picks.length == expected.length && picks.every(expected.contains);
              if (isRight) {
                status = 'correct';
                await ps.recordCorrect(q, picks.first, clearWrong: true);
              } else {
                status = 'wrong';
                final wrongPick = picks.firstWhere((p) => !expected.contains(p), orElse: () => picks.first);
                await ps.recordWrong(q, wrongPick);
              }
              await PomodoroService.instance.recordQuestionAnswer(isRight);
              _scheduleReadinessRefresh();
      await HabitsService.instance.recordDailySolve();
              FirebaseService.instance.recordQuestionStat(q.qId, attempted: true, wrong: !isRight);
                                    RankService.instance.recordAnswer(q.bankKey, q.qId, isRight);
            }
          } else {
            final pick = _examStrictPicks[k];
            if (pick != null) {
              final isRight = q.isOptionCorrect(pick);
              if (isRight) {
                status = 'correct';
                await ps.recordCorrect(q, pick, clearWrong: true);
              } else {
                status = 'wrong';
                await ps.recordWrong(q, pick);
              }
              await PomodoroService.instance.recordQuestionAnswer(isRight);
              _scheduleReadinessRefresh();
      await HabitsService.instance.recordDailySolve();
              FirebaseService.instance.recordQuestionStat(q.qId, attempted: true, wrong: !isRight);
            }
          }
        } else {
          final a = ps.getAnswer(q);
          final wt = ps.getWrongTries(q).isNotEmpty;
          if (a != null || wt) {
            status = (!wt && a != null && q.isOptionCorrect(a)) ? 'correct' : 'wrong';
          }
        }
        if (!q.missingAnswer) {
          gradable++;
          if (status == 'correct') correct++;
        }
        rows.add(ExamReportRow(index: i, q: q, status: status, flagged: _examFlags.contains(k), seconds: _examQSec[k] ?? 0));
      }

      final answeredInExam = rows.where((r) => r.status != 'unanswered').length;
      final isFullyAnswered = fullQs.isNotEmpty && answeredInExam >= fullQs.length;
      final pct = gradable == 0 ? 0 : (100 * correct / gradable).round();
      await ps.upsertSavedExam({
        if (_activeExamId != null) 'id': _activeExamId!,
        'title': _examTitle,
        'date': DateTime.now().toIso8601String().substring(0, 16).replaceAll('T', ' '),
        'mins': _examTotalMins,
        'mode': wasStrict ? 'strict' : 'tutor',
        'completed': isFullyAnswered,
        'lastScore': isFullyAnswered ? pct : null,
        'answeredCount': answeredInExam,
        'remainingSec': _examRemSec,
        'index': _index,
        'totalQs': fullQs.length,
        'picks': Map<String, int>.from(_examStrictPicks),
        'multiPicks': _examStrictMultiPicks.map((k, v) => MapEntry(k, v.toList())),
        'flags': _examFlags.toList(),
        'qSec': Map<String, int>.from(_examQSec),
        'freshReset': !isFullyAnswered && _examFreshReset,
        'sessionAnswered': _examSessionAnswered.toList(),
        'qRefs': fullQs.map((q) => {'b': q.bankKey, 'm': q.chapter, 'id': q.qId}).toList(),
      });
      if (_activeGroupExamCode != null) {
        final code = _activeGroupExamCode!;
        _activeGroupExamCode = null;
        FirebaseService.instance.submitGroupExamScore(code, pct, correct, gradable);
      }
      FirebaseService.instance.syncProgress();

      if (!mounted) return;
      setState(() {
        _lastReportRows = rows;
        _examReviewUnlocked = true;
      });
      _showExamReportDialog();
    } finally {
      _finishingExam = false;
    }
  }

  void _showExamReportDialog() {
    if (_lastReportRows.isEmpty) return;
    showDialog(
      context: context,
      builder: (_) => ExamReportDialog(
        rows: _lastReportRows,
        onJump: (idx) => _goTo(idx),
        onDrillPool: (pool) => _loadCustomPool(pool, isExam: false),
      ),
    );
  }

  Future<void> _goTo(int next) async {
    if (_examPaused || next < 0 || next >= _metas.length) return;
    RankService.instance.markQuestionRendered();
    _flushExamQTime();
    final targetMeta = _metas[next];
    final q = DbService.instance.getCachedQuestion(targetMeta.pk) ??
        await DbService.instance.getQuestionByPk(targetMeta.pk);
    if (q == null || !mounted) return;

    if (!_examActive) {
      final locked = await ProgressService.instance.recordTrialQuestion(q);
      if (locked) {
        if (mounted) _openAuth(mandatory: true);
        return;
      }
    }
    setState(() {
      _index = next;
      _currentQ = q;
      FirebaseService.instance.fetchQuestionStat(q.qId).then((st) {
        if (st != null && mounted && _currentQ?.qId == q.qId) setState(() {});
      });
      _hintStep = 0;
      _resetRecallGate();
      if (_examActive) _examQEnterAt = DateTime.now();
    });
    if (_examActive) _persistActiveExamState();
    _prefetchNeighbors(next);
    _syncNoteEditor();
    if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
  }

  Future<void> _openAuth({bool mandatory = false}) async {
    await showDialog<bool>(
      context: context,
      barrierDismissible: !mandatory,
      builder: (_) => AuthDialog(
        mandatoryLock: mandatory,
        onAuthChanged: () {
          if (mounted) {
            _syncNoteEditor();
            setState(() {});
          }
        },
      ),
    );
  }

  Widget _filterCollapsibleDrawer(
    ColorScheme cs, {
    required IconData icon,
    required String title,
    required String badge,
    required Widget child,
  }) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(11),
        color: cs.surfaceContainerLowest,
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          visualDensity: VisualDensity.compact,
          leading: Icon(icon, size: 17, color: cs.primary),
          title: Row(
            children: [
              Text(title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
              const SizedBox(width: 6),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: cs.onPrimaryContainer),
                  ),
                ),
              ),
            ],
          ),
          children: [child],
        ),
      ),
    );
  }

  String _fmtTimer(int sec) {
    final s = sec < 0 ? 0 : sec;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final r = s % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = r.toString().padLeft(2, '0');
    return h > 0 ? '${h.toString().padLeft(2, '0')}:$mm:$ss' : '$mm:$ss';
  }

  /// Medical-abbreviation-safe Clinical Concise Summarizer (⚡ Concise vs 📖 Full).
  /// Never breaks on "C. difficile", "S. aureus", "e.g.", "i.e.", "vs.", "Dr.", or decimals.

  Widget _buildGuidelinePearlCard(String qId, ColorScheme cs) {
    final pearl = ClinicalUpdates.guidelinePearlFor(qId);
    if (pearl == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.tertiaryContainer.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.tertiary.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.medical_information_outlined, size: 17, color: cs.tertiary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  pearl.title,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: cs.onTertiaryContainer),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            pearl.body,
            style: TextStyle(fontSize: 13.0 * _textScale, height: 1.5, color: cs.onSurface),
          ),
          const SizedBox(height: 5),
          Text(
            'Reference: ${pearl.source}',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  String _conciseText(String full) {
    if (!_concise) return full;
    const dotToken = '\uE000';
    var safe = full.replaceAll(RegExp(r'\n+'), '\n');
    // Protect decimal numbers (e.g. 1.5)
    safe = safe.replaceAllMapped(RegExp(r'(\d)\.(\d)'), (m) => '${m[1]}$dotToken${m[2]}');
    // Protect single-letter organism/initial abbreviations (C. difficile, S. aureus, H. pylori)
    safe = safe.replaceAllMapped(RegExp(r'\b([A-Z])\.\s+(?=[a-z])'), (m) => '${m[1]}$dotToken ');
    // Protect common medical/Latin abbreviations
    safe = safe.replaceAllMapped(
      RegExp(r'\b(e\.g|i\.e|vs|v|Dr|Mr|Mrs|Ms|Prof|Fig|Tab|Ref|Ch|Sec|Vol|No|approx|esp|incl|ca|cf|min|max|pt|pts|hx|dx|tx|rx|sx|Staph|Strep|Chlam|Myco|Pseud|St|sp|spp|et al|q\.d|b\.i\.d|t\.i\.d|q\.i\.d|p\.r\.n|i\.v|i\.m|s\.c|p\.o|U\.S|U\.K)\.', caseSensitive: false),
      (m) => '${m[1]!.replaceAll('.', dotToken)}$dotToken',
    );

    final rawChunks = safe.split(RegExp(r'(?<=[.!?])\s+|\n+'));
    final sentences = rawChunks
        .map((s) => s.replaceAll(dotToken, '.').replaceFirst(RegExp(r'^[•\-\*]\s*'), '').trim())
        .where((s) => s.length >= 18)
        .toList();

    if (sentences.length <= 3) {
      return sentences.isEmpty ? full : sentences.map((s) => '• $s').join('\n\n');
    }

    final hiYieldRx = RegExp(
      r'\b(first[- ]line|treatment|management|therapy|diagnos|most common|classic|contraindicat|gold standard|mechanism|recommend|NICE|guideline|indicat|characteristic|drug of choice|prognosis|complication)\b',
      caseSensitive: false,
    );

    final picked = <int>{0};
    final scored = <(int, int)>[];
    for (int i = 1; i < sentences.length; i++) {
      final matches = hiYieldRx.allMatches(sentences[i]).length;
      if (matches > 0) scored.add((i, matches));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    for (final s in scored) {
      if (picked.length >= 4) break;
      picked.add(s.$1);
    }
    for (int i = 1; i < sentences.length && picked.length < 3; i++) {
      picked.add(i);
    }
    final ordered = picked.toList()..sort();
    return ordered.map((i) => '• ${sentences[i]}').join('\n\n');
  }

  void _openImageZoom(Uint8List bytes) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(14),
        child: Stack(
          children: [
            InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.5,
              child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton.filledTonal(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isTextInputFocused() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus.context == null) return false;
    return focus.context!.widget is EditableText ||
        focus.context!.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  Future<void> _selectOptionByIndex(int i) async {
    final _rkQ = _currentQ;
    if (_rkQ != null) { RankService.instance.recordAnswer(_rkQ.bankKey, _rkQ.qId, _rkQ.isOptionCorrect(i)); }
    final q = _currentQ;
    if (q == null || _examPaused || i < 0 || i >= q.options.length) return;
    final strictNow = _examActive && _examStrict;
    final ps = ProgressService.instance;
    final qk = _qKey(q);
    if (strictNow) {
      setState(() {
        if (q.correctMulti.length > 1) {
          final set = _examStrictMultiPicks.putIfAbsent(qk, () => <int>{});
          if (set.contains(i)) {
            set.remove(i);
          } else {
            set.add(i);
          }
        } else {
          if (_examStrictPicks[qk] == i) {
            _examStrictPicks.remove(qk);
          } else {
            _examStrictPicks[qk] = i;
          }
        }
      });
      return;
    }
    final answered = (ps.getAnswer(q) != null) || _examReviewUnlocked;
    final isTriedWrong = ps.getWrongTries(q).contains(i);
    if (answered || isTriedWrong) return;
    if (q.correctMulti.length > 1) {
      final picks = _tutorMultiPicks.putIfAbsent(qk, () => <int>{});
      if (picks.contains(i)) {
        setState(() => picks.remove(i));
        return;
      }
      setState(() => picks.add(i));
      if (picks.length < q.correctMulti.length) return;
      final expected = q.correctMulti.toSet();
      final allRight = picks.length == expected.length && picks.every(expected.contains);
      if (allRight) {
        await ps.recordCorrect(q, picks.first, clearWrong: true);
      } else {
        final wrongPick = picks.firstWhere((p) => !expected.contains(p), orElse: () => picks.first);
        await ps.recordWrong(q, wrongPick);
      }
      FirebaseService.instance.recordQuestionStat(q.qId, attempted: true, wrong: !allRight);
                                      RankService.instance.recordAnswer(q.bankKey, q.qId, allRight);
      await PomodoroService.instance.recordQuestionAnswer(allRight);
      return;
    }
    final isRight = q.isOptionCorrect(i);
    if (isRight) {
      if (_examActive) { _examSessionAnswered.add(qk); _persistActiveExamState(); }
await ps.recordCorrect(q, i);
    } else {
      if (_examActive) { _examSessionAnswered.add(qk); _persistActiveExamState(); }
await ps.recordWrong(q, i);
    }
    FirebaseService.instance.recordQuestionStat(q.qId, attempted: true, wrong: !isRight);
    final rewardMsg = await PomodoroService.instance.recordQuestionAnswer(isRight);
    final hitGoal = await HabitsService.instance.recordDailySolve();
    if (!hitGoal && rewardMsg != null && mounted && !_examActive) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(rewardMsg, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          duration: const Duration(milliseconds: 1800),
          behavior: SnackBarBehavior.floating,
        ));
    }
      _scheduleReadinessRefresh();
    if (hitGoal && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('🎉 Daily Goal Reached! 🔥 ${HabitsService.instance.streakDays}-day streak protected!')),
      );
    }
    FirebaseService.instance.syncProgress();
    if (mounted) setState(() {});
  }

  Future<void> _openExamSetupSheet() async {
    if (ProgressService.instance.isTrialLocked) {
      _openAuth(mandatory: true);
      return;
    }
    final res = await showModalBottomSheet<ExamConfigResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ExamSetupSheet(
        banks: _banks,
        currentBankKeys: _selectedBanks,
        onOpenGroupExam: () {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openGroupExamDialog(initialJoinTab: true);
          });
        },
      ),
    );
    if (res != null) {
      if (res.isGroupExam) {
        _openGroupExamDialog(prebuiltConfig: res);
      } else {
        _startTimedExam(res);
      }
    }
  }

  Future<void> _openSupportDialog() async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (_) => const SupportDialog(),
    );
    if (sent == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.t('✓ Sent to Admin successfully!', '✓ تم إرسال رسالتك للإدارة بنجاح!'))),
      );
      if (FirebaseService.instance.isAdmin) {
        FirebaseService.instance.refreshPendingUsersCount().then((_) {
          if (mounted) setState(() {});
        });
      }
    }
  }

  Widget _buildNavigationRail(ColorScheme cs) {
    final isAdmin = FirebaseService.instance.isAdmin;
    return LayoutBuilder(
      builder: (ctx, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(
            child: NavigationRail(
              selectedIndex: 0,
              labelType: NavigationRailLabelType.all,
              minWidth: 68,
              onDestinationSelected: (idx) {
                if (idx == 0) return;
                if (idx == 1) {
                  _openExamSetupSheet();
                } else if (idx == 2) {
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ReviewHubsScreen(initialTab: 0, onStartDrill: (pool) => _loadCustomPool(pool, isExam: false)),
                  ));
                } else if (idx == 3) {
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ReviewHubsScreen(initialTab: 1, onStartDrill: (pool) => _loadCustomPool(pool, isExam: false)),
                  ));
                } else if (idx == 4) {
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const PomodoroScreen(),
                  ));
                } else if (idx == 5) {
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => HabitsScreen(banks: _banks, onChanged: () { if (mounted) setState(() {}); }),
                  ));
                } else if (idx == 6) {
                  if (ProgressService.instance.isTrialLocked) {
                    _openAuth(mandatory: true);
                    return;
                  }
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => AnalyticsScreen(onStartDrill: (pool) => _loadCustomPool(pool, isExam: false), onOpenExam: _startTimedExam),
                  ));
                } else if (idx == 7) {
                  if (ProgressService.instance.isTrialLocked) {
                    _openAuth(mandatory: true);
                    return;
                  }
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => AnalyticsScreen(initialTabIndex: 5, onStartDrill: (pool) => _loadCustomPool(pool, isExam: false), onOpenExam: _startTimedExam),
                  )).then((_) { if (mounted) setState(() {}); });
                } else if (idx == 8) {
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => BackupResetScreen(
                      mode: 'backup',
                      currentBankKeys: _selectedBanks,
                      currentChapter: _selectedChapter ?? _currentQ?.chapter,
                      currentTopic: _selectedTopic ?? _currentQ?.topic,
                      onProgressChanged: () {
                        if (mounted) {
                          _loadQuestions();
                          setState(() {});
                        }
                      },
                    ),
                  ));
                } else if (idx == 9) {
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => BackupResetScreen(
                      mode: 'reset',
                      currentBankKeys: _selectedBanks,
                      currentChapter: _selectedChapter ?? _currentQ?.chapter,
                      currentTopic: _selectedTopic ?? _currentQ?.topic,
                      onProgressChanged: () {
                        if (mounted) {
                          _loadQuestions();
                          setState(() {});
                        }
                      },
                    ),
                  ));
                } else if (idx == 10) {
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HelpManualScreen()));
                } else if (idx == 11) {
                  _openSupportDialog();
                } else if (idx == 12 && isAdmin) {
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => AdminScreen(
                      onOpenQuestion: (q) => _loadCustomPool([q], isExam: false),
                      onPendingChanged: () { if (mounted) setState(() {}); },
                    ),
                  )).then((_) { if (mounted) setState(() {}); });
                }
              },
              destinations: [
                const NavigationRailDestination(icon: Icon(Icons.menu_book_outlined), selectedIcon: Icon(Icons.menu_book), label: Text('Study', style: TextStyle(fontSize: 11))),
                const NavigationRailDestination(icon: Icon(Icons.assignment_turned_in_outlined), selectedIcon: Icon(Icons.assignment_turned_in), label: Text('EXAM', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
                const NavigationRailDestination(icon: Icon(Icons.cancel_outlined), label: Text('Wrong', style: TextStyle(fontSize: 11))),
                const NavigationRailDestination(icon: Icon(Icons.sticky_note_2_outlined), label: Text('Notes', style: TextStyle(fontSize: 11))),
                const NavigationRailDestination(icon: Icon(Icons.hourglass_bottom_rounded), label: Text('Focus', style: TextStyle(fontSize: 11))),
                const NavigationRailDestination(icon: Icon(Icons.local_fire_department_outlined), label: Text('Habits', style: TextStyle(fontSize: 11))),
                const NavigationRailDestination(icon: Icon(Icons.bar_chart_rounded), label: Text('Stats', style: TextStyle(fontSize: 11))),
                const NavigationRailDestination(icon: Icon(Icons.emoji_events_outlined), label: Text('Rank', style: TextStyle(fontSize: 11))),
                NavigationRailDestination(icon: const Icon(Icons.backup_outlined), label: Text(S.t('Backup', 'نسخ'), style: const TextStyle(fontSize: 11))),
                NavigationRailDestination(icon: const Icon(Icons.restart_alt_outlined), label: Text(S.t('Reset', 'إعادة ضبط'), style: const TextStyle(fontSize: 11))),
                const NavigationRailDestination(icon: Icon(Icons.help_outline), label: Text('Help', style: TextStyle(fontSize: 11))),
                NavigationRailDestination(icon: const Icon(Icons.support_agent_outlined), label: Text(S.t('Support', 'الدعم'), style: const TextStyle(fontSize: 11))),
                if (isAdmin)
                  NavigationRailDestination(
                    icon: Badge(
                      isLabelVisible: FirebaseService.instance.totalAdminAlerts > 0,
                      label: Text('${FirebaseService.instance.totalAdminAlerts}'),
                      backgroundColor: Colors.red,
                      child: Icon(Icons.shield_outlined, color: cs.primary),
                    ),
                    label: Text('Admin', style: TextStyle(fontSize: 11, color: cs.primary)),
                  ),
              ],
              trailing: Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: S.t('Switch Language (AR / EN)', 'تغيير اللغة (عربي / إنجليزي)'),
                      icon: const Icon(Icons.translate, size: 20),
                      onPressed: () {
                        S.setLang(S.isAr ? 'en' : 'ar');
                        if (mounted) setState(() {});
                      },
                    ),
                    Text(S.isAr ? 'EN' : 'عربي', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ps = ProgressService.instance;
    final cs = Theme.of(context).colorScheme;
    final s = ps.session;
    final trialBadge = s != null
        ? '👤 ${s.username}'
        : (ps.config.trialEnabled ? '👤 (${ps.trialCount}/${ps.config.trialLimit})' : '👤 Sign In');
    const compactBtn = BoxConstraints(minWidth: 44, minHeight: 44);

    final screenWidth = MediaQuery.sizeOf(context).width;
    final showRail = screenWidth >= 600;
    final isExpanded = screenWidth >= 840;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          if (!_isTextInputFocused() && !_examPaused && _index < _metas.length - 1) _goTo(_index + 1);
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          if (!_isTextInputFocused() && !_examPaused && _index > 0) _goTo(_index - 1);
        },
        const SingleActivator(LogicalKeyboardKey.digit1): () { if (!_isTextInputFocused()) _selectOptionByIndex(0); },
        const SingleActivator(LogicalKeyboardKey.digit2): () { if (!_isTextInputFocused()) _selectOptionByIndex(1); },
        const SingleActivator(LogicalKeyboardKey.digit3): () { if (!_isTextInputFocused()) _selectOptionByIndex(2); },
        const SingleActivator(LogicalKeyboardKey.digit4): () { if (!_isTextInputFocused()) _selectOptionByIndex(3); },
        const SingleActivator(LogicalKeyboardKey.digit5): () { if (!_isTextInputFocused()) _selectOptionByIndex(4); },
        const SingleActivator(LogicalKeyboardKey.keyC): () {
          if (!_isTextInputFocused()) setState(() => _showClues = !_showClues);
        },
        const SingleActivator(LogicalKeyboardKey.keyH): () {
          if (!_isTextInputFocused() && !(_examActive && _examStrict) && _currentQ != null && _currentQ!.smartHints.isNotEmpty) {
            setState(() => _hintStep = _hintStep < _currentQ!.smartHints.length ? _hintStep + 1 : 0);
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyF): () {
          if (!_isTextInputFocused() && _examActive && _currentQ != null) {
            final qk = _qKey(_currentQ!);
            setState(() {
              if (_examFlags.contains(qk)) {
                _examFlags.remove(qk);
              } else {
                _examFlags.add(qk);
              }
            });
          }
        },
      },
      child: PopScope(
        canPop: !_examActive,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop || !_examActive) return;
          final action = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Active Exam in Progress'),
              content: const Text('You have an active timed/group exam running. Would you like to keep studying or finish and submit now?'),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop('stay'), child: const Text('Keep Studying')),
                FilledButton(onPressed: () => Navigator.of(ctx).pop('finish'), child: const Text('Finish & Submit')),
              ],
            ),
          );
          if (action == 'finish' && mounted) {
            await _finishExam();
          }
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
      onDrawerChanged: (isOpen) {
        if (isOpen) _refreshReadiness();
      },
      drawer: showRail ? null : Drawer(
        child: SafeArea(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 16, 14, 14),
                color: cs.primaryContainer.withValues(alpha: 0.55),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ClipOval(
                                child: Image.asset('assets/icon/icon-512.png', width: 34, height: 34, fit: BoxFit.cover),
                              ),
                              const SizedBox(width: 9),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('MedBoard IM', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800), overflow: TextOverflow.ellipsis),
                                    Text('Part 1 & Part 2 · 12 Q-Banks', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            s != null ? 'Signed in as ${s.username}' : 'Guest Mode · $trialBadge',
                            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Builder(
                      builder: (_) {
                        final rep = _readiness ?? ReadinessService.instance.cached;
                        final score = rep?.predictedScore ?? 0;
                        final ci = rep?.marginOfError ?? 12;
                        final hasData = (rep?.totalAnswered ?? 0) > 0;
                        final ringColor = rep?.tierColor ?? cs.primary;
                        final _rkS = RankService.instance;
                        final _rkTxt = (_rkS.mode != 'private' && _rkS.cachedRankNum > 0) ? ' · #${_rkS.cachedRankNum}' : '';
                        final tierTxt = '${S.t('Your Score', 'درجتك')}$_rkTxt';
                        return Tooltip(
                          message: S.t('Predicted Exam Score (Tap for full Analytics)', 'العلامة المتوقعة في الامتحان (اضغط للتفاصيل)'),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              Navigator.of(context).pop();
                              Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => AnalyticsScreen(onStartDrill: (pool) => _loadCustomPool(pool, isExam: false), onOpenExam: _startTimedExam),
                              ));
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: cs.surface.withValues(alpha: 0.88),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: ringColor.withValues(alpha: 0.38), width: 1.2),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 48,
                                    height: 48,
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        CircularProgressIndicator(
                                          value: hasData ? (score / 100.0).clamp(0.0, 1.0) : 0.0,
                                          strokeWidth: 4.5,
                                          backgroundColor: cs.outlineVariant.withValues(alpha: 0.32),
                                          color: ringColor,
                                        ),
                                        Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              hasData ? '$score%' : '--%',
                                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, height: 1.0, color: ringColor),
                                            ),
                                            Text(
                                              hasData ? '±$ci%' : '',
                                              style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant, height: 1.15),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    tierTxt,
                                    style: TextStyle(fontSize: 9.2, fontWeight: FontWeight.w800, color: ringColor),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: Icon(Icons.menu_book_outlined, color: cs.primary),
                title: Text(S.t('Study', 'الدراسة'), style: const TextStyle(fontWeight: FontWeight.w700)),
                onTap: () => Navigator.of(context).pop(),
              ),
              ListTile(
                leading: Icon(Icons.assignment_turned_in_outlined, color: cs.primary),
                title: const Text('EXAM', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(S.t('Timed Exam & Saved Exams', 'اختبار مؤقّت والامتحانات السابقة'), style: const TextStyle(fontSize: 11.5)),
                onTap: () {
                  Navigator.of(context).pop();
                  _openExamSetupSheet();
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.collections_bookmark_outlined),
                title: Text(S.t('Wrong & Notes Hub', 'الأخطاء والملاحظات')),
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ReviewHubsScreen(initialTab: 0, onStartDrill: (pool) => _loadCustomPool(pool, isExam: false)),
                  ));
                },
              ),
              ListTile(
                leading: const Icon(Icons.hourglass_bottom_rounded),
                title: Text(S.get('pomodoro')),
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const PomodoroScreen(),
                  ));
                },
              ),
              ListTile(
                leading: const Icon(Icons.bar_chart_rounded),
                title: Text(S.get('analytics_hub')),
                onTap: () {
                  Navigator.of(context).pop();
                  if (ps.isTrialLocked) {
                    _openAuth(mandatory: true);
                    return;
                  }
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => AnalyticsScreen(onStartDrill: (pool) => _loadCustomPool(pool, isExam: false), onOpenExam: _startTimedExam),
                  ));
                },
              ),
              ListTile(
                leading: const Icon(Icons.emoji_events_outlined),
                title: Text(S.t('Rank', 'الترتيب')),
                trailing: (RankService.instance.mode != 'private' && RankService.instance.cachedRankNum > 0)
                    ? Text('#${RankService.instance.cachedRankNum}', style: TextStyle(fontWeight: FontWeight.w800, color: cs.primary))
                    : null,
                onTap: () {
                  Navigator.of(context).pop();
                  if (ps.isTrialLocked) {
                    _openAuth(mandatory: true);
                    return;
                  }
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => AnalyticsScreen(initialTabIndex: 5, onStartDrill: (pool) => _loadCustomPool(pool, isExam: false), onOpenExam: _startTimedExam),
                  )).then((_) { if (mounted) setState(() {}); });
                },
              ),
              const Divider(),
              ExpansionTile(
                leading: const Icon(Icons.palette_outlined),
                title: Text('${S.get('theme')} (${AppThemes.label(widget.themeMode)})'),
                children: AppThemeMode.values
                    .map((m) => ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.only(left: 56, right: 16),
                          title: Text(AppThemes.label(m)),
                          trailing: widget.themeMode == m ? Icon(Icons.check, size: 18, color: cs.primary) : null,
                          onTap: () {
                            widget.onThemeChanged(m);
                            Navigator.of(context).pop();
                          },
                        ))
                    .toList(),
              ),
              ExpansionTile(
                leading: const Icon(Icons.translate_rounded),
                title: Text('${S.get('language')} (${S.isAr ? 'العربية' : 'English'})'),
                children: [
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 56, right: 16),
                    title: const Text('English (Default)'),
                    trailing: !S.isAr ? Icon(Icons.check, size: 18, color: cs.primary) : null,
                    onTap: () {
                      S.setLang('en');
                      Navigator.of(context).pop();
                    },
                  ),
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 56, right: 16),
                    title: const Text('العربية'),
                    trailing: S.isAr ? Icon(Icons.check, size: 18, color: cs.primary) : null,
                    onTap: () {
                      S.setLang('ar');
                      Navigator.of(context).pop();
                    },
                  ),
                ],
              ),
              ListTile(
                leading: const Icon(Icons.science_outlined),
                title: Text(S.t('Normal Lab Values (SI & US)', 'القيم المخبرية الطبيعية')),
                onTap: () {
                  Navigator.of(context).pop();
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => const LabValuesSheet(),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.backup_outlined),
                title: Text(S.t('Backup & Restore', 'النسخ الاحتياطي والاستعادة')),
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => BackupResetScreen(
                      mode: 'backup',
                      currentBankKeys: _selectedBanks,
                      currentChapter: _selectedChapter ?? _currentQ?.chapter,
                      currentTopic: _selectedTopic ?? _currentQ?.topic,
                      onProgressChanged: () {
                        if (mounted) {
                          _loadQuestions();
                          setState(() {});
                        }
                      },
                    ),
                  ));
                },
              ),
              ListTile(
                leading: const Icon(Icons.restart_alt_outlined),
                title: Text(S.t('Reset Progress', 'إعادة الضبط')),
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => BackupResetScreen(
                      mode: 'reset',
                      currentBankKeys: _selectedBanks,
                      currentChapter: _selectedChapter ?? _currentQ?.chapter,
                      currentTopic: _selectedTopic ?? _currentQ?.topic,
                      onProgressChanged: () {
                        if (mounted) {
                          _loadQuestions();
                          setState(() {});
                        }
                      },
                    ),
                  ));
                },
              ),
              ListTile(
                leading: const Icon(Icons.local_fire_department_outlined),
                title: Text(S.get('habits_hub')),
                subtitle: Text('🔥 ${_effectiveStreakDays}d · ${HabitsService.instance.todaySolved}/${HabitsService.instance.dailyGoal} today', style: const TextStyle(fontSize: 11.5)),
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => HabitsScreen(
                      banks: _banks,
                      onChanged: () {
                        if (mounted) setState(() {});
                      },
                    ),
                  ));
                },
              ),
              ListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: Text(S.get('help_manual')),
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HelpManualScreen()));
                },
              ),
              ListTile(
                leading: const Icon(Icons.support_agent_outlined),
                title: Text(S.t('Support & Complaints', 'الدعم والشكاوى والاقتراحات')),
                onTap: () {
                  Navigator.of(context).pop();
                  _openSupportDialog();
                },
              ),
              if (FirebaseService.instance.isAdmin) ...[
                const Divider(),
                ListTile(
                  leading: Badge(
                    isLabelVisible: FirebaseService.instance.totalAdminAlerts > 0,
                    label: Text('${FirebaseService.instance.totalAdminAlerts}'),
                    backgroundColor: Colors.red,
                    child: Icon(Icons.shield_outlined, color: cs.primary),
                  ),
                  title: Text(FirebaseService.instance.isSuperAdmin ? 'Admin Panel (Phoenix)' : 'Admin Panel (Co-Admin)', style: TextStyle(fontWeight: FontWeight.w800, color: cs.primary)),
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => AdminScreen(onOpenQuestion: (q) => _loadCustomPool([q], isExam: false), onPendingChanged: () { if (mounted) setState(() {}); }),
                    ));
                  },
                ),
              ],
            ],
          ),
        ),
      ),
      appBar: _focusMode ? null : AppBar(
        titleSpacing: 4,
        title: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('MedBoard IM', style: TextStyle(fontSize: showRail ? 17 : 15, fontWeight: FontWeight.w800))),
        actions: [
          if (ps.config.enableSearch || FirebaseService.instance.isAdmin)
            IconButton(
              icon: const Icon(Icons.search, size: 21),
            padding: const EdgeInsets.all(4),
            constraints: compactBtn,
            tooltip: 'Search + Filters',
            onPressed: _openFtsSearch,
          ),

          IconButton(
            icon: const Icon(Icons.biotech_outlined, size: 21),
            padding: const EdgeInsets.all(4),
            constraints: compactBtn,
            tooltip: S.t('Normal Lab Values (SI & US)', 'القيم المخبرية الطبيعية'),
            onPressed: () => showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => const LabValuesSheet(),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.fullscreen, size: 21),
            padding: const EdgeInsets.all(4),
            constraints: compactBtn,
            tooltip: S.t('Focus / Full Screen Mode', 'وضع التركيز / ملء الشاشة'),
            onPressed: () => setState(() => _focusMode = true),
          ),
          IconButton(
            icon: const Icon(Icons.tune, size: 21),
            padding: const EdgeInsets.all(4),
            constraints: compactBtn,
            tooltip: 'Banks / Chapter / Topic',
            onPressed: _openFilterSheet,
          ),
          if (showRail)
            PopupMenuButton<AppThemeMode>(
              icon: const Icon(Icons.palette_outlined, size: 21),
              tooltip: 'Theme',
              onSelected: widget.onThemeChanged,
              itemBuilder: (_) => AppThemeMode.values.map((m) => PopupMenuItem(value: m, child: Text(AppThemes.label(m)))).toList(),
            ),
          if (isExpanded)
            IconButton(
              icon: Icon(_tabletShowSidePane ? Icons.view_sidebar : Icons.view_sidebar_outlined, size: 21),
              padding: const EdgeInsets.all(4),
              constraints: compactBtn,
              tooltip: _tabletShowSidePane ? 'Hide Side Panel' : 'Show Side Panel',
              onPressed: () => setState(() => _tabletShowSidePane = !_tabletShowSidePane),
            ),
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: const Size(0, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => _openAuth(mandatory: false),
            child: Text(trialBadge, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _loading
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 14),
                  Text(_loadingMsg, style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
            )
          : (_metas.isEmpty || _currentQ == null)
              ? const Center(child: Text('No questions match this filter.'))
              : Stack(
                  children: [
                    Row(
                      children: [
                        if (showRail && !_focusMode) ...[
                          _buildNavigationRail(cs),
                          const VerticalDivider(width: 1),
                        ],
                        Expanded(
                          child: SafeArea(
                            top: _focusMode,
                            bottom: false,
                            child: _buildQuestionWorkspace(cs, isExpanded: isExpanded, isMedium: showRail && !isExpanded),
                          ),
                        ),
                      ],
                    ),
                    if (_focusMode)
                      Positioned(
                        top: MediaQuery.paddingOf(context).top + 6,
                        right: 10,
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            minimumSize: const Size(0, 32),
                          ),
                          onPressed: () => setState(() => _focusMode = false),
                          icon: const Icon(Icons.fullscreen_exit, size: 16),
                          label: Text(S.t('Show Bars', 'إظهار الأشرطة'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    FloatingPomodoroOverlay(
                      onOpenFullTimer: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const PomodoroScreen()),
                      ),
                    ),
                  ],
                ),
      bottomNavigationBar: _loading || _metas.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: !_examPaused && _index > 0 ? () => _goTo(_index - 1) : null,
                        icon: const Icon(Icons.chevron_left),
                        label: const Text('Previous'),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text('${_index + 1} / ${_metas.length}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: !_examPaused && _index < _metas.length - 1 ? () => _goTo(_index + 1) : null,
                        icon: const Icon(Icons.chevron_right),
                        label: const Text('Next'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ),
      ),
      ),
    );
  }

  Widget _buildQuestionWorkspace(ColorScheme cs, {bool isExpanded = false, bool isMedium = false}) {
    final ps = ProgressService.instance;
    final q = _currentQ!;
    final qk = _qKey(q);
    final strictNow = _examActive && _examStrict;
    final hideOldForReset = _examActive && _examFreshReset && !_examSessionAnswered.contains(qk);
    final ans = (strictNow || hideOldForReset) ? null : ps.getAnswer(q);
    final wrongTries = (strictNow || hideOldForReset) ? const <int>[] : ps.getWrongTries(q);
    final answered = (ans != null) || _examReviewUnlocked;
    final strictPick = strictNow ? _examStrictPicks[qk] : null;
    final rating = ps.getRating(q.qId);
    final tags = ps.getTags(q.qId);
    final isFlagged = _examFlags.contains(qk);

    // Fallback Clinical Breakdown for banks without gen_exp (Pastest, OnExamination, Davidson)
    String? correctOptExp;
    if (q.correctIdx != null && q.correctIdx! < q.optionExps.length && q.optionExps[q.correctIdx!].isNotEmpty) {
      correctOptExp = q.optionExps[q.correctIdx!];
    } else if (q.correctMulti.isNotEmpty) {
      final parts = q.correctMulti
          .where((idx) => idx < q.optionExps.length && q.optionExps[idx].isNotEmpty)
          .map((idx) => q.optionExps[idx])
          .toList();
      if (parts.isNotEmpty) correctOptExp = parts.join('\n\n');
    }
    final bool usingFallbackBreakdown = q.genExp.isEmpty && (correctOptExp?.isNotEmpty ?? false);
    final String breakdownText = q.genExp.isNotEmpty ? q.genExp : (correctOptExp ?? '');

    return Column(
      children: [
        // Customizable Smart Reminder & Streak Bar
        if (!_examActive && !_focusMode && HabitsService.instance.showReminderBar)
          InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => HabitsScreen(
                banks: _banks,
                onChanged: () {
                  if (mounted) setState(() {});
                },
              ),
            )),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: cs.secondaryContainer.withValues(alpha: 0.45),
              child: Row(
                children: [
                  Text(
                    '⚡${PomodoroService.instance.xp} XP',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: cs.primary),
                  ),
                  if (PomodoroService.instance.combo >= 2) ...[
                    const SizedBox(width: 6),
                    Text(
                      '🔥${PomodoroService.instance.combo}×',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Colors.orange.shade700),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        minHeight: 7,
                        value: (HabitsService.instance.todaySolved / HabitsService.instance.dailyGoal).clamp(0.0, 1.0),
                        backgroundColor: cs.outlineVariant.withValues(alpha: 0.4),
                        color: HabitsService.instance.todaySolved >= HabitsService.instance.dailyGoal ? Imp2SemanticColors.of(context).correctBadgeBg : cs.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    HabitsService.instance.todaySolved >= HabitsService.instance.dailyGoal
                        ? '🏆 ${HabitsService.instance.todaySolved}/${HabitsService.instance.dailyGoal}'
                        : '🎯 ${HabitsService.instance.todaySolved}/${HabitsService.instance.dailyGoal}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '📅${_effectiveStreakDays}d · 🛡️${PomodoroService.instance.streakShields}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        // Active Exam HUD Bar
        if (_examActive || _lastReportRows.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: cs.primaryContainer.withValues(alpha: 0.55),
            child: Row(
              children: [
                if (_examActive) ...[
                  ValueListenableBuilder<int>(
                    valueListenable: _examRemSecNotifier,
                    builder: (_, remSec, __) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.timer, size: 16, color: remSec <= 300 ? cs.error : cs.primary),
                        const SizedBox(width: 4),
                        Text(
                          _fmtTimer(remSec),
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: remSec <= 300 ? cs.error : cs.onSurface),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: Icon(_examPaused ? Icons.play_arrow : Icons.pause, size: 19),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      setState(() {
                        if (!_examPaused) {
                          _flushExamQTime();
                          _examPaused = true;
                        } else {
                          _examPaused = false;
                          _examQEnterAt = DateTime.now();
                        }
                      });
                    },
                  ),
                  ActionChip(
                    label: Text(isFlagged ? '🚩 Flagged' : '⚑ Flag', style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() {
                      if (isFlagged) {
                        _examFlags.remove(qk);
                      } else {
                        _examFlags.add(qk);
                      }
                    }),
                  ),
                  const Spacer(),
                  FilledButton(
                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => _finishExam(),
                    child: const Text('END', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                ] else if (_lastReportRows.isNotEmpty) ...[
                  Text(S.t('Exam Review Mode', 'وضع مراجعة الاختبار'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: _showExamReportDialog,
                    child: Text(S.t('📊 Report', '📊 التقرير'), style: const TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10)),
                    onPressed: () => _loadQuestions(),
                    child: Text(S.t('✕ Exit', '✕ خروج'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
                ],
              ],
            ),
          ),
        // Collapsible & Draggable Question Number Strip (HTML-style)
        if (!_examPaused && !_focusMode && _metas.length > 1)
          CollapsibleNavStrip(
            itemCount: _metas.length,
            currentIndex: _index,
            statusForIndex: (i) {
              final item = _metas[i];
              final ik = _mKey(item);
              if (strictNow) {
                return (_examStrictPicks.containsKey(ik) || (_examStrictMultiPicks[ik]?.isNotEmpty ?? false)) ? 'correct' : 'unanswered';
              }
              if (_examActive && _examFreshReset && !_examSessionAnswered.contains(ik)) {
                return 'unanswered';
              }
              final itWrg = ps.getWrongTriesByKeys(item.bankKey, item.qId).isNotEmpty;
              if (itWrg) return 'wrong';
              final itAns = ps.getAnswerByKeys(item.bankKey, item.qId);
              if (itAns != null) {
                return ps.usedAnyAid(item.bankKey, item.qId) ? 'aid' : 'correct';
              }
              return ps.usedAnyAid(item.bankKey, item.qId) ? 'aid' : 'unanswered';
            },
            isStarredForIndex: (i) => ps.getRating(_metas[i].qId) > 0,
            isFlaggedForIndex: (i) => _examFlags.contains(_mKey(_metas[i])),
            onSelect: _goTo,
          ),
        // Main Question Content or Pause Privacy Screen
        Expanded(
          child: _examPaused
              ? Center(
                  child: Card(
                    margin: const EdgeInsets.all(24),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.pause_circle_outline, size: 48),
                          const SizedBox(height: 10),
                          const Text('Exam Paused — Question Hidden', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: () => setState(() {
                              _examPaused = false;
                              _examQEnterAt = DateTime.now();
                            }),
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('Resume Exam'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : Builder(builder: (_) {
                  final twoPane = isExpanded && _tabletShowSidePane;
                  final leftScroll = SingleChildScrollView(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: isMedium ? 740 : double.infinity),
                        child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (ps.config.announcementText.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(10)),
                          child: Text(ps.config.announcementText, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cs.onPrimaryContainer)),
                        ),
                      // Meta & Tools Row (Bank, Topic, Hint, Clues, AI Tutor)
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Chip(label: Text(q.bankName, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)), visualDensity: VisualDensity.compact),
                          ActionChip(
                            avatar: const Icon(Icons.tag, size: 14),
                            label: Text(q.topic, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                            tooltip: S.t('Jump to this Topic', 'الانتقال إلى هذا الموضوع'),
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              _selectedChapter = q.chapter;
                              _selectedTopic = q.topic;
                              _loadQuestions();
                            },
                          ),
                          if (!strictNow && q.smartHints.isNotEmpty)
                            ActionChip(
                              label: Text('💡 Hint ($_hintStep/${q.smartHints.length})', style: const TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                final next = _hintStep < q.smartHints.length ? _hintStep + 1 : 0;
                                setState(() => _hintStep = next);
                                if (next > 0) {
                                  ps.recordAidUsed(q, 'hints');
                                  FirebaseService.instance.recordQuestionStat(q.qId, usedAid: true);
                                }
                              },
                            ),
                          if (!strictNow)
                            FilterChip(
                              label: Text(_recallMode ? '🧠 Recall ON' : '🧠 Recall', style: const TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              selected: _recallMode,
                              onSelected: (v) {
                                setState(() {
                                  _recallMode = v;
                                  _resetRecallGate();
                                });
                              },
                            ),
                          if (!strictNow && q.clues.isNotEmpty)
                            FilterChip(
                              label: const Text('🖍️ Clues', style: TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              selected: _showClues,
                              onSelected: (v) {
                                setState(() => _showClues = v);
                                if (v) {
                                  ps.recordAidUsed(q, 'clues');
                                  FirebaseService.instance.recordQuestionStat(q.qId, usedAid: true);
                                }
                              },
                            ),
                          if (!strictNow && (ps.config.enableAI || FirebaseService.instance.isAdmin))
                            ActionChip(
                              avatar: const Text('🤖', style: TextStyle(fontSize: 12)),
                              label: const Text('AI Tutor', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                showModalBottomSheet(
                                  context: context,
                                  isScrollControlled: true,
                                  useSafeArea: true,
                                  builder: (_) => AiTutorSheet(
                                    question: q,
                                    answered: answered,
                                    wasWrong: wrongTries.isNotEmpty,
                                    wrongPickIdx: wrongTries.isNotEmpty ? wrongTries.last : null,
                                    onAiUsed: () { ps.recordAidUsed(q, 'ai');
                                  FirebaseService.instance.recordQuestionStat(q.qId, usedAid: true); if (mounted) setState(() {}); },
                                    onNoteSaved: () {
                                      _syncNoteEditor();
                                      if (mounted) setState(() {});
                                    },
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      // Clinical Stem Card with Inline Red-Underlined Clues
                      Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: cs.outlineVariant)),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () {
                                      setState(() => _textScale = (_textScale - 0.1).clamp(0.85, 1.45));
                                      ProgressService.instance.setTextScale(_textScale);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      child: Text('A−', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
                                    ),
                                  ),
                                  Text('${(_textScale * 100).round()}%', style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant)),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () {
                                      setState(() => _textScale = (_textScale + 0.1).clamp(0.85, 1.45));
                                      ProgressService.instance.setTextScale(_textScale);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      child: Text('A+', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              ClinicalContentView(
                                html: q.stemHtml,
                                plainText: q.stem,
                                clues: strictNow ? const [] : q.clues,
                                showClues: !strictNow && (_showClues || _effectiveRecallMode),
                                fontSize: 15.0 * _textScale,
                                imgKeys: q.stemImgKeys,
                                onImageTap: _openImageZoom,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (!strictNow && _hintStep > 0 && q.smartHints.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: cs.secondaryContainer.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(12)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: List.generate(
                              _hintStep,
                              (i) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text('💡 Step ${i + 1}: ${q.smartHints[i]}', style: const TextStyle(fontSize: 13)),
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      // Multi-select instruction banner (Davidson multi-answer questions!)
                      if (q.correctMulti.length > 1)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: cs.primary.withValues(alpha: 0.35)),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.checklist_rounded, size: 16, color: cs.primary),
                              const SizedBox(width: 6),
                              Text(
                                S.t(
                                  'Select ${q.correctMulti.length} correct answers (${(strictNow ? (_examStrictMultiPicks[qk]?.length ?? 0) : (_tutorMultiPicks[qk]?.length ?? 0))}/${q.correctMulti.length})',
                                  'اختر ${q.correctMulti.length} إجابات صحيحة (${(strictNow ? (_examStrictMultiPicks[qk]?.length ?? 0) : (_tutorMultiPicks[qk]?.length ?? 0))}/${q.correctMulti.length})',
                                ),
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.primary),
                              ),
                            ],
                          ),
                        ),
                      // Community Peer Difficulty Chip (shown after answering!)
                      if (!strictNow && answered)
                        Builder(builder: (_) {
                          final cst = FirebaseService.instance.getCachedQuestionStat(q.qId);
                          final att = cst?['attempts'] ?? 0;
                          if (att <= 0) return const SizedBox.shrink();
                          final wrg = cst?['wrong'] ?? 0;
                          final aids = cst?['aids'] ?? 0;
                          final corPct = ((att - wrg) * 100 / att).round().clamp(0, 100);
                          final aidPct = (aids * 100 / att).round().clamp(0, 100);
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: cs.secondaryContainer.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '👥 ${S.t('Community', 'إحصائيات المستخدمين')}: $corPct% ${S.t('correct', 'صحيح')} · $aidPct% ${S.t('used aids', 'بمساعدة')} (n=$att)',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: cs.onSecondaryContainer),
                            ),
                          );
                        }),
                      // Two-Stage Active Recall (Clue-First) Gate
                      if (_effectiveRecallMode && !strictNow && !answered && !_recallRevealed)
                        Container(
                          margin: const EdgeInsets.only(top: 4, bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: cs.primary.withValues(alpha: 0.5), width: 1.4),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.psychology_rounded, size: 20, color: cs.primary),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      S.t('Active Recall (Clue-First)', 'الاسترجاع النشط (المؤشرات أولاً)'),
                                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: cs.onSurface),
                                    ),
                                  ),
                                  ValueListenableBuilder<int>(
                                    valueListenable: _recallSecsN,
                                    builder: (_, secs, __) => secs > 0
                                        ? Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: cs.primary.withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(20),
                                            ),
                                            child: Text('${secs}s', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: cs.primary)),
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                S.t(
                                  'Formulate your diagnosis or next step mentally using the highlighted clues before viewing the choices.',
                                  'حدّد التشخيص أو الخطوة العلاجية ذهنياً اعتماداً على المؤشرات المظلّلة قبل رؤية الخيارات.',
                                ),
                                style: TextStyle(fontSize: 12.5, height: 1.45, color: cs.onSurfaceVariant),
                              ),
                              const SizedBox(height: 10),
                              FilledButton.icon(
                                onPressed: () {
                                  _recallTimer?.cancel();
                                  _recallTimer = null;
                                  setState(() {
                                    _recallSecsN.value = 0;
                                    _recallRevealed = true;
                                  });
                                },
                                icon: const Icon(Icons.visibility_rounded, size: 17),
                                label: Text(S.t('Reveal Options', 'إظهار الخيارات')),
                              ),
                            ],
                          ),
                        )
                      else
                      // Options A-E
                      ...List.generate(q.options.length, (i) {
                        final isRight = q.isOptionCorrect(i);
                        final isTriedWrong = wrongTries.contains(i);
                        final isStrictSelected = strictNow && (q.correctMulti.length > 1 ? (_examStrictMultiPicks[qk]?.contains(i) ?? false) : strictPick == i);
                        final showRight = !strictNow && answered && isRight;
                        final showWrong = !strictNow && (isTriedWrong || (answered && ans == i && !isRight));
                        final optExp = i < q.optionExps.length ? q.optionExps[i] : '';
                        final showOptExp = !strictNow && (answered || isTriedWrong) && optExp.isNotEmpty;
                        final deferToBreakdown = showOptExp && isRight && usingFallbackBreakdown && answered;

                        Color borderColor = cs.outlineVariant;
                        Color? fillColor;
                        if (isStrictSelected) {
                          borderColor = cs.primary;
                          fillColor = cs.primaryContainer.withValues(alpha: 0.45);
                        } else if (showRight) {
                          borderColor = Imp2SemanticColors.of(context).correctBadgeBg;
                          fillColor = Colors.green.withValues(alpha: 0.12);
                        } else if (showWrong) {
                          borderColor = cs.error;
                          fillColor = cs.error.withValues(alpha: 0.10);
                        }
                        final isTutorMultiPicked = !strictNow && !answered && q.correctMulti.length > 1 && (_tutorMultiPicks[qk]?.contains(i) ?? false);
                        final isCrossed = _crossedOut[qk]?.contains(i) ?? false;
                        if (isTutorMultiPicked) {
                          borderColor = cs.primary;
                          fillColor = cs.primaryContainer.withValues(alpha: 0.35);
                        }
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onLongPress: () {
                              setState(() {
                                final s = _crossedOut.putIfAbsent(qk, () => <int>{});
                                if (s.contains(i)) {
                                  s.remove(i);
                                } else {
                                  s.add(i);
                                }
                              });
                            },
                            onTap: (!strictNow && (answered || isTriedWrong))
                                ? null
                                : () async {
                                    if (strictNow) {
                                      setState(() {
                                        if (q.correctMulti.length > 1) {
                                          final set = _examStrictMultiPicks.putIfAbsent(qk, () => <int>{});
                                          if (set.contains(i)) {
                                            set.remove(i);
                                          } else {
                                            set.add(i);
                                          }
                                        } else {
                                          if (_examStrictPicks[qk] == i) {
                                            _examStrictPicks.remove(qk);
                                          } else {
                                            _examStrictPicks[qk] = i;
                                          }
                                        }
                                      });
                                      return;
                                    }
                                    if (q.correctMulti.length > 1) {
                                      final picks = _tutorMultiPicks.putIfAbsent(qk, () => <int>{});
                                      if (picks.contains(i)) {
                                        setState(() => picks.remove(i));
                                        return;
                                      }
                                      setState(() => picks.add(i));
                                      if (picks.length < q.correctMulti.length) return;
                                      final expected = q.correctMulti.toSet();
                                      final allRight = picks.length == expected.length && picks.every(expected.contains);
                                      if (allRight) {
                                        await ps.recordCorrect(q, picks.first, clearWrong: true);
                                      } else {
                                        final wrongPick = picks.firstWhere((p) => !expected.contains(p), orElse: () => picks.first);
                                        await ps.recordWrong(q, wrongPick);
                                      }
                                      FirebaseService.instance.recordQuestionStat(q.qId, attempted: true, wrong: !allRight);
                                      final rewardMsg = await PomodoroService.instance.recordQuestionAnswer(allRight);
                                      final hitGoal = await HabitsService.instance.recordDailySolve();
                                      if (!hitGoal && rewardMsg != null && mounted && !_examActive) {
                                        final isGold = PomodoroService.instance.lastRewardGold;
                                        ScaffoldMessenger.of(context)
                                          ..hideCurrentSnackBar()
                                          ..showSnackBar(SnackBar(
                                            content: Text(rewardMsg, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                                            backgroundColor: isGold ? const Color(0xFFB45309) : null,
                                            duration: const Duration(milliseconds: 2000),
                                            behavior: SnackBarBehavior.floating,
                                          ));
                                      }
      _scheduleReadinessRefresh();
                                      if (hitGoal && mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('🎉 Daily Goal Reached! 🔥 ${HabitsService.instance.streakDays}-day streak protected!')),
                                        );
                                      }
                                      FirebaseService.instance.syncProgress();
                                      if (mounted) setState(() {});
                                      return;
                                    }
                                    if (isRight) {
                                      if (_examActive) { _examSessionAnswered.add(qk); _persistActiveExamState(); }
await ps.recordCorrect(q, i);
                                    } else {
                                      if (_examActive) { _examSessionAnswered.add(qk); _persistActiveExamState(); }
await ps.recordWrong(q, i);
                                    }
                                    FirebaseService.instance.recordQuestionStat(q.qId, attempted: true, wrong: !isRight);
                                    final rewardMsg = await PomodoroService.instance.recordQuestionAnswer(isRight);
                                    final hitGoal = await HabitsService.instance.recordDailySolve();
                                    if (!hitGoal && rewardMsg != null && mounted && !_examActive) {
                                      final isGold = PomodoroService.instance.lastRewardGold;
                                      ScaffoldMessenger.of(context)
                                        ..hideCurrentSnackBar()
                                        ..showSnackBar(SnackBar(
                                          content: Text(rewardMsg, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                                          backgroundColor: isGold ? const Color(0xFFB45309) : null,
                                          duration: const Duration(milliseconds: 2000),
                                          behavior: SnackBarBehavior.floating,
                                        ));
                                    }
      _scheduleReadinessRefresh();
                                    if (hitGoal && mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('🎉 Daily Goal Reached! 🔥 ${HabitsService.instance.streakDays}-day streak protected!')),
                                      );
                                    }
                                    FirebaseService.instance.syncProgress();
                                    if (mounted) setState(() {});
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              foregroundDecoration: isCrossed ? BoxDecoration(color: cs.surface.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(12)) : null,
                              decoration: BoxDecoration(
                                color: fillColor,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: borderColor, width: (isStrictSelected || showRight || showWrong) ? 1.6 : 1),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 13,
                                        backgroundColor: isStrictSelected
                                            ? cs.primary
                                            : showRight
                                                ? Imp2SemanticColors.of(context).correctBadgeBg
                                                : showWrong
                                                    ? cs.error
                                                    : cs.surfaceContainerHighest,
                                        child: Text(
                                          showRight ? '✓' : (showWrong ? '✕' : String.fromCharCode(65 + i)),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: (isStrictSelected || showRight || showWrong) ? Colors.white : cs.onSurface,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(q.options[i], style: TextStyle(fontSize: 14.5 * _textScale, height: 1.55, letterSpacing: 0.12))),
                                      if (isStrictSelected)
                                        Text('Selected', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: cs.primary)),
                                    ],
                                  ),
                                  if (showOptExp) ...[
                                    const SizedBox(height: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: isRight ? Colors.green.withValues(alpha: 0.16) : cs.error.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        isRight ? 'Why Correct' : 'Distractor',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: isRight ? Imp2SemanticColors.of(context).correctInk : cs.error,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      deferToBreakdown ? 'See Clinical Breakdown below.' : optExp,
                                      style: TextStyle(
                                        fontSize: 13.0 * _textScale,
                                        fontStyle: deferToBreakdown ? FontStyle.italic : FontStyle.normal,
                                        color: cs.onSurfaceVariant,
                                        height: 1.58,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                      if (!strictNow && !_examReviewUnlocked && (answered || wrongTries.isNotEmpty))
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 6,
                          children: [
                            if (answered && wrongTries.isEmpty)
                              TextButton.icon(
                                onPressed: () async {
                                  await ps.markLuckyGuess(q);
                                  FirebaseService.instance.syncProgress();
                                  if (mounted) {
                                    ScaffoldMessenger.of(context)
                                      ..hideCurrentSnackBar()
                                      ..showSnackBar(SnackBar(
                                        content: Text(S.t('🎲 Scheduled for early FSRS review (tomorrow)!', '🎲 تمت الجدولة لمراجعة FSRS قريبة (غداً)!')),
                                        duration: const Duration(milliseconds: 1800),
                                        behavior: SnackBarBehavior.floating,
                                      ));
                                  }
                                },
                                icon: const Icon(Icons.casino_outlined, size: 17),
                                label: Text(S.t('Lucky Guess? Review Soon', 'تخمين؟ راجعه قريباً')),
                              ),
                            TextButton.icon(
                              onPressed: () async {
                                await ps.resetQuestion(q);
                                _tutorMultiPicks.remove(_qKey(q));
                                _crossedOut.remove(_qKey(q));
                                _scheduleReadinessRefresh();
                                FirebaseService.instance.syncProgress();
                                if (mounted) setState(() {});
                              },
                              icon: const Icon(Icons.refresh, size: 17),
                              label: Text(S.t('Reset Question', 'إعادة السؤال')),
                            ),
                          ],
                        ),
                      // 🎯 Key Clinical Takeaway (Error-Driven Neuroplasticity on missed questions)
                      if (!strictNow && wrongTries.isNotEmpty && (answered || _examReviewUnlocked))
                        Builder(builder: (context) {
                          final corrText = (q.correctIdx != null && q.correctIdx! >= 0 && q.correctIdx! < q.options.length)
                              ? q.options[q.correctIdx!]
                              : '';
                          final rawPearl = q.genExp.trim().split(RegExp(r'(?<=[.!?])\s+')).first.trim();
                          final pearl = rawPearl.length > 220 ? '${rawPearl.substring(0, 217)}…' : rawPearl;
                          if (corrText.isEmpty && pearl.isEmpty) return const SizedBox.shrink();
                          return Container(
                            margin: const EdgeInsets.only(top: 4, bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: cs.tertiaryContainer.withValues(alpha: 0.42),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: cs.tertiary.withValues(alpha: 0.45)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  S.t('🎯 Key Clinical Takeaway', '🎯 القاعدة السريرية الذهبية'),
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.tertiary),
                                ),
                                if (corrText.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    '${S.t('Correct Answer', 'الإجابة الصحيحة')}: $corrText',
                                    style: TextStyle(fontSize: 12.5 * _textScale, fontWeight: FontWeight.w700, color: cs.onSurface),
                                  ),
                                ],
                                if (pearl.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    pearl,
                                    style: TextStyle(fontSize: 12.5 * _textScale, color: cs.onSurfaceVariant, height: 1.45),
                                  ),
                                ],
                              ],
                            ),
                          );
                        }),
                      // Clinical Breakdown (⚡ Concise | 📖 Full)
                      if (!twoPane && !strictNow && answered && breakdownText.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: cs.outlineVariant)),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    const Text('Clinical Breakdown', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        InkWell(
                                          borderRadius: BorderRadius.circular(8),
                                          onTap: () {
                                            setState(() => _textScale = (_textScale - 0.1).clamp(0.85, 1.45));
                                            ps.setTextScale(_textScale);
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                            child: Text('A−', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
                                          ),
                                        ),
                                        Text('${(_textScale * 100).round()}%', style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant)),
                                        InkWell(
                                          borderRadius: BorderRadius.circular(8),
                                          onTap: () {
                                            setState(() => _textScale = (_textScale + 0.1).clamp(0.85, 1.45));
                                            ps.setTextScale(_textScale);
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                            child: Text('A+', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
                                          ),
                                        ),
                                      ],
                                    ),
                                    SegmentedButton<bool>(
                                      segments: const [
                                        ButtonSegment(value: true, label: Text('⚡ Concise', style: TextStyle(fontSize: 11))),
                                        ButtonSegment(value: false, label: Text('📖 Full', style: TextStyle(fontSize: 11))),
                                      ],
                                      selected: {_concise},
                                      onSelectionChanged: (v) async {
                                        setState(() => _concise = v.first);
                                        await ps.setConciseMode(v.first);
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                ClinicalContentView(
                                  html: (!_concise && q.genExpHtml.isNotEmpty) ? ClinicalUpdates.cleanOcr(q.qId, q.genExpHtml) : null,
                                  plainText: ClinicalUpdates.cleanOcr(q.qId, _conciseText(breakdownText)),
                                  fontSize: 14.5 * _textScale,
                                  imgKeys: q.expImgKeys,
                                  onImageTap: _openImageZoom,
                                ),
                                _buildGuidelinePearlCard(q.qId, cs),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (!twoPane) ...[
                      const SizedBox(height: 14),
                      // Unified Difficulty & Clinical Note Card + Report Button
                      Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: cs.outlineVariant)),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(S.t('⭐ Difficulty & Clinical Note', '⭐ الصعوبة والملاحظات السريرية'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                                  Builder(builder: (_) {
                                    final shownStars = ps.difficultyMode == 'personal' ? rating : ps.getActiveDifficultyStars(q);
                                    return Row(
                                      children: List.generate(
                                        5,
                                        (idx) {
                                        return GestureDetector(
                                          onTap: () async {
                                            if (ps.difficultyMode != 'personal') await ps.setDifficultyMode('personal');
                                            final next = rating == idx + 1 ? 0 : idx + 1;
                                            await ps.setRating(q, next);
                                            FirebaseService.instance.syncProgress();
                                            if (mounted) setState(() {});
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 2),
                                            child: Icon(
                                              idx < shownStars ? Icons.star : Icons.star_border,
                                              color: ps.difficultyMode == 'smart' ? Colors.deepOrange.shade600 : (ps.difficultyMode == 'community' ? Colors.blue.shade600 : Colors.amber.shade700),
                                              size: 22,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    );
                                  }),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  for (final dm in [
                                    ('smart', S.t('🧠 Smart', '🧠 ذكي')),
                                    ('community', S.t('👥 Users', '👥 المستخدمين')),
                                    ('personal', S.t('👤 My Rating', '👤 تصنيفي')),
                                  ])
                                    ChoiceChip(
                                      label: Text(dm.$2, style: const TextStyle(fontSize: 10.5)),
                                      visualDensity: VisualDensity.compact,
                                      selected: ps.difficultyMode == dm.$1,
                                      onSelected: (_) async {
                                        await ps.setDifficultyMode(dm.$1);
                                        if (mounted) setState(() {});
                                      },
                                    ),
                                  if (ps.getAidPoints(q.bankKey, q.qId) > 0)
                                    Chip(
                                      label: Text('+${ps.getAidPoints(q.bankKey, q.qId).toStringAsFixed(1)} ${S.t('aid pts', 'نقاط مساعدة')}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                                      visualDensity: VisualDensity.compact,
                                      backgroundColor: Colors.amber.withValues(alpha: 0.18),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: _pearlTags.map((t) {
                                  final active = tags.contains(t.$1);
                                  return FilterChip(
                                    label: Text(t.$2, style: const TextStyle(fontSize: 11)),
                                    visualDensity: VisualDensity.compact,
                                    selected: active,
                                    onSelected: (sel) async {
                                      final next = List<String>.from(tags);
                                      if (sel) {
                                        next.add(t.$1);
                                      } else {
                                        next.remove(t.$1);
                                      }
                                      await ps.saveNoteAndTags(q, _noteCtrl.text, next);
                                      FirebaseService.instance.syncProgress();
                                      if (mounted) setState(() {});
                                    },
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _noteCtrl,
                                maxLines: 3,
                                decoration: const InputDecoration(
                                  hintText: 'Write a personal clinical pearl, cutoff, or guideline update…',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onChanged: (val) {
                                  _noteSyncDebounce?.cancel();
                                  _noteSyncDebounce = Timer(const Duration(milliseconds: 600), () async {
                                    await ps.saveNoteAndTags(q, val, ps.getTags(q.qId));
                                    FirebaseService.instance.syncProgress();
                                  });
                                },
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: cs.error,
                                      side: BorderSide(color: cs.error.withValues(alpha: 0.5)),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    onPressed: () => showDialog(context: context, builder: (_) => ReportDialog(question: q)),
                                    icon: const Icon(Icons.flag_outlined, size: 16),
                                    label: const Text('Report', style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      ],
                    ],
                  ),
                      ),
                    ),
                  );
                  if (!twoPane) return leftScroll;

                  // RIGHT SUPPORTING PANE FOR TABLET / iPAD (Breakdown | AI Tutor | Notes — Resizable & Collapsible)
                  final safeSideTab = _tabletSideTab.clamp(0, 2);
                  final rightPane = Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: SegmentedButton<int>(
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(value: 0, label: Text('📖 Explain', style: TextStyle(fontSize: 11.5))),
                                  ButtonSegment(value: 1, label: Text('🤖 AI', style: TextStyle(fontSize: 11.5))),
                                  ButtonSegment(value: 2, label: Text('📝 Notes', style: TextStyle(fontSize: 11.5))),
                                ],
                                selected: {safeSideTab},
                                onSelectionChanged: (v) => setState(() => _tabletSideTab = v.first),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                              tooltip: S.t('Hide Panel', 'إخفاء اللوحة'),
                              icon: const Icon(Icons.chevron_right_rounded, size: 20),
                              onPressed: () => setState(() => _rightPaneHidden = true),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: _tabletSideTab == 0
                            ? SingleChildScrollView(
                                padding: const EdgeInsets.all(14),
                                child: strictNow
                                    ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Explanations are hidden during Strict Exam Mode.', textAlign: TextAlign.center)))
                                    : !answered
                                        ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Select an answer on the left to view the Clinical Breakdown side-by-side.', textAlign: TextAlign.center)))
                                        : breakdownText.isEmpty
                                            ? const Center(child: Text('No general explanation for this item.'))
                                            : Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                    children: [
                                                      const Text('Clinical Breakdown', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                                                      SegmentedButton<bool>(
                                                        segments: const [
                                                          ButtonSegment(value: true, label: Text('⚡ Concise', style: TextStyle(fontSize: 11))),
                                                          ButtonSegment(value: false, label: Text('📖 Full', style: TextStyle(fontSize: 11))),
                                                        ],
                                                        selected: {_concise},
                                                        onSelectionChanged: (v) async {
                                                          setState(() => _concise = v.first);
                                                          await ps.setConciseMode(v.first);
                                                        },
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 12),
                                                  ClinicalContentView(
                                                    html: (!_concise && q.genExpHtml.isNotEmpty) ? ClinicalUpdates.cleanOcr(q.qId, q.genExpHtml) : null,
                                                    plainText: ClinicalUpdates.cleanOcr(q.qId, _conciseText(breakdownText)),
                                                    fontSize: 14.5 * _textScale,
                                                    imgKeys: q.expImgKeys,
                                                    onImageTap: _openImageZoom,
                                                  ),
                                                  _buildGuidelinePearlCard(q.qId, cs),
                                                ],
                                              ),
                              )
                            : _tabletSideTab == 1
                                ? (strictNow
                                    ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('AI Tutor is disabled during Strict Exam Mode.')))
                                    : AiTutorSheet(
                                        key: ValueKey('tablet_ai_${q.qId}'),
                                        question: q,
                                        answered: answered,
                                        wasWrong: wrongTries.isNotEmpty,
                                        wrongPickIdx: wrongTries.isNotEmpty ? wrongTries.last : null,
                                        embedded: true,
                                        onAiUsed: () { ps.recordAidUsed(q, 'ai');
                                  FirebaseService.instance.recordQuestionStat(q.qId, usedAid: true); if (mounted) setState(() {}); },
                                    onNoteSaved: () {
                                          _syncNoteEditor();
                                          if (mounted) setState(() {});
                                        },
                                      ))
                                : _tabletSideTab == 2
                                    ? SingleChildScrollView(
                                        padding: const EdgeInsets.all(14),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                const Text('⭐ Difficulty & Pearls', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                                                Row(
                                                  children: List.generate(
                                                    5,
                                                    (idx) => GestureDetector(
                                                      onTap: () async {
                                                        final next = rating == idx + 1 ? 0 : idx + 1;
                                                        await ps.setRating(q, next);
                                                        FirebaseService.instance.syncProgress();
                                                        if (mounted) setState(() {});
                                                      },
                                                      child: Padding(
                                                        padding: const EdgeInsets.symmetric(horizontal: 2),
                                                        child: Icon(idx < rating ? Icons.star : Icons.star_border, color: Colors.amber.shade700, size: 24),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 10),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: _pearlTags.map((t) {
                                                final active = tags.contains(t.$1);
                                                return FilterChip(
                                                  label: Text(t.$2, style: const TextStyle(fontSize: 11.5)),
                                                  visualDensity: VisualDensity.compact,
                                                  selected: active,
                                                  onSelected: (sel) async {
                                                    final next = List<String>.from(tags);
                                                    if (sel) {
                                                      next.add(t.$1);
                                                    } else {
                                                      next.remove(t.$1);
                                                    }
                                                    await ps.saveNoteAndTags(q, _noteCtrl.text, next);
                                                    FirebaseService.instance.syncProgress();
                                                    if (mounted) setState(() {});
                                                  },
                                                );
                                              }).toList(),
                                            ),
                                            const SizedBox(height: 12),
                                            TextField(
                                              controller: _noteCtrl,
                                              maxLines: 8,
                                              decoration: const InputDecoration(
                                                hintText: 'Write clinical pearls, cutoffs, or guideline updates side-by-side…',
                                                border: OutlineInputBorder(),
                                              ),
                                              onChanged: (val) {
                                                _noteSyncDebounce?.cancel();
                                                _noteSyncDebounce = Timer(const Duration(milliseconds: 600), () async {
                                                  await ps.saveNoteAndTags(q, val, ps.getTags(q.qId));
                                                  FirebaseService.instance.syncProgress();
                                                });
                                              },
                                            ),
                                            const SizedBox(height: 12),
                                            Align(
                                              alignment: Alignment.centerRight,
                                              child: OutlinedButton.icon(
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: cs.error,
                                                  side: BorderSide(color: cs.error.withValues(alpha: 0.5)),
                                                ),
                                                onPressed: () => showDialog(context: context, builder: (_) => ReportDialog(question: q)),
                                                icon: const Icon(Icons.flag_outlined, size: 16),
                                                label: const Text('Report Question'),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                      ),
                    ],
                  );

                  return LayoutBuilder(
                    builder: (ctx, box) {
                      final totalW = box.maxWidth;
                      if (_rightPaneHidden) {
                        return Stack(
                          children: [
                            Positioned.fill(child: leftScroll),
                            Positioned(
                              right: 0,
                              top: box.maxHeight * 0.38,
                              child: GestureDetector(
                                onHorizontalDragUpdate: (d) {
                                  if (d.delta.dx < -4) {
                                    setState(() {
                                      _rightPaneHidden = false;
                                      _rightPaneFraction = _rightPaneFraction.clamp(0.28, 0.65);
                                    });
                                  }
                                },
                                onTap: () => setState(() {
                                  _rightPaneHidden = false;
                                  _rightPaneFraction = _rightPaneFraction.clamp(0.28, 0.65);
                                }),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 14),
                                  decoration: BoxDecoration(
                                    color: cs.primaryContainer,
                                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
                                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 8)],
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.chevron_left_rounded, size: 18, color: cs.onPrimaryContainer),
                                      const SizedBox(height: 4),
                                      RotatedBox(
                                        quarterTurns: 3,
                                        child: Text(
                                          'Explain · AI',
                                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: cs.onPrimaryContainer),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      }
                      final rightW = (totalW * _rightPaneFraction).clamp(220.0, totalW * 0.68);
                      return Row(
                        children: [
                          Expanded(child: leftScroll),
                          MouseRegion(
                            cursor: SystemMouseCursors.resizeColumn,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onHorizontalDragUpdate: (d) {
                                if (totalW <= 0) return;
                                final nextFrac = _rightPaneFraction - (d.delta.dx / totalW);
                                setState(() {
                                  if (nextFrac < 0.17) {
                                    _rightPaneHidden = true;
                                  } else {
                                    _rightPaneFraction = nextFrac.clamp(0.22, 0.68);
                                  }
                                });
                              },
                              onDoubleTap: () => setState(() => _rightPaneFraction = 0.44),
                              child: Container(
                                width: 14,
                                color: Colors.transparent,
                                alignment: Alignment.center,
                                child: Container(
                                  width: 4,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: cs.outlineVariant,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: rightW, child: rightPane),
                        ],
                      );
                    },
                  );
                }),
        ),
      ],
    );
  }
}
