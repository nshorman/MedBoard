import 'package:flutter/material.dart';
import '../services/app_strings.dart';
import '../services/pomodoro_service.dart';

class PomodoroScreen extends StatefulWidget {
  const PomodoroScreen({super.key});

  @override
  State<PomodoroScreen> createState() => _PomodoroScreenState();
}

class _PomodoroScreenState extends State<PomodoroScreen> {
  final _ps = PomodoroService.instance;

  @override
  void initState() {
    super.initState();
    _ps.init();
    _ps.addListener(_onChanged);
  }

  @override
  void dispose() {
    _ps.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _showNeuralResetDialog() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.t('🌿 Guided Neural Reset (60s)', '🌿 استراحة عصبية موجهة')),
        content: Text(
          S.t(
            '1. Look 20 feet away to relax ocular & prefrontal fatigue.\n2. Take 4 slow physiological sighs (double inhale + long exhale).\n3. Roll your shoulders back before your next active recall block.',
            '1. انظر لمسافة بعيدة لإراحة العين والتركيز.\n2. خذ 4 أنفاس عميقة هادئة (شهيق مزدوج + زفير طويل).\n3. أرخِ الكتفين قبل العودة لجلسة الأسئلة التالية.',
          ),
          style: const TextStyle(height: 1.55, fontSize: 13.5),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(S.t('Close', 'إغلاق'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(S.t('✓ Complete Reset (+15 XP)', '✓ إتمام الاستراحة (+15 XP)'))),
        ],
      ),
    );
    if (ok == true) {
      await _ps.completeNeuralReset();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.t('🌿 Neural Reset complete! +15 XP & Badge unlocked.', '🌿 اكتملت الاستراحة العصبية! +15 XP.'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (rankTitle, nextXp, prevXp) = _ps.rankInfo;
    final rankPct = ((_ps.xp - prevXp) / (nextXp - prevXp).clamp(1, 99999)).clamp(0.0, 1.0);
    final unlocked = _ps.unlockedBadges;

    return Scaffold(
      appBar: AppBar(
        title: Text(S.t('🍅 Pomodoro & Brain Reward Center', '🍅 مركز بومودورو ومكافآت الدماغ'), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          // 1. Rank & XP Progress Header Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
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
                          Text(rankTitle, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 2),
                          Text(
                            '${_ps.xp} XP · ${(nextXp - _ps.xp).clamp(0, 99999)} XP ${S.t('to next rank', 'للرتبة التالية')}',
                            style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('🍅 ${S.t('Today', 'اليوم')}: ${_ps.pomosToday} / ${_ps.dailyGoal}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text('🔥 Best Streak: ${_ps.bestCombo}× · 📅 ${_ps.dayStreak}d', style: TextStyle(fontSize: 11.5, color: cs.primary, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(value: rankPct, minHeight: 7),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. Live Timer Banner + Controls
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: cs.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.primary.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _ps.modeId == 'stopwatch'
                          ? S.t('⏱️ Stopwatch (Count-Up)', '⏱️ مؤقت تصاعدي')
                          : (_ps.isBreak ? S.t('☕ Break Phase', '☕ فترة استراحة') : S.t('🧠 Active Recall Focus', '🧠 وضع التركيز')),
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: cs.primary),
                    ),
                    Text(_ps.formatTime(), style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 1.0)),
                  ],
                ),
                const Spacer(),
                IconButton(onPressed: _ps.resetTimer, icon: Icon(Icons.refresh_rounded), tooltip: S.t('Reset', 'إعادة')),
                FilledButton.icon(
                  onPressed: _ps.toggleRun,
                  icon: Icon(_ps.running ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 18),
                  label: Text(_ps.running ? S.t('Pause', 'إيقاف') : S.t('Start Focus', 'بدء التركيز')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 3. Study Rhythm Mode (2x2 Grid)
          Text(S.t('Study Rhythm Mode', 'نظام إيقاع الدراسة'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: MediaQuery.sizeOf(context).width >= 600 ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: MediaQuery.sizeOf(context).width >= 600 ? 1.85 : 2.35,
            children: PomodoroService.modes.map((m) {
              final selected = _ps.modeId == m.$1;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _ps.selectMode(m.$1),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: selected ? cs.primaryContainer.withValues(alpha: 0.55) : cs.surfaceContainerHighest.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: selected ? cs.primary : cs.outlineVariant, width: selected ? 1.8 : 1),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(m.$2, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 3),
                      Text(m.$3, style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant, height: 1.25), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),

          // 4. Gentle Chime + Switch to Break + Neural Reset
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(S.t('🔔 Gentle Chime on Completion & Bonus', '🔔 تنبيه لطيف عند الإنجاز'), style: const TextStyle(fontSize: 12)),
                  value: _ps.soundOn,
                  onChanged: (v) => _ps.toggleSound(v ?? true),
                ),
              ),
              if (_ps.modeId != 'stopwatch')
                OutlinedButton(
                  onPressed: _ps.switchBreak,
                  child: Text(_ps.isBreak ? S.t('Switch to Focus', 'عودة للتركيز') : S.t('Switch to Break', 'تبديل للاستراحة'), style: const TextStyle(fontSize: 11.5)),
                ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _showNeuralResetDialog,
              icon: const Icon(Icons.spa_outlined, size: 17),
              label: Text(S.t('🌿 Guided Neural Reset (+15 XP)', '🌿 استراحة عصبية موجهة (+15 XP)'), style: const TextStyle(fontSize: 12)),
            ),
          ),
          const SizedBox(height: 8),

          // 5. Brain Mastery Badges (0/8)
          Text('${S.t('Brain Mastery Badges', 'أوسمة إتقان الدماغ')} (${unlocked.length}/${PomodoroService.badgesCatalog.length})', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: MediaQuery.sizeOf(context).width >= 600 ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: MediaQuery.sizeOf(context).width >= 600 ? 2.0 : 2.6,
            children: PomodoroService.badgesCatalog.map((b) {
              final has = unlocked.contains(b.id);
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: has ? cs.primaryContainer.withValues(alpha: 0.45) : cs.surfaceContainerHighest.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: has ? cs.primary : cs.outlineVariant.withValues(alpha: 0.6)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('${b.icon} ${b.title}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: has ? cs.primary : cs.onSurface.withValues(alpha: 0.55)), maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(b.desc, textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),

          // 5b. Floating Movable Timer & Auto-Stop Rules
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: cs.outlineVariant)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(S.t('🍅 Floating Movable Focus Timer', '🍅 عدّاد التركيز العائم القابل للتحريك'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    subtitle: Text(S.t('Show a draggable timer pill anywhere across the app', 'يظهر بشكل عائم ويمكن تحريكه في أي مكان داخل التطبيق'), style: const TextStyle(fontSize: 11.5)),
                    value: _ps.floatingEnabled,
                    onChanged: (v) => _ps.setFloatingEnabled(v),
                  ),
                  const Divider(height: 12),
                  Text(S.t('When leaving the app:', 'عند الخروج من التطبيق:'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      ChoiceChip(
                        label: Text(S.t('Pause', 'إيقاف مؤقت'), style: const TextStyle(fontSize: 11)),
                        selected: _ps.pauseOnAppLeave && !_ps.resetOnAppLeave,
                        onSelected: (_) => _ps.setPauseOnAppLeave(true),
                      ),
                      ChoiceChip(
                        label: Text(S.t('Reset', 'تصفير'), style: const TextStyle(fontSize: 11)),
                        selected: _ps.resetOnAppLeave,
                        onSelected: (_) => _ps.setResetOnAppLeave(true),
                      ),
                      ChoiceChip(
                        label: Text(S.t('Keep Running', 'يستمر'), style: const TextStyle(fontSize: 11)),
                        selected: !_ps.pauseOnAppLeave && !_ps.resetOnAppLeave,
                        onSelected: (_) {
                          _ps.setPauseOnAppLeave(false);
                          _ps.setResetOnAppLeave(false);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(S.t('Idle limit on same question:', 'الحد الأقصى للبقاء على نفس السؤال:'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: PomodoroService.idleLimitChoices.map((m) => ChoiceChip(
                      label: Text(m == 0 ? S.t('Off', 'إيقاف') : '${m}m', style: const TextStyle(fontSize: 11)),
                      selected: _ps.idleQuestionLimitMins == m,
                      onSelected: (_) => _ps.setIdleQuestionLimitMins(m),
                    )).toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // 6. Neuroscience Principle Footer
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Text(
              S.t(
                'Neuroscience Principle: Correct recall earns +10 XP (+streak & intermittent surprise bonuses); wrong attempts still earn +3 Effort XP to reinforce growth-mindset learning without dopamine crash.',
                'مبدأ علم الأعصاب: الإجابة الصحيحة تمنح +10 XP (مع مكافآت السلسلة)، والمحاولات الخاطئة تمنح +3 Effort XP لتعزيز التعلم المستمر دون إحباط.',
              ),
              style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant, height: 1.45),
            ),
          ),
        ],
      ),
        ),
      ),
    );
  }
}
