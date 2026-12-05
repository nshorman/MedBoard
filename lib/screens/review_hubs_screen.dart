import 'package:flutter/material.dart';
import '../data/db_service.dart';
import '../data/models.dart';
import '../services/app_strings.dart';
import '../services/firebase_service.dart';
import '../services/progress_service.dart';

class ReviewHubsScreen extends StatefulWidget {
  final int initialTab; // 0 = Wrong, 1 = Notes
  final ValueChanged<List<QuestionItem>> onStartDrill;

  const ReviewHubsScreen({
    super.key,
    this.initialTab = 0,
    required this.onStartDrill,
  });

  @override
  State<ReviewHubsScreen> createState() => _ReviewHubsScreenState();
}

class _ReviewHubsScreenState extends State<ReviewHubsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  bool _loading = true;
  List<QuestionItem> _wrongQs = [];
  List<QuestionItem> _noteQs = [];
  Map<String, int> _chapterTotals = {};
  Map<String, int> _topicTotals = {};
  String _selectedTag = 'all';
  int _minStars = 0;

  // Wrong & Assisted Error Notebook filters & sort (Exam-style multi-select collapsible drawers)
  String _wSearch = '';
  String _wAidFilter = 'all'; // all | pure_wrong | any_aid | ai | clues | hints
  final Set<String> _wBanks = {}; // empty = All Banks
  final Set<String> _wChapters = {}; // empty = All Chapters
  final Set<String> _wTopics = {}; // empty = All Topics
  final _wTopicSearchCtrl = TextEditingController();
  String _wTopicQuery = '';
  String _wSort = 'chapter'; // chapter | misses | bank
  int _wLimit = 0; // 0 = All

  static const _pearlTags = <(String id, String label)>[
    ('all', 'All Tags'),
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
    _tabs = TabController(length: 2, vsync: this, initialIndex: widget.initialTab.clamp(0, 1));
    _loadHubs();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _wTopicSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHubs() async {
    setState(() => _loading = true);
    try {
    final ps = ProgressService.instance;
    final wrongAndAssistedIds = <String>{};

    final wt = ps.state['wrongTries'];
    if (wt is Map) {
      for (final bm in wt.values) {
        if (bm is Map) {
          for (final e in bm.entries) {
            if (e.value is List && (e.value as List).isNotEmpty) {
              wrongAndAssistedIds.add(e.key.toString());
            }
          }
        }
      }
    }

    final aids = ps.state['aids'];
    if (aids is Map) {
      for (final e in aids.entries) {
        if (e.value is Map) {
          final m = e.value as Map;
          if (m['clues'] == true || m['hints'] == true || m['ai'] == true) {
            final parts = e.key.toString().split('::');
            if (parts.length == 2) {
              wrongAndAssistedIds.add(parts[1]);
            }
          }
        }
      }
    }

    final noteIds = <String>{};
    final notes = ps.state['notes'];
    if (notes is Map) {
      for (final e in notes.entries) {
        if (e.value.toString().trim().isNotEmpty) noteIds.add(e.key.toString());
      }
    }
    final ratings = ps.state['ratings'];
    if (ratings is Map) {
      for (final e in ratings.entries) {
        final rawR = e.value is Map ? (e.value as Map)['r'] : e.value;
        if (rawR is num && rawR > 0) noteIds.add(e.key.toString());
      }
    }
    final meta = ps.state['noteMeta'];
    if (meta is Map) {
      for (final e in meta.entries) {
        if (e.value is Map) {
          final tags = (e.value as Map)['tags'];
          if (tags is List && tags.isNotEmpty) noteIds.add(e.key.toString());
        }
      }
    }

    final results = await Future.wait([
      DbService.instance.getQuestionsByIds(wrongAndAssistedIds.toList()),
      DbService.instance.getQuestionsByIds(noteIds.toList()),
      DbService.instance.getChapters(const []),
      DbService.instance.getTopics(const [], null),
    ]);

    final rawWrong = results[0] as List<QuestionItem>;
    // Keep only items that actually match this bankKey::qId wrong or assisted state
    final wList = rawWrong.where((q) => ps.isQuestionWrong(q) || ps.usedAnyAid(q.bankKey, q.qId)).toList();
    final nList = results[1] as List<QuestionItem>;
    final chRows = results[2] as List<Map<String, Object?>>;
    final tpRows = results[3] as List<Map<String, Object?>>;

    final chTotals = <String, int>{};
    for (final r in chRows) {
      final name = r['chapter']?.toString();
      final cnt = (r['cnt'] as num?)?.toInt() ?? 0;
      if (name != null && name.isNotEmpty) chTotals[name] = cnt;
    }

    final tpTotals = <String, int>{};
    for (final r in tpRows) {
      final name = r['topic']?.toString();
      final cnt = (r['cnt'] as num?)?.toInt() ?? 0;
      if (name != null && name.isNotEmpty) tpTotals[name] = cnt;
    }

    if (mounted) {
      setState(() {
        _wrongQs = wList;
        _noteQs = nList;
        _chapterTotals = chTotals;
        _topicTotals = tpTotals;
        _loading = false;
      });
    }
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.t('Failed to load review items.', 'تعذر تحميل عناصر المراجعة.'))),
        );
      }
    }
  }

  int _missCount(QuestionItem q) {
    final tries = ProgressService.instance.getWrongTriesByKeys(q.bankKey, q.qId);
    if (tries.isNotEmpty) return tries.length;
    return ProgressService.instance.isQuestionWrong(q) ? 1 : 0;
  }

  String _formatPct(int count, int denominator) {
    if (denominator <= 0 || count <= 0) return '0%';
    final pct = (count * 100.0) / denominator;
    if (pct < 1.0) return '${pct.toStringAsFixed(1)}%';
    return '${pct.round()}%';
  }

  String _chapterLeftLabel(String chapter, int count) {
    final total = _chapterTotals[chapter] ?? _wrongQs.length;
    final pct = _formatPct(count, total);
    return '$count ${S.t('left', 'متبقي')} · $pct';
  }

  String _topicLeftLabel(String topic, int count) {
    final total = _topicTotals[topic] ?? _wrongQs.length;
    final pct = _formatPct(count, total);
    return '$count ${S.t('left', 'متبقي')} · $pct';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(S.t('📚 Study Hubs', '📚 مراكز المراجعة'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: '❌ ${S.t('Wrong', 'الأخطاء')} (${_wrongQs.length})'),
            Tab(text: '📝 ${S.t('Notes', 'الملاحظات')} (${_noteQs.length})'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _loading ? const Center(child: CircularProgressIndicator()) : _buildWrongTab(),
          _loading ? const Center(child: CircularProgressIndicator()) : _buildNotesTab(),
        ],
      ),
    );
  }

  Widget _buildWrongTab() {
    final cs = Theme.of(context).colorScheme;
    final ps = ProgressService.instance;
    final dueSrsIds = ps.getDueSrsQuestionIds();
    if (_wrongQs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(S.t('No wrong or assisted questions recorded yet — keep going!', 'لا توجد أسئلة خاطئة أو بمساعدة مسجلة بعد — أحسنت!'), textAlign: TextAlign.center),
              if (dueSrsIds.isNotEmpty) ...[
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () async {
                    final rawQs = await DbService.instance.getQuestionsByIds(dueSrsIds);
                    final byId = {for (final q in rawQs) q.qId: q};
                    final ordered = dueSrsIds.map((id) => byId[id]).whereType<QuestionItem>().toList();
                    if (!mounted || ordered.isEmpty) return;
                    Navigator.of(context).pop();
                    widget.onStartDrill(ordered);
                  },
                  icon: const Icon(Icons.psychology_outlined),
                  label: Text('${S.t('Start SRS Due Review', 'بدء مراجعة التكرار المتباعد')} (${dueSrsIds.length})'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    // 1. Summary KPI stats across all wrong & assisted questions
    final repeatMisses = _wrongQs.where((q) => _missCount(q) >= 2).length;
    final chapCounts = <String, int>{};
    final topicCounts = <String, int>{};
    final bankMap = <String, String>{};
    for (final q in _wrongQs) {
      chapCounts[q.chapter] = (chapCounts[q.chapter] ?? 0) + 1;
      topicCounts[q.topic] = (topicCounts[q.topic] ?? 0) + 1;
      bankMap[q.bankKey] = q.bankName;
    }
    final topChap = chapCounts.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final topTopic = topicCounts.entries.reduce((a, b) => a.value >= b.value ? a : b);

    final bankCounts = <String, int>{};
    for (final q in _wrongQs) {
      bankCounts[q.bankKey] = (bankCounts[q.bankKey] ?? 0) + 1;
    }
    final availChapters = chapCounts.keys.toList()..sort();
    final activeChaps = _wChapters.intersection(availChapters.toSet());
    final scopedTopicCounts = <String, int>{};
    for (final q in _wrongQs) {
      if (activeChaps.isEmpty || activeChaps.contains(q.chapter)) {
        scopedTopicCounts[q.topic] = (scopedTopicCounts[q.topic] ?? 0) + 1;
      }
    }
    final scopedEntries = scopedTopicCounts.entries.toList();
    DbService.sortTopicEntries(scopedEntries, activeChaps.length == 1 ? activeChaps.first : null);
    final availTopics = scopedEntries.map((e) => e.key).toList();
    final activeBanks = _wBanks.intersection(bankMap.keys.toSet());
    final activeTopics = _wTopics.intersection(availTopics.toSet());

    // 2. Apply Filters & Sort
    var filtered = _wrongQs.where((q) {
      final aids = ps.getAidsUsed(q.bankKey, q.qId);
      final anyAid = aids['clues'] == true || aids['hints'] == true || aids['ai'] == true;
      if (_wAidFilter == 'pure_wrong' && (!ps.isQuestionWrong(q) || anyAid)) return false;
      if (_wAidFilter == 'any_aid' && !anyAid) return false;
      if (_wAidFilter == 'ai' && aids['ai'] != true) return false;
      if (_wAidFilter == 'clues' && aids['clues'] != true) return false;
      if (_wAidFilter == 'hints' && aids['hints'] != true) return false;

      if (activeBanks.isNotEmpty && !activeBanks.contains(q.bankKey)) return false;
      if (activeChaps.isNotEmpty && !activeChaps.contains(q.chapter)) return false;
      if (activeTopics.isNotEmpty && !activeTopics.contains(q.topic)) return false;
      if (_wSearch.isNotEmpty) {
        final s = _wSearch.toLowerCase();
        if (!q.stem.toLowerCase().contains(s) &&
            !q.topic.toLowerCase().contains(s) &&
            !q.chapter.toLowerCase().contains(s) &&
            !q.bankName.toLowerCase().contains(s)) {
          return false;
        }
      }
      return true;
    }).toList();

    if (_wSort == 'misses') {
      filtered.sort((a, b) => _missCount(b).compareTo(_missCount(a)));
    } else if (_wSort == 'bank') {
      filtered.sort((a, b) => a.bankName.compareTo(b.bankName));
    } else {
      filtered.sort((a, b) => a.chapter.compareTo(b.chapter));
    }

    if (_wLimit > 0 && filtered.length > _wLimit) {
      filtered = filtered.take(_wLimit).toList();
    }

    // Group by chapter / bank / most missed
    final grouped = <String, List<QuestionItem>>{};
    for (final q in filtered) {
      final k = _wSort == 'bank' ? q.bankName : (_wSort == 'chapter' ? q.chapter : S.t('Sorted by Most Missed', 'مرتبة حسب الأكثر خطأً'));
      grouped.putIfAbsent(k, () => []).add(q);
    }


    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        // Top Header + Quiz Wrong Button
        Row(
          children: [
            Expanded(
              child: Text(
                S.t('❌ Wrong Answers & Error Notebook', '❌ دفتر الأخطاء والمراجعة'),
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
              ),
            ),
            Builder(builder: (_) {
              final dueIds = ps.getDueSrsQuestionIds();
              if (dueIds.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilledButton(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
                  onPressed: () async {
                    final dueQs = await DbService.instance.getQuestionsByIds(dueIds);
                    if (!mounted || dueQs.isEmpty) return;
                    Navigator.of(context).pop();
                    widget.onStartDrill(dueQs);
                  },
                  child: Text('🧠 SRS (${dueIds.length})', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
              );
            }),
            FilledButton.tonal(
              onPressed: filtered.isEmpty
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.onStartDrill(filtered);
                    },
              child: Text('${S.t('Quiz Wrong', 'اختبار الأخطاء')} (${filtered.length})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Compact 1-Row 4-KPI Summary Strip (Total Wrong, Repeat, Top Chapter, Top Topic)
        Row(
          children: [
            _wKpiCard(cs, '${_wrongQs.length}', S.t('Total Wrong', 'الأخطاء'), cs.error, flex: 2),
            const SizedBox(width: 5),
            _wKpiCard(cs, '$repeatMisses', S.t('Repeat (2+×)', 'متكررة'), Colors.orange.shade800, flex: 2),
            const SizedBox(width: 5),
            _wKpiCard(cs, topChap.key, '${S.t('Top Ch', 'تخصص')} · ${_chapterLeftLabel(topChap.key, topChap.value)}', cs.primary, flex: 3),
            const SizedBox(width: 5),
            _wKpiCard(cs, topTopic.key, '${S.t('Top Topic', 'موضوع')} · ${_topicLeftLabel(topTopic.key, topTopic.value)}', cs.primary, flex: 4),
          ],
        ),
        const SizedBox(height: 8),

        // Compact Search Box
        TextField(
          decoration: InputDecoration(
            hintText: S.t('Search wrong questions, topics…', 'ابحث في الأسئلة الخاطئة والمواضيع…'),
            prefixIcon: const Icon(Icons.search, size: 18),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onChanged: (v) => setState(() => _wSearch = v.trim()),
        ),
        const SizedBox(height: 8),

        // Exam-Style Collapsible Filters Drawer (Classification/Sort/Count + Banks/Chapters/Topics)
        Builder(
          builder: (context) {
            final activeFilterCnt = (_wAidFilter != 'all' ? 1 : 0) +
                (activeBanks.isNotEmpty ? 1 : 0) +
                (activeChaps.isNotEmpty ? 1 : 0) +
                (activeTopics.isNotEmpty ? 1 : 0) +
                (_wLimit > 0 ? 1 : 0);
            final filterBadge = activeFilterCnt > 0
                ? '$activeFilterCnt ${S.t('active', 'نشط')} · ${filtered.length} Qs'
                : '${S.t('All', 'الكل')} · ${filtered.length} Qs';
            final visibleWTopics = _wTopicQuery.trim().isEmpty
                ? availTopics
                : availTopics.where((t) => t.toLowerCase().contains(_wTopicQuery.trim().toLowerCase())).toList();

            return _hubCollapsibleDrawer(
              cs,
              icon: Icons.tune,
              title: S.t('Filters', 'الفلاتر'),
              badge: filterBadge,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Row 1: Classification + Sort + Count (responsive 1-row on wide screens, 2 rows on narrow phones)
                  LayoutBuilder(
                    builder: (_, box) {
                      final isWide = box.maxWidth >= 480;
                      final aidDd = DropdownButtonFormField<String>(
                        value: _wAidFilter,
                        isDense: true,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: S.t('Classification', 'التصنيف'),
                          border: const OutlineInputBorder(),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                        ),
                        items: [
                          DropdownMenuItem(value: 'all', child: Text(S.t('All Wrong & Aids', 'الكل'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: 'pure_wrong', child: Text(S.t('Pure Wrong', 'أخطاء خالصة'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: 'any_aid', child: Text(S.t('Used Any Aid', 'أي مساعدة'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: 'ai', child: Text(S.t('Used AI Tutor', 'AI Tutor'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: 'clues', child: Text(S.t('Used Clues', 'Clues'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: 'hints', child: Text(S.t('Used Hints', 'Hints'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                        ],
                        onChanged: (v) => setState(() => _wAidFilter = v ?? 'all'),
                      );
                      final sortDd = DropdownButtonFormField<String>(
                        value: _wSort,
                        isDense: true,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: S.t('Sort', 'الترتيب'),
                          border: const OutlineInputBorder(),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                        ),
                        items: [
                          DropdownMenuItem(value: 'chapter', child: Text(S.t('Chapter', 'التخصص'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: 'misses', child: Text(S.t('Most Missed', 'الأكثر خطأ'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: 'bank', child: Text(S.t('Bank', 'البنك'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                        ],
                        onChanged: (v) => setState(() => _wSort = v ?? 'chapter'),
                      );
                      final limitDd = DropdownButtonFormField<int>(
                        value: _wLimit,
                        isDense: true,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: S.t('Count', 'العدد'),
                          border: const OutlineInputBorder(),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                        ),
                        items: const [
                          DropdownMenuItem(value: 0, child: Text('All', style: TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: 10, child: Text('10', style: TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: 20, child: Text('20', style: TextStyle(fontSize: 12))),
                          DropdownMenuItem(value: 40, child: Text('40', style: TextStyle(fontSize: 12))),
                        ],
                        onChanged: (v) => setState(() => _wLimit = v ?? 0),
                      );

                      if (isWide) {
                        return Row(
                          children: [
                            Expanded(flex: 3, child: aidDd),
                            const SizedBox(width: 6),
                            Expanded(flex: 2, child: sortDd),
                            const SizedBox(width: 6),
                            Expanded(flex: 1, child: limitDd),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          aidDd,
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(flex: 2, child: sortDd),
                              const SizedBox(width: 6),
                              Expanded(flex: 1, child: limitDd),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 8),

                  // Collapsible Drawer: Question Banks
                  _hubCollapsibleDrawer(
                    cs,
                    icon: Icons.library_books_outlined,
                    title: S.t('Question Banks', 'بنوك الأسئلة'),
                    badge: activeBanks.isEmpty
                        ? '${S.t('All', 'الكل')} (${bankMap.length})'
                        : '${activeBanks.length}/${bankMap.length}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), minimumSize: const Size(0, 24), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                              onPressed: () => setState(() => _wBanks.clear()),
                              child: Text(S.t('All', 'الكل'), style: const TextStyle(fontSize: 11.5)),
                            ),
                          ],
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 140),
                          child: SingleChildScrollView(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: bankMap.entries.map((e) {
                                final sel = activeBanks.isEmpty || activeBanks.contains(e.key);
                                return FilterChip(
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  label: Text('${e.value} (${bankCounts[e.key] ?? 0})', style: const TextStyle(fontSize: 11)),
                                  selected: sel,
                                  onSelected: (v) => setState(() {
                                    if (_wBanks.isEmpty) {
                                      _wBanks.addAll(bankMap.keys);
                                    }
                                    if (v) {
                                      _wBanks.add(e.key);
                                    } else {
                                      _wBanks.remove(e.key);
                                    }
                                    if (_wBanks.length == bankMap.length) _wBanks.clear();
                                  }),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),

                  // Collapsible Drawer: Chapters
                  _hubCollapsibleDrawer(
                    cs,
                    icon: Icons.menu_book_outlined,
                    title: S.t('Chapters', 'التخصصات'),
                    badge: activeChaps.isEmpty
                        ? '${S.t('All', 'الكل')} (${availChapters.length})'
                        : '${activeChaps.length}/${availChapters.length}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), minimumSize: const Size(0, 24), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                              onPressed: () => setState(() {
                                _wChapters.clear();
                                _wTopics.clear();
                              }),
                              child: Text(S.t('All', 'الكل'), style: const TextStyle(fontSize: 11.5)),
                            ),
                          ],
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 140),
                          child: SingleChildScrollView(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: availChapters.map((c) {
                                final sel = activeChaps.isEmpty || activeChaps.contains(c);
                                final cnt = chapCounts[c] ?? 0;
                                return FilterChip(
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  label: Text('$c ($cnt)', style: const TextStyle(fontSize: 11)),
                                  selected: sel,
                                  onSelected: (v) => setState(() {
                                    if (_wChapters.isEmpty) {
                                      _wChapters.addAll(availChapters);
                                    }
                                    if (v) {
                                      _wChapters.add(c);
                                    } else {
                                      _wChapters.remove(c);
                                    }
                                    if (_wChapters.length == availChapters.length) _wChapters.clear();
                                    _wTopics.clear();
                                  }),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),

                  // Collapsible Drawer: Topics + Live Search
                  _hubCollapsibleDrawer(
                    cs,
                    icon: Icons.label_outline,
                    title: S.t('Topics', 'المواضيع'),
                    badge: activeTopics.isEmpty
                        ? '${S.t('All', 'الكل')} (${availTopics.length})'
                        : '${activeTopics.length}/${availTopics.length}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _wTopicSearchCtrl,
                                decoration: InputDecoration(
                                  hintText: S.t('Search topics…', 'ابحث في المواضيع…'),
                                  prefixIcon: const Icon(Icons.search, size: 16),
                                  suffixIcon: _wTopicQuery.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.clear, size: 15),
                                          onPressed: () {
                                            _wTopicSearchCtrl.clear();
                                            setState(() => _wTopicQuery = '');
                                          },
                                        )
                                      : null,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                ),
                                style: const TextStyle(fontSize: 12),
                                onChanged: (v) => setState(() => _wTopicQuery = v),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), minimumSize: const Size(0, 24), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                              onPressed: () => setState(() => _wTopics.clear()),
                              child: Text(S.t('All', 'الكل'), style: const TextStyle(fontSize: 11.5)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 140),
                          child: SingleChildScrollView(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: visibleWTopics.map((t) {
                                final sel = activeTopics.isEmpty || activeTopics.contains(t);
                                final cnt = scopedTopicCounts[t] ?? 0;
                                return FilterChip(
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  label: Text('$t ($cnt)', style: const TextStyle(fontSize: 11)),
                                  selected: sel,
                                  onSelected: (v) => setState(() {
                                    if (_wTopics.isEmpty) {
                                      _wTopics.addAll(availTopics);
                                    }
                                    if (v) {
                                      _wTopics.add(t);
                                    } else {
                                      _wTopics.remove(t);
                                    }
                                    if (_wTopics.length == availTopics.length) _wTopics.clear();
                                  }),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 10),

        // Grouped Chapter Cards
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: Text(S.t('No wrong questions match your filters.', 'لا توجد أسئلة مطابقة للتصفية.'))),
          )
        else
          ...grouped.entries.map((grp) {
            final grpName = grp.key;
            final grpItems = grp.value;
            final grpStatLabel = _wSort == 'chapter'
                ? _chapterLeftLabel(grpName, grpItems.length)
                : '${grpItems.length} ${S.t('left', 'متبقي')} · ${_formatPct(grpItems.length, _wrongQs.length)}';

            // Per-topic breakdown inside this group
            final grpTopicMap = <String, List<QuestionItem>>{};
            for (final q in grpItems) {
              grpTopicMap.putIfAbsent(q.topic, () => []).add(q);
            }
            final sortedTopics = grpTopicMap.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.32),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(grpName, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 2),
                            Text(
                              grpStatLabel,
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cs.error),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10)),
                        onPressed: () {
                          Navigator.of(context).pop();
                          widget.onStartDrill(grpItems);
                        },
                        child: Text('${S.t('Quiz Group', 'اختبار القسم')} (${grpItems.length})', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  if (sortedTopics.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: sortedTopics.map((te) {
                        final tName = te.key;
                        final tItems = te.value;
                        return InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            Navigator.of(context).pop();
                            widget.onStartDrill(tItems);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: cs.surface,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.8)),
                            ),
                            child: Text(
                              '$tName · ${_topicLeftLabel(tName, tItems.length)}',
                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 8),
                  ...grpItems.map((q) {
                    final misses = _missCount(q);
                    final aids = ps.getAidsUsed(q.bankKey, q.qId);
                    final smartStars = ps.getSmartDifficultyStars(q);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cs.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.7)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (misses > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(color: cs.error.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
                                  child: Text('${misses}× ${S.t('missed', 'خطأ')}', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: cs.error)),
                                )
                              else
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(color: Colors.indigo.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
                                  child: Text(S.t('Assisted', 'بمساعدة'), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.indigo.shade700)),
                                ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text('${q.topic} · ${q.bankName}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cs.primary), overflow: TextOverflow.ellipsis),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () {
                                  Navigator.of(context).pop();
                                  widget.onStartDrill([q, ...filtered.where((x) => x.pk != q.pk)]);
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(border: Border.all(color: cs.outlineVariant), borderRadius: BorderRadius.circular(8)),
                                  child: Text(S.t('Open', 'فتح'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                ),
                              ),
                              const SizedBox(width: 5),
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () async {
                                  await ps.resolveWrong(q);
                                  FirebaseService.instance.syncProgress();
                                  _loadHubs();
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
                                  child: Text('✓', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Colors.green.shade800)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          // Smart Difficulty Stars + Aid Badges Row
                          Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${'★' * smartStars}${'☆' * (5 - smartStars)}',
                                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.amber.shade900),
                                ),
                              ),
                              if (aids['ai'] == true) _aidBadge('AI', Colors.deepPurple.shade700),
                              if (aids['clues'] == true) _aidBadge('Clues', Colors.teal.shade700),
                              if (aids['hints'] == true) _aidBadge('Hints', Colors.orange.shade800),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(q.stem, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, height: 1.4)),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _aidBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color),
      ),
    );
  }

  Widget _wKpiCard(ColorScheme cs, String value, String label, Color valColor, {int flex = 1}) {
    return Expanded(
      flex: flex,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 7),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.7)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: valColor), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 1),
            Text(label, style: TextStyle(fontSize: 9.5, color: cs.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _hubCollapsibleDrawer(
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

  Widget _buildNotesTab() {
    final ps = ProgressService.instance;
    final filtered = _noteQs.where((q) {
      if (_selectedTag != 'all' && !ps.getTags(q.qId).contains(_selectedTag)) return false;
      if (_minStars > 0 && ps.getRating(q.qId) < _minStars) return false;
      return true;
    }).toList();

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            children: [
              ..._pearlTags.map((t) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(t.$2, style: const TextStyle(fontSize: 11)),
                      visualDensity: VisualDensity.compact,
                      selected: _selectedTag == t.$1,
                      onSelected: (_) => setState(() => _selectedTag = t.$1),
                    ),
                  )),
              const SizedBox(width: 6),
              DropdownButton<int>(
                value: _minStars,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('All ★', style: TextStyle(fontSize: 12))),
                  DropdownMenuItem(value: 3, child: Text('3+ ★', style: TextStyle(fontSize: 12))),
                  DropdownMenuItem(value: 4, child: Text('4+ ★', style: TextStyle(fontSize: 12))),
                  DropdownMenuItem(value: 5, child: Text('5 ★', style: TextStyle(fontSize: 12))),
                ],
                onChanged: (v) => setState(() => _minStars = v ?? 0),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(child: Text(S.t('No matching notes or starred pearls.', 'لا توجد ملاحظات مطابقة.')))
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final q = filtered[i];
                    final note = ps.getNote(q.qId);
                    final stars = ps.getRating(q.qId);
                    final tags = ps.getTags(q.qId);
                    return Card(
                      elevation: 0,
                      child: ListTile(
                        title: Text(
                          '${q.bankName} · ${q.topic}${stars > 0 ? '  (${'★' * stars})' : ''}',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              note.isNotEmpty ? note : q.stem,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                            if (tags.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(tags.join(' · '), style: TextStyle(fontSize: 10.5, color: Theme.of(context).colorScheme.primary)),
                              ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              tooltip: S.t('Edit Note', 'تعديل الملاحظة'),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              onPressed: () async {
                                final ctrl = TextEditingController(text: note);
                                final saved = await showDialog<String>(
                                  context: context,
                                  builder: (dCtx) => AlertDialog(
                                    title: Text(S.t('Edit Clinical Note', 'تعديل الملاحظة السريرية')),
                                    content: TextField(
                                      controller: ctrl,
                                      maxLines: 5,
                                      autofocus: true,
                                      decoration: InputDecoration(
                                        hintText: S.t('Write your clinical note…', 'اكتب ملاحظتك السريرية…'),
                                        border: const OutlineInputBorder(),
                                      ),
                                    ),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.of(dCtx).pop(), child: Text(S.t('Cancel', 'إلغاء'))),
                                      FilledButton(onPressed: () => Navigator.of(dCtx).pop(ctrl.text), child: Text(S.t('Save', 'حفظ'))),
                                    ],
                                  ),
                                );
                                ctrl.dispose();
                                if (saved != null) {
                                  await ps.setNote(q, saved.trim());
                                  FirebaseService.instance.syncProgress();
                                  _loadHubs();
                                }
                              },
                            ),
                            IconButton(
                              icon: Icon(Icons.delete_outline, size: 18, color: Theme.of(context).colorScheme.error),
                              tooltip: S.t('Delete Note', 'حذف الملاحظة'),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (dCtx) => AlertDialog(
                                    title: Text(S.t('Delete Note?', 'حذف الملاحظة؟')),
                                    content: Text(S.t('Remove this note permanently?', 'هل تريد حذف هذه الملاحظة نهائياً؟')),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.of(dCtx).pop(false), child: Text(S.t('Cancel', 'إلغاء'))),
                                      FilledButton(onPressed: () => Navigator.of(dCtx).pop(true), child: Text(S.t('Delete', 'حذف'))),
                                    ],
                                  ),
                                );
                                if (ok == true) {
                                  await ps.deleteNote(q.qId);
                                  FirebaseService.instance.syncProgress(forceOverwriteCloud: true);
                                  _loadHubs();
                                }
                              },
                            ),
                          ],
                        ),
                        onTap: () {
                          Navigator.of(context).pop();
                          widget.onStartDrill([q, ...filtered.where((x) => x.pk != q.pk)]);
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
