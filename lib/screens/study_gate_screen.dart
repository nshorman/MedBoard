import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../data/db_service.dart';
import '../data/models.dart';
import '../services/firebase_service.dart';
import '../services/app_strings.dart';
import '../services/habits_service.dart';
import '../services/pomodoro_service.dart';
import '../services/progress_service.dart';

class StudyGateScreen extends StatefulWidget {
  final QuestionItem question;
  final ValueChanged<QuestionItem>? onOpenInWorkspace;

  const StudyGateScreen({super.key, required this.question, this.onOpenInWorkspace});

  @override
  State<StudyGateScreen> createState() => _StudyGateScreenState();
}

class _StudyGateScreenState extends State<StudyGateScreen> {
  int? _picked;
  bool _solved = false;
  bool _showHints = false;

  @override
  Widget build(BuildContext context) {
    final q = widget.question;
    final cs = Theme.of(context).colorScheme;
    final breakdown = q.genExp.isNotEmpty
        ? q.genExp
        : (q.correctIdx != null && q.correctIdx! < q.optionExps.length ? q.optionExps[q.correctIdx!] : '');

    return PopScope(
      canPop: _solved,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(S.t('🔓 Unlock Study Gate · 1 Quick Q', '🔓 فتح بوابة الدراسة · سؤال سريع'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          actions: [
            TextButton(
              onPressed: () async {
                await HabitsService.instance.snoozeStudyGate(15);
                if (mounted) Navigator.of(context).pop();
              },
              child: Text(S.t('Snooze 15m', 'تأجيل 15د'), style: const TextStyle(fontSize: 12)),
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  Chip(label: Text(q.bankName, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)), visualDensity: VisualDensity.compact),
                  Chip(label: Text(q.topic, style: const TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact),
                  ActionChip(
                    label: Text(_showHints ? '💡 Hide Hints' : '💡 Hints', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _showHints = !_showHints),
                  ),
                ],
              ),
              if (_showHints) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber.shade700.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(S.t('💡 Clinical Hints & Clues', '💡 مفاتيح وتلميحات سريرية'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      ...(q.smartHints.isNotEmpty
                              ? q.smartHints
                              : (q.clues.isNotEmpty ? q.clues : ['Focus on key topic: ${q.topic} (${q.chapter})']))
                          .map((h) => Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: Text('• $h', style: const TextStyle(fontSize: 12.5, height: 1.45)),
                              )),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: cs.outlineVariant)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(q.stem, style: const TextStyle(fontSize: 14.5, height: 1.55)),
                      if (q.imgs.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        ...q.imgs.map((imgKey) => FutureBuilder<Uint8List?>(
                              future: DbService.instance.getAssetBytes(imgKey),
                              builder: (_, snap) {
                                if (!snap.hasData || snap.data == null) return const SizedBox.shrink();
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.memory(snap.data!, fit: BoxFit.contain),
                                  ),
                                );
                              },
                            )),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ...List.generate(q.options.length, (i) {
                final isRight = q.isOptionCorrect(i);
                final showRight = _solved && isRight;
                final showWrong = _solved && _picked == i && !isRight;
                final optExp = i < q.optionExps.length ? q.optionExps[i] : '';
                final showOptExp = _solved && (showWrong || (showRight && q.genExp.isNotEmpty)) && optExp.isNotEmpty;

                Color border = cs.outlineVariant;
                Color? fill;
                if (showRight) {
                  border = Colors.green.shade600;
                  fill = Colors.green.withValues(alpha: 0.12);
                } else if (showWrong) {
                  border = cs.error;
                  fill = cs.error.withValues(alpha: 0.10);
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _solved
                        ? null
                        : () async {
                            setState(() {
                              _picked = i;
                              _solved = true;
                            });
                            final ps = ProgressService.instance;
                            if (isRight) {
                              await ps.recordCorrect(q, i);
                            } else {
                              await ps.recordWrong(q, i);
                            }
                            await PomodoroService.instance.recordQuestionAnswer(isRight);
                            await HabitsService.instance.recordDailySolve();
                            FirebaseService.instance.syncProgress();
                          },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: border, width: (showRight || showWrong) ? 1.6 : 1),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 13,
                                backgroundColor: showRight
                                    ? Colors.green.shade600
                                    : (showWrong ? cs.error : cs.surfaceContainerHighest),
                                child: Text(
                                  showRight ? '✓' : (showWrong ? '✕' : String.fromCharCode(65 + i)),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: (showRight || showWrong) ? Colors.white : cs.onSurface,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(child: Text(q.options[i], style: const TextStyle(fontSize: 14))),
                            ],
                          ),
                          if (showOptExp) ...[
                            const SizedBox(height: 6),
                            Text(
                              '${isRight ? 'Why Correct: ' : 'Distractor: '}$optExp',
                              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant, height: 1.45),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              }),
              if (_solved) ...[
                if (breakdown.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: cs.outlineVariant)),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        breakdown.length > 480 ? '${breakdown.substring(0, 480)}…' : breakdown,
                        style: const TextStyle(fontSize: 13, height: 1.5),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.lock_open_rounded),
                  label: Text('✓ Unlocked! (🔥 ${HabitsService.instance.streakDays}d · ${HabitsService.instance.todaySolved}/${HabitsService.instance.dailyGoal})'),
                ),
                if (widget.onOpenInWorkspace != null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onOpenInWorkspace!(q);
                    },
                    icon: const Icon(Icons.open_in_new, size: 17),
                    label: Text(S.t('Open Full Question (AI Tutor / Notes)', 'فتح السؤال كاملاً (المعلم الذكي / الملاحظات)')),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
