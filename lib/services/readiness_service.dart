import 'dart:math';
import 'package:flutter/material.dart';
import '../data/db_service.dart';
import '../data/models.dart';
import 'app_strings.dart';
import 'habits_service.dart';
import 'progress_service.dart';

/// Scientific Board Exam Readiness & Predicted Score (0–100)
/// Grounded in:
/// 1. Stratified Internal Medicine Blueprint (ABIM 2026 & MRCP Part 2) + Empirical Bayes Beta-Binomial shrinkage
/// 2. First-Pass vs. Repeat/Aided discount (Joncas et al., 2018; Koriat & Bjork, 2005)
/// 3. Timed Exam simulation weighting (McDonald et al., 2020; Guilbault et al., 2020)
/// 4. FSRS power-law memory retrievability R(t, S) (Murre & Dros, 2015; Ye et al., 2022)
/// 5. Sleep-dependent distributed practice consolidation (Rasch & Born, 2013; Kerfoot RCTs)
/// 6. Irreducible Exam-Day SEM (~2.9 pts, Tighe & McManus, BMC Med Educ 2010)
/// 7. Anxiety-safe non-red progression bands & feed-forward highest-yield CTA (Elliot et al., 2007; Hattie & Timperley, 2007)
class ReadinessReport {
  final int predictedScore;
  final int marginOfError;
  final int passProbability;
  final String tierEn;
  final String tierAr;
  final Color tierColor;
  final bool isCalibrating;

  final int totalAnswered;
  final int totalQuestions;
  final int cleanFirstPassPct;
  final int aidedCount;
  final int repeatErrorCount;
  final int calibrationGapPct;

  final int blueprintMasteryPct;
  final int retentionPct;
  final int blueprintCoveragePct;
  final int coreCoveragePct;
  final int fullCoveragePct;
  final String coverageMode;
  final int consistencyPct;

  final int timedExamCount;
  final int? timedExamAvgPct;
  final int overdueSrsCount;
  final int streakDays;

  final String? nextHighYieldChapter;
  final double nextHighYieldGainPts;
  final List<int> nextHighYieldPks;

  const ReadinessReport({
    required this.predictedScore,
    required this.marginOfError,
    required this.passProbability,
    required this.tierEn,
    required this.tierAr,
    required this.tierColor,
    required this.isCalibrating,
    required this.totalAnswered,
    required this.totalQuestions,
    required this.cleanFirstPassPct,
    required this.aidedCount,
    required this.repeatErrorCount,
    required this.calibrationGapPct,
    required this.blueprintMasteryPct,
    required this.retentionPct,
    required this.blueprintCoveragePct,
    required this.coreCoveragePct,
    required this.fullCoveragePct,
    required this.coverageMode,
    required this.consistencyPct,
    required this.timedExamCount,
    required this.timedExamAvgPct,
    required this.overdueSrsCount,
    required this.streakDays,
    required this.nextHighYieldChapter,
    required this.nextHighYieldGainPts,
    required this.nextHighYieldPks,
  });

  String get tierLabel => S.t(tierEn, tierAr);
}

class _ChapterBucket {
  final String name;
  double blueprintWeight;
  int total = 0;
  int answered = 0;
  double effN = 0;
  double effY = 0;
  final Map<String, int> topicTotal = {};
  final Map<String, int> topicAnswered = {};
  final List<int> priorityPks = [];
  _ChapterBucket(this.name, this.blueprintWeight);
}

class ReadinessService {
  static final ReadinessService instance = ReadinessService._();
  ReadinessService._();

  ReadinessReport? cached;
  int _lastComputedMs = 0;

  void invalidate() {
    _lastComputedMs = 0;
  }

