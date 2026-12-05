import 'dart:math' as math;
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import '../services/app_strings.dart';
import '../services/pomodoro_service.dart';

/// Sleek, freely-draggable floating Pomodoro timer pill.
/// Place this widget directly inside a [Stack] wrapping [HomeScreen] or the app shell.
class FloatingPomodoroOverlay extends StatefulWidget {
  /// Optional callback invoked when the user taps "Full Timer" in the quick settings popup.
  final VoidCallback? onOpenFullTimer;

  const FloatingPomodoroOverlay({
    super.key,
    this.onOpenFullTimer,
  });

  @override
  State<FloatingPomodoroOverlay> createState() => _FloatingPomodoroOverlayState();
}

class _FloatingPomodoroOverlayState extends State<FloatingPomodoroOverlay> {
  final PomodoroService _ps = PomodoroService.instance;
  Offset? _position;

  static const double _estimatedPillWidth = 178.0;
  static const double _estimatedPillHeight = 52.0;

  Offset _clampedPosition(Size screenSize, EdgeInsets safePadding, bool hasAutoStopBanner) {
    final minX = safePadding.left + 8.0;
    final maxX = math.max(minX, screenSize.width - safePadding.right - _estimatedPillWidth - 8.0);
    final pillH = hasAutoStopBanner ? _estimatedPillHeight + 18.0 : _estimatedPillHeight;
    final minY = safePadding.top + 8.0;
    final maxY = math.max(minY, screenSize.height - safePadding.bottom - pillH - 8.0);

    final raw = _position ?? Offset(maxX, math.min(maxY, safePadding.top + 64.0));
    return Offset(
      raw.dx.clamp(minX, maxX),
      raw.dy.clamp(minY, maxY),
    );
  }

  String _autoStopShortLabel(String? reason) {
    switch (reason) {
      case 'idle_pause':
        return S.t('Idle paused', 'توقف للخمول');
      case 'idle_reset':
        return S.t('Idle reset', 'إعادة للخمول');
      case 'app_leave_pause':
        return S.t('Paused on leave', 'توقف عند المغادرة');
      case 'app_leave_reset':
        return S.t('Reset on leave', 'إعادة عند المغادرة');
      default:
        return '';
    }
  }

