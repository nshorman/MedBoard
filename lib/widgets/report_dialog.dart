import 'package:flutter/material.dart';
import '../data/models.dart';
import '../services/app_strings.dart';
import '../services/firebase_service.dart';

class ReportDialog extends StatefulWidget {
  final QuestionItem? question;
  final bool initialSuggestionMode;

  const ReportDialog({
    super.key,
    this.question,
    this.initialSuggestionMode = false,
  });

  @override
  State<ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<ReportDialog> {
  late bool _isSuggestionMode;
  String _cat = 'wrong_answer';
  bool _busy = false;
  String? _status;
  final _ctrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _isSuggestionMode = widget.initialSuggestionMode || widget.question == null;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<(String, String)> _buildCategories() => [
        ('wrong_answer', S.t('❌ Wrong Answer', '❌ إجابة خاطئة')),
        ('wrong_topic', S.t('🏷️ Wrong Topic', '🏷️ موضوع خاطئ (Wrong Topic)')),
        ('guideline', S.t('📚 Outdated Guideline', '📚 إرشاد طبي قديم')),
        ('typo', S.t('✏️ Typo / Format', '✏️ خطأ إملائي / تنسيق')),
        ('media', S.t('🖼️ Image / Lab', '🖼️ صورة / تحاليل')),
        ('note', S.t('💬 Other Note', '💬 ملاحظة أخرى')),
      ];

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _status = S.t('Sending…', 'جارٍ الإرسال…');
    });
    final err = await FirebaseService.instance.submitReport(
      _isSuggestionMode ? null : widget.question,
      _isSuggestionMode ? 'suggestion' : _cat,
      _ctrl.text,
      type: _isSuggestionMode ? 'suggestion' : 'report',
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _status = err;
      });
    } else {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isSuggestionMode
                ? S.t('✓ Suggestion sent to Admin! Thank you.', '✓ تم إرسال اقتراحك للإدارة! شكراً لك.')
                : S.t('✓ Report sent to Admin!', '✓ تم إرسال البلاغ للإدارة!'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cats = _buildCategories();
    final canReportQuestion = widget.question != null;

    return AlertDialog(
      title: Text(
        _isSuggestionMode
            ? S.t('💡 Suggestion for Admin', '💡 صندوق الاقتراحات لإدارة الموقع')
            : S.t('🚩 Report Question to Admin', '🚩 الإبلاغ عن سؤال للإدارة'),
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (canReportQuestion) ...[
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(S.t('🚩 Report Question', '🚩 إبلاغ عن سؤال'), style: const TextStyle(fontSize: 11.5)),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(S.t('💡 Suggestion', '💡 اقتراح للإدارة'), style: const TextStyle(fontSize: 11.5)),
                  ),
                ],
                selected: {_isSuggestionMode},
                onSelectionChanged: (v) => setState(() {
                  _isSuggestionMode = v.first;
                  _status = null;
                }),
              ),
              const SizedBox(height: 10),
            ],
            if (!_isSuggestionMode && widget.question != null) ...[
              Text(
                '${widget.question!.bankName} · ${widget.question!.chapter} (#${widget.question!.qId})',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: cats
                    .map((c) => ChoiceChip(
                          label: Text(c.$2, style: const TextStyle(fontSize: 11.5)),
                          selected: _cat == c.$1,
                          onSelected: (_) => setState(() => _cat = c.$1),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 10),
            ] else ...[
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: cs.secondaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  S.t(
                    'Share ideas, feature requests, or general feedback directly with the site administrator.',
                    'شاركنا أفكارك أو الميزات التي تقترح إضافتها أو أي ملاحظات عامة لإدارة الموقع.',
                  ),
                  textDirection: S.isAr ? TextDirection.rtl : TextDirection.ltr,
                  style: TextStyle(fontSize: 12, color: cs.onSecondaryContainer),
                ),
              ),
            ],
            TextField(
              controller: _ctrl,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: _isSuggestionMode
                    ? S.t('Write your suggestion for Admin…', 'اكتب اقتراحك لإدارة الموقع…')
                    : S.t('Describe the issue or suggested fix…', 'اشرح الخطأ أو التعديل المقترح…'),
                border: const OutlineInputBorder(),
              ),
            ),
            if (_status != null) ...[
              const SizedBox(height: 8),
              Text(_status!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(S.t('Cancel', 'إلغاء')),
        ),
        FilledButton(
          onPressed: _busy ? null : _send,
          child: Text(_isSuggestionMode ? S.t('💡 Send Suggestion', '💡 إرسال الاقتراح') : S.t('📨 Send Report', '📨 إرسال البلاغ')),
        ),
      ],
    );
  }
}
