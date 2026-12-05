import 'dart:math';
import 'package:flutter/material.dart';
import '../data/db_service.dart';
import '../data/models.dart';
import '../services/app_strings.dart';
import '../services/firebase_service.dart';
import '../services/progress_service.dart';

class ExamConfigResult {
  final List<QuestionItem> questions;
  final int minutes;
  final bool strictMode;
  final String title;
  final String statusFilter; // all | unanswered | wrong | used_aids | starred | notes
  final bool isGroupExam;
  final Map<String, dynamic>? resumedExam; // non-null when resuming/reviewing a saved exam
  final bool resetFromScratch; // true when retaking a saved exam fresh from Q1

  const ExamConfigResult({
    required this.questions,
    required this.minutes,
    required this.strictMode,
    required this.title,
    this.statusFilter = 'all',
    this.isGroupExam = false,
    this.resumedExam,
    this.resetFromScratch = false,
  });
}

class ExamSetupSheet extends StatefulWidget {
  final List<BankInfo> banks;
  final List<String> currentBankKeys;
  final VoidCallback? onOpenGroupExam;

  const ExamSetupSheet({
    super.key,
    required this.banks,
    required this.currentBankKeys,
    this.onOpenGroupExam,
  });

  @override
  State<ExamSetupSheet> createState() => _ExamSetupSheetState();
}

class _ExamSetupSheetState extends State<ExamSetupSheet> {
  bool _strict = true;
  // Multi-bank selection (empty = no banks selected)
  final Set<String> _selectedBankKeys = {};
  String _statusFilter = 'all'; // all | unanswered | wrong | used_aids | starred | notes
  int _starRating = 0; // 0 = all starred (1-5★), or 1..5
  int _count = 100;
  int _minutes = 150;
  bool _manualMinutes = false;
  bool _busy = false;
  bool _loadingPool = true;

  // All metas across all 14 banks (cached once on open for instant live recomputation!)
  List<QuestionMeta> _allMetas = [];
  // Live filtered counts under current _statusFilter & _starRating
  Map<String, int> _bankLiveCounts = {};
  int _allBanksLiveCount = 0;
  // Chapters & topics for selected bank scope under current status filter
  List<MapEntry<String, int>> _chapterEntries = [];
  final Set<String> _selectedChapters = {};
  List<MapEntry<String, int>> _topicEntries = []; // key = 'chapter::topic'
  final Set<String> _selectedTopics = {};

  final TextEditingController _topicSearchCtrl = TextEditingController();
  final TextEditingController _examNameCtrl = TextEditingController();
  String _topicQuery = '';
  List<Map<String, dynamic>> _savedExams = [];

  @override
  void initState() {
    super.initState();
    _savedExams = ProgressService.instance.savedExams;
    if (widget.currentBankKeys.isNotEmpty) {
      _selectedBankKeys.addAll(widget.currentBankKeys);
    } else {
      _selectedBankKeys.addAll(widget.banks.map((b) => b.key));
    }
    _initData();
  }

  @override
  void dispose() {
    _topicSearchCtrl.dispose();
    _examNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    final metas = await DbService.instance.getQuestionMetas();
    if (!mounted) return;
    _allMetas = metas;
    _recomputeLiveCounts(selectAllChapters: true, selectAllTopics: true);
  }

  List<String> _activeBankKeys() => _selectedBankKeys.toList();

