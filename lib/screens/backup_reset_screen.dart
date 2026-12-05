import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../data/db_service.dart';
import '../services/app_strings.dart';
import '../services/firebase_service.dart';
import '../services/progress_service.dart';

class BackupResetScreen extends StatefulWidget {
  final List<String> currentBankKeys;
  final String? currentChapter;
  final String? currentTopic;
  final List<String> currentTopicQIds;
  final List<String> currentChapterQIds;
  final String? activeBanksLabel;
  final VoidCallback? onProgressChanged;
  final String mode; // 'all' | 'backup' | 'reset'

  const BackupResetScreen({
    super.key,
    this.currentBankKeys = const [],
    this.currentChapter,
    this.currentTopic,
    this.currentTopicQIds = const [],
    this.currentChapterQIds = const [],
    this.activeBanksLabel,
    this.onProgressChanged,
    this.mode = 'all',
  });

  @override
  State<BackupResetScreen> createState() => _BackupResetScreenState();
}

class _BackupResetScreenState extends State<BackupResetScreen> {
  bool _busy = false;
  String? _lastExportPath;

  String _timestampTag() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    final h = now.hour.toString().padLeft(2, '0');
    final min = now.minute.toString().padLeft(2, '0');
    final s = now.second.toString().padLeft(2, '0');
    return '$y$m${d}_$h$min$s';
  }

  Future<String?> _saveBackupFile(String jsonContent) async {
    final fileName = 'imp2_backup_${_timestampTag()}.json';
    // Try Android public Download folder first if accessible
    try {
      final dlDir = Directory('/storage/emulated/0/Download');
      if (await dlDir.exists()) {
        final file = File(p.join(dlDir.path, fileName));
        await file.writeAsString(jsonContent, flush: true);
        return file.path;
      }
    } catch (_) {}

    // Fallback to app private documents/backups directory (always writable without extra permissions)
    try {
      final dbDir = await getDatabasesPath();
      final backupDir = Directory(p.join(p.dirname(dbDir), 'backups'));
      if (!await backupDir.exists()) {
        await backupDir.create(recursive: true);
      }
      final file = File(p.join(backupDir.path, fileName));
      await file.writeAsString(jsonContent, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> _exportBackup() async {
    setState(() => _busy = true);
    try {
      final jsonStr = ProgressService.instance.exportFullBackupJson();
      await Clipboard.setData(ClipboardData(text: jsonStr));
      final savedPath = await _saveBackupFile(jsonStr);
      if (!mounted) return;
      setState(() => _lastExportPath = savedPath);
      final msg = savedPath != null
          ? S.t(
              'Backup copied to clipboard & saved to:\n$savedPath',
              'تم نسخ النسخة الاحتياطية للحافظة وحفظها في:\n$savedPath',
            )
          : S.t(
              'Backup JSON copied to clipboard!',
              'تم نسخ النسخة الاحتياطية (JSON) إلى الحافظة!',
            );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 5)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openRestoreDialog() async {
    final ctrl = TextEditingController();
    String? errorMsg;

    try {
      await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final cs = Theme.of(ctx).colorScheme;
          return AlertDialog(
            title: Text(
              S.t('📥 Restore Backup (Paste JSON)', '📥 استعادة نسخة احتياطية (لصق JSON)'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      S.t(
                        'Paste your exported MedBoard IM backup JSON below, then choose Merge (safe, keeps existing progress) or Replace All.',
                        'الصق نص النسخة الاحتياطية (JSON) أدناه، ثم اختر الدمج الآمن (يحافظ على تقدمك الحالي) أو الاستبدال الكامل.',
                      ),
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, height: 1.4),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: () async {
                          final data = await Clipboard.getData(Clipboard.kTextPlain);
                          if (data?.text != null && data!.text!.isNotEmpty) {
                            ctrl.text = data.text!;
                            setDlgState(() => errorMsg = null);
                          }
                        },
                        icon: const Icon(Icons.paste_rounded, size: 16),
                        label: Text(S.t('Paste from Clipboard', 'لصق من الحافظة'), style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                    TextField(
                      controller: ctrl,
                      maxLines: 7,
                      style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
                      decoration: InputDecoration(
                        hintText: '{"version": 1, "state": { ... }}',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.all(10),
                      ),
                    ),
                    if (errorMsg != null) ...[
                      const SizedBox(height: 8),
                      Text(errorMsg!, style: TextStyle(color: cs.error, fontSize: 12, fontWeight: FontWeight.w700)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(S.t('Cancel', 'إلغاء')),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: cs.error, side: BorderSide(color: cs.error)),
                onPressed: () async {
                  final err = await ProgressService.instance.importBackupJson(ctrl.text, merge: false);
                  if (err != null) {
                    setDlgState(() => errorMsg = err);
                    return;
                  }
                  await FirebaseService.instance.syncProgress(forceOverwriteCloud: true);
                  widget.onProgressChanged?.call();
                  if (!ctx.mounted) return;
                  Navigator.of(ctx).pop();
                  if (mounted) {
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(S.t('Backup restored (Replace All).', 'تمت استعادة النسخة الاحتياطية (استبدال كامل).'))),
                    );
                  }
                },
                child: Text(S.t('Replace All', 'استبدال الكل')),
              ),
              FilledButton(
                onPressed: () async {
                  final err = await ProgressService.instance.importBackupJson(ctrl.text, merge: true);
                  if (err != null) {
                    setDlgState(() => errorMsg = err);
                    return;
                  }
                  FirebaseService.instance.syncProgress();
                  widget.onProgressChanged?.call();
                  if (!ctx.mounted) return;
                  Navigator.of(ctx).pop();
                  if (mounted) {
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(S.t('Backup merged safely!', 'تم دمج النسخة الاحتياطية بأمان!'))),
                    );
                  }
                },
                child: Text(S.t('Merge (Safe)', 'دمج آمن')),
              ),
            ],
          );
        },
      ),
      );
    } finally {
      ctrl.dispose();
    }
  }

  Future<bool> _confirmDialog({
    required String title,
    required String body,
    required String confirmLabel,
    bool danger = false,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: Text(
            title,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: danger ? cs.error : null),
          ),
          content: Text(body, style: const TextStyle(fontSize: 13, height: 1.45)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(S.t('Cancel', 'إلغاء')),
            ),
            FilledButton(
              style: danger ? FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError) : null,
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    );
    return res == true;
  }

  Future<void> _handleResetTopic() async {
    final topic = widget.currentTopic;
    if (topic == null || topic.isEmpty) return;
    final ok = await _confirmDialog(
      title: S.t('Reset Current Topic?', 'إعادة ضبط الموضوع الحالي؟'),
      body: S.t(
        'This will clear your answers, wrong attempts, aids, and SRS schedule for "$topic". Notes and ratings will remain intact.',
        'سيؤدي هذا إلى مسح إجاباتك وأخطائك والمساعدات وجدول SRS للموضوع "$topic". ستبقى ملاحظاتك وتقييماتك محفوظة.',
      ),
      confirmLabel: S.t('Reset Topic', 'إعادة ضبط الموضوع'),
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      var qIds = widget.currentTopicQIds;
      if (qIds.isEmpty) {
        final metas = await DbService.instance.getQuestionMetas(
          bankKeys: widget.currentBankKeys,
          chapter: widget.currentChapter,
          topic: topic,
        );
        qIds = metas.map((m) => m.qId).toList();
      }
      final count = await ProgressService.instance.resetTopic(widget.currentBankKeys, qIds);
      await FirebaseService.instance.syncProgress(forceOverwriteCloud: true);
      widget.onProgressChanged?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.t('Cleared progress for $count question(s) in "$topic".', 'تم مسح تقدم $count سؤال في "$topic".'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleResetChapter() async {
    final chapter = widget.currentChapter;
    if (chapter == null || chapter.isEmpty) return;
    final ok = await _confirmDialog(
      title: S.t('Reset Current Chapter?', 'إعادة ضبط التخصص الحالي؟'),
      body: S.t(
        'This will clear your answers, wrong attempts, aids, and SRS schedule for all topics in "$chapter".',
        'سيؤدي هذا إلى مسح إجاباتك وأخطائك والمساعدات وجدول SRS لجميع المواضيع في تخصص "$chapter".',
      ),
      confirmLabel: S.t('Reset Chapter', 'إعادة ضبط التخصص'),
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      var qIds = widget.currentChapterQIds;
      if (qIds.isEmpty) {
        final metas = await DbService.instance.getQuestionMetas(
          bankKeys: widget.currentBankKeys,
          chapter: chapter,
        );
        qIds = metas.map((m) => m.qId).toList();
      }
      final count = await ProgressService.instance.resetChapter(widget.currentBankKeys, qIds);
      await FirebaseService.instance.syncProgress(forceOverwriteCloud: true);
      widget.onProgressChanged?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.t('Cleared progress for $count question(s) in "$chapter".', 'تم مسح تقدم $count سؤال في "$chapter".'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleResetBanks() async {
    final bankDesc = widget.activeBanksLabel ??
        (widget.currentBankKeys.isEmpty ? S.t('All Active Banks', 'جميع البنوك النشطة') : widget.currentBankKeys.join(', '));
    final ok = await _confirmDialog(
      title: S.t('Reset Active Bank(s)?', 'إعادة ضبط البنوك النشطة؟'),
      body: S.t(
        'This will clear your answers, wrong attempts, aids, and SRS schedule for: $bankDesc.',
        'سيؤدي هذا إلى مسح إجاباتك وأخطائك والمساعدات وجدول SRS للبنوك: $bankDesc.',
      ),
      confirmLabel: S.t('Reset Bank(s)', 'إعادة ضبط البنوك'),
      danger: true,
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      final count = await ProgressService.instance.resetBanks(widget.currentBankKeys);
      await FirebaseService.instance.syncProgress(forceOverwriteCloud: true);
      widget.onProgressChanged?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.t('Cleared progress for $count question(s).', 'تم مسح تقدم $count سؤال.'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleResetAll() async {
    final ok = await _confirmDialog(
      title: S.t('⚠️ Reset ALL Progress?', '⚠️ مسح جميع البيانات والتقدم؟'),
      body: S.t(
        'DANGER: This permanently wipes ALL answers, wrong notebook entries, notes, star ratings, aids telemetry, SRS history, and completed exams on this device. Export a JSON backup first if you want a safety copy!',
        'تحذير خطير: سيؤدي هذا إلى مسح جميع الإجابات، دفتر الأخطاء، الملاحظات، التقييمات، سجل المساعدات، جدول SRS، والاختبارات المكتملة نهائياً. يُنصح بتصدير نسخة احتياطية (JSON) أولاً!',
      ),
      confirmLabel: S.t('Yes, Wipe Everything', 'نعم، امسح كل شيء'),
      danger: true,
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await ProgressService.instance.resetAllProgress();
      await FirebaseService.instance.syncProgress(forceOverwriteCloud: true);
      widget.onProgressChanged?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.t('All study progress has been reset.', 'تم مسح جميع بيانات التقدم بنجاح.'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final stats = ProgressService.instance.getProgressSummaryStats();
    final hasTopic = widget.currentTopic != null && widget.currentTopic!.isNotEmpty;
    final hasChapter = widget.currentChapter != null && widget.currentChapter!.isNotEmpty;
    final bankDesc = widget.activeBanksLabel ??
        (widget.currentBankKeys.isEmpty
            ? S.t('All 14 Banks', 'كل البنوك (14)')
            : '${widget.currentBankKeys.length} ${S.t('active bank(s)', 'بنك نشط')} (${widget.currentBankKeys.join(', ')})');

    final showBackup = widget.mode != 'reset';
    final showReset = widget.mode != 'backup';
    final appBarTitle = widget.mode == 'backup'
        ? S.t('💾 Backup & Restore', '💾 النسخ الاحتياطي والاستعادة')
        : widget.mode == 'reset'
            ? S.t('🔄 Reset Progress', '🔄 إعادة الضبط')
            : S.t('💾 Backup & Reset Center', '💾 النسخ الاحتياطي وإعادة الضبط');

    return Scaffold(
      appBar: AppBar(
        title: Text(
          appBarTitle,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (showBackup) ...[
          // Section 1: Local Backup
          Text(
            S.t('Local Backup & Restore', 'النسخ الاحتياطي المحلي والاستعادة'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),

          // Summary KPI Card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    _kpiCell(cs, '${stats['answered'] ?? 0}', S.t('Answered', 'محلولة'), cs.primary),
                    _kpiCell(cs, '${stats['wrong'] ?? 0}', S.t('Wrong', 'أخطاء'), cs.error),
                    _kpiCell(cs, '${stats['notes'] ?? 0}', S.t('Notes', 'ملاحظات'), Colors.teal.shade700),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _kpiCell(cs, '${stats['ratings'] ?? 0}', S.t('Ratings', 'تقييمات'), Colors.amber.shade800),
                    _kpiCell(cs, '${stats['exams'] ?? 0}', S.t('Exams', 'اختبارات'), Colors.indigo.shade700),
                    _kpiCell(cs, '${stats['aided'] ?? 0}', S.t('Assisted', 'بمساعدة'), Colors.deepPurple.shade700),
                  ],
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _exportBackup,
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: Text(S.t('📤 Copy / Export JSON Backup', '📤 نسخ / تصدير نسخة احتياطية JSON')),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _openRestoreDialog,
                  icon: const Icon(Icons.restore_rounded, size: 18),
                  label: Text(S.t('📥 Restore Backup (Paste JSON)', '📥 استعادة نسخة احتياطية (لصق JSON)')),
                ),
                if (_lastExportPath != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.green.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      '${S.t('Saved file:', 'مسار الملف المحفوظ:')} $_lastExportPath',
                      style: TextStyle(fontSize: 11, color: Colors.green.shade900, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
          ),

          if (showReset) const SizedBox(height: 20),
          ],

          if (showReset) ...[
          // Section 2: Granular Reset
          Text(
            S.t('Granular Progress Reset', 'إعادة الضبط الجزئي للتقدم'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            S.t(
              'Clear answers, wrong history, aids, and SRS for a specific scope without losing your entire Q-Bank progress.',
              'امسح الإجابات والأخطاء والمساعدات وجدول SRS لنطاق محدد دون فقدان كامل تقدمك في البنك.',
            ),
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 10),

          // Card 1: Reset Current Topic
          _resetCard(
            cs: cs,
            icon: Icons.topic_outlined,
            title: S.t('1. Reset Current Topic', '1. إعادة ضبط الموضوع الحالي'),
            subtitle: hasTopic
                ? '${S.t('Active topic:', 'الموضوع النشط:')} ${widget.currentTopic}'
                : S.t('Select a specific topic from Filters first to enable.', 'اختر موضوعاً محدداً من التصفية أولاً للتفعيل.'),
            buttonLabel: S.t('Reset Topic', 'إعادة ضبط الموضوع'),
            enabled: hasTopic && !_busy,
            onPressed: _handleResetTopic,
          ),
          const SizedBox(height: 10),

          // Card 2: Reset Current Chapter
          _resetCard(
            cs: cs,
            icon: Icons.menu_book_outlined,
            title: S.t('2. Reset Current Chapter', '2. إعادة ضبط التخصص الحالي'),
            subtitle: hasChapter
                ? '${S.t('Active chapter:', 'التخصص النشط:')} ${widget.currentChapter}'
                : S.t('Select a specific chapter from Filters first to enable.', 'اختر تخصصاً محدداً من التصفية أولاً للتفعيل.'),
            buttonLabel: S.t('Reset Chapter', 'إعادة ضبط التخصص'),
            enabled: hasChapter && !_busy,
            onPressed: _handleResetChapter,
          ),
          const SizedBox(height: 10),

          // Card 3: Reset Active Bank(s)
          _resetCard(
            cs: cs,
            icon: Icons.library_books_outlined,
            title: S.t('3. Reset Active Bank(s)', '3. إعادة ضبط البنوك النشطة'),
            subtitle: '${S.t('Scope:', 'النطاق:')} $bankDesc',
            buttonLabel: S.t('Reset Bank(s)', 'إعادة ضبط البنوك'),
            enabled: !_busy,
            onPressed: _handleResetBanks,
          ),
          const SizedBox(height: 10),

          // Card 4: Reset All Progress (Red Danger Card)
          _resetCard(
            cs: cs,
            icon: Icons.delete_forever_rounded,
            title: S.t('4. Reset All Progress', '4. مسح جميع البيانات والتقدم'),
            subtitle: S.t(
              'Permanently clears all answers, wrong questions, notes, ratings, aids, SRS, and exam history.',
              'يمسح نهائياً جميع الإجابات، الأخطاء، الملاحظات، التقييمات، المساعدات، SRS، وسجل الاختبارات.',
            ),
            buttonLabel: S.t('Reset All', 'مسح الكل'),
            enabled: !_busy,
            danger: true,
            onPressed: _handleResetAll,
          ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _kpiCell(ColorScheme cs, String val, String lbl, Color color) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.7)),
        ),
        child: Column(
          children: [
            Text(val, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: color)),
            const SizedBox(height: 2),
            Text(lbl, style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _resetCard({
    required ColorScheme cs,
    required IconData icon,
    required String title,
    required String subtitle,
    required String buttonLabel,
    required bool enabled,
    required VoidCallback onPressed,
    bool danger = false,
  }) {
    final borderColor = danger ? cs.error.withValues(alpha: 0.6) : cs.outlineVariant;
    final bgColor = danger ? cs.error.withValues(alpha: 0.06) : cs.surfaceContainerHighest.withValues(alpha: 0.28);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, color: danger ? cs.error : cs.primary, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: danger ? cs.error : null),
                ),
                const SizedBox(height: 3),
                Text(subtitle, style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant, height: 1.35)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (danger)
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: cs.error,
                foregroundColor: cs.onError,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: enabled ? onPressed : null,
              child: Text(buttonLabel, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
            )
          else
            OutlinedButton(
              style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: enabled ? onPressed : null,
              child: Text(buttonLabel, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }
}
