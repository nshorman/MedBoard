part of 'home_screen.dart';

extension _HomeFilterSheetPart on _HomeScreenState {
  Future<void> _openFilterSheet() async {
    final allMetas = await DbService.instance.getQuestionMetas(deduplicate: false);
    if (!mounted) return;
    final topicSearchCtrl = TextEditingController();
    var topicSearchQuery = '';

    final allBankKeys = _banks.map((b) => b.key).toSet();
    final tempBankKeys = _selectedBanks.isEmpty
        ? Set<String>.from(allBankKeys)
        : Set<String>.from(_selectedBanks);
    final tempChapters = Set<String>.from(_selectedChapters);
    final tempTopics = Set<String>.from(_selectedTopics);
    var tempHideDupes = _hideDuplicates;
    var tempStatus = _statusFilter;
    var tempStarRating = _starRating;

    if (_selectedChapter != null && tempChapters.isEmpty) {
      tempChapters.add(_selectedChapter!);
    }

    Map<String, int> bankCounts = {};
    List<MapEntry<String, int>> chapterEntries = [];
    List<MapEntry<String, int>> topicEntries = [];
    int allBanksLiveCount = 0;
    int matchingTotal = 0;

    bool matchesStatusAndStar(QuestionMeta m) {
      final ps = ProgressService.instance;
      if (!ps.matchesStatusFilter(m, tempStatus)) return false;
      if (tempStatus == 'starred' && tempStarRating > 0) {
        if (ps.getRating(m.qId) != tempStarRating) return false;
      }
      return true;
    }

    void recompute({
      bool selectAllChapters = false,
      bool selectAllTopics = false,
      bool keepChapterSelection = false,
    }) {
      final filteredMetas = <QuestionMeta>[];
      for (final m in allMetas) {
        if (!matchesStatusAndStar(m)) continue;
        filteredMetas.add(m);
      }

      final bMap = <String, int>{};
      final cMap = <String, int>{};
      final chTopicMap = <String, Map<String, int>>{};
      int allCnt = 0;

      for (final m in filteredMetas) {
        bMap[m.bankKey] = (bMap[m.bankKey] ?? 0) + 1;
        allCnt++;
        if (!tempBankKeys.contains(m.bankKey)) continue;
        cMap[m.chapter] = (cMap[m.chapter] ?? 0) + 1;
        final tm = chTopicMap.putIfAbsent(m.chapter, () => <String, int>{});
        tm[m.topic] = (tm[m.topic] ?? 0) + 1;
      }

      chapterEntries = cMap.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
      final validChNames = chapterEntries.map((e) => e.key).toSet();

      if (selectAllChapters) {
        tempChapters
          ..clear()
          ..addAll(validChNames);
      } else if (keepChapterSelection) {
        tempChapters.removeWhere((c) => !validChNames.contains(c));
      } else {
        tempChapters.removeWhere((c) => !validChNames.contains(c));
        if (tempChapters.isEmpty && validChNames.isNotEmpty) {
          tempChapters.addAll(validChNames);
        }
      }

      final prevSelTopics = Set<String>.from(tempTopics);
      final newTopics = <MapEntry<String, int>>[];
      final singleChapter = tempChapters.length == 1 ? tempChapters.first : null;
      for (final ch in chapterEntries) {
        if (!tempChapters.contains(ch.key)) continue;
        final tm = chTopicMap[ch.key];
        if (tm == null) continue;
        final localList = tm.entries.toList();
        DbService.sortTopicEntries(localList, ch.key);
        for (final te in localList) {
          newTopics.add(MapEntry('${ch.key}::${te.key}', te.value));
        }
      }
      if (singleChapter == null && newTopics.length > 1) {
        final rawPairs = newTopics.map((e) => MapEntry(e.key.split('::').skip(1).join('::'), e.value)).toList();
        DbService.sortTopicEntries(rawPairs, null);
        final orderMap = <String, int>{};
        for (int i = 0; i < rawPairs.length; i++) {
          orderMap.putIfAbsent(rawPairs[i].key, () => i);
        }
        newTopics.sort((a, b) {
          final ta = a.key.split('::').skip(1).join('::');
          final tb = b.key.split('::').skip(1).join('::');
          return (orderMap[ta] ?? 99999).compareTo(orderMap[tb] ?? 99999);
        });
      }

      tempTopics.clear();
      if (selectAllTopics || prevSelTopics.isEmpty) {
        if (_selectedTopic != null && !selectAllTopics && _selectedChapter != null) {
          final targetKey = '$_selectedChapter::$_selectedTopic';
          if (newTopics.any((e) => e.key == targetKey)) {
            tempTopics.add(targetKey);
          } else {
            tempTopics.addAll(newTopics.map((e) => e.key));
          }
        } else {
          tempTopics.addAll(newTopics.map((e) => e.key));
        }
      } else {
        for (final te in newTopics) {
          if (prevSelTopics.contains(te.key)) {
            tempTopics.add(te.key);
          }
        }
      }

      bankCounts = bMap;
      allBanksLiveCount = allCnt;
      topicEntries = newTopics;
      int sum = 0;
      for (final te in topicEntries) {
        if (tempTopics.contains(te.key)) sum += te.value;
      }
      matchingTotal = sum;
    }

    recompute(
      selectAllChapters: _selectedChapter == null && _selectedChapters.isEmpty,
      selectAllTopics: _selectedTopic == null && _selectedTopics.isEmpty,
    );

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final cs = Theme.of(ctx).colorScheme;
          final qLow = topicSearchQuery.trim().toLowerCase();
          final visibleTopics = qLow.isEmpty
              ? topicEntries
              : topicEntries.where((e) => e.key.toLowerCase().contains(qLow)).toList();

          final isAllBanksSelected = tempBankKeys.length == _banks.length && _banks.isNotEmpty;
          int selectedBankLiveTotal = 0;
          for (final k in tempBankKeys) {
            selectedBankLiveTotal += bankCounts[k] ?? 0;
          }
          final bankSummaryLabel = isAllBanksSelected
              ? '${S.t('All', 'الكل')} (${_banks.length}) · $allBanksLiveCount'
              : tempBankKeys.isEmpty
                  ? S.t('None', 'لا شيء')
                  : tempBankKeys.length == 1
                      ? '${_banks.firstWhere((b) => b.key == tempBankKeys.first, orElse: () => _banks.first).name} ($selectedBankLiveTotal)'
                      : '${tempBankKeys.length} ${S.t('Banks', 'بنوك')} · $selectedBankLiveTotal';

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            minChildSize: 0.45,
            maxChildSize: 0.94,
            builder: (_, ctrl) => Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
              child: ListView(
                controller: ctrl,
                children: [
                  Row(
                    children: [
                      Icon(Icons.tune, color: cs.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          S.t('Study Filter & Q-Banks', 'فلتر الدراسة وبنوك الأسئلة'),
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: matchingTotal > 0 ? cs.primaryContainer : cs.errorContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '$matchingTotal ${S.t('matching', 'متاح')}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: matchingTotal > 0 ? cs.onPrimaryContainer : cs.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // 1) Status Filter Dropdown (with optional Star Rating Filter, matching Exam Mode)
                  DropdownButtonFormField<String>(
                    value: tempStatus,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: S.t('Status Filter', 'فلتر حالة الأسئلة'),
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
                      setM(() {
                        tempStatus = v;
                        if (v != 'starred') tempStarRating = 0;
                        recompute(keepChapterSelection: true);
                      });
                    },
                  ),
                  if (tempStatus == 'starred') ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      value: tempStarRating,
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
                      onChanged: (v) => setM(() {
                        tempStarRating = v ?? 0;
                        recompute(keepChapterSelection: true);
                      }),
                    ),
                  ],
                  const SizedBox(height: 10),

                  // 2) Collapsible Drawer: Question Banks
                  _filterCollapsibleDrawer(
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
                              onPressed: () => setM(() {
                                tempBankKeys
                                  ..clear()
                                  ..addAll(_banks.map((b) => b.key));
                                recompute(selectAllChapters: true, selectAllTopics: true);
                              }),
                              child: Text(S.t('All 14', 'الكل'), style: const TextStyle(fontSize: 11.5)),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                              onPressed: () => setM(() {
                                tempBankKeys.clear();
                                recompute(selectAllChapters: true, selectAllTopics: true);
                              }),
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
                              children: _banks.map((b) {
                                final sel = tempBankKeys.contains(b.key);
                                final cnt = bankCounts[b.key] ?? 0;
                                return FilterChip(
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  label: Text('${b.name} ($cnt)', style: const TextStyle(fontSize: 11.5)),
                                  selected: sel,
                                  onSelected: (v) => setM(() {
                                    if (v) {
                                      tempBankKeys.add(b.key);
                                    } else {
                                      tempBankKeys.remove(b.key);
                                    }
                                    recompute(selectAllChapters: true, selectAllTopics: true);
                                  }),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // 3) Collapsible Drawer: Chapters
                  _filterCollapsibleDrawer(
                    cs,
                    icon: Icons.menu_book_outlined,
                    title: S.t('Chapters', 'التخصصات'),
                    badge: '${tempChapters.length}/${chapterEntries.length}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                              onPressed: () => setM(() {
                                tempChapters
                                  ..clear()
                                  ..addAll(chapterEntries.map((e) => e.key));
                                recompute(keepChapterSelection: true, selectAllTopics: true);
                              }),
                              child: Text(S.t('All', 'الكل'), style: const TextStyle(fontSize: 11.5)),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                              onPressed: () => setM(() {
                                tempChapters.clear();
                                recompute(keepChapterSelection: true);
                              }),
                              child: Text(S.t('Clear', 'مسح'), style: const TextStyle(fontSize: 11.5)),
                            ),
                          ],
                        ),
                        if (chapterEntries.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(S.t('Select at least one bank above.', 'اختر بنكاً واحداً على الأقل.'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                          )
                        else
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 165),
                            child: SingleChildScrollView(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: chapterEntries.map((ch) {
                                  final sel = tempChapters.contains(ch.key);
                                  return FilterChip(
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    label: Text('${ch.key} (${ch.value})', style: const TextStyle(fontSize: 11.5)),
                                    selected: sel,
                                    onSelected: (v) => setM(() {
                                      if (v) {
                                        tempChapters.add(ch.key);
                                      } else {
                                        tempChapters.remove(ch.key);
                                      }
                                      recompute(keepChapterSelection: true);
                                    }),
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // 4) Collapsible Drawer: Topics + Live Topic Search
                  _filterCollapsibleDrawer(
                    cs,
                    icon: Icons.label_outline,
                    title: S.t('Topics', 'المواضيع'),
                    badge: '${tempTopics.length}/${topicEntries.length} · $matchingTotal Qs',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: topicSearchCtrl,
                                decoration: InputDecoration(
                                  hintText: S.t('Search topics…', 'ابحث في المواضيع…'),
                                  prefixIcon: const Icon(Icons.search, size: 17),
                                  suffixIcon: topicSearchQuery.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.clear, size: 15),
                                          onPressed: () {
                                            topicSearchCtrl.clear();
                                            setM(() => topicSearchQuery = '');
                                          },
                                        )
                                      : null,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                ),
                                style: const TextStyle(fontSize: 12),
                                onChanged: (v) => setM(() => topicSearchQuery = v),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                              onPressed: () => setM(() {
                                for (final te in visibleTopics) {
                                  tempTopics.add(te.key);
                                }
                                int sum = 0;
                                for (final te in topicEntries) {
                                  if (tempTopics.contains(te.key)) sum += te.value;
                                }
                                matchingTotal = sum;
                              }),
                              child: Text(S.t('All', 'الكل'), style: const TextStyle(fontSize: 11.5)),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), minimumSize: const Size(0, 26), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                              onPressed: () => setM(() {
                                for (final te in visibleTopics) {
                                  tempTopics.remove(te.key);
                                }
                                int sum = 0;
                                for (final te in topicEntries) {
                                  if (tempTopics.contains(te.key)) sum += te.value;
                                }
                                matchingTotal = sum;
                              }),
                              child: Text(S.t('Clear', 'مسح'), style: const TextStyle(fontSize: 11.5)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (visibleTopics.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(6),
                            child: Text(
                              tempChapters.isEmpty
                                  ? S.t('Select at least one chapter above.', 'اختر تخصصاً واحداً على الأقل.')
                                  : S.t('No topics match your search.', 'لا توجد مواضيع مطابقة لبحثك.'),
                              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                            ),
                          )
                        else
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 165),
                            child: SingleChildScrollView(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: visibleTopics.map((te) {
                                  final sel = tempTopics.contains(te.key);
                                  final label = te.key.split('::').skip(1).join('::');
                                  return FilterChip(
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    label: Text('$label (${te.value})', style: const TextStyle(fontSize: 11)),
                                    selected: sel,
                                    onSelected: (v) => setM(() {
                                      if (v) {
                                        tempTopics.add(te.key);
                                      } else {
                                        tempTopics.remove(te.key);
                                      }
                                      int sum = 0;
                                      for (final item in topicEntries) {
                                        if (tempTopics.contains(item.key)) sum += item.value;
                                      }
                                      matchingTotal = sum;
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

                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(S.t('Hide Near-Duplicate Questions', 'إخفاء الأسئلة المتكررة'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    subtitle: Text(S.t('Filters repeated stems across banks without deleting data', 'يخفي النصوص المتشابهة بين البنوك دون حذفها'), style: const TextStyle(fontSize: 11)),
                    value: tempHideDupes,
                    onChanged: (v) => setM(() {
                      tempHideDupes = v;
                      recompute(keepChapterSelection: true);
                    }),
                  ),
                  const SizedBox(height: 8),

                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      onPressed: matchingTotal == 0
                          ? null
                          : () async {
                              Navigator.of(ctx).pop();
                              _selectedBanks = tempBankKeys.length == _banks.length ? [] : tempBankKeys.toList();
                              _selectedChapters = Set<String>.from(tempChapters);
                              _selectedTopics = Set<String>.from(tempTopics);
                              _statusFilter = tempStatus;
                              _starRating = tempStarRating;
                              _hideDuplicates = tempHideDupes;
                              _selectedChapter = tempChapters.length == 1 ? tempChapters.first : null;
                              _selectedTopic = tempTopics.length == 1 ? tempTopics.first.split('::').skip(1).join('::') : null;

                              final isAllChaps = tempChapters.length == chapterEntries.length;
                              final isAllTops = tempTopics.length == topicEntries.length;
                              if (tempStatus == 'all' && isAllChaps && isAllTops) {
                                _selectedChapter = null;
                                _selectedTopic = null;
                                _loadQuestions();
                              } else if (tempStatus == 'all' && tempChapters.length == 1 && isAllTops) {
                                _selectedChapter = tempChapters.first;
                                _selectedTopic = null;
                                _loadQuestions();
                              } else if (tempStatus == 'all' && tempChapters.length == 1 && tempTopics.length == 1) {
                                _selectedChapter = tempChapters.first;
                                _selectedTopic = tempTopics.first.split('::').skip(1).join('::');
                                _loadQuestions();
                              } else {
                                final activeBase = tempHideDupes
                                    ? await DbService.instance.getQuestionMetas(deduplicate: true)
                                    : allMetas;
                                final matchedMetas = activeBase.where((m) {
                                  if (!tempBankKeys.contains(m.bankKey)) return false;
                                  if (!tempChapters.contains(m.chapter)) return false;
                                  if (!tempTopics.contains('${m.chapter}::${m.topic}')) return false;
                                  return matchesStatusAndStar(m);
                                }).toList();
                                if (mounted && matchedMetas.isNotEmpty) {
                                  await _loadMetaPool(matchedMetas);
                                }
                              }
                            },
                      label: Text(
                        matchingTotal > 0
                            ? '${S.t('Apply Filter', 'تطبيق الفلتر')} ($matchingTotal Qs)'
                            : S.t('No Matching Questions', 'لا توجد أسئلة مطابقة'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(topicSearchCtrl.dispose);
  }

  /// Topics-First Search with live status-filtered counts across Banks, Chapters, and Topics!
}