  /// Canonical Internal Medicine blueprint weights (synthesized ABIM 2026 & MRCP Part 2)
  static double _rawBlueprintWeight(String chapter) {
    final c = chapter.toLowerCase();
    if (c.contains('cardio') || c.contains('heart') || c.contains('vascular')) return 0.125;
    if (c.contains('endocrin') || c.contains('diabet') || c.contains('metabol')) return 0.092;
    if (c.contains('gastro') || c.contains('hepato') || c.contains('liver') || c.contains('gi')) return 0.092;
    if (c.contains('infect') || c.contains('microb') || c.contains('hiv') || c.contains('sepsis')) return 0.092;
    if (c.contains('respir') || c.contains('pulmon') || c.contains('chest') || c.contains('thorac')) return 0.092;
    if (c.contains('nephro') || c.contains('renal') || c.contains('kidney') || c.contains('electrolyte')) return 0.080;
    if (c.contains('rheumat') || c.contains('musculoskelet') || c.contains('immun')) return 0.070;
    if (c.contains('neuro')) return 0.068;
    if (c.contains('hemat') || c.contains('haemat')) return 0.055;
    if (c.contains('oncol') || c.contains('cancer')) return 0.045;
    if (c.contains('pharm') || c.contains('toxic') || c.contains('therap')) return 0.055;
    if (c.contains('dermat') || c.contains('skin')) return 0.032;
    if (c.contains('geriat') || c.contains('elder')) return 0.030;
    if (c.contains('psych')) return 0.025;
    if (c.contains('ophth') || c.contains('eye') || c.contains('ent')) return 0.022;
    if (c.contains('allerg')) return 0.018;
    return 0.022;
  }

  /// Standard Normal CDF via Abramowitz & Stegun 7.1.26 (error < 1.5e-7)
  static double _normalCdf(double x) {
    final sign = x < 0 ? -1.0 : 1.0;
    final ax = x.abs() / sqrt2;
    const p = 0.3275911;
    const a1 = 0.254829592;
    const a2 = -0.284496736;
    const a3 = 1.421413741;
    const a4 = -1.453152027;
    const a5 = 1.061405429;
    final t = 1.0 / (1.0 + p * ax);
    final y = 1.0 - (((((a5 * t + a4) * t) + a3) * t + a2) * t + a1) * t * exp(-ax * ax);
    return 0.5 * (1.0 + sign * y);
  }

