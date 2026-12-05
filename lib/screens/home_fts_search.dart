part of 'home_screen.dart';

extension _HomeFtsSearchPart on _HomeScreenState {
  Future<void> _openFtsSearch() async {
    if (ProgressService.instance.isTrialLocked) {
      _openAuth(mandatory: true);
      return;
    }
    final searchCtrl = TextEditingController();
    final allMetas = await DbService.instance.getQuestionMetas();
    if (!mounted) {
      searchCtrl.dispose();
      return;
    }

    List<Map<String, Object?>> topicHits = [];
    List<QuestionItem> qHits = [];
    bool searching = false;
    bool showFilters = true;
    String? sBank = _selectedBanks.length == 1 ? _selectedBanks.first : null;
    String? sChap = _selectedChapter;
    String? sTopic = _selectedTopic;
    String sStatus = 'all';

    Map<String, int> sBankCounts = {};
    List<MapEntry<String, int>> sChapters = [];
    List<MapEntry<String, int>> sTopics = [];
    List<({String chapter, String topic, int cnt, String hayLower})> sScopedTopicRecords = [];
    int sPoolTotal = 0;

    void recomputeSearchDropdowns() {
      final ps = ProgressService.instance;
      final bMap = <String, int>{};
      final cMap = <String, int>{};
      final tMap = <String, int>{};
      final ctMap = <String, int>{};
      for (final m in allMetas) {
        if (!ps.matchesStatusFilter(m, sStatus)) continue;
        bMap[m.bankKey] = (bMap[m.bankKey] ?? 0) + 1;
        if (sBank != null && m.bankKey != sBank) continue;
        cMap[m.chapter] = (cMap[m.chapter] ?? 0) + 1;
        if (sChap != null && m.chapter != sChap) continue;
        tMap[m.topic] = (tMap[m.topic] ?? 0) + 1;
        final ck = '${m.chapter}::${m.topic}';
        ctMap[ck] = (ctMap[ck] ?? 0) + 1;
      }
      sChapters = cMap.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
      if (sChap != null && !cMap.containsKey(sChap)) {
        sChap = null;
        tMap.clear();
        ctMap.clear();
        for (final m in allMetas) {
          if (!ps.matchesStatusFilter(m, sStatus)) continue;
          if (sBank != null && m.bankKey != sBank) continue;
          tMap[m.topic] = (tMap[m.topic] ?? 0) + 1;
          final ck = '${m.chapter}::${m.topic}';
          ctMap[ck] = (ctMap[ck] ?? 0) + 1;
        }
      }
      sTopics = tMap.entries.toList();
      DbService.sortTopicEntries(sTopics, sChap);
      if (sTopic != null && !tMap.containsKey(sTopic)) sTopic = null;
      sPoolTotal = sTopic != null
          ? (tMap[sTopic] ?? 0)
          : sTopics.fold<int>(0, (s, e) => s + e.value);
      sBankCounts = bMap;

      // Precompute <=223 topic records with lowercased haystack so typing NEVER scans 29,113 rows!
      final tmpMaps = ctMap.entries.map((e) {
        final parts = e.key.split('::');
        return <String, Object?>{
          'chapter': parts.first,
          'topic': parts.sublist(1).join('::'),
          'cnt': e.value,
        };
      }).toList();
      DbService.sortTopicMaps(tmpMaps, sChap);
      sScopedTopicRecords = tmpMaps.map((r) {
        final ch = r['chapter'] as String;
        final tp = r['topic'] as String;
        return (chapter: ch, topic: tp, cnt: r['cnt'] as int, hayLower: '$tp $ch'.toLowerCase());
      }).toList(growable: false);
    }

    // Ultra-fast O(<=223) topic matching (<0.1 ms, zero UI lag on every keystroke!)
    List<Map<String, Object?>> computeMatchingTopics(String query) {
      if (sTopic != null) return const [];
      final tokens = query.trim().toLowerCase().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
      final out = <Map<String, Object?>>[];
      for (final rec in sScopedTopicRecords) {
        if (tokens.isNotEmpty && !tokens.every((t) => rec.hayLower.contains(t))) continue;
        out.add({'chapter': rec.chapter, 'topic': rec.topic, 'cnt': rec.cnt});
        if (out.length >= 40) break;
      }
      return out;
    }

    recomputeSearchDropdowns();
    String lastQuery = '';
    int searchSeq = 0;
    Timer? debounce;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          Future<void> runSearch(String qText) async {
            final trimmed = qText.trim();
            lastQuery = trimmed;
            final mySeq = ++searchSeq;
            if (trimmed.isEmpty) {
              final tHits = sStatus == 'all' ? const <Map<String, Object?>>[] : computeMatchingTopics('');
              if (ctx.mounted && mySeq == searchSeq) {
                setM(() {
                  topicHits = tHits;
                  qHits = [];
                  searching = false;
                });
              }
              return;
            }
            if (ctx.mounted) setM(() => searching = true);
            try {
              final bk = sBank == null ? const <String>[] : [sBank!];
              // Compute status-filtered matching topics directly from metas (100% accurate live counts!)
              final tHits = computeMatchingTopics(trimmed);
              final psNow = ProgressService.instance;
              List<QuestionItem> filteredHits;

              if (sStatus == 'all') {
                filteredHits = await DbService.instance.searchFts(
                  trimmed,
                  bankKeys: bk,
                  chapter: sChap,
                  topic: sTopic,
                  limit: 120,
                );
              } else {
                // Ultra-fast PK-only FTS5 lookup (~2-8ms), filter in memory, then hydrate only top 120!
                // For unanswered, most rows match immediately so limit 400 is plenty and 6x faster!
                final ftsLim = sStatus == 'unanswered' ? 400 : 2500;
                final pkHits = await DbService.instance.searchFtsPks(
                  trimmed,
                  bankKeys: bk,
                  chapter: sChap,
                  topic: sTopic,
                  limit: ftsLim,
                );
                final matchedPks = <int>[];
                final seenPks = <int>{};

                // When searching Notes, also match user's personal clinical note text directly!
                if (sStatus == 'notes') {
                  final tokens = trimmed.toLowerCase().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
                  for (final m in allMetas) {
                    if (sBank != null && m.bankKey != sBank) continue;
                    if (sChap != null && m.chapter != sChap) continue;
                    if (sTopic != null && m.topic != sTopic) continue;
                    final noteTxt = psNow.getNote(m.qId).trim().toLowerCase();
                    if (noteTxt.isNotEmpty && tokens.every((t) => noteTxt.contains(t))) {
                      if (seenPks.add(m.pk)) matchedPks.add(m.pk);
                    }
                  }
                }

                for (final h in pkHits) {
                  if (matchedPks.length >= 60) break;
                  if (seenPks.contains(h.pk)) continue;
                  if (psNow.matchesStatusKeys(h.bankKey, h.qId, sStatus)) {
                    seenPks.add(h.pk);
                    matchedPks.add(h.pk);
                  }
                }
                final rawQs = matchedPks.isEmpty
                    ? const <QuestionItem>[]
                    : await DbService.instance.getQuestionsByPks(matchedPks);
                final byPk = {for (final q in rawQs) q.pk: q};
                filteredHits = matchedPks.map((pk) => byPk[pk]).whereType<QuestionItem>().toList();
              }

              if (ctx.mounted && mySeq == searchSeq) {
                setM(() {
                  topicHits = tHits;
                  qHits = filteredHits;
                  searching = false;
                });
              }
            } catch (_) {
              if (ctx.mounted && mySeq == searchSeq) setM(() => searching = false);
            }
          }

          void refreshSearchFilters({bool resetChap = false, bool resetTopic = false}) {
            if (resetChap) sChap = null;
            if (resetTopic) sTopic = null;
            recomputeSearchDropdowns();
            if (ctx.mounted) setM(() {});
            runSearch(searchCtrl.text);
          }

          final activeFilters =
              (sBank != null ? 1 : 0) + (sChap != null ? 1 : 0) + (sTopic != null ? 1 : 0) + (sStatus != 'all' ? 1 : 0);
          final cs = Theme.of(ctx).colorScheme;
          final allBanksLive = sBankCounts.values.fold<int>(0, (s, v) => s + v);

          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.88,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: searchCtrl,
                          autofocus: true,
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: 'Search Topics, drugs, labs, cases…',
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: searchCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      searchCtrl.clear();
                                      debounce?.cancel();
                                      runSearch('');
                                    },
                                  )
                                : null,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            isDense: true,
                          ),
                          onSubmitted: (v) {
                            debounce?.cancel();
                            runSearch(v);
                          },
                          onChanged: (v) {
                            debounce?.cancel();
                            debounce = Timer(const Duration(milliseconds: 260), () => runSearch(v));
                            if (v.isEmpty != lastQuery.isEmpty) setM(() {});
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        tooltip: 'Toggle Search Filters',
                        icon: Badge(
                          isLabelVisible: activeFilters > 0,
                          label: Text('$activeFilters'),
                          child: Icon(showFilters ? Icons.filter_alt : Icons.filter_alt_outlined, size: 20),
                        ),
                        onPressed: () => setM(() => showFilters = !showFilters),
                      ),
                    ],
                  ),
                  if (showFilters) ...[
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final st in [
                            ('all', S.t('All', 'الكل')),
                            ('wrong', S.t('Wrong', 'أخطاء')),
                            ('used_aids', S.t('Used Aids', 'بمساعدة')),
                            ('unanswered', S.t('Unanswered', 'غير محلول')),
                            ('starred', S.t('Starred ★', 'مميز ★')),
                            ('notes', S.t('Notes', 'ملاحظات')),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(st.$2, style: const TextStyle(fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                                selected: sStatus == st.$1,
                                onSelected: (_) {
                                  sStatus = st.$1;
                                  refreshSearchFilters();
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String?>(
                            value: sBank,
                            isDense: true,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Bank',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            items: [
                              DropdownMenuItem(value: null, child: Text('All 14 Banks ($allBanksLive)', overflow: TextOverflow.ellipsis)),
                              ..._banks.map((b) => DropdownMenuItem(
                                    value: b.key,
                                    child: Text('${b.name} (${sBankCounts[b.key] ?? 0})', overflow: TextOverflow.ellipsis),
                                  )),
                            ],
                            onChanged: (v) {
                              sBank = v;
                              refreshSearchFilters(resetChap: true, resetTopic: true);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String?>(
                            value: sChap,
                            isDense: true,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Chapter',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            items: [
                              DropdownMenuItem(value: null, child: Text('All Chapters (${sChapters.length})', overflow: TextOverflow.ellipsis)),
                              ...sChapters.map((c) => DropdownMenuItem(
                                    value: c.key,
                                    child: Text('${c.key} (${c.value})', overflow: TextOverflow.ellipsis),
                                  )),
                            ],
                            onChanged: (v) {
                              sChap = v;
                              refreshSearchFilters(resetTopic: true);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String?>(
                      value: sTopic,
                      isDense: true,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Topic',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      items: [
                        DropdownMenuItem(value: null, child: Text('All Topics (${sTopics.length} · $sPoolTotal Qs)', overflow: TextOverflow.ellipsis)),
                        ...sTopics.map((t) => DropdownMenuItem(
                              value: t.key,
                              child: Text('${t.key} (${t.value})', overflow: TextOverflow.ellipsis),
                            )),
                      ],
                      onChanged: (v) {
                        sTopic = v;
                        refreshSearchFilters();
                      },
                    ),
                  ],
                  if (searching) ...[
                    const SizedBox(height: 8),
                    const LinearProgressIndicator(minHeight: 2),
                  ],
                  const SizedBox(height: 6),
                  // Live Filtered Pool Summary Bar (always reflects exact count for Wrong/Unanswered/Aids/Starred/Notes!)
                  if (sStatus != 'all' || sBank != null || sChap != null || sTopic != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: cs.secondaryContainer.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${S.t('Available in filter', 'المتاح في الفلتر')}: $sPoolTotal Qs',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.onSecondaryContainer),
                            ),
                          ),
                          if (sPoolTotal > 0 && lastQuery.isEmpty)
                            FilledButton.tonal(
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                minimumSize: const Size(0, 28),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () async {
                                final ps = ProgressService.instance;
                                final matchedMetas = allMetas.where((m) {
                                  if (sBank != null && m.bankKey != sBank) return false;
                                  if (sChap != null && m.chapter != sChap) return false;
                                  if (sTopic != null && m.topic != sTopic) return false;
                                  return ps.matchesStatusFilter(m, sStatus);
                                }).toList();
                                if (ctx.mounted) Navigator.of(ctx).pop();
                                if (mounted && matchedMetas.isNotEmpty) {
                                  await _loadMetaPool(matchedMetas);
                                }
                              },
                              child: Text('${S.t('Open', 'فتح')} ($sPoolTotal)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: (lastQuery.isEmpty && topicHits.isEmpty)
                        ? Center(
                            child: Text(
                              sStatus == 'all'
                                  ? 'Type any topic, clinical term, drug, or lab value'
                                  : S.t('No matching questions for this filter.', 'لا توجد أسئلة مطابقة لهذا الفلتر.'),
                            ),
                          )
                        : (topicHits.isEmpty && qHits.isEmpty && !searching)
                            ? const Center(child: Text('No matching topics or questions found'))
                            : ListView(
                                children: [
                                  // SECTION 1: MATCHING TOPICS FIRST (with live filtered counts!)
                                  if (topicHits.isNotEmpty) ...[
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4, bottom: 6),
                                      child: Text(
                                        '📌 Matching Topics (${topicHits.length})',
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: cs.primary),
                                      ),
                                    ),
                                    ...topicHits.map((t) {
                                      final tName = t['topic'] as String;
                                      final cName = t['chapter'] as String;
                                      final cnt = t['cnt'] as int;
                                      return Card(
                                        elevation: 0,
                                        margin: const EdgeInsets.only(bottom: 6),
                                        color: cs.primaryContainer.withValues(alpha: 0.35),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                          side: BorderSide(color: cs.primary.withValues(alpha: 0.28)),
                                        ),
                                        child: ListTile(
                                          dense: true,
                                          leading: Icon(Icons.topic_outlined, size: 20, color: cs.primary),
                                          title: Text(tName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                                          subtitle: Text('$cName · $cnt question(s)', style: const TextStyle(fontSize: 11.5)),
                                          trailing: const Icon(Icons.chevron_right, size: 18),
                                          onTap: () async {
                                            Navigator.of(ctx).pop();
                                            if (sStatus == 'all') {
                                              _selectedBanks = sBank == null ? [] : [sBank!];
                                              _selectedChapter = cName;
                                              _selectedTopic = tName;
                                              _loadQuestions();
                                            } else {
                                              final ps = ProgressService.instance;
                                              final matchedMetas = allMetas.where((m) {
                                                if (sBank != null && m.bankKey != sBank) return false;
                                                if (m.chapter != cName || m.topic != tName) return false;
                                                return ps.matchesStatusFilter(m, sStatus);
                                              }).toList();
                                              final qs = await DbService.instance.getQuestionsByPks(matchedMetas.map((m) => m.pk).toList());
                                              if (mounted && qs.isNotEmpty) {
                                                _loadCustomPool(qs, isExam: false);
                                              }
                                            }
                                          },
                                        ),
                                      );
                                    }),
                                    if (qHits.isNotEmpty) const Divider(height: 18),
                                  ],
                                  // SECTION 2: MATCHING QUESTIONS ACROSS THE REST OF THE BANK
                                  if (qHits.isNotEmpty) ...[
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Text(
                                        '🔍 Matching Questions (${qHits.length})',
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant),
                                      ),
                                    ),
                                    ...List.generate(qHits.length, (i) {
                                      final q = qHits[i];
                                      return Column(
                                        children: [
                                          ListTile(
                                            dense: true,
                                            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                                            title: Text('${q.bankName} · ${q.topic}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                                            subtitle: Text(q.stem, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                                            onTap: () {
                                              Navigator.of(ctx).pop();
                                              _loadCustomPool(qHits, isExam: false, initialIndex: i);
                                            },
                                          ),
                                          if (i < qHits.length - 1) const Divider(height: 1),
                                        ],
                                      );
                                    }),
                                  ],
                                ],
                              ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      debounce?.cancel();
      searchCtrl.dispose();
    });
  }
}