  void _recomputeLiveCounts({
    bool selectAllChapters = false,
    bool selectAllTopics = false,
    bool keepChapterSelection = false,
  }) {
    final ps = ProgressService.instance;
    final bCounts = <String, int>{};
    int totalAll = 0;
    final activeKeys = _activeBankKeys();
    final activeSet = activeKeys.toSet();

    final chCounts = <String, int>{};
    final topCountsByCh = <String, Map<String, int>>{};

    for (final m in _allMetas) {
      if (!ps.matchesStatusFilter(m, _statusFilter, starRating: _starRating)) {
        continue;
      }
      totalAll++;
      bCounts[m.bankKey] = (bCounts[m.bankKey] ?? 0) + 1;
      if (activeSet.isNotEmpty && activeSet.contains(m.bankKey)) {
        chCounts[m.chapter] = (chCounts[m.chapter] ?? 0) + 1;
        final tMap = topCountsByCh.putIfAbsent(m.chapter, () => <String, int>{});
        tMap[m.topic] = (tMap[m.topic] ?? 0) + 1;
      }
    }

    final sortedChapters = chCounts.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final validChNames = sortedChapters.map((e) => e.key).toSet();

    if (selectAllChapters) {
      _selectedChapters
        ..clear()
        ..addAll(validChNames);
    } else if (keepChapterSelection) {
      _selectedChapters.removeWhere((c) => !validChNames.contains(c));
    } else {
      _selectedChapters.removeWhere((c) => !validChNames.contains(c));
      if (_selectedChapters.isEmpty && validChNames.isNotEmpty) {
        _selectedChapters.addAll(validChNames);
      }
    }

    final prevAllTopics = _topicEntries.map((e) => e.key).toSet();
    final prevSelTopics = Set<String>.from(_selectedTopics);

    final newTopics = <MapEntry<String, int>>[];
    final singleChapter = _selectedChapters.length == 1 ? _selectedChapters.first : null;
    for (final ch in sortedChapters) {
      if (!_selectedChapters.contains(ch.key)) continue;
      final tMap = topCountsByCh[ch.key];
      if (tMap == null) continue;
      final tList = tMap.entries.toList();
      if (singleChapter != null) {
        DbService.sortTopicEntries(tList, singleChapter);
      }
      for (final te in tList) {
        newTopics.add(MapEntry('${ch.key}::${te.key}', te.value));
      }
    }
    if (singleChapter == null) {
      newTopics.sort((a, b) {
        final ta = a.key.split('::').last.toLowerCase();
        final tb = b.key.split('::').last.toLowerCase();
        return ta.compareTo(tb);
      });
    }

    _selectedTopics.clear();
    if (selectAllTopics) {
      _selectedTopics.addAll(newTopics.map((e) => e.key));
    } else {
      for (final te in newTopics) {
        if (!prevAllTopics.contains(te.key) || prevSelTopics.contains(te.key)) {
          _selectedTopics.add(te.key);
        }
      }
    }

    _bankLiveCounts = bCounts;
    _allBanksLiveCount = totalAll;
    _chapterEntries = sortedChapters;
    _topicEntries = newTopics;
    _loadingPool = false;

    _syncAutoMinutes();
    if (mounted) setState(() {});
  }

  int get _availableCount {
    int sum = 0;
    for (final te in _topicEntries) {
      if (_selectedTopics.contains(te.key)) sum += te.value;
    }
    return sum;
  }

  int get _effectiveQCount {
    final avail = _availableCount;
    if (avail <= 0) return 0;
    if (_count <= 0) return avail;
    return min(_count, avail);
  }

  int _calcAutoMinutes(int qCount) => qCount <= 0 ? 0 : max(1, (qCount * 1.5).ceil());

  void _syncAutoMinutes() {
    if (!_manualMinutes) {
      final eff = _effectiveQCount;
      _minutes = eff > 0 ? _calcAutoMinutes(eff) : _calcAutoMinutes(_count > 0 ? _count : 20);
    }
  }

  List<MapEntry<String, int>> get _visibleTopicEntries {
    final q = _topicQuery.trim().toLowerCase();
    if (q.isEmpty) return _topicEntries;
    return _topicEntries.where((e) {
      final parts = e.key.split('::');
      final ch = parts.first.toLowerCase();
      final tp = parts.length > 1 ? parts.sublist(1).join('::').toLowerCase() : '';
      return tp.contains(q) || ch.contains(q);
    }).toList();
  }

  void _applyPreset({required bool strict, required int count, bool allBanks = false}) {
    _strict = strict;
    _count = count;
    _manualMinutes = false;
    _statusFilter = 'all';
    _starRating = 0;
    if (allBanks) {
      _selectedBankKeys
        ..clear()
        ..addAll(widget.banks.map((b) => b.key));
    }
    _recomputeLiveCounts(selectAllChapters: true, selectAllTopics: true);
  }

