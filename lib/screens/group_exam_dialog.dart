import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/db_service.dart';
import '../data/models.dart';
import '../services/app_strings.dart';
import '../services/firebase_service.dart';
import 'exam_setup_sheet.dart';

class GroupExamLaunchData {
  final String code;
  final String title;
  final String mode; // 'strict' | 'tutor'
  final int minutes;
  final bool sameOrder;
  final int startAt;
  final bool isHost;
  final List<QuestionItem> questions;
  final List<Map<String, dynamic>> participants;

  const GroupExamLaunchData({
    required this.code,
    required this.title,
    required this.mode,
    required this.minutes,
    required this.sameOrder,
    required this.startAt,
    required this.isHost,
    required this.questions,
    required this.participants,
  });
}

class GroupExamDialog extends StatefulWidget {
  final List<BankInfo> banks;
  final List<String> currentBankKeys;
  final ExamConfigResult? prebuiltConfig;
  final bool initialJoinTab;
  final ValueChanged<GroupExamLaunchData> onLaunchGroupExam;

  const GroupExamDialog({
    super.key,
    required this.banks,
    required this.currentBankKeys,
    this.prebuiltConfig,
    this.initialJoinTab = false,
    required this.onLaunchGroupExam,
  });

  @override
  State<GroupExamDialog> createState() => _GroupExamDialogState();
}

class _GroupExamDialogState extends State<GroupExamDialog> {
  bool _isJoinTab = false;
  bool _busy = false;
  String? _error;

  // Create Exam config
  String _selectedBankKey = '__all__';
  String? _chapter;
  String? _topic;
  int _count = 40;
  int _minutes = 60;
  bool _strict = true;
  bool _sameOrder = true;
  List<Map<String, Object?>> _chapters = [];
  List<Map<String, Object?>> _topics = [];

  // Create / Join inputs
  final _groupNameCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();

  // Active Room / Lobby state
  Map<String, dynamic>? _room;
  bool _isHost = false;
  Timer? _pollTimer;
  bool _launching = false;