  Future<void> _showQuickSettings(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return AnimatedBuilder(
          animation: _ps,
          builder: (context, _) {
            final cs = Theme.of(context).colorScheme;
            final leaveMode = _ps.resetOnAppLeave
                ? 'reset'
                : (_ps.pauseOnAppLeave ? 'pause' : 'off');
            final stopLabel = _autoStopShortLabel(_ps.lastAutoStopReason);

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header row
                    Row(
                      children: [
                        Text(
                          '${_ps.phaseIcon} ${S.t('Floating Pomodoro Rules', 'إعدادات المؤقت العائم')}',
                          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _ps.formatTime(),
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: cs.onPrimaryContainer,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),

                    if (stopLabel.isNotEmpty && !_ps.running) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.45)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.pause_circle_outline_rounded, size: 17, color: Color(0xFFD97706)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${S.t('Auto-stopped:', 'توقف تلقائي:')} $stopLabel',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFB45309),
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _ps.toggleRun,
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              child: Text(S.t('Resume', 'استئناف')),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 14),
                    Text(
                      S.t('When Leaving App', 'عند مغادرة التطبيق'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: Text(S.t('Keep Running', 'يستمر')),
                          selected: leaveMode == 'off',
                          onSelected: (_) {
                            _ps.setPauseOnAppLeave(false);
                            _ps.setResetOnAppLeave(false);
                          },
                        ),
                        ChoiceChip(
                          label: Text(S.t('Pause', 'إيقاف مؤقت')),
                          selected: leaveMode == 'pause',
                          onSelected: (_) => _ps.setPauseOnAppLeave(true),
                        ),
                        ChoiceChip(
                          label: Text(S.t('Reset', 'إعادة ضبط')),
                          selected: leaveMode == 'reset',
                          onSelected: (_) => _ps.setResetOnAppLeave(true),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),
                    Text(
                      S.t('Idle Question Timeout (Same Question)', 'مهلة الخمول على نفس السؤال'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: PomodoroService.idleLimitChoices.map((mins) {
                        final label = mins == 0 ? S.t('Off', 'إيقاف') : '${mins}m';
                        return ChoiceChip(
                          label: Text(label),
                          selected: _ps.idleQuestionLimitMins == mins,
                          onSelected: (_) => _ps.setIdleQuestionLimitMins(mins),
                        );
                      }).toList(),
                    ),

                    if (_ps.idleQuestionLimitMins > 0) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Text(
                            S.t('On Idle Timeout:', 'عند انتهاء مهلة الخمول:'),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 10),
                          ChoiceChip(
                            label: Text(S.t('Pause', 'إيقاف')),
                            selected: !_ps.resetOnIdle,
                            onSelected: (_) => _ps.setResetOnIdle(false),
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: Text(S.t('Reset', 'إعادة')),
                            selected: _ps.resetOnIdle,
                            onSelected: (_) => _ps.setResetOnIdle(true),
                          ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 16),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: _ps.resetTimer,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: Text(S.t('Reset', 'إعادة')),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: _ps.toggleRun,
                          icon: Icon(
                            _ps.running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            size: 18,
                          ),
                          label: Text(_ps.running ? S.t('Pause', 'إيقاف') : S.t('Start', 'بدء')),
                        ),
                        const Spacer(),
                        if (widget.onOpenFullTimer != null)
                          IconButton(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              widget.onOpenFullTimer?.call();
                            },
                            icon: const Icon(Icons.open_in_full_rounded, size: 19),
                            tooltip: S.t('Open Full Pomodoro', 'فتح صفحة بومودورو'),
                          ),
                        IconButton(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _ps.setFloatingEnabled(false);
                          },
                          icon: Icon(Icons.visibility_off_rounded, size: 19, color: cs.error),
                          tooltip: S.t('Hide Floating Pill', 'إخفاء المؤقت العائم'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ps,
      builder: (context, _) {
        if (!_ps.floatingEnabled) {
          return const SizedBox.shrink();
        }

        final mq = MediaQuery.of(context);
        final cs = Theme.of(context).colorScheme;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final autoStopText = (!_ps.running && _ps.lastAutoStopReason != null)
            ? _autoStopShortLabel(_ps.lastAutoStopReason)
            : '';
        final hasAutoStop = autoStopText.isNotEmpty;

        final pos = _clampedPosition(mq.size, mq.padding, hasAutoStop);

        final bgColor = isDark
            ? const Color(0xFF1A1826).withValues(alpha: 0.95)
            : const Color(0xFF1E1B2E).withValues(alpha: 0.94);
        final borderColor = hasAutoStop
            ? const Color(0xFFF59E0B)
            : (_ps.running ? cs.primary : Colors.white24);

        return Positioned(
          left: pos.dx,
          top: pos.dy,
          child: GestureDetector(
            onPanUpdate: (details) {
              setState(() {
                final next = pos + details.delta;
                _position = next;
                _position = _clampedPosition(mq.size, mq.padding, hasAutoStop);
              });
            },
            onTap: () => _showQuickSettings(context),
            onLongPress: () => _ps.setFloatingEnabled(false),
            child: Material(
              color: Colors.transparent,
              elevation: 8,
              shadowColor: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(26),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: borderColor, width: 1.4),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Phase icon + subtle status dot
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Text(_ps.phaseIcon, style: const TextStyle(fontSize: 15)),
                            if (hasAutoStop)
                              const Positioned(
                                right: -2,
                                top: -2,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Color(0xFFF59E0B),
                                    shape: BoxShape.circle,
                                  ),
                                  child: SizedBox(width: 7, height: 7),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(width: 6),
                        // Live MM:SS countdown
                        Text(
                          _ps.formatTime(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 6),
                        // Play / Pause button
                        InkWell(
                          onTap: _ps.toggleRun,
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: _ps.running
                                  ? cs.primary.withValues(alpha: 0.28)
                                  : cs.primary,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              _ps.running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        // Hide (×) button
                        InkWell(
                          onTap: () => _ps.setFloatingEnabled(false),
                          borderRadius: BorderRadius.circular(12),
                          child: const Padding(
                            padding: EdgeInsets.all(3),
                            child: Icon(
                              Icons.close_rounded,
                              size: 15,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (hasAutoStop) ...[
                      const SizedBox(height: 2),
                      Text(
                        '⏸ $autoStopText',
                        style: const TextStyle(
                          color: Color(0xFFFBBF24),
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