  Future<void> _start({bool asGroup = false}) async {
    if (_effectiveQCount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.t('No matching questions for this filter.', 'لا توجد أسئلة مطابقة لهذا الفلتر.'))),
      );
      return;
    }
    setState(() => _busy = true);
    final ps = ProgressService.instance;
    final activeSet = _activeBankKeys().toSet();

    final pool = _allMetas.where((m) {
      if (activeSet.isEmpty || !activeSet.contains(m.bankKey)) return false;
      if (!_selectedChapters.contains(m.chapter)) return false;
      if (!_selectedTopics.contains('${m.chapter}::${m.topic}')) return false;
      return ps.matchesStatusFilter(m, _statusFilter, starRating: _starRating);
    }).toList();

    pool.shuffle(Random());
    final pickedMetas = (_count > 0 && pool.length > _count) ? pool.sublist(0, _count) : pool;
    final rawPicked = await DbService.instance.getQuestionsByPks(pickedMetas.map((m) => m.pk).toList());
    // Preserve exact shuffled order!
    final byPk = {for (final q in rawPicked) q.pk: q};
    final picked = pickedMetas.map((m) => byPk[m.pk]).whereType<QuestionItem>().toList();

    if (!mounted) return;
    if (picked.isEmpty) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.t('No matching questions for this filter.', 'لا توجد أسئلة مطابقة لهذا الفلتر.'))),
      );
      return;
    }

    final finalMins = _manualMinutes ? _minutes : _calcAutoMinutes(picked.length);
    final scopeLabel = _selectedTopics.length == 1
        ? _selectedTopics.first.split('::').last
        : (_selectedChapters.length == 1 ? _selectedChapters.first : 'Timed Exam');
    final statusTag = _statusFilter == 'all' ? '' : ' · $_statusFilter';
    final modeTag = _strict ? 'Strict' : 'Tutor';
    final customName = _examNameCtrl.text.trim();
    final title = customName.isNotEmpty ? customName : '$scopeLabel$statusTag · ${picked.length}Q · ${finalMins}m ($modeTag)';

    Navigator.of(context).pop(ExamConfigResult(
      questions: picked,
      minutes: finalMins,
      strictMode: _strict,
      title: title,
      statusFilter: _statusFilter,
      isGroupExam: asGroup,
    ));
  }

  Future<void> _resumeOrReviewExam(Map<String, dynamic> ex, {bool resetFromScratch = false}) async {
    setState(() => _busy = true);
    try {
      final rawRefs = ex['qRefs'];
      final refs = <Map<String, dynamic>>[];
      if (rawRefs is List) {
        for (final r in rawRefs) {
          if (r is Map) refs.add(Map<String, dynamic>.from(r));
        }
      }
      if (refs.isEmpty) {
        if (mounted) {
          setState(() => _busy = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(S.t('Saved exam has no stored question references.', 'هذا الامتحان لا يحتوي على مراجع أسئلة محفوظة.'))),
          );
        }
        return;
      }
      final qs = await DbService.instance.getQuestionsByRefs(refs);
      if (!mounted) return;
      if (qs.isEmpty) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.t('Could not load saved exam questions.', 'تعذر تحميل أسئلة الامتحان المحفوظ.'))),
        );
        return;
      }
      final mins = (ex['mins'] as num?)?.toInt() ?? _calcAutoMinutes(qs.length);
      final strict = (ex['mode']?.toString() ?? 'strict') == 'strict';
      Navigator.of(context).pop(ExamConfigResult(
        questions: qs,
        minutes: mins,
        strictMode: strict,
        title: ex['title']?.toString() ?? 'Saved Exam',
        resumedExam: ex,
        resetFromScratch: resetFromScratch,
      ));
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteSavedExam(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.t('Delete Saved Exam?', 'حذف الامتحان المحفوظ؟')),
        content: Text(S.t('Remove this exam from your saved history?', 'هل تريد حذف هذا الاختبار من سجل الامتحانات السابقة؟')),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(S.t('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(S.t('Delete', 'حذف'))),
        ],
      ),
    );
    if (ok == true) {
      await ProgressService.instance.deleteSavedExam(id);
      FirebaseService.instance.syncProgress();
      if (mounted) {
        setState(() => _savedExams = ProgressService.instance.savedExams);
      }
    }
  }

  Future<void> _renameSavedExam(String id, String currentTitle) async {
    final ctrl = TextEditingController(text: currentTitle);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.t('Rename Exam', 'إعادة تسمية الامتحان'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 90,
          decoration: InputDecoration(
            labelText: S.t('Exam Name', 'اسم الامتحان'),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(S.t('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(ctrl.text), child: Text(S.t('Save', 'حفظ'))),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null && res.trim().isNotEmpty && res.trim() != currentTitle) {
      await ProgressService.instance.renameSavedExam(id, res.trim());
      FirebaseService.instance.syncProgress();
      if (mounted) {
        setState(() => _savedExams = ProgressService.instance.savedExams);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final avail = _availableCount;
    final effQ = _effectiveQCount;
    final autoMins = _calcAutoMinutes(effQ > 0 ? effQ : (_count > 0 ? _count : 20));
    final visibleTopics = _visibleTopicEntries;

    // Build time limit items ensuring current _minutes and autoMins are always present
    final baseMins = <int>{autoMins, 20, 30, 45, 60, 90, 120, 150, 180, _minutes}
      ..removeWhere((m) => m <= 0);
    final sortedMins = baseMins.toList()..sort();

    final allBankKeysSet = widget.banks.map((b) => b.key).toSet();
    final isAllBanksSelected = allBankKeysSet.isNotEmpty && _selectedBankKeys.length == allBankKeysSet.length;
    final selectedBankLiveTotal = _selectedBankKeys.fold<int>(0, (s, k) => s + (_bankLiveCounts[k] ?? 0));
    final bankSummaryLabel = isAllBanksSelected
        ? '${S.t('All', 'الكل')} (${widget.banks.length}) · $_allBanksLiveCount'
        : _selectedBankKeys.isEmpty
            ? S.t('None', 'لا شيء')
            : _selectedBankKeys.length == 1
                ? '${widget.banks.firstWhere((b) => b.key == _selectedBankKeys.first, orElse: () => widget.banks.first).name} ($selectedBankLiveTotal)'
                : '${_selectedBankKeys.length} ${S.t('Banks', 'بنوك')} · $selectedBankLiveTotal';

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      builder: (_, ctrl) => Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: ListView(
          controller: ctrl,
          children: [
            Row(
              children: [
                Icon(Icons.timer_outlined, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    S.t('Start Timed Exam', 'بدء اختبار مؤقّت'),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                if (!_loadingPool)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: effQ > 0 ? cs.primaryContainer : cs.errorContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '$avail ${S.t('matching', 'متاح')}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: effQ > 0 ? cs.onPrimaryContainer : cs.onErrorContainer,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            // 1) Presets (1.5 min/Q!)
            Row(
              children: [
                _presetCard(
                  cs,
                  '🇯🇴 Board P2 Mock',
                  '100 Qs · 150m · Strict',
                  _strict && _count == 100 && isAllBanksSelected,
                  () => _applyPreset(strict: true, count: 100, allBanks: true),
                ),
                const SizedBox(width: 8),
                _presetCard(
                  cs,
                  '⏱️ Standard Block',
                  '40 Qs · 60m · Strict',
                  _strict && _count == 40,
                  () => _applyPreset(strict: true, count: 40),
                ),
                const SizedBox(width: 8),
                _presetCard(
                  cs,
                  '⚡ Quick Drill',
                  '20 Qs · 30m · Tutor',
                  !_strict && _count == 20,
                  () => _applyPreset(strict: false, count: 20),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 2) Responsive Controls: 4-in-1-Row on wide screens (>= 540px) without shrinking font size, 2x2 on phones
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 540;
                final modeField = DropdownButtonFormField<bool>(
                  value: _strict,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: S.t('Exam Mode', 'نمط الامتحان'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                  items: [
                    DropdownMenuItem(value: true, child: Text(S.t('Strict', 'محاكاة صارمة'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(value: false, child: Text(S.t('Tutor', 'تعليمي فوري'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                  ],
                  onChanged: (v) => setState(() => _strict = v ?? true),
                );

                final filterField = DropdownButtonFormField<String>(
                  value: _statusFilter,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: S.t('Question Filter', 'فلتر الأسئلة'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                  items: [
                    DropdownMenuItem(value: 'all', child: Text(S.t('All Questions', 'جميع الأسئلة'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(value: 'unanswered', child: Text(S.t('Unanswered', 'غير المحلولة'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(value: 'wrong', child: Text(S.t('Wrong Only', 'الأخطاء فقط'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(value: 'used_aids', child: Text(S.t('Used Aids', 'استُخدمت مساعدة'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(value: 'starred', child: Text(S.t('Starred ★', 'المميزة ★'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(value: 'notes', child: Text(S.t('With Notes 📝', 'بملاحظات 📝'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    _statusFilter = v;
                    if (v != 'starred') _starRating = 0;
                    _manualMinutes = false;
                    _recomputeLiveCounts(selectAllChapters: true, selectAllTopics: true);
                  },
                );

                final countField = DropdownButtonFormField<int>(
                  value: _count,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: S.t('Questions', 'عدد الأسئلة'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                  items: [
                    const DropdownMenuItem(value: 20, child: Text('20 Qs', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5))),
                    const DropdownMenuItem(value: 40, child: Text('40 Qs', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5))),
                    const DropdownMenuItem(value: 50, child: Text('50 Qs', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5))),
                    const DropdownMenuItem(value: 100, child: Text('100 Qs', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5))),
                    const DropdownMenuItem(value: 120, child: Text('120 Qs', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5))),
                    const DropdownMenuItem(value: 150, child: Text('150 Qs', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5))),
                    const DropdownMenuItem(value: 200, child: Text('200 Qs', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5))),
                    DropdownMenuItem(value: 0, child: Text('${S.t('All', 'الكل')} ($avail)', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                  ],
                  onChanged: (v) {
                    _count = v ?? 100;
                    _manualMinutes = false;
                    _syncAutoMinutes();
                    setState(() {});
                  },
                );

                final timeField = DropdownButtonFormField<int>(
                  value: _minutes,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: S.t('Time (1.5m/Q)', 'الوقت (1.5 د/س)'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                  items: sortedMins.map((m) {
                    final isAuto = m == autoMins;
                    return DropdownMenuItem(
                      value: m,
                      child: Text(
                        isAuto ? 'Auto: $m min' : '$m min',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    );
                  }).toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      _minutes = v;
                      _manualMinutes = (v != autoMins);
                    });
                  },
                );

                final starField = DropdownButtonFormField<int>(
                  value: _starRating,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: S.t('Star Rating Filter', 'تصفية النجوم'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                  items: [
                    DropdownMenuItem(value: 0, child: Text(S.t('All Starred (1–5 ★)', 'كل المميزة (1–5 ★)'), style: const TextStyle(fontSize: 12.5))),
                    for (final r in [5, 4, 3, 2, 1]) DropdownMenuItem(value: r, child: Text('$r ★', style: const TextStyle(fontSize: 12.5))),
                  ],
                  onChanged: (v) {
                    _starRating = v ?? 0;
                    _manualMinutes = false;
                    _recomputeLiveCounts(selectAllChapters: true, selectAllTopics: true);
                  },
                );

                if (isWide) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(child: modeField),
                          const SizedBox(width: 8),
                          Expanded(child: filterField),
                          const SizedBox(width: 8),
                          Expanded(child: countField),
                          const SizedBox(width: 8),
                          Expanded(child: timeField),
                        ],
                      ),
                      if (_statusFilter == 'starred') ...[
                        const SizedBox(height: 8),
                        starField,
                      ],
                    ],
                  );
                }

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(child: modeField),
                        const SizedBox(width: 8),
                        Expanded(child: filterField),
                      ],
                    ),
                    if (_statusFilter == 'starred') ...[
                      const SizedBox(height: 8),
                      starField,
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: countField),
                        const SizedBox(width: 8),
                        Expanded(child: timeField),
                      ],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),

            // 4) Collapsible Drawer: Multi-Bank Selector
            _collapsibleDrawer(
              cs,
              icon: Icons.library_books_outlined,
              title: S.t('Question Banks', 'بنوك الأسئلة'),
              badge: bankSummaryLabel,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        onPressed: () {
                          _selectedBankKeys
                            ..clear()
                            ..addAll(widget.banks.map((b) => b.key));
                          _manualMinutes = false;
                          _recomputeLiveCounts(selectAllChapters: true, selectAllTopics: true);
                        },
                        child: Text(S.t('All 14', 'الكل'), style: const TextStyle(fontSize: 11.5)),
                      ),
                      if (widget.currentBankKeys.isNotEmpty)
                        TextButton(
                          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                          onPressed: () {
                            _selectedBankKeys
                              ..clear()
                              ..addAll(widget.currentBankKeys);
                            _manualMinutes = false;
                            _recomputeLiveCounts(selectAllChapters: true, selectAllTopics: true);
                          },
                          child: Text(S.t('Current', 'الحالي'), style: const TextStyle(fontSize: 11.5)),
                        ),
                      TextButton(
                        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        onPressed: () {
                          _selectedBankKeys.clear();
                          _manualMinutes = false;
                          _recomputeLiveCounts(selectAllChapters: true, selectAllTopics: true);
                        },
                        child: Text(S.t('Clear', 'مسح'), style: const TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 165),
                    child: SingleChildScrollView(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: widget.banks.map((b) {
                          final sel = _selectedBankKeys.contains(b.key);
                          final cnt = _bankLiveCounts[b.key] ?? b.count;
                          return FilterChip(
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            label: Text('${b.name} ($cnt)', style: const TextStyle(fontSize: 11.5)),
                            selected: sel,
                            onSelected: (v) {
                              if (v) {
                                _selectedBankKeys.add(b.key);
                              } else {
                                _selectedBankKeys.remove(b.key);
                              }
                              _manualMinutes = false;
                              _recomputeLiveCounts(selectAllChapters: true, selectAllTopics: true);
                            },
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // 5) Collapsible Drawer: Chapters
            _collapsibleDrawer(
              cs,
              icon: Icons.menu_book_outlined,
              title: S.t('Chapters', 'التخصصات'),
              badge: '${_selectedChapters.length}/${_chapterEntries.length}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        onPressed: () {
                          _selectedChapters
                            ..clear()
                            ..addAll(_chapterEntries.map((e) => e.key));
                          _manualMinutes = false;
                          _recomputeLiveCounts(keepChapterSelection: true, selectAllTopics: true);
                        },
                        child: Text(S.t('All', 'الكل'), style: const TextStyle(fontSize: 11.5)),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        onPressed: () {
                          _selectedChapters.clear();
                          _manualMinutes = false;
                          _recomputeLiveCounts(keepChapterSelection: true);
                        },
                        child: Text(S.t('Clear', 'مسح'), style: const TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                  if (_loadingPool)
                    const Padding(padding: EdgeInsets.all(10), child: Center(child: LinearProgressIndicator()))
                  else if (_chapterEntries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(S.t('Select at least one bank above.', 'اختر بنكاً واحداً على الأقل.'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 155),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _chapterEntries.map((ch) {
                            final sel = _selectedChapters.contains(ch.key);
                            return FilterChip(
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              label: Text('${ch.key} (${ch.value})', style: const TextStyle(fontSize: 11.5)),
                              selected: sel,
                              onSelected: (v) {
                                if (v) {
                                  _selectedChapters.add(ch.key);
                                } else {
                                  _selectedChapters.remove(ch.key);
                                }
                                _manualMinutes = false;
                                _recomputeLiveCounts(keepChapterSelection: true);
                              },
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // 6) Collapsible Drawer: Topics + Live Topic Search
            _collapsibleDrawer(
              cs,
              icon: Icons.label_outline,
              title: S.t('Topics', 'المواضيع'),
              badge: '${_selectedTopics.length}/${_topicEntries.length} · $avail Qs',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _topicSearchCtrl,
                          decoration: InputDecoration(
                            hintText: S.t('Search topics…', 'ابحث في المواضيع…'),
                            prefixIcon: const Icon(Icons.search, size: 17),
                            suffixIcon: _topicQuery.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 15),
                                    onPressed: () {
                                      _topicSearchCtrl.clear();
                                      setState(() => _topicQuery = '');
                                    },
                                  )
                                : null,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                          ),
                          style: const TextStyle(fontSize: 12),
                          onChanged: (v) => setState(() => _topicQuery = v),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        onPressed: () {
                          for (final te in visibleTopics) {
                            _selectedTopics.add(te.key);
                          }
                          _manualMinutes = false;
                          _syncAutoMinutes();
                          setState(() {});
                        },
                        child: Text(S.t('All', 'الكل'), style: const TextStyle(fontSize: 11.5)),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        onPressed: () {
                          for (final te in visibleTopics) {
                            _selectedTopics.remove(te.key);
                          }
                          _manualMinutes = false;
                          _syncAutoMinutes();
                          setState(() {});
                        },
                        child: Text(S.t('Clear', 'مسح'), style: const TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (visibleTopics.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(6),
                      child: Text(
                        _selectedChapters.isEmpty
                            ? S.t('Select at least one chapter above.', 'اختر تخصصاً واحداً على الأقل.')
                            : S.t('No topics match your search.', 'لا توجد مواضيع مطابقة لبحثك.'),
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 155),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: visibleTopics.map((te) {
                            final sel = _selectedTopics.contains(te.key);
                            final label = te.key.split('::').skip(1).join('::');
                            return FilterChip(
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              label: Text('$label (${te.value})', style: const TextStyle(fontSize: 11.5)),
                              selected: sel,
                              onSelected: (v) {
                                if (v) {
                                  _selectedTopics.add(te.key);
                                } else {
                                  _selectedTopics.remove(te.key);
                                }
                                _manualMinutes = false;
                                _syncAutoMinutes();
                                setState(() {});
                              },
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // 6b) Optional Custom Exam Name
            TextField(
              controller: _examNameCtrl,
              maxLength: 90,
              decoration: InputDecoration(
                labelText: S.t('Exam Name (Optional)', 'اسم الامتحان (اختياري)'),
                hintText: S.t('Auto-named if left blank', 'يُسمّى تلقائياً إذا تُرك فارغاً'),
                prefixIcon: const Icon(Icons.edit_outlined, size: 17),
                border: const OutlineInputBorder(),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),

            // 7) Collapsible Drawer: Saved / Previous Exams
            _collapsibleDrawer(
              cs,
              icon: Icons.history,
              title: S.t('Saved Exams', 'الامتحانات السابقة'),
              badge: '${_savedExams.length}',
              child: _savedExams.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        S.t('No saved exams yet. Any exam you start is saved here to resume or review.', 'لا توجد امتحانات سابقة بعد. أي اختبار تبدؤه سيُحفظ هنا للمتابعة أو المراجعة.'),
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                      ),
                    )
                  : ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: (MediaQuery.of(context).size.height * 0.48).clamp(280.0, 560.0),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _savedExams.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, i) {
                          final ex = _savedExams[i];
                          final id = ex['id']?.toString() ?? '';
                          final title = ex['title']?.toString() ?? 'Timed Exam';
                          final date = ex['date']?.toString() ?? '';
                          final mode = (ex['mode']?.toString() ?? 'strict') == 'strict' ? 'Strict' : 'Tutor';
                          final completed = ex['completed'] == true;
                          final score = ex['lastScore'];
                          final remSec = (ex['remainingSec'] as num?)?.toInt() ?? 0;
                          final remMin = max(0, (remSec / 60).ceil());
                          final idx = ((ex['index'] as num?)?.toInt() ?? 0) + 1;
                          final totalQ = (ex['qRefs'] is List)
                              ? (ex['qRefs'] as List).length
                              : ((ex['totalQs'] as num?)?.toInt() ?? 0);
                          final statusStr = completed
                              ? 'Completed${score is num ? ' · $score%' : ''}'
                              : 'Q $idx/$totalQ · $remMin min left';
                          final hasRefs = ex['qRefs'] is List && (ex['qRefs'] as List).isNotEmpty;

                          final resumeBtn = FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                              minimumSize: const Size(0, 28),
                              visualDensity: VisualDensity.compact,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _busy ? null : () => _resumeOrReviewExam(ex),
                            child: Text(completed ? S.t('Review', 'مراجعة') : S.t('Resume', 'متابعة'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                          );
                          final resetBtn = OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              minimumSize: const Size(0, 28),
                              visualDensity: VisualDensity.compact,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _busy ? null : () => _resumeOrReviewExam(ex, resetFromScratch: true),
                            child: Text(S.t('Reset', 'إعادة'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                          );
                          final editBtn = IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                            tooltip: S.t('Rename', 'إعادة تسمية'),
                            onPressed: _busy ? null : () => _renameSavedExam(id, title),
                          );
                          final delBtn = IconButton(
                            icon: const Icon(Icons.close, size: 16),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                            tooltip: S.t('Delete', 'حذف'),
                            onPressed: _busy ? null : () => _deleteSavedExam(id),
                          );

                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.7)),
                              borderRadius: BorderRadius.circular(10),
                              color: cs.surface,
                            ),
                            child: LayoutBuilder(
                              builder: (_, cardBox) {
                                final wideCard = cardBox.maxWidth >= 460;
                                if (wideCard) {
                                  return Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                                            const SizedBox(height: 2),
                                            Text('$date · $mode · $statusStr', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (hasRefs) ...[
                                        resumeBtn,
                                        const SizedBox(width: 4),
                                        resetBtn,
                                      ],
                                      if (id.isNotEmpty) ...[
                                        const SizedBox(width: 2),
                                        editBtn,
                                        delBtn,
                                      ],
                                    ],
                                  );
                                }
                                // Phone / Narrow layout: full width for title + compact action row below
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                                    const SizedBox(height: 2),
                                    Text('$date · $mode · $statusStr', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        if (hasRefs) ...[
                                          resumeBtn,
                                          const SizedBox(width: 6),
                                          resetBtn,
                                        ],
                                        const Spacer(),
                                        if (id.isNotEmpty) ...[
                                          editBtn,
                                          const SizedBox(width: 2),
                                          delBtn,
                                        ],
                                      ],
                                    ),
                                  ],
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),
            ),
            const SizedBox(height: 12),

            // 8) Start Exam & Group Exam Buttons
            Row(
              children: [
                if (widget.onOpenGroupExam != null) ...[
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () {
                            Navigator.of(context).pop();
                            widget.onOpenGroupExam?.call();
                          },
                    icon: const Icon(Icons.groups_outlined, size: 18),
                    label: Text(S.t('Group', 'جماعي')),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: FilledButton.icon(
                    onPressed: (_busy || effQ <= 0) ? null : () => _start(asGroup: false),
                    icon: _busy
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.play_arrow_rounded),
                    label: Text(
                      effQ > 0
                          ? '${S.t('Start Exam', 'بدء الامتحان')} ($effQ Qs · $_minutes min)'
                          : S.t('No Matching Questions', 'لا توجد أسئلة مطابقة'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _presetCard(ColorScheme cs, String title, String sub, bool active, VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: active ? cs.primary : cs.outlineVariant, width: active ? 1.6 : 1),
            color: active ? cs.primaryContainer.withValues(alpha: 0.45) : cs.surface,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _collapsibleDrawer(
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
}


class ExamReportRow {
  final int index;
  final QuestionItem q;
  final String status; // correct | wrong | unanswered
  final bool flagged;
  final int seconds;
  const ExamReportRow({required this.index, required this.q, required this.status, required this.flagged, required this.seconds});
}

class ExamReportDialog extends StatefulWidget {
  final List<ExamReportRow> rows;
  final ValueChanged<int> onJump;
  final ValueChanged<List<QuestionItem>> onDrillPool;

  const ExamReportDialog({super.key, required this.rows, required this.onJump, required this.onDrillPool});

  @override
  State<ExamReportDialog> createState() => _ExamReportDialogState();
}

class _ExamReportDialogState extends State<ExamReportDialog> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final gradable = widget.rows.where((r) => !r.q.missingAnswer).toList();
    final correct = gradable.where((r) => r.status == 'correct').length;
    final wrongRows = widget.rows.where((r) => r.status == 'wrong').toList();
    final flaggedRows = widget.rows.where((r) => r.flagged).toList();
    final answered = widget.rows.where((r) => r.status != 'unanswered').length;
    final pct = gradable.isEmpty ? 0 : (100 * correct / gradable.length).round();
    final viewed = widget.rows.where((r) => r.seconds > 0).toList();
    final avgSec = viewed.isEmpty ? 0 : (viewed.fold<int>(0, (s, r) => s + r.seconds) / viewed.length).round();

    final visible = widget.rows.where((r) {
      if (_filter == 'wrong') return r.status == 'wrong';
      if (_filter == 'unanswered') return r.status == 'unanswered';
      if (_filter == 'flagged') return r.flagged;
      if (_filter == 'slow') return r.seconds > 90;
      return true;
    }).toList();

    final passColor = pct >= 65 ? Colors.green.shade700 : (pct >= 55 ? Colors.orange.shade800 : cs.error);
    final passLbl = pct >= 65
        ? S.t('✓ Board Pass Benchmark (≥ 65%)', '✓ اجتياز معيار البورد (≥ 65%)')
        : (pct >= 55
            ? S.t('⚠ Borderline (55–64%) — Target ≥ 65%', '⚠ حدي (55–64%) — الهدف ≥ 65%')
            : S.t('✕ Below Pass Benchmark (< 55%)', '✕ دون معيار النجاح (< 55%)'));

    return AlertDialog(
      title: Text(S.t('📊 Board Exam Report', '📊 تقرير الاختبار'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: double.maxFinite,
        height: MediaQuery.of(context).size.height * 0.68,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: passColor.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(10)),
              child: Text(passLbl, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, color: passColor, fontSize: 12.5)),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _statBox('$correct/${gradable.length}', '${S.t('Score', 'النتيجة')} ($pct%)', cs),
                const SizedBox(width: 6),
                _statBox('$answered', S.t('Answered', 'المحلولة'), cs),
                const SizedBox(width: 6),
                _statBox('${avgSec}s', S.t('Avg / Q', 'المعدل / س'), cs),
              ],
            ),
            if (wrongRows.isNotEmpty || flaggedRows.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  if (wrongRows.isNotEmpty)
                    FilledButton.tonal(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onDrillPool(wrongRows.map((r) => r.q).toList());
                      },
                      child: Text('${S.t('Review Wrong', 'مراجعة الأخطاء')} (${wrongRows.length})', style: const TextStyle(fontSize: 12)),
                    ),
                  if (flaggedRows.isNotEmpty)
                    OutlinedButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onDrillPool(flaggedRows.map((r) => r.q).toList());
                      },
                      child: Text('${S.t('Review Flagged', 'مراجعة المُعلَّمة')} (${flaggedRows.length})', style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ('all', '${S.t('All', 'الكل')} (${widget.rows.length})'),
                  ('wrong', '${S.t('Wrong', 'الأخطاء')} (${wrongRows.length})'),
                  ('flagged', '${S.t('Flagged', 'مُعلَّمة')} (${flaggedRows.length})'),
                  ('slow', '${S.t('Slow >90s', 'بطيء >90ث')} (${widget.rows.where((r) => r.seconds > 90).length})'),
                ]
                    .map((f) => Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: ChoiceChip(
                            label: Text(f.$2, style: const TextStyle(fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                            selected: _filter == f.$1,
                            onSelected: (_) => setState(() => _filter = f.$1),
                          ),
                        ))
                    .toList(),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ListView.separated(
                itemCount: visible.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final r = visible[i];
                  final icon = r.status == 'correct' ? '✓' : (r.status == 'wrong' ? '✕' : '—');
                  final col = r.status == 'correct' ? Colors.green.shade700 : (r.status == 'wrong' ? cs.error : cs.onSurfaceVariant);
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Text('Q${r.index + 1}${r.flagged ? ' 🚩' : ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                    title: Text(r.q.topic, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                    trailing: Text('${r.seconds}s  $icon', style: TextStyle(fontWeight: FontWeight.w800, color: col, fontSize: 12)),
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onJump(r.index);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(S.t('Close', 'إغلاق')))],
    );
  }

  Widget _statBox(String val, String lbl, ColorScheme cs) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: cs.surfaceContainerHighest.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(10)),
          child: Column(
            children: [
              Text(val, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              Text(lbl, style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant)),
            ],
          ),
        ),
      );
}