  Future<ReadinessReport> compute({
    String bankScope = 'all',
    List<QuestionMeta>? preloadedMetas,
    bool forceRefresh = false,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (bankScope == 'all' && !forceRefresh && cached != null && (now - _lastComputedMs) < 15000) {
      return cached!;
    }

    final ps = ProgressService.instance;
    final hs = HabitsService.instance;
    final metas = preloadedMetas ??
        await DbService.instance.getQuestionMetas(
          bankKeys: bankScope == 'all' ? const [] : [bankScope],
        );

    final buckets = <String, _ChapterBucket>{};
    int totalQs = 0;
    int totalAnswered = 0;
    int cleanCorrect = 0;
    int cleanTotal = 0;
    int aidedCount = 0;
    int repeatErrorCount = 0;
    int rawFinalCorrect = 0;

    for (final q in metas) {
      if (q.missingAnswer) continue;
      totalQs++;
      final ch = q.chapter.trim().isEmpty ? 'General Medicine' : q.chapter.trim();
      final b = buckets.putIfAbsent(ch, () => _ChapterBucket(ch, _rawBlueprintWeight(ch)));
      b.total++;
      final tp = q.topic.trim().isEmpty ? 'General' : q.topic.trim();
      b.topicTotal[tp] = (b.topicTotal[tp] ?? 0) + 1;

      final ans = ps.getAnswerByKeys(q.bankKey, q.qId);
      final wt = ps.getWrongTriesByKeys(q.bankKey, q.qId).isNotEmpty;
      final usedAid = ps.usedAnyAid(q.bankKey, q.qId);

      if (ans == null && !wt) {
        if (b.priorityPks.length < 40) b.priorityPks.add(q.pk);
        continue;
      }

      totalAnswered++;
      b.answered++;
      b.topicAnswered[tp] = (b.topicAnswered[tp] ?? 0) + 1;

      final currentlyCorrect = ans != null && q.isOptionCorrect(ans);
      if (currentlyCorrect) rawFinalCorrect++;

      if (wt) {
        // First-pass incorrect (even if later retried to correct -> guard against recognition inflation)
        repeatErrorCount++;
        cleanTotal++;
        b.effN += 1.0;
        if (b.priorityPks.length < 40) b.priorityPks.insert(0, q.pk);
      } else if (currentlyCorrect) {
        if (usedAid) {
          // Aided correct: discount for foresight/fluency bias (Koriat & Bjork, 2005)
          aidedCount++;
          b.effN += 0.70;
          b.effY += 0.55;
        } else {
          // Clean unseen first-pass correct
          cleanCorrect++;
          cleanTotal++;
          b.effN += 1.0;
          b.effY += 1.0;
        }
      } else {
        cleanTotal++;
        b.effN += 1.0;
        if (b.priorityPks.length < 40) b.priorityPks.insert(0, q.pk);
      }
    }

    // Normalize blueprint weights across active chapters so sum(w_k) = 1.0
    double sumW = 0.0;
    for (final b in buckets.values) {
      sumW += b.blueprintWeight;
    }
    if (sumW <= 0) sumW = 1.0;

    // 1. Stratified Blueprint-Weighted Empirical Bayes (Beta-Binomial Shrinkage)
    // Prior: conservative early-trainee baseline mu_0 = 0.54, strength m = 18 (alpha=9.72, beta=8.28)
    const double priorMu = 0.54;
    const double priorM = 18.0;
    const double alpha0 = priorMu * priorM;
    const double beta0 = (1.0 - priorMu) * priorM;

    double bpMean = 0.0;
    double bpVar = 0.0;
    double coreCoveredWeight = 0.0;
    double fullCoveredWeight = 0.0;
    final covMode = ps.coverageMode;

    String? bestChapter;
    double bestChapterGain = 0.0;
    List<int> bestChapterPks = const [];

    for (final b in buckets.values) {
      final w = b.blueprintWeight / sumW;
      final postAlpha = alpha0 + b.effY;
      final postBeta = beta0 + max(0.0, b.effN - b.effY);
      final denom = postAlpha + postBeta;
      final postMean = postAlpha / denom;
      final postVar = (postAlpha * postBeta) / (denom * denom * (denom + 1.0));

      bpMean += w * postMean;
      bpVar += w * w * postVar;

      // Mode 1 (Core Board Pass ~2,000 Qs): proportional blueprint target (60% vol + 40% topic breadth)
      final coreTarget = min(b.total.toDouble(), max(20.0, w * 2000.0));
      final volRatio = coreTarget > 0 ? min(1.0, b.answered / coreTarget) : 0.0;
      final totalTopics = b.topicTotal.length;
      final touchedTopics = b.topicAnswered.length;
      final topicBreadth = totalTopics > 0 ? min(1.0, touchedTopics / totalTopics) : volRatio;
      coreCoveredWeight += w * (0.60 * volRatio + 0.40 * topicBreadth);

      // Mode 2 (Full Library / Exact Topics): mean completion across every topic in this specialty
      double topicFullSum = 0.0;
      b.topicTotal.forEach((tName, tTot) {
        if (tTot > 0) {
          topicFullSum += min(1.0, (b.topicAnswered[tName] ?? 0) / tTot);
        }
      });
      final chapterFullRatio = totalTopics > 0 ? (topicFullSum / totalTopics) : (b.total > 0 ? b.answered / b.total : 0.0);
      fullCoveredWeight += w * chapterFullRatio;

      // Feed-forward highest-yield opportunity: how many exam pts gained by mastering 20 unseen Qs in this system?
      if (b.priorityPks.isNotEmpty) {
        final simAlpha = postAlpha + 16.0; // assuming 80% on 20 new Qs
        final simDenom = denom + 20.0;
        final simGainPts = w * ((simAlpha / simDenom) - postMean) * 100.0;
        if (simGainPts > bestChapterGain) {
          bestChapterGain = simGainPts;
          bestChapter = b.name;
          bestChapterPks = b.priorityPks.take(20).toList();
        }
      }
    }

    // 2. Timed Exam Simulation Integration (1.35x fidelity weight per McDonald 2020 & Guilbault 2020)
    final exams = ps.completedExams;
    int timedCount = 0;
    double timedWeightedSum = 0.0;
    double timedWeightTotal = 0.0;
    for (final ex in exams) {
      final sc = (ex['lastScore'] as num?)?.toDouble();
      final qCnt = (ex['totalQs'] as num?)?.toDouble() ?? 20.0;
      if (sc == null || qCnt < 5 || sc <= 0) continue;
      timedCount++;
      final isTimed = (ex['mode'] ?? '').toString().toLowerCase() != 'tutor';
      final w = min(qCnt, 100.0) * (isTimed ? 1.35 : 0.85);
      timedWeightedSum += (sc / 100.0) * w;
      timedWeightTotal += w;
    }
    double? timedAvg;
    double combinedMastery = bpMean;
    if (timedWeightTotal > 0) {
      timedAvg = timedWeightedSum / timedWeightTotal;
      // Blend timed simulations into posterior (up to 35% share as timed volume grows)
      final timedShare = min(0.35, timedWeightTotal / (timedWeightTotal + 160.0));
      combinedMastery = (1.0 - timedShare) * bpMean + timedShare * timedAvg;
    }

    // 3. FSRS Power-Law Memory Retrievability R(t, S) (Murre & Dros 2015; FSRS-4.5/6)
    final srsMap = ps.state['srs'];
    double retSum = 0.0;
    int retCount = 0;
    int overdueCount = 0;
    if (srsMap is Map && srsMap.isNotEmpty) {
      for (final entry in srsMap.values) {
        if (entry is! Map) continue;
        final dueMs = ((entry['dueAt'] ?? entry['due']) as num?)?.toInt() ?? 0;
        final intervalDays = max(1.0, ((entry['interval'] as num?)?.toDouble() ?? 1.0));
        final lastMs = (entry['lastReview'] as num?)?.toInt() ??
            (dueMs > 0 ? (dueMs - (intervalDays * 86400000).round()) : now);
        final elapsedDays = max(0.0, (now - lastMs) / 86400000.0);
        // FSRS-4.5 power-law retrievability: R(t, S) = (1 + (19/81) * t / S)^(-0.5)
        final r = pow(1.0 + (19.0 / 81.0) * (elapsedDays / intervalDays), -0.5).toDouble();
        retSum += r.clamp(0.0, 1.0);
        retCount++;
        if (dueMs > 0 && dueMs < now) overdueCount++;
      }
    }
    final double meanRetrievability;
    if (retCount > 0) {
      meanRetrievability = retSum / retCount;
    } else if (totalAnswered > 0) {
      // Fallback recency decay from updatedAt if SRS not yet populated
      final updatedMs = (ps.state['updatedAt'] as num?)?.toInt() ?? now;
      final daysIdle = max(0.0, (now - updatedMs) / 86400000.0);
      meanRetrievability = pow(1.0 + (19.0 / 81.0) * (daysIdle / 7.0), -0.5).toDouble().clamp(0.45, 0.96);
    } else {
      meanRetrievability = 0.85;
    }

    // Retention adjustment: [-4.0, +2.0] pts (active forgetting visibly decays readiness; high retention rewards stability)
    final double retentionDelta = totalAnswered >= 10
        ? ((meanRetrievability - 0.82) * 16.0).clamp(-4.0, 2.0)
        : 0.0;

    // 4. Sleep-Dependent Consolidation & Behavioral Consistency (Rasch & Born 2013; Kerfoot RCTs)
    final int streakDays = hs.streakDays;
    final double streakFactor = (min(streakDays, 14) / 14.0);
    final double timedFactor = (min(timedCount, 4) / 4.0);
    final int consistencyPct = ((streakFactor * 0.65 + timedFactor * 0.35) * 100.0).round().clamp(0, 100);
    final double consolidationBonus = totalAnswered >= 20 ? (streakFactor * 2.0 + timedFactor * 1.0) : 0.0;

    // Final Predicted Exam Score (0–100)
    final double rawScore = totalAnswered == 0
        ? 0.0
        : (combinedMastery * 100.0 + retentionDelta + consolidationBonus).clamp(15.0, 99.0);
    final int predictedScore = rawScore.round();

    // 5. Irreducible Exam-Day SEM (~2.9 pts, Tighe & McManus 2010) + Blueprint Posterior Variance
    final double seTotal = sqrt(10000.0 * bpVar + 2.9 * 2.9);
    // 90% confidence margin (1.645 * SE), widened gently if very low sample size
    final double samplePenalty = totalAnswered < 50 ? (50 - totalAnswered) * 0.08 : 0.0;
    final int marginOfError = (1.645 * seTotal + samplePenalty).round().clamp(4, 14);

    // 6. Pass Probability P(Pass) against C_pass = 65 (Rollins / ABIM / MRCP benchmark)
    final int passProb = totalAnswered == 0
        ? 0
        : ((1.0 - _normalCdf((65.0 - rawScore) / max(seTotal, 2.9))) * 100.0).round().clamp(1, 99);

    // 7. Metacognitive Calibration Check (Raw Final % vs Clean First-Pass %)
    final int cleanPct = cleanTotal > 0 ? ((cleanCorrect / cleanTotal) * 100.0).round() : 0;
    final int rawFinalPct = totalAnswered > 0 ? ((rawFinalCorrect / totalAnswered) * 100.0).round() : 0;
    final int calibrationGap = max(0, rawFinalPct - cleanPct);

    // 8. Anxiety-Safe Readiness Bands (Elliot et al. 2007 — Warm progression, NO alarm red)
    final bool isCalibrating = totalAnswered < 30;
    final String tierEn;
    final String tierAr;
    final Color tierColor;
    if (isCalibrating) {
      tierEn = 'Calibrating';
      tierAr = 'معايرة مبدئية';
      tierColor = const Color(0xFF6B7280); // Muted Slate
    } else if (predictedScore >= 75) {
      tierEn = 'Exam Ready';
      tierAr = 'جاهز للامتحان';
      tierColor = const Color(0xFF2E7D5B); // Sage / Emerald
    } else if (predictedScore >= 65) {
      tierEn = 'On Track';
      tierAr = 'قريب من الجاهزية';
      tierColor = const Color(0xFF6E8B3D); // Ochre-Olive
    } else if (predictedScore >= 55) {
      tierEn = 'Developing';
      tierAr = 'قيد التطور';
      tierColor = const Color(0xFFB47B2B); // Warm Amber
    } else {
      tierEn = 'Building Base';
      tierAr = 'بناء الأساس';
      tierColor = const Color(0xFF9A6B52); // Warm Terracotta Clay (Non-alarming)
    }

    final report = ReadinessReport(
      predictedScore: predictedScore,
      marginOfError: marginOfError,
      passProbability: passProb,
      tierEn: tierEn,
      tierAr: tierAr,
      tierColor: tierColor,
      isCalibrating: isCalibrating,
      totalAnswered: totalAnswered,
      totalQuestions: totalQs,
      cleanFirstPassPct: cleanPct,
      aidedCount: aidedCount,
      repeatErrorCount: repeatErrorCount,
      calibrationGapPct: calibrationGap,
      blueprintMasteryPct: (combinedMastery * 100.0).round().clamp(0, 100),
      retentionPct: (meanRetrievability * 100.0).round().clamp(0, 100),
      blueprintCoveragePct: ((covMode == 'full' ? fullCoveredWeight : coreCoveredWeight) * 100.0).round().clamp(0, 100),
      coreCoveragePct: (coreCoveredWeight * 100.0).round().clamp(0, 100),
      fullCoveragePct: (fullCoveredWeight * 100.0).round().clamp(0, 100),
      coverageMode: covMode,
      consistencyPct: consistencyPct,
      timedExamCount: timedCount,
      timedExamAvgPct: timedAvg != null ? (timedAvg * 100.0).round() : null,
      overdueSrsCount: overdueCount,
      streakDays: streakDays,
      nextHighYieldChapter: bestChapter,
      nextHighYieldGainPts: double.parse(bestChapterGain.clamp(0.2, 6.0).toStringAsFixed(1)),
      nextHighYieldPks: bestChapterPks,
    );

    if (bankScope == 'all') {
      cached = report;
      _lastComputedMs = now;
    }
    return report;
  }
}