  @override
  void initState() {
    super.initState();
    _isJoinTab = widget.initialJoinTab;
    if (widget.prebuiltConfig != null) {
      _strict = widget.prebuiltConfig!.strictMode;
      _minutes = widget.prebuiltConfig!.minutes;
      _count = widget.prebuiltConfig!.questions.length;
    } else {
      _loadChapters();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _groupNameCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  List<String> _resolvedBankKeys() {
    if (_selectedBankKey == '__all__') return const [];
    if (_selectedBankKey == '__current__') return widget.currentBankKeys;
    return [_selectedBankKey];
  }

  Future<void> _loadChapters() async {
    final banks = _resolvedBankKeys();
    final ch = await DbService.instance.getChapters(banks);
    final validCh = ch.any((e) => e['chapter'] == _chapter) ? _chapter : null;
    final tp = await DbService.instance.getTopics(banks, validCh);
    final validTp = tp.any((e) => e['topic'] == _topic) ? _topic : null;
    if (mounted) {
      setState(() {
        _chapters = ch;
        _chapter = validCh;
        _topics = tp;
        _topic = validTp;
      });
    }
  }

  Future<void> _loadTopicsOnly() async {
    final tp = await DbService.instance.getTopics(_resolvedBankKeys(), _chapter);
    if (mounted) {
      setState(() {
        _topics = tp;
        _topic = null;
      });
    }
  }

  void _startPolling(String code) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (!mounted || _launching) return;
      final latest = await FirebaseService.instance.fetchGroupExam(code);
      if (!mounted || latest == null) return;
      setState(() => _room = latest);
      if (latest['status'] == 'started' && !_launching) {
        await _launchFromRoom(latest);
      }
    });
  }

  Future<void> _createRoom() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
    final pre = widget.prebuiltConfig;
    final grpName = _groupNameCtrl.text.trim();
    late List<Map<String, String>> qRefs;
    late String modeStr;
    late int mins;
    late String title;
    if (pre != null) {
      qRefs = pre.questions.map((q) => {'bankKey': q.bankKey, 'qId': q.qId}).toList();
      modeStr = pre.strictMode ? 'strict' : 'tutor';
      mins = pre.minutes;
      title = grpName.isNotEmpty ? '$grpName · ${pre.title}' : pre.title;
    } else {
      final all = await DbService.instance.getQuestionMetas(
        bankKeys: _resolvedBankKeys(),
        chapter: _chapter,
        topic: _topic,
      );
      if (!mounted) return;
      if (all.isEmpty) {
        setState(() {
          _busy = false;
          _error = S.t('No matching questions for this filter.', 'لا توجد أسئلة مطابقة لهذا الفلتر.');
        });
        return;
      }
      final pool = all.toList()..shuffle(Random());
      final picked = (_count > 0 && pool.length > _count) ? pool.sublist(0, _count) : pool;
      qRefs = picked.map((m) => {'bankKey': m.bankKey, 'qId': m.qId}).toList();
      modeStr = _strict ? 'strict' : 'tutor';
      mins = _minutes;
      final scopeLbl = _topic ?? _chapter ?? S.t('Mixed', 'شامل');
      final baseTitle = '$scopeLbl · ${picked.length}Q · ${_minutes}m (${_strict ? 'Strict' : 'Tutor'})';
      title = grpName.isNotEmpty ? '$grpName · $baseTitle' : baseTitle;
    }

    final room = await FirebaseService.instance.createGroupExam(
      groupName: grpName,
      title: title,
      mode: modeStr,
      mins: mins,
      sameOrder: _sameOrder,
      qRefs: qRefs,
    );
    if (!mounted) return;
    if (room == null) {
      setState(() {
        _busy = false;
        _error = S.t('Could not create group room. Check your internet connection.', 'تعذّر إنشاء غرفة الاختبار. تحقّق من الاتصال بالإنترنت.');
      });
      return;
    }
    setState(() {
      _busy = false;
      _room = room;
      _isHost = true;
    });
    _startPolling(room['code'] as String);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = S.t('Network or database error while creating room.', 'حدث خطأ في الشبكة أو قاعدة البيانات أثناء إنشاء الغرفة.');
        });
      }
    }
  }

  Future<void> _joinRoom() async {
    final code = _codeCtrl.text.trim().toUpperCase();
    if (code.length < 4) {
      setState(() => _error = S.t('Enter a valid 6-character invite code (e.g. IMP482).', 'أدخل رمز الدعوة المكون من 6 أحرف (مثل IMP482).'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
    final room = await FirebaseService.instance.joinGroupExam(code);
    if (!mounted) return;
    if (room == null) {
      setState(() {
        _busy = false;
        _error = S.t('Room not found or network error. Check the code.', 'لم يتم العثور على الغرفة أو حدث خطأ بالشبكة. تحقّق من الرمز.');
      });
      return;
    }
    setState(() {
      _busy = false;
      _room = room;
      _isHost = false;
    });
    if (room['status'] == 'started') {
      await _launchFromRoom(room);
    } else {
      _startPolling(room['code'] as String);
    }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = S.t('Could not join room. Check your connection.', 'تعذر الانضمام للغرفة. تحقّق من الاتصال.');
        });
      }
    }
  }

  Future<void> _hostStartTogether() async {
    if (_room == null || _busy) return;
    final code = _room!['code'] as String;
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await FirebaseService.instance.startGroupExamRoom(code);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    final latest = await FirebaseService.instance.fetchGroupExam(code) ?? _room!;
    await _launchFromRoom(latest);
  }

  Future<void> _launchFromRoom(Map<String, dynamic> room) async {
    if (_launching) return;
    _launching = true;
    _pollTimer?.cancel();
    if (mounted) setState(() => _busy = true);

    final qRefs = (room['qRefs'] as List).cast<Map<String, String>>();
    final resolved = <QuestionItem>[];
    for (final ref in qRefs) {
      final q = await DbService.instance.getQuestionById(
        ref['qId'] ?? '',
        bankKey: ref['bankKey'],
      );
      if (q != null) resolved.add(q);
    }

    if (!mounted) return;
    if (resolved.isEmpty) {
      _launching = false;
      setState(() {
        _busy = false;
        _error = S.t('No matching questions found in local database.', 'لم يتم العثور على الأسئلة في قاعدة البيانات المحلية.');
      });
      return;
    }

    final sameOrder = room['sameOrder'] != false;
    if (!sameOrder) {
      resolved.shuffle(Random());
    }

    final startAt = (room['startAt'] as int?) ?? 0;
    final waitMs = startAt - DateTime.now().millisecondsSinceEpoch;
    if (waitMs > 0 && waitMs <= 3500) {
      await Future.delayed(Duration(milliseconds: waitMs));
    }
    if (!mounted) return;

    final data = GroupExamLaunchData(
      code: (room['code'] ?? '').toString(),
      title: (room['title'] ?? 'Group Exam').toString(),
      mode: (room['mode'] ?? 'strict').toString(),
      minutes: (room['mins'] as int?) ?? 60,
      sameOrder: sameOrder,
      startAt: startAt,
      isHost: _isHost,
      questions: resolved,
      participants: (room['participants'] as List).cast<Map<String, dynamic>>(),
    );

    Navigator.of(context).pop(data);
    widget.onLaunchGroupExam(data);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    S.t('👥 Group Exam Co-Op', '👥 اختبار جماعي متزامن (Co-Op)'),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_room != null)
              _buildLobby(cs)
            else ...[
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(S.t('Create Room', 'إنشاء غرفة')),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(S.t('Join Room', 'الانضمام برمز')),
                  ),
                ],
                selected: {_isJoinTab},
                onSelectionChanged: (v) => setState(() {
                  _isJoinTab = v.first;
                  _error = null;
                }),
              ),
              const SizedBox(height: 12),
              if (_isJoinTab) _buildJoinForm(cs) else _buildCreateForm(cs),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: cs.error, fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCreateForm(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _groupNameCtrl,
          maxLength: 40,
          decoration: InputDecoration(
            labelText: S.t('Group Name (Optional)', 'اسم المجموعة (اختياري)'),
            hintText: S.t('e.g. Cardiology Study Squad', 'مثال: مجموعة الباطنية'),
            border: const OutlineInputBorder(),
            isDense: true,
            counterText: '',
          ),
        ),
        const SizedBox(height: 10),
        if (widget.prebuiltConfig != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: cs.primary.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                Icon(Icons.filter_alt_rounded, size: 18, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.prebuiltConfig!.title,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: cs.onPrimaryContainer),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
        ] else ...[
        DropdownButtonFormField<String>(
          value: _selectedBankKey,
          isDense: true,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: S.t('Question Bank', 'بنك الأسئلة'),
            border: const OutlineInputBorder(),
          ),
          items: [
            DropdownMenuItem(value: '__all__', child: Text(S.t('All Banks', 'جميع البنوك'))),
            if (widget.currentBankKeys.isNotEmpty)
              DropdownMenuItem(value: '__current__', child: Text(S.t('Current Active Banks', 'البنوك المفعّلة حالياً'))),
            ...widget.banks.map((b) => DropdownMenuItem(value: b.key, child: Text('${b.name} (${b.count})'))),
          ],
          onChanged: (v) {
            setState(() {
              _selectedBankKey = v ?? '__all__';
              _chapter = null;
              _topic = null;
            });
            _loadChapters();
          },
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String?>(
          value: _chapter,
          isDense: true,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: S.t('Chapter / Specialty', 'التخصص (Chapter)'),
            border: const OutlineInputBorder(),
          ),
          items: [
            DropdownMenuItem(value: null, child: Text(S.t('All Chapters', 'جميع التخصصات'))),
            ..._chapters.map((c) => DropdownMenuItem(
                  value: c['chapter'] as String,
                  child: Text('${c['chapter']} (${c['cnt']})', overflow: TextOverflow.ellipsis),
                )),
          ],
          onChanged: (v) {
            setState(() {
              _chapter = v;
              _topic = null;
            });
            _loadTopicsOnly();
          },
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String?>(
          value: _topic,
          isDense: true,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: S.t('Topic', 'الموضوع (Topic)'),
            border: const OutlineInputBorder(),
          ),
          items: [
            DropdownMenuItem(value: null, child: Text(S.t('All Topics (${_topics.length})', 'جميع المواضيع (${_topics.length})'))),
            ..._topics.map((t) => DropdownMenuItem(
                  value: t['topic'] as String,
                  child: Text('${t['topic']} (${t['cnt']})', overflow: TextOverflow.ellipsis),
                )),
          ],
          onChanged: (v) => setState(() => _topic = v),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                value: _count,
                isDense: true,
                decoration: InputDecoration(
                  labelText: S.t('Questions', 'عدد الأسئلة'),
                  border: const OutlineInputBorder(),
                ),
                items: const [10, 20, 40, 50, 100]
                    .map((n) => DropdownMenuItem(value: n, child: Text('$n Qs')))
                    .toList(),
                onChanged: (v) => setState(() => _count = v ?? 40),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<int>(
                value: _minutes,
                isDense: true,
                decoration: InputDecoration(
                  labelText: S.t('Minutes', 'الوقت (دقيقة)'),
                  border: const OutlineInputBorder(),
                ),
                items: const [15, 25, 45, 60, 120, 180]
                    .map((m) => DropdownMenuItem(value: m, child: Text('$m min')))
                    .toList(),
                onChanged: (v) => setState(() => _minutes = v ?? 60),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: true, label: Text(S.t('Strict Mode', 'وضع الاختبار (Strict)'))),
            ButtonSegment(value: false, label: Text(S.t('Tutor Mode', 'وضع التدريب (Tutor)'))),
          ],
          selected: {_strict},
          onSelectionChanged: (v) => setState(() => _strict = v.first),
        ),
        ],
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(
            _sameOrder
                ? S.t('Same Question Order for Everyone', 'نفس ترتيب الأسئلة للجميع')
                : S.t('Shuffled Order per Participant', 'ترتيب عشوائي مختلف لكل متسابق'),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            _sameOrder
                ? S.t('All friends see Q1, Q2, Q3 in the exact same order', 'يشاهد جميع الأصدقاء نفس السؤال في نفس الترتيب')
                : S.t('Same question pool, shuffled differently for each person', 'نفس مجموعة الأسئلة لكن بترتيب عشوائي لكل شخص'),
            style: const TextStyle(fontSize: 11.5),
          ),
          value: _sameOrder,
          onChanged: (v) => setState(() => _sameOrder = v),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _busy ? null : _createRoom,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.group_add),
          label: Text(S.t('Create Group Exam Room', 'إنشاء غرفة الاختبار الجماعي')),
        ),
      ],
    );
  }

  Widget _buildJoinForm(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _codeCtrl,
          textCapitalization: TextCapitalization.characters,
          maxLength: 6,
          decoration: InputDecoration(
            labelText: S.t('6-Character Invite Code', 'رمز الدعوة (6 أحرف)'),
            hintText: 'IMP482',
            border: const OutlineInputBorder(),
            counterText: '',
          ),
          onSubmitted: (_) => _joinRoom(),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _busy ? null : _joinRoom,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.login),
          label: Text(S.t('Join Group Exam', 'الانضمام للاختبار الجماعي')),
        ),
      ],
    );
  }

  Widget _buildLobby(ColorScheme cs) {
    final room = _room!;
    final code = (room['code'] ?? '').toString();
    final title = (room['title'] ?? '').toString();
    final sameOrder = room['sameOrder'] != false;
    final participants = (room['participants'] as List).cast<Map<String, dynamic>>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cs.primaryContainer.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Text(
                S.t('Invite Code', 'رمز الدعوة'),
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: cs.onPrimaryContainer),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SelectableText(
                    code,
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 4,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: S.t('Copy Code', 'نسخ الرمز'),
                    icon: const Icon(Icons.copy, size: 18),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: code));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(S.t('Invite code $code copied!', 'تم نسخ رمز الدعوة $code!'))),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cs.onPrimaryContainer),
              ),
              const SizedBox(height: 2),
              Text(
                '${(room['mode'] ?? 'strict') == 'tutor' ? S.t('📖 Tutor Mode', '📖 وضع التدريب') : S.t('🔒 Strict Mode', '🔒 الوضع الصارم')} · ${sameOrder ? S.t('Same Order', 'نفس الترتيب') : S.t('Shuffled', 'ترتيب عشوائي')}',
                style: TextStyle(fontSize: 11, color: cs.onPrimaryContainer.withValues(alpha: 0.85)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Text(
              S.t('Joined Participants (${participants.length})', 'المشاركون المنضمون (${participants.length})'),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
            const Spacer(),
            const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 6),
            Text(S.t('Live sync', 'تحديث مباشر'), style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: participants
              .map((p) => Chip(
                    avatar: Icon(p['isHost'] == true ? Icons.star : Icons.person, size: 16),
                    label: Text(
                      '${p['name'] ?? 'Guest'}${p['isHost'] == true ? S.t(' (Host)', ' (المضيف)') : ''}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    visualDensity: VisualDensity.compact,
                  ))
              .toList(),
        ),
        const SizedBox(height: 12),
        if (_isHost) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  S.t('Host Exam Mode (Live Switch)', 'وضع الاختبار (تحكم المدير)'),
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: true, label: Text(S.t('🔒 Strict Mode', '🔒 وضع صارم (Strict)'), style: const TextStyle(fontSize: 11.5))),
                    ButtonSegment(value: false, label: Text(S.t('📖 Tutor Mode', '📖 تدريب (Tutor)'), style: const TextStyle(fontSize: 11.5))),
                  ],
                  selected: {(room['mode'] ?? 'strict') != 'tutor'},
                  onSelectionChanged: (v) async {
                    final newStrict = v.first;
                    final newMode = newStrict ? 'strict' : 'tutor';
                    setState(() => _room = {...room, 'mode': newMode});
                    await FirebaseService.instance.updateGroupExamMode(code, newMode);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _hostStartTogether,
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.rocket_launch),
            label: Text(S.t('Start Together Now', 'ابدأوا معاً الآن')),
          ),
        ] else
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    S.t('Waiting for host to start the exam…', 'بانتظار المضيف لبدء الاختبار معاً…'),
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
