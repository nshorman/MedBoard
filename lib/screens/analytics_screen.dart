import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/db_service.dart';
import '../data/models.dart';
import '../services/app_strings.dart';
import '../services/firebase_service.dart';
import '../services/progress_service.dart';
import '../services/readiness_service.dart';
import '../services/rank_service.dart';
import '../widgets/trajectory_chart_card.dart';
import 'exam_setup_sheet.dart';

class _StatRec {
  final String name;
  final String sub;
  int total = 0;
  int answered = 0;
  int correct = 0;
  final List<int> wrongPks = [];
  final List<int> unansPks = [];
  final List<int> aidPks = [];
  final List<int> starredPks = [];
  final List<int> notePks = [];
  _StatRec(this.name, [this.sub = '']);
}

class AnalyticsScreen extends StatefulWidget {
  final ValueChanged<List<QuestionItem>> onStartDrill;
  final ValueChanged<ExamConfigResult>? onOpenExam;
  final int initialTabIndex;
  const AnalyticsScreen({super.key, required this.onStartDrill, this.onOpenExam, this.initialTabIndex = 0});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  bool _loading = true;
  String _bankScope = 'all';
  List<BankInfo> _bankOptions = [];
  int _total = 0, _answered = 0, _correct = 0, _wrong = 0;
  List<int> _answeredPks = [];
  List<int> _correctPks = [];
  List<int> _wrongPks = [];
  List<int> _unansPks = [];
  List<_StatRec> _specs = [];
  List<_StatRec> _weakTopics = [];
  List<_StatRec> _allTopics = [];
  String _topicSearch = '';
  String _topicChapFilter = 'all';
  List<_StatRec> _banks = [];
  List<_StatRec> _types = [];
  ReadinessReport? _readiness;
  bool _scoreExpanded = false;
  bool _topPanelExpanded = false;
  bool _editingAlias = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 6, initialIndex: widget.initialTabIndex.clamp(0, 5), vsync: this);
    _compute();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _aliasCtrl.dispose();
    super.dispose();
  }

  static (int lo, int hi, int mid, double loRaw) _wilson(int k, int n) {
    if (n == 0) return (0, 0, 0, 0.0);
    const z = 1.96;
    final p = k / n;
    const z2 = z * z;
    final den = 1 + z2 / n;
    final cen = (p + z2 / (2 * n)) / den;
    final rad = (z * sqrt((p * (1 - p) + z2 / (4 * n)) / n)) / den;
    final loRaw = max(0.0, cen - rad);
    return ((loRaw * 100).round(), min(100, ((cen + rad) * 100).round()), (p * 100).round(), loRaw);
  }

  Future<void> _compute() async {
    setState(() => _loading = true);
    try {
    final ps = ProgressService.instance;
    final banksList = await DbService.instance.getBanks();
    final all = await DbService.instance.getQuestionMetas(
      bankKeys: _bankScope == 'all' ? const [] : [_bankScope],
    );
    final specMap = <String, _StatRec>{};
    final topMap = <String, _StatRec>{};
    final bankMap = <String, _StatRec>{};
    final typeMap = <String, _StatRec>{};

    int total = 0, ans = 0, cor = 0, wrg = 0;
    final ansPks = <int>[], corPks = <int>[], wrgPks = <int>[], unPks = <int>[];
    for (final q in all) {
      if (q.missingAnswer) continue;
      total++;
      final sRec = specMap.putIfAbsent(q.chapter, () => _StatRec(q.chapter));
      final tRec = topMap.putIfAbsent('${q.chapter}::${q.topic}', () => _StatRec(q.topic, q.chapter));
      final bRec = bankMap.putIfAbsent(q.bankKey, () => _StatRec(q.bankName));
      final qRec = typeMap.putIfAbsent(q.qtype, () => _StatRec(q.qtype));
      sRec.total++;
      tRec.total++;
      bRec.total++;
      qRec.total++;

      if (ps.usedAnyAid(q.bankKey, q.qId)) tRec.aidPks.add(q.pk);
      if (ps.getRating(q.qId) > 0) tRec.starredPks.add(q.pk);
      if (ps.getNote(q.qId).trim().isNotEmpty) tRec.notePks.add(q.pk);
      final a = ps.getAnswerByKeys(q.bankKey, q.qId);
      final wt = ps.getWrongTriesByKeys(q.bankKey, q.qId).isNotEmpty;
      if (a == null && !wt) {
        unPks.add(q.pk);
        sRec.unansPks.add(q.pk);
        tRec.unansPks.add(q.pk);
      } else {
        ans++;
        ansPks.add(q.pk);
        sRec.answered++;
        tRec.answered++;
        bRec.answered++;
        qRec.answered++;
        final right = !wt && a != null && q.isOptionCorrect(a);
        if (right) {
          cor++;
          corPks.add(q.pk);
          sRec.correct++;
          tRec.correct++;
          bRec.correct++;
          qRec.correct++;
        } else {
          wrg++;
          wrgPks.add(q.pk);
          sRec.wrongPks.add(q.pk);
          tRec.wrongPks.add(q.pk);
        }
      }
    }

    final specs = specMap.values.where((r) => r.answered > 0).toList()
      ..sort((a, b) => (a.correct / a.answered).compareTo(b.correct / b.answered));

    final weak = topMap.values.where((r) => r.answered >= 2 && (r.correct / r.answered) < 0.72).toList()
      ..sort((a, b) {
        final pa = a.wrongPks.length * (1 - _wilson(a.correct, a.answered).$4);
        final pb = b.wrongPks.length * (1 - _wilson(b.correct, b.answered).$4);
        return pb.compareTo(pa);
      });

    final banks = bankMap.values.toList()..sort((a, b) => b.answered.compareTo(a.answered));
    final types = typeMap.values.toList()..sort((a, b) => b.total.compareTo(a.total));

    final readiness = await ReadinessService.instance.compute(
      bankScope: _bankScope,
      preloadedMetas: all,
      forceRefresh: true,
    );
    if (!mounted) return;
    setState(() {
      _readiness = readiness;
      _bankOptions = banksList;
      _total = total;
      _answered = ans;
      _correct = cor;
      _wrong = wrg;
      _answeredPks = ansPks;
      _correctPks = corPks;
      _wrongPks = wrgPks;
      _unansPks = unPks;
      _specs = specs;
      _weakTopics = weak.take(15).toList();
      _allTopics = topMap.values.toList()..sort((a, b) => b.total.compareTo(a.total));
      _banks = banks;
      _types = types;
      _loading = false;
    });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.t('Failed to load analytics. Please retry.', 'تعذر تحميل الإحصائيات. حاول مجدداً.'))),
        );
      }
    }
  }

  Future<void> _exportCsv() async {
    final buf = StringBuffer('Category,Name,Answered,Total,Correct,Accuracy%\n');
    for (final s in _specs) {
      final p = s.answered > 0 ? ((s.correct / s.answered) * 100).round() : 0;
      buf.writeln('Specialty,"${s.name}",${s.answered},${s.total},${s.correct},$p');
    }
    for (final w in _weakTopics) {
      final p = w.answered > 0 ? ((w.correct / w.answered) * 100).round() : 0;
      buf.writeln('WeakTopic,"${w.name} (${w.sub})",${w.answered},${w.total},${w.correct},$p');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.t('✓ Analytics CSV copied to clipboard!', '✓ تم نسخ تقرير CSV بنجاح!'))),
    );
  }

  Future<void> _launchDrill(List<int> pks) async {
    if (pks.isEmpty) return;
    final qs = await DbService.instance.getQuestionsByPks(pks);
    if (!mounted || qs.isEmpty) return;
    Navigator.of(context).pop();
    widget.onStartDrill(qs);
  }

  Future<void> _openTrendExam(Map ex) async {
    final exMap = Map<String, dynamic>.from(ex);
    final rawRefs = exMap['qRefs'];
    final refs = <Map<String, dynamic>>[];
    if (rawRefs is List) {
      for (final r in rawRefs) {
        if (r is Map) refs.add(Map<String, dynamic>.from(r));
      }
    }
    if (refs.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.t('This exam has no saved question references.', 'هذا الامتحان لا يحتوي على مراجع أسئلة محفوظة.'))),
        );
      }
      return;
    }
    final qs = await DbService.instance.getQuestionsByRefs(refs);
    if (!mounted) return;
    if (qs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.t('Could not load saved exam questions.', 'تعذر تحميل أسئلة الامتحان المحفوظ.'))),
      );
      return;
    }
    final mins = (exMap['mins'] as num?)?.toInt() ?? max(1, (qs.length * 1.5).ceil());
    final strict = (exMap['mode']?.toString() ?? 'strict') == 'strict';
    final title = exMap['title']?.toString() ?? 'Saved Exam';
    Navigator.of(context).pop();
    if (widget.onOpenExam != null) {
      widget.onOpenExam!(ExamConfigResult(
        questions: qs,
        minutes: mins,
        strictMode: strict,
        title: title,
        resumedExam: exMap,
      ));
    } else {
      widget.onStartDrill(qs);
    }
  }

  Future<void> _renameTrendExam(Map ex) async {
    final id = ex['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final curTitle = (ex['title'] ?? 'Timed Exam').toString();
    final ctrl = TextEditingController(text: curTitle);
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
    if (res != null && res.trim().isNotEmpty && res.trim() != curTitle) {
      await ProgressService.instance.renameSavedExam(id, res.trim());
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (lo, hi, mid, _) = _wilson(_correct, _answered);
    final exams = ProgressService.instance.completedExams;
    final unattempted = (_total - _answered).clamp(0, _total);
    final coverage = _total > 0 ? ((_answered / _total) * 100).round() : 0;


    return Scaffold(
      appBar: AppBar(
        title: Text(S.t('📊 Board Performance Analytics', '📊 تحليل الأداء للبورد'), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
        actions: [
          if (_bankOptions.isNotEmpty)
            DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _bankScope,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cs.onSurface),
                items: [
                  DropdownMenuItem(value: 'all', child: Text(S.t('All 14 Banks', 'كل البنوك'))),
                  ..._bankOptions.map((b) => DropdownMenuItem(value: b.key, child: Text(b.name, overflow: TextOverflow.ellipsis))),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  _bankScope = v;
                  _topicChapFilter = 'all';
                  _compute();
                },
              ),
            ),
          TextButton(
            onPressed: _loading ? null : _exportCsv,
            child: const Text('CSV', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabs: [
            Tab(text: S.t('Specialties', 'التخصصات')),
            Tab(text: '${S.t('Topics', 'المواضيع')} (${_allTopics.length})'),
            Tab(text: '${S.t('Weak Areas', 'نقاط الضعف')} (${_weakTopics.length})'),
            Tab(text: S.t('Banks & Types', 'البنوك والأنواع')),
            Tab(text: '${S.t('Exam Trend', 'الاختبارات')} (${exams.length})'),
            Tab(text: '🏆 ${S.t('Rank', 'الترتيب')}'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Readiness Hero Card + 5 KPI Grid
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: Column(
                    children: [
                      _buildCollapsibleScoreBar(cs, lo, hi, mid, coverage, exams),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          _kpiBox(cs, S.t('Answered', 'المحلولة'), '$_answered', cs.onSurface, onTap: _answeredPks.isEmpty ? null : () => _launchDrill(_answeredPks)),
                          const SizedBox(width: 5),
                          _kpiBox(cs, S.t('Correct', 'الصحيحة'), '$_correct', Colors.green.shade700, onTap: _correctPks.isEmpty ? null : () => _launchDrill(_correctPks)),
                          const SizedBox(width: 5),
                          _kpiBox(cs, S.t('Incorrect', 'الخاطئة'), '$_wrong', cs.error, onTap: _wrongPks.isEmpty ? null : () => _launchDrill(_wrongPks)),
                          const SizedBox(width: 5),
                          _kpiBox(cs, 'Acc ($lo–$hi%)', '$mid%', cs.primary),
                          const SizedBox(width: 5),
                          _kpiBox(cs, S.t('Left', 'المتبقية'), '$unattempted', cs.onSurfaceVariant, onTap: _unansPks.isEmpty ? null : () => _launchDrill(_unansPks.take(200).toList())),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [
                      // 1. Specialties
                      _specs.isEmpty
                          ? Center(child: Text(S.t('No questions answered yet in this scope.', 'لم تُحل أسئلة في هذا النطاق بعد.')))
                          : ListView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: _specs.length,
                              itemBuilder: (_, i) {
                                final r = _specs[i];
                                final (slo, shi, smid, _) = _wilson(r.correct, r.answered);
                                return Card(
                                  elevation: 0,
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: ListTile(
                                    title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                    subtitle: LinearProgressIndicator(
                                      value: smid / 100.0,
                                      color: smid >= 70 ? Colors.green : (smid >= 55 ? Colors.orange : cs.error),
                                      backgroundColor: cs.surfaceContainerHighest,
                                    ),
                                    trailing: Text('$smid% (${r.correct}/${r.answered})\nCI $slo–$shi%', textAlign: TextAlign.end, style: const TextStyle(fontSize: 11)),
                                    onTap: () => _launchDrill(r.wrongPks.isNotEmpty ? r.wrongPks : r.unansPks),
                                  ),
                                );
                              },
                            ),
                      // 1b. All Topics Breakdown with Instant Tag Jump!
                      _buildTopicsBreakdownTab(cs),
                      // 2. Weak Areas (with Top 3 High-Yield Score Boosters header card)
                      _weakTopics.isEmpty
                          ? Center(child: Text(S.t('No weak topics yet (needs ≥2 answered <72%).', 'لا توجد نقاط ضعف بعد (يتطلب سؤالين على الأقل <72%).')))
                          : ListView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: _weakTopics.length + 1,
                              itemBuilder: (_, idx) {
                                if (idx == 0) {
                                  final top3 = _weakTopics.take(3).toList();
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 12),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: cs.errorContainer.withValues(alpha: 0.28),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: cs.error.withValues(alpha: 0.35)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                S.t('🚀 Top 3 High-Yield Topics to Boost Score', '🚀 أسرع 3 مواضيع لرفع درجتك'),
                                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: cs.onSurface),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        for (var k = 0; k < top3.length; k++) ...[
                                          if (k > 0) Divider(height: 12, color: cs.outlineVariant.withValues(alpha: 0.5)),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text('#${k + 1} ${top3[k].name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                                                    Text('${top3[k].sub} · ${top3[k].answered > 0 ? ((top3[k].correct / top3[k].answered) * 100).round() : 0}% (${top3[k].correct}/${top3[k].answered})', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              FilledButton.tonal(
                                                onPressed: () => _launchDrill((top3[k].wrongPks + top3[k].unansPks).take(30).toList()),
                                                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4)),
                                                child: Text(S.t('Practice', 'تدرّب'), style: const TextStyle(fontSize: 11.5)),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                }
                                final i = idx - 1;
                                final w = _weakTopics[i];
                                final (wLo, wHi, wMid, _) = _wilson(w.correct, w.answered);
                                return Card(
                                  elevation: 0,
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: ListTile(
                                    title: Text('#${i + 1} ${w.name}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                    subtitle: Text('${w.sub} · $wMid% (${w.correct}/${w.answered}) · CI $wLo–$wHi%', style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                                    trailing: FilledButton.tonal(
                                      onPressed: () => _launchDrill((w.wrongPks + w.unansPks).take(30).toList()),
                                      child: Text(S.t('Drill', 'تدريب'), style: const TextStyle(fontSize: 12)),
                                    ),
                                  ),
                                );
                              },
                            ),
                      // 3. Banks & Types
                      ListView(
                        padding: const EdgeInsets.all(12),
                        children: [
                          Text(S.t('Q-Banks Performance', 'أداء البنوك (Q-Banks)'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                          const SizedBox(height: 6),
                          ..._banks.map((b) {
                            final p = b.answered > 0 ? ((b.correct / b.answered) * 100).round() : 0;
                            return ListTile(
                              dense: true,
                              title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                              subtitle: LinearProgressIndicator(value: p / 100.0),
                              trailing: Text('${b.answered}/${b.total} · $p%', style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                            );
                          }),
                          const SizedBox(height: 12),
                          Text(S.t('Question Types', 'أنواع الأسئلة'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                          const SizedBox(height: 6),
                          ..._types.map((t) {
                            final p = t.answered > 0 ? ((t.correct / t.answered) * 100).round() : 0;
                            return ListTile(
                              dense: true,
                              title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                              subtitle: LinearProgressIndicator(value: p / 100.0),
                              trailing: Text('${t.answered}/${t.total} · $p%', style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                            );
                          }),
                        ],
                      ),
                      // 4. Exam Trend
                      exams.isEmpty
                          ? Center(child: Text(S.t('No completed timed exams yet.', 'لا توجد اختبارات مؤقتة مكتملة بعد.')))
                          : ListView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: exams.length,
                              itemBuilder: (_, i) {
                                final ex = exams[i] as Map;
                                final hasRefs = ex['qRefs'] is List && (ex['qRefs'] as List).isNotEmpty;
                                final pct = ((ex['lastScore'] ?? ex['pct'] ?? 0) as num).round();
                                final tot = ((ex['totalQs'] ?? ex['total'] ?? (ex['qRefs'] is List ? (ex['qRefs'] as List).length : 0)) as num).round();
                                final cor = ex['correct'] is num ? (ex['correct'] as num).round() : ((pct * tot) / 100.0).round();
                                return Card(
                                  elevation: 0,
                                  child: ListTile(
                                    onTap: hasRefs ? () => _openTrendExam(ex) : null,
                                    title: Text((ex['title'] ?? 'Timed Exam').toString(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                    subtitle: Text('${ex['date'] ?? ''} · ${ex['mode'] == 'strict' ? 'Strict' : 'Tutor'}${hasRefs ? ' · ↗ ${S.t('Open', 'فتح')}' : ''}', style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text('$pct% ($cor/$tot)', style: const TextStyle(fontWeight: FontWeight.w800)),
                                        if ((ex['id']?.toString() ?? '').isNotEmpty)
                                          IconButton(
                                            icon: const Icon(Icons.edit_outlined, size: 17),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                                            tooltip: S.t('Rename', 'إعادة تسمية'),
                                            onPressed: () => _renameTrendExam(ex),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                      // 5. 🏆 Rank
                      _buildRankTab(cs),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _topicTagChip(ColorScheme cs, String label, int count, Color color, List<int> pks) {
    if (count <= 0) return const SizedBox.shrink();
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _launchDrill(pks),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text('$label: $count', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color)),
      ),
    );
  }

  Widget _buildTopicsBreakdownTab(ColorScheme cs) {
    final chapters = _allTopics.map((e) => e.sub).toSet().toList()..sort();
    final qLow = _topicSearch.trim().toLowerCase();
    final list = _allTopics.where((t) {
      if (_topicChapFilter != 'all' && t.sub != _topicChapFilter) return false;
      if (qLow.isNotEmpty && !t.name.toLowerCase().contains(qLow) && !t.sub.toLowerCase().contains(qLow)) return false;
      return true;
    }).toList();
    if (_topicChapFilter == 'all') {
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } else {
      list.sort((a, b) {
        final oa = DbService.topicOrderIndex(_topicChapFilter, a.name);
        final ob = DbService.topicOrderIndex(_topicChapFilter, b.name);
        return oa != ob ? oa.compareTo(ob) : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  decoration: InputDecoration(
                    hintText: S.t('Search topics…', 'ابحث في المواضيع…'),
                    prefixIcon: const Icon(Icons.search, size: 18),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  style: const TextStyle(fontSize: 12.5),
                  onChanged: (v) => setState(() => _topicSearch = v),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  value: chapters.contains(_topicChapFilter) ? _topicChapFilter : 'all',
                  isExpanded: true,
                  isDense: true,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  ),
                  items: [
                    DropdownMenuItem(value: 'all', child: Text(S.t('All Chapters', 'كل التخصصات'), style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ...chapters.map((c) => DropdownMenuItem(value: c, child: Text(c, style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis))),
                  ],
                  onChanged: (v) => setState(() => _topicChapFilter = v ?? 'all'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? Center(child: Text(S.t('No topics match.', 'لا توجد مواضيع مطابقة.')))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 16),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final t = list[i];
                    final pct = t.answered == 0 ? 0 : (100 * t.correct / t.answered).round();
                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.7)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                                ),
                                Text(
                                  '${t.answered}/${t.total} ($pct%)',
                                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: cs.primary),
                                ),
                              ],
                            ),
                            Text(t.sub, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 5,
                              children: [
                                _topicTagChip(cs, S.t('Unanswered', 'غير محلول'), t.unansPks.length, cs.primary, t.unansPks),
                                _topicTagChip(cs, S.t('Wrong', 'أخطاء'), t.wrongPks.length, cs.error, t.wrongPks),
                                _topicTagChip(cs, S.t('Aids', 'مساعدة'), t.aidPks.length, Colors.deepPurple.shade700, t.aidPks),
                                _topicTagChip(cs, S.t('Starred ★', 'مميز ★'), t.starredPks.length, Colors.amber.shade900, t.starredPks),
                                _topicTagChip(cs, S.t('Notes', 'ملاحظات'), t.notePks.length, Colors.teal.shade700, t.notePks),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _showModelInfoDialog() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(S.t('🧠 Scientific Scoring Basis', '🧠 الأساس العلمي لحساب العلامة المتوقعة'), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(
          child: Text(
            S.t(
              'Your Predicted Board Exam Score (0–100) synthesizes 5 peer-reviewed psychometric & cognitive-neuroscience pillars:\n\n'
              '1. Blueprint-Weighted Empirical Bayes Shrinkage: Scores each Internal Medicine system by ABIM/MRCP blueprint share with Beta-Binomial shrinkage so small samples or single-specialty streaks cannot inflate your score.\n\n'
              '2. First-Pass & Metacognitive Calibration: Unseen first-pass attempts carry full weight; repeat attempts and aided answers are discounted to prevent item-recognition inflation.\n\n'
              '3. Timed Simulation Priority: Completed timed exams carry 1.35× fidelity weight over untimed study mode.\n\n'
              '4. FSRS Memory Retrievability R(t, S): Applies power-law forgetting decay to overdue reviews so stale topics visibly lower readiness until reinforced.\n\n'
              '5. Sleep-Dependent Consolidation & Exam-Day SEM: Rewards multi-day distributed practice and pairs your score with a 90% confidence band (±) incorporating real board exam measurement error (~2.9 pts).',
              'تعتمد العلامة المتوقعة للامتحان (من 100) على 5 ركائز علمية محكّمة في القياس النفسي الطبي وعلم الأعصاب المعرفي:\n\n'
              '1. وزن التخصصات وتقليص بايز (Empirical Bayes): يزن كل تخصص حسب مخطط البورد (ABIM/MRCP) بحيث لا يرفع حل عدد قليل من الأسئلة أو تخصص واحد العلامة بشكل وهمي.\n\n'
              '2. دقة المحاولة الأولى (First-Pass): تُمنح المحاولة الأولى غير المساعدة الوزن الكامل، بينما يُخفض وزن التكرار أو الأسئلة المحلولة بمساعدة لمنع وهم الإتقان.\n\n'
              '3. أولوية الامتحانات المؤقتة: تحصل اختبارات المحاكاة المؤقتة على وزن تنبؤي أعلى (1.35×) من وضع الدراسة العادي.\n\n'
              '4. منحنى النسيان واسترجاع الذاكرة R(t, S): يطبّق معادلة FSRS لتقدير قوة التذكر وتأثير المراجعات المتأخرة.\n\n'
              '5. ترسيخ الذاكرة عبر النوم وهامش الثقة (±): يكافئ الاستمرارية اليومية الموزعة ويضيف هامش خطأ واقعي (±) يأخذ بالحسبان خطأ القياس القياسي لامتحانات البورد (~2.9 درجة).'
            ),
            style: const TextStyle(fontSize: 12.5, height: 1.45),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(S.t('Close', 'إغلاق'))),
        ],
      ),
    );
  }

  Widget _pillarMiniBar(ColorScheme cs, String label, int pct, Color barColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: Text(label, style: TextStyle(fontSize: 10.2, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant), overflow: TextOverflow.ellipsis)),
            Text('$pct%', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: cs.onSurface)),
          ],
        ),
        const SizedBox(height: 3),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (pct / 100.0).clamp(0.0, 1.0),
            minHeight: 5,
            backgroundColor: cs.outlineVariant.withValues(alpha: 0.32),
            color: barColor,
          ),
        ),
      ],
    );
  }

  Widget _buildCollapsibleScoreBar(ColorScheme cs, int lo, int hi, int mid, int coverage, List<Map<String, dynamic>> exams) {
    final rep = _readiness;
    final score = rep?.predictedScore ?? 0;
    final ci = rep?.marginOfError ?? 12;
    final passProb = rep?.passProbability ?? 0;
    final tierColor = rep?.tierColor ?? const Color(0xFF6B7280);
    final tierLabel = rep?.tierLabel ?? S.t('Calibrating', 'معايرة مبدئية');
    final hasData = (rep?.totalAnswered ?? 0) > 0;

    return Column(
      children: [
        InkWell(
          onTap: () => setState(() => _topPanelExpanded = !_topPanelExpanded),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tierColor.withValues(alpha: 0.38)),
            ),
            child: Row(
              children: [
                Text(
                  hasData ? '🎯 $score%' : '🎯 --%',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: tierColor),
                ),
                if (hasData) ...[
                  const SizedBox(width: 4),
                  Text('±$ci%', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
                ],
                const SizedBox(width: 6),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: tierColor.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
                    child: Text(tierLabel, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: tierColor), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
                if (hasData) ...[
                  const SizedBox(width: 6),
                  Text('Pass $passProb%', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
                ],
                const Spacer(),
                Icon(_topPanelExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, size: 19, color: cs.onSurfaceVariant),
              ],
            ),
          ),
        ),
        if (_topPanelExpanded) ...[
          const SizedBox(height: 6),
          _buildPredictedScoreHeroCard(cs, lo, hi, coverage),
          TrajectoryChartCard(
            currentScore: (_readiness?.predictedScore ?? mid).toDouble(),
            currentCi: (_readiness?.marginOfError ?? ((hi - lo) / 2)).toDouble(),
            currentAnswered: _answered,
            currentCorrect: _correct,
            completedExams: exams,
          ),
        ],
      ],
    );
  }

  Widget _buildPredictedScoreHeroCard(ColorScheme cs, int lo, int hi, int coverage) {
    final rep = _readiness;
    final score = rep?.predictedScore ?? 0;
    final ci = rep?.marginOfError ?? 12;
    final passProb = rep?.passProbability ?? 0;
    final tierColor = rep?.tierColor ?? const Color(0xFF6B7280);
    final tierLabel = rep?.tierLabel ?? S.t('Calibrating', 'معايرة مبدئية');
    final hasData = (rep?.totalAnswered ?? 0) > 0;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tierColor.withValues(alpha: 0.38)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _scoreExpanded = !_scoreExpanded),
            borderRadius: BorderRadius.circular(10),
            child: Row(
              children: [
              SizedBox(
                width: 68,
                height: 68,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: hasData ? (score / 100.0).clamp(0.0, 1.0) : 0.0,
                      strokeWidth: 6.5,
                      backgroundColor: cs.outlineVariant.withValues(alpha: 0.32),
                      color: tierColor,
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          hasData ? '$score%' : '--%',
                          style: TextStyle(fontSize: 15.0, fontWeight: FontWeight.w900, color: tierColor, height: 1.0),
                        ),
                        Text(
                          hasData ? '±$ci%' : '',
                          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant, height: 1.2),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            S.t('Predicted Exam Score', 'العلامة المتوقعة في الامتحان'),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        InkWell(
                          onTap: _showModelInfoDialog,
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(Icons.info_outline, size: 17, color: cs.onSurfaceVariant),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest.withValues(alpha: 0.75),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _scoreExpanded ? S.t('Hide', 'إخفاء') : S.t('Details', 'التفاصيل'),
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
                              ),
                              Icon(
                                _scoreExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                size: 15,
                                color: cs.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: tierColor.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
                          child: Text(tierLabel, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: tierColor)),
                        ),
                        if (hasData)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(8)),
                            child: Text(
                              S.t('Pass Prob: $passProb%', 'احتمال النجاح: $passProb%'),
                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: cs.onPrimaryContainer),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      rep == null || rep.isCalibrating
                          ? S.t('Calibrating (${rep?.totalAnswered ?? 0}/30 unseen Qs for stable prediction)', 'معايرة مبدئية (${rep?.totalAnswered ?? 0}/30 سؤالاً لتثبيت التوقع)')
                          : S.t('Expected Range: ${(score - ci).clamp(0, 100)}%–${(score + ci).clamp(0, 100)}% · Timed Exams: ${rep.timedExamCount}', 'النطاق المتوقع: ${(score - ci).clamp(0, 100)}%–${(score + ci).clamp(0, 100)}% · اختبارات مؤقتة: ${rep.timedExamCount}'),
                      style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant, height: 1.25),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: (rep != null && _scoreExpanded)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _pillarMiniBar(cs, S.t('Blueprint Mastery', 'إتقان المنهج'), rep.blueprintMasteryPct, tierColor)),
                const SizedBox(width: 12),
                Expanded(child: _pillarMiniBar(cs, S.t('Memory R(t)', 'قوة التذكر R(t)'), rep.retentionPct, const Color(0xFF3B7A9E))),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () async {
                      final next = rep.coverageMode == 'full' ? 'core' : 'full';
                      await ProgressService.instance.setCoverageMode(next);
                      ReadinessService.instance.invalidate();
                      _compute();
                    },
                    child: _pillarMiniBar(
                      cs,
                      rep.coverageMode == 'full'
                          ? S.t('Full Bank (${rep.totalAnswered}/${rep.totalQuestions}) ⇄', 'كامل البنك (${rep.totalAnswered}/${rep.totalQuestions}) ⇄')
                          : S.t('IM Core (2k) ⇄', 'تغطية البورد (2k) ⇄'),
                      rep.blueprintCoveragePct,
                      const Color(0xFF6E8B3D),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: _pillarMiniBar(cs, S.t('Consistency & Timed', 'الاستمرارية والمؤقت'), rep.consistencyPct, const Color(0xFFB47B2B))),
              ],
            ),
            if (rep.calibrationGapPct >= 10) ...[
              const SizedBox(height: 7),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFB47B2B).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  S.t(
                    '⚖️ Calibration Note: Repeat/aided accuracy is +${rep.calibrationGapPct}% higher than clean first-pass (${rep.cleanFirstPassPct}%). Solve fresh unseen blocks for truest calibration.',
                    '⚖️ ملاحظة معايرة: دقة الأسئلة المكررة/بمساعدة أعلى بـ +${rep.calibrationGapPct}% من المحاولة الأولى (${rep.cleanFirstPassPct}%). حل أسئلة جديدة يعطي التوقع الأدق.'
                  ),
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF8A5A19)),
                ),
              ),
            ],
            if (rep.nextHighYieldChapter != null && rep.nextHighYieldPks.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        S.t(
                          '🎯 Highest-Yield Next: ${rep.nextHighYieldChapter} (+${rep.nextHighYieldGainPts} pts est.)',
                          '🎯 أعلى عائد تالٍ: ${rep.nextHighYieldChapter} (+${rep.nextHighYieldGainPts} درجة متوقعة)'
                        ),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: cs.onPrimaryContainer),
                      ),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.tonal(
                      onPressed: () => _launchDrill(rep.nextHighYieldPks),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                        minimumSize: const Size(0, 28),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(S.t('Drill 20 Qs', 'تدريب 20'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
            ],
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _kpiBox(ColorScheme cs, String label, String value, Color valColor, {VoidCallback? onTap}) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: (onTap != null ? cs.primary : cs.outlineVariant).withValues(alpha: onTap != null ? 0.45 : 0.6)),
          ),
        child: Column(
          children: [
            Text(value, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: valColor), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 1),
            Text(label, style: TextStyle(fontSize: 9.5, color: cs.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
      ),
    );
  }

  // ===========================================================================
  // 🏆 RANK TAB v2 (Unified All-Banks · User-Chosen Part 1 / Part 2 · Admin Backfill)
  // ===========================================================================
  bool _rankLoading = false;
  bool _rankLoadedOnce = false;
  String _adminBackfillMsg = '';
  RankEntry? _myRankEntry;
  List<RankEntry> _rankRows = const [];
  String? _rankError;
  final TextEditingController _aliasCtrl = TextEditingController();

  Future<void> _loadRank({bool force = false}) async {
    if (_rankLoading) return;
    setState(() => _rankLoading = true);
    final rs = RankService.instance;
    await rs.ensureLoaded();
    if (!mounted) return;
    if (_aliasCtrl.text != rs.alias) _aliasCtrl.text = rs.alias;
    final me = await rs.computeMyEntry();
    if (rs.mode == 'private') {
      await rs.syncMyRankToCloud();
      await rs.setCachedRankNum(0);
      if (!mounted) return;
      setState(() {
        _myRankEntry = me;
        _rankRows = const [];
        _rankError = null;
        _rankLoading = false;
        _rankLoadedOnce = true;
      });
      return;
    }
    bool didAutoSeed = false;
    if (ProgressService.instance.session != null) {
      final ok = await rs.syncMyRankToCloud();
      if (!ok && force && rs.lastSyncError != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.t('Rank sync failed: ${rs.lastSyncError}', 'تعذّرت مزامنة الترتيب: ${rs.lastSyncError}'))),
        );
      }
      didAutoSeed = await rs.autoBackfillIfAdmin();
    }
    final res = await rs.fetchLeaderboard(force: force || didAutoSeed);
    final rows = List<RankEntry>.from(res.rows);
    final idx = rows.indexWhere((r) => r.uid == me.uid);
    if (idx >= 0) {
      rows[idx] = me;
    } else {
      rows.add(me);
    }
    final sorted = rs.sortRows(rows, me.weekKey, me.monthKey);
    final myPos = sorted.indexWhere((r) => r.uid == me.uid);
    if (myPos >= 0 && rs.viewTrack == rs.examTrack) await rs.setCachedRankNum(myPos + 1);
    if (!mounted) return;
    setState(() {
      _myRankEntry = me;
      _rankRows = sorted;
      _rankError = res.error;
      _rankLoading = false;
      _rankLoadedOnce = true;
    });
  }

  Widget _buildRankTab(ColorScheme cs) {
    final rs = RankService.instance;
    if (!_rankLoadedOnce && !_rankLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadRank());
    }
    final me = _myRankEntry;
    final wkNow = me?.weekKey ?? RankService.isoWeekKey();
    final moNow = me?.monthKey ?? RankService.monthKey();
    final myPos = me == null ? -1 : _rankRows.indexWhere((r) => r.uid == me.uid);
    final isAdmin = FirebaseService.instance.isAdmin;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        // 1. Privacy & My Exam Track Bar
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(S.t('Privacy:', 'الخصوصية:'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
                  ChoiceChip(
                    label: Text(S.t('Anonymous', 'مجهول'), style: const TextStyle(fontSize: 11.5)),
                    selected: rs.mode == 'anonymous',
                    onSelected: (_) async {
                      rs.mode = 'anonymous';
                      await rs.savePrefs();
                      _loadRank(force: true);
                    },
                  ),
                  ChoiceChip(
                    label: Text(S.t('Name', 'الاسم'), style: const TextStyle(fontSize: 11.5)),
                    selected: rs.mode == 'visible',
                    onSelected: (_) async {
                      rs.mode = 'visible';
                      await rs.savePrefs();
                      _loadRank(force: true);
                    },
                  ),
                  ChoiceChip(
                    label: Text(S.t('Private (Off)', 'خاص (إلغاء)'), style: const TextStyle(fontSize: 11.5)),
                    selected: rs.mode == 'private',
                    onSelected: (_) async {
                      rs.mode = 'private';
                      await rs.savePrefs();
                      _loadRank(force: true);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(S.t('My Exam:', 'امتحاني:'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
                  ChoiceChip(
                    label: const Text('Part 1', style: TextStyle(fontSize: 11.5)),
                    selected: rs.examTrack == 'p1',
                    onSelected: (_) async {
                      rs.examTrack = 'p1';
                      rs.viewTrack = 'p1';
                      await rs.savePrefs();
                      _loadRank(force: true);
                    },
                  ),
                  ChoiceChip(
                    label: const Text('Part 2', style: TextStyle(fontSize: 11.5)),
                    selected: rs.examTrack == 'p2',
                    onSelected: (_) async {
                      rs.examTrack = 'p2';
                      rs.viewTrack = 'p2';
                      await rs.savePrefs();
                      _loadRank(force: true);
                    },
                  ),
                ],
              ),
              if (rs.mode == 'anonymous')
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${S.t('Shown to peers as', 'تظهر للزملاء باسم')}: ${rs.anonDisplayName}',
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
                  ),
                ),
              if (rs.mode == 'visible' && (_editingAlias || rs.alias.trim().isEmpty))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _aliasCtrl,
                          maxLength: 30,
                          decoration: InputDecoration(
                            isDense: true,
                            counterText: '',
                            hintText: S.t('Dr. Initials or Name...', 'الاسم أو الأحرف الأولى...'),
                            border: const OutlineInputBorder(),
                          ),
                          onSubmitted: (_) async {
                            FocusScope.of(context).unfocus();
                            rs.alias = _aliasCtrl.text.trim();
                            await rs.savePrefs();
                            if (mounted) setState(() => _editingAlias = false);
                            _loadRank(force: true);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () async {
                          FocusScope.of(context).unfocus();
                          rs.alias = _aliasCtrl.text.trim();
                          await rs.savePrefs();
                          if (mounted) setState(() => _editingAlias = false);
                          _loadRank(force: true);
                        },
                        child: Text(S.t('Save', 'حفظ')),
                      ),
                    ],
                  ),
                ),
              if (rs.mode == 'visible' && !_editingAlias && rs.alias.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Text(
                        '${S.t('Shown as:', 'يظهر باسم:')} ${rs.alias}',
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () => setState(() => _editingAlias = true),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Icon(Icons.edit_outlined, size: 15, color: cs.primary),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (isAdmin) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(10)),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _adminBackfillMsg.isEmpty ? S.t('Admin: Sync existing subscribers to Rank', 'الإدارة: مزامنة المستخدمين القدماء إلى Rank') : _adminBackfillMsg,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ),
                FilledButton.tonal(
                  onPressed: _rankLoading
                      ? null
                      : () async {
                          setState(() => _adminBackfillMsg = S.t('Syncing...', 'جارٍ المزامنة...'));
                          final msg = await rs.adminBackfillLegacyUsers();
                          if (!mounted) return;
                          setState(() => _adminBackfillMsg = msg);
                          _loadRank(force: true);
                        },
                  child: Text(S.t('Sync Users', 'مزامنة'), style: const TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),

        // 2. Reciprocal Opt-In Lock Screen when Private
        if (rs.mode == 'private')
          Container(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Column(
              children: [
                Icon(Icons.lock_outline_rounded, size: 36, color: cs.onSurfaceVariant),
                const SizedBox(height: 8),
                Text(S.t('Rank is Private', 'قسم الترتيب خاص'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  S.t('You opted out of Rank. Your profile is hidden from all peers, and peer rankings remain locked until you participate.',
                      'ألغيت مشاركتك في الترتيب. ملفك مخفي عن الجميع، وتبقى قائمة الزملاء مقفلة حتى تختار المشاركة.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton(
                      onPressed: () async {
                        rs.mode = 'anonymous';
                        await rs.savePrefs();
                        _loadRank(force: true);
                      },
                      child: Text(S.t('Join Anonymously', 'انضم باسم مجهول')),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        rs.mode = 'visible';
                        await rs.savePrefs();
                        _loadRank(force: true);
                      },
                      child: Text(S.t('Join with Name', 'انضم بالاسم')),
                    ),
                  ],
                ),
              ],
            ),
          )
        else ...[
          // 3. View Track & Sort Controls
          Row(
            children: [
              Expanded(
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'p1', label: Text('Part 1 Exam', style: TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ButtonSegment(value: 'p2', label: Text('Part 2 Exam', style: TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ],
                  selected: {rs.viewTrack},
                  onSelectionChanged: (v) async {
                    rs.viewTrack = v.first;
                    await rs.savePrefs();
                    _loadRank();
                  },
                ),
              ),
              IconButton(
                tooltip: S.t('Refresh', 'تحديث'),
                onPressed: _rankLoading ? null : () => _loadRank(force: true),
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: 'correct', label: Text(S.t('Correct Solved', 'الأسئلة الصحيحة'), style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
              ButtonSegment(value: 'score', label: Text(S.t('Predicted Score', 'العلامة المتوقعة'), style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
            selected: {rs.sort},
            onSelectionChanged: (v) async {
              rs.sort = v.first;
              await rs.savePrefs();
              _loadRank();
            },
          ),
          const SizedBox(height: 8),
          if (rs.sort == 'correct')
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'week', label: Text(S.t('Week', 'أسبوعي'), style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
                ButtonSegment(value: 'month', label: Text(S.t('Month', 'شهري'), style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
                ButtonSegment(value: 'all', label: Text(S.t('All-Time', 'الكلي'), style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
              selected: {rs.period},
              onSelectionChanged: (v) async {
                rs.period = v.first;
                await rs.savePrefs();
                _loadRank();
              },
            )
          else
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'month', label: Text(S.t('Month', 'شهري'), style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
                ButtonSegment(value: 'all', label: Text(S.t('All-Time', 'الكلي'), style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
              selected: {rs.scorePeriod},
              onSelectionChanged: (v) async {
                rs.scorePeriod = v.first;
                await rs.savePrefs();
                _loadRank();
              },
            ),
          const SizedBox(height: 8),
          if (_rankError == 'not_signed_in')
            Container(
              padding: const EdgeInsets.all(8),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(color: Colors.amber.shade100, borderRadius: BorderRadius.circular(10)),
              child: Text(S.t('Sign in to sync your standing and view live peers.', 'سجّل الدخول لمزامنة ترتيبك ومشاهدة الزملاء.'), style: TextStyle(fontSize: 11.5, color: Colors.amber.shade900)),
            )
          else if (_rankError == 'rules_required')
            Container(
              padding: const EdgeInsets.all(8),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(color: Colors.amber.shade100, borderRadius: BorderRadius.circular(10)),
              child: Text(S.t('Publish Firestore v128 rules to activate live peers.', 'انشر قواعد Firestore v128 لتفعيل القائمة الحية.'), style: TextStyle(fontSize: 11.5, color: Colors.amber.shade900)),
            ),
          Text(
            rs.sort == 'score'
                ? (rs.scorePeriod == 'month'
                    ? S.t('All 14 banks counted · Monthly Predicted Score (requires ≥30 Qs this month).', 'تُحسب النقاط من كل البنوك الـ14 · العلامة المتوقعة الشهرية (≥30 سؤالاً هذا الشهر).')
                    : S.t('All 14 banks counted · 90% Lower CI of Predicted Score (≥100 Qs across ≥5 specialties).', 'تُحسب النقاط من كل البنوك الـ14 · الحد الأدنى لفترة الثقة (≥100 سؤال عبر ≥5 تخصصات).'))
                : S.t('First-try correct answers across all 14 banks (<6s speed-clicks excluded).', 'الأسئلة الصحيحة الفريدة من كل البنوك الـ14 (مع استبعاد النقر السريع <6 ثوانٍ).'),
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          if (_rankLoading)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (_rankRows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: Text(S.t('No ranked peers in this track yet.', 'لا يوجد مشاركون مصنفون في هذا المسار بعد.'))),
            )
          else
            ..._rankRows.asMap().entries.map((e) {
              final i = e.key;
              final r = e.value;
              final isMe = me != null && r.uid == me.uid;
              final corr = r.correctFor(rs.period, wkNow, moNow);
              final pred = r.predFor(rs.scorePeriod, moNow);
              final ci = r.ciFor(rs.scorePeriod, moNow);
              final primaryTxt = rs.sort == 'score' ? '${pred.toStringAsFixed(1)}% (±${ci.toStringAsFixed(1)})' : '$corr Qs';
              final secondaryTxt = rs.sort == 'score' ? '${r.correctAll}✓ / ${r.uniqueAns} solved' : '${r.uniqueAns} solved${r.pred > 0 ? ' · ${r.pred.toStringAsFixed(1)}%' : ''}';
              return Card(
                elevation: 0,
                color: isMe ? cs.primaryContainer.withValues(alpha: 0.45) : cs.surfaceContainerHighest.withValues(alpha: 0.35),
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  dense: true,
                  leading: Text('#${i + 1}', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5, color: i < 3 ? Colors.amber.shade800 : cs.onSurfaceVariant)),
                  title: Text('${r.displayName}${isMe ? " (You)" : ""}', style: TextStyle(fontWeight: isMe ? FontWeight.w800 : FontWeight.w600, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(primaryTxt, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: cs.primary)),
                      Text(secondaryTxt, style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
              );
            }),
          if (me != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.38),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cs.primary, width: 1.3),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '${myPos >= 0 ? "#${myPos + 1} / ${_rankRows.length}" : (rs.viewTrack != rs.examTrack ? S.t("Other track", "مسار آخر") : S.t("Calibrating", "قيد المعايرة"))} · ${me.displayName}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '${me.correctFor(rs.period, wkNow, moNow)} Qs · ${me.predFor(rs.scorePeriod, moNow).toStringAsFixed(1)}%',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: cs.primary),
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }
}
