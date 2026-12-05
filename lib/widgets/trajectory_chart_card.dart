import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/app_strings.dart';

class _TrajPoint {
  final String label;
  final double ema;
  final double ci;
  final int vol;
  const _TrajPoint(this.label, this.ema, this.ci, this.vol);
}

class TrajectoryChartCard extends StatefulWidget {
  final double currentScore;
  final double currentCi;
  final int currentAnswered;
  final int currentCorrect;
  final List<dynamic> completedExams;

  const TrajectoryChartCard({
    super.key,
    required this.currentScore,
    required this.currentCi,
    required this.currentAnswered,
    required this.currentCorrect,
    required this.completedExams,
  });

  @override
  State<TrajectoryChartCard> createState() => _TrajectoryChartCardState();
}

class _TrajectoryChartCardState extends State<TrajectoryChartCard> {
  static const String _histKey = 'imp2_prog_hist_v1';
  String _range = 'all';
  List<_TrajPoint> _pts = const [];
  String _modeTag = 'Daily EMA';

  @override
  void initState() {
    super.initState();
    _loadAndRecord();
  }

  @override
  void didUpdateWidget(covariant TrajectoryChartCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentAnswered != widget.currentAnswered || oldWidget.currentScore != widget.currentScore) {
      _loadAndRecord();
    }
  }

  Future<void> _loadAndRecord() async {
    final sp = await SharedPreferences.getInstance();
    List<Map<String, dynamic>> raw = [];
    try {
      final s = sp.getString(_histKey);
      if (s != null && s.isNotEmpty) {
        raw = (jsonDecode(s) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}

    if (widget.currentAnswered > 0) {
      final today = DateTime.now().toIso8601String().substring(0, 10);
      final rec = {
        'd': today,
        's': (widget.currentScore * 10).round() / 10.0,
        'ci': (max(2.0, widget.currentCi) * 10).round() / 10.0,
        'q': widget.currentAnswered,
        'c': widget.currentCorrect,
      };
      final idx = raw.indexWhere((x) => x['d'] == today);
      if (idx >= 0) {
        raw[idx] = rec;
      } else {
        raw.add(rec);
      }
      raw.sort((a, b) => (a['d'] as String).compareTo(b['d'] as String));
      if (raw.length > 180) raw = raw.sublist(raw.length - 180);
      await sp.setString(_histKey, jsonEncode(raw));
    }
    _rebuildPoints(raw);
  }

  void _rebuildPoints(List<Map<String, dynamic>> raw) {
    final now = DateTime.now();
    final cutoff = _range == '7d'
        ? now.subtract(const Duration(days: 7))
        : _range == '30d'
            ? now.subtract(const Duration(days: 30))
            : _range == '90d'
                ? now.subtract(const Duration(days: 90))
                : null;

    final filtered = raw.where((x) {
      if (cutoff == null) return true;
      final dt = DateTime.tryParse((x['d'] ?? '').toString());
      return dt == null || !dt.isBefore(cutoff);
    }).toList();

    List<(String, double, double, int)> base = [];
    String tag = 'Daily EMA';

    if (filtered.length >= 3) {
      for (int i = 0; i < filtered.length; i++) {
        final cur = filtered[i];
        final prevQ = i > 0 ? ((filtered[i - 1]['q'] as num?)?.toInt() ?? 0) : 0;
        final curQ = (cur['q'] as num?)?.toInt() ?? 0;
        final dStr = (cur['d'] ?? '').toString();
        base.add((dStr.length >= 10 ? dStr.substring(5) : dStr, (cur['s'] as num? ?? 0).toDouble(), (cur['ci'] as num? ?? 5).toDouble(), max(1, curQ - prevQ)));
      }
    } else {
      final exList = widget.completedExams.whereType<Map>().where((e) => e['lastScore'] is num || e['pct'] is num).toList();
      if (exList.length >= 2) {
        final take = exList.length > 8 ? exList.sublist(exList.length - 8) : exList;
        for (int i = 0; i < take.length; i++) {
          final e = take[i];
          final sc = ((e['lastScore'] ?? e['pct'] ?? 0) as num).toDouble();
          final dt = (e['date'] ?? 'Exam ${i + 1}').toString();
          final tot = ((e['totalQs'] ?? e['total'] ?? 20) as num).toInt();
          base.add((dt.length > 10 ? dt.substring(0, 10) : dt, sc, 6.0, max(1, tot)));
        }
        base.add(('Now', widget.currentScore, max(2.0, widget.currentCi), max(5, widget.currentAnswered)));
        tag = 'Exam & Live Milestones';
      } else if (widget.currentAnswered > 0) {
        final steps = min(6, max(2, (widget.currentAnswered / 50).ceil()));
        for (int i = 1; i <= steps; i++) {
          final frac = i / steps;
          final qMark = (widget.currentAnswered * frac).round();
          final est = max(25.0, min(98.0, widget.currentScore - (1 - frac) * min(12.0, widget.currentScore * 0.18)));
          base.add(('Q$qMark', (est * 10).round() / 10.0, max(2.0, widget.currentCi * (1.35 - 0.35 * frac)), max(1, (widget.currentAnswered / steps).round())));
        }
        tag = 'By Qs Milestone';
      }
    }

    const alpha = 0.35;
    double ema = base.isNotEmpty ? base.first.$2 : 0.0;
    final pts = <_TrajPoint>[];
    for (int i = 0; i < base.length; i++) {
      final b = base[i];
      ema = i == 0 ? b.$2 : (alpha * b.$2 + (1 - alpha) * ema);
      pts.add(_TrajPoint(b.$1, (ema * 10).round() / 10.0, b.$3, b.$4));
    }

    if (!mounted) return;
    setState(() {
      _pts = pts;
      _modeTag = tag;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final firstS = _pts.isNotEmpty ? _pts.first.ema : 0.0;
    final lastS = _pts.isNotEmpty ? _pts.last.ema : widget.currentScore;
    final delta = ((lastS - firstS) * 10).round() / 10.0;
    final stage = lastS >= 75
        ? 'Board Ready'
        : lastS >= 65
            ? 'On Track'
            : lastS >= 55
                ? 'Developing'
                : 'Building Base';
    final deltaTxt = '${delta >= 0 ? "↗ +" : "↘ "}${delta.toStringAsFixed(1)}% · $stage';

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(S.t('📈 Progress Trajectory', '📈 منحنى التطور'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(99)),
                      child: Text(deltaTxt, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: cs.primary)),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: ['7d', '30d', '90d', 'all'].map((k) {
                  final on = _range == k;
                  return InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () {
                      setState(() => _range = k);
                      _loadAndRecord();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      margin: const EdgeInsets.only(left: 2),
                      decoration: BoxDecoration(
                        color: on ? cs.primary : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(k.toUpperCase(), style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: on ? cs.onPrimary : cs.onSurfaceVariant)),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 148,
            width: double.infinity,
            child: CustomPaint(
              painter: _TrajectoryPainter(_pts, lastS, cs.primary, cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('$_modeTag · 65% Pass · Volume', style: TextStyle(fontSize: 9.5, color: cs.onSurfaceVariant)),
              Text('${S.t("Latest", "الأحدث")}: ${lastS.toStringAsFixed(1)}%', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: cs.primary)),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrajectoryPainter extends CustomPainter {
  final List<_TrajPoint> pts;
  final double lastS;
  final Color accent;
  final Color muted;
  _TrajectoryPainter(this.pts, this.lastS, this.accent, this.muted);

  @override
  void paint(Canvas canvas, Size size) {
    const pL = 26.0, pR = 54.0, pT = 8.0, pB = 18.0;
    final plotW = max(10.0, size.width - pL - pR);
    final plotH = max(10.0, size.height - pT - pB);
    double yOf(double v) => pT + plotH * (1.0 - v.clamp(0.0, 100.0) / 100.0);
    double xOf(int i) => pts.length <= 1 ? pL + plotW / 2 : pL + (plotW * i / (pts.length - 1));

    // 4 Evolution Stage Zones
    final zones = [
      (75.0, 100.0, Colors.green, 'Ready'),
      (65.0, 75.0, Colors.lightGreen, 'On Track'),
      (55.0, 65.0, Colors.orange, 'Develop'),
      (0.0, 55.0, Colors.brown, 'Base'),
    ];
    for (final z in zones) {
      final y1 = yOf(z.$2), y2 = yOf(z.$1);
      final act = lastS >= z.$1 && lastS < (z.$2 == 100 ? 101 : z.$2);
      canvas.drawRect(Rect.fromLTRB(pL, y1, pL + plotW, y2), Paint()..color = z.$3.withValues(alpha: act ? 0.11 : 0.04));
      final tp = TextPainter(
        text: TextSpan(text: z.$4, style: TextStyle(fontSize: 8.5, fontWeight: act ? FontWeight.w800 : FontWeight.w600, color: act ? z.$3 : muted.withValues(alpha: 0.55))),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(size.width - tp.width - 2, (y1 + y2) / 2 - tp.height / 2));
    }

    // Y-axis ticks
    for (final v in [0.0, 50.0, 65.0, 100.0]) {
      final tp = TextPainter(
        text: TextSpan(text: '${v.toInt()}%', style: TextStyle(fontSize: 8.5, color: muted.withValues(alpha: 0.65))),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(pL - tp.width - 4, yOf(v) - tp.height / 2));
    }

    // 65% Pass dashed line
    final yPass = yOf(65);
    final passPaint = Paint()..color = Colors.green.withValues(alpha: 0.75)..strokeWidth = 1.1;
    for (double x = pL; x < pL + plotW; x += 7) {
      canvas.drawLine(Offset(x, yPass), Offset(min(x + 4, pL + plotW), yPass), passPaint);
    }

    if (pts.isEmpty) {
      final tp = TextPainter(
        text: TextSpan(text: 'Answer questions to chart progression', style: TextStyle(fontSize: 10.5, color: muted)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(pL + (plotW - tp.width) / 2, pT + (plotH - tp.height) / 2));
      return;
    }

    // Volume histogram bars
    final maxV = pts.map((p) => p.vol).reduce(max).clamp(1, 999999);
    final bw = (plotW / max(4, pts.length * 1.8)).clamp(4.0, 14.0);
    final barPaint = Paint()..color = accent.withValues(alpha: 0.16);
    for (int i = 0; i < pts.length; i++) {
      final bh = (pts[i].vol / maxV) * (plotH * 0.32);
      final cx = xOf(i);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx - bw / 2, pT + plotH - bh, bw, bh), const Radius.circular(2)), barPaint);
    }

    // ±CI ribbon + Smooth EMA spline
    if (pts.length >= 2) {
      final ribbon = Path()..moveTo(xOf(0), yOf(pts[0].ema + pts[0].ci));
      for (int i = 1; i < pts.length; i++) {
        ribbon.lineTo(xOf(i), yOf(pts[i].ema + pts[i].ci));
      }
      for (int i = pts.length - 1; i >= 0; i--) {
        ribbon.lineTo(xOf(i), yOf(pts[i].ema - pts[i].ci));
      }
      ribbon.close();
      canvas.drawPath(ribbon, Paint()..color = accent.withValues(alpha: 0.14));

      final line = Path()..moveTo(xOf(0), yOf(pts[0].ema));
      for (int i = 1; i < pts.length; i++) {
        final x0 = xOf(i - 1), y0 = yOf(pts[i - 1].ema), x1 = xOf(i), y1 = yOf(pts[i].ema);
        final cx = (x0 + x1) / 2;
        line.cubicTo(cx, y0, cx, y1, x1, y1);
      }
      canvas.drawPath(line, Paint()..color = accent..strokeWidth = 2.3..style = PaintingStyle.stroke..strokeCap = StrokeCap.round);
    }

    // Data nodes & X labels
    for (int i = 0; i < pts.length; i++) {
      final cx = xOf(i), cy = yOf(pts[i].ema);
      final isLast = i == pts.length - 1;
      if (isLast) canvas.drawCircle(Offset(cx, cy), 6.0, Paint()..color = accent.withValues(alpha: 0.22));
      canvas.drawCircle(Offset(cx, cy), isLast ? 3.5 : 2.3, Paint()..color = accent);
      if (i == 0 || isLast || i == pts.length ~/ 2) {
        final tp = TextPainter(
          text: TextSpan(text: pts[i].label, style: TextStyle(fontSize: 8.5, color: muted.withValues(alpha: 0.7))),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset((cx - tp.width / 2).clamp(pL, pL + plotW - tp.width), size.height - tp.height - 2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrajectoryPainter old) => old.pts != pts || old.lastS != lastS || old.accent != accent;
}
