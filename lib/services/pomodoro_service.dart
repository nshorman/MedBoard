import 'dart:math';
import 'dart:async';
import 'app_strings.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'habits_service.dart';

class BrainBadge {
  final String id;
  final String icon;
  final String title;
  final String desc;
  const BrainBadge(this.id, this.icon, this.title, this.desc);
}

class PomodoroService extends ChangeNotifier {
  static final PomodoroService instance = PomodoroService._();
  PomodoroService._();

  static const badgesCatalog = <BrainBadge>[
    BrainBadge('first_focus', '🍅', 'First Focus', 'Complete 1 Pomodoro'),
    BrainBadge('daily_goal', '🎯', 'Daily Focus', 'Hit 4 Pomodoros in 1 day'),
    BrainBadge('daily_q_goal', '🏅', 'Daily Champion', 'Complete your Daily Question Goal'),
    BrainBadge('streak_5', '🔥', '5× Sharp', '5 correct answers in a row'),
    BrainBadge('streak_10', '⚡', '10× Flow', '10 correct answers in a row'),
    BrainBadge('streak_15', '🚀', '15× Unstoppable', '15 correct answers in a row'),
    BrainBadge('comeback_5', '💪', 'Resilience Master', '5 Comeback recoveries after misses'),
    BrainBadge('shield_keeper', '🛡️', 'Shift Survivor', 'Earn an On-Call Streak Shield'),
    BrainBadge('deep_flow', '🧠', 'Deep Flow', 'Finish a 50-min Deep block'),
    BrainBadge('neural_reset', '🌿', 'Neural Reset', 'Complete a guided break reset'),
    BrainBadge('century', '💯', 'Century Club', 'Answer 100 clinical questions'),
    BrainBadge('consistency', '📅', 'Consistency', 'Study 3 consecutive days'),
  ];

  static const modes = <(String id, String title, String desc, int focusMin, int breakMin, int xp)>[
    ('classic', 'Classic Pomodoro', '25m focus · 5m break · 15m long break (Active Recall)', 25, 5, 25),
    ('deep', 'Deep Medical Flow', '50m focus · 10m break · Ultradian deep reasoning', 50, 10, 55),
    ('sprint', 'Rapid Recall Sprint', '15m low-friction sprint · Ideal post-call starter', 15, 3, 15),
    ('stopwatch', 'Classic Stopwatch', 'Count-up session timer without breaks', 0, 0, 20),
  ];

  /// Allowed choices (in minutes) for idle question timeout (`0` = Off).
  static const List<int> idleLimitChoices = <int>[0, 2, 3, 5, 10];

  bool _inited = false;
  late SharedPreferences _prefs;

  String modeId = 'classic';
  bool isBreak = false;
  bool running = false;
  bool soundOn = true;
  int sec = 25 * 60;
  int xp = 0;
  int pomosToday = 0;
  int dailyGoal = 4;
  int dayStreak = 0;
  int combo = 0;
  int bestCombo = 0;
  int qsDone = 0;
  String lastDay = '';
  String lastActiveDay = '';
  Set<String> unlockedBadges = {};
  bool motivationEnabled = true; // Always ON by default
  int streakShields = 1; // Auto-protects streak during 24h on-call shifts (max 2)
  int comebacks = 0;
  bool _lastWasWrong = false;
  String? lastRewardMessage;
  bool lastRewardGold = false;
  final Random _rng = Random();
  Timer? _timer;

  // Floating Pomodoro & Auto-Pause / Auto-Reset rules
  bool floatingEnabled = false;
  bool pauseOnAppLeave = true;
  bool resetOnAppLeave = false;
  int idleQuestionLimitMins = 5;
  bool resetOnIdle = false;

  DateTime _lastQuestionActivity = DateTime.now();
  String? _lastQuestionKey;

  /// Non-null when the timer was automatically stopped by idle timeout or app leave.
  /// Values: `'idle_pause'`, `'idle_reset'`, `'app_leave_pause'`, `'app_leave_reset'`.
  String? lastAutoStopReason;

  DateTime get lastQuestionActivity => _lastQuestionActivity;
  String? get lastQuestionKey => _lastQuestionKey;

  String get phaseIcon => modeId == 'stopwatch' ? '⏱️' : (isBreak ? '☕' : '🍅');

  bool get wasIdleAutoStopped =>
      lastAutoStopReason == 'idle_pause' || lastAutoStopReason == 'idle_reset';

  bool get wasAppLeaveAutoStopped =>
      lastAutoStopReason == 'app_leave_pause' || lastAutoStopReason == 'app_leave_reset';

  Future<void> init() async {
    if (_inited) return;
    _prefs = await SharedPreferences.getInstance();
    _inited = true;

    modeId = _prefs.getString('pm_mode') ?? 'classic';
    soundOn = _prefs.getBool('pm_sound') ?? true;
    xp = _prefs.getInt('pm_xp') ?? 0;
    pomosToday = _prefs.getInt('pm_today') ?? 0;
    dailyGoal = _prefs.getInt('pm_goal') ?? 4;
    dayStreak = _prefs.getInt('pm_day_streak') ?? 0;
    combo = _prefs.getInt('pm_combo') ?? 0;
    bestCombo = _prefs.getInt('pm_best_combo') ?? 0;
    qsDone = _prefs.getInt('pm_qs_done') ?? 0;
    lastDay = _prefs.getString('pm_last_day') ?? '';
    lastActiveDay = _prefs.getString('pm_last_active_day') ?? '';
    motivationEnabled = _prefs.getBool('pm_motivation_on') ?? true;
    streakShields = _prefs.getInt('pm_shields') ?? 1;
    comebacks = _prefs.getInt('pm_comebacks') ?? 0;

    floatingEnabled = _prefs.getBool('pm_floating') ?? false;
    pauseOnAppLeave = _prefs.getBool('pm_pause_leave') ?? true;
    resetOnAppLeave = _prefs.getBool('pm_reset_leave') ?? false;
    final storedIdle = _prefs.getInt('pm_idle_mins') ?? 5;
    idleQuestionLimitMins = idleLimitChoices.contains(storedIdle) ? storedIdle : 5;
    resetOnIdle = _prefs.getBool('pm_reset_idle') ?? false;

    try {
      final raw = jsonDecode(_prefs.getString('pm_badges') ?? '[]') as List;
      unlockedBadges = raw.map((e) => e.toString()).toSet();
    } catch (_) {}

    final today = _todayStr();
    if (lastDay != today) {
      if (lastActiveDay.isNotEmpty) {
        final d1 = DateTime.tryParse(lastActiveDay);
        final d2 = DateTime.tryParse(today);
        if (d1 != null && d2 != null && d2.difference(d1).inDays > 1) {
          dayStreak = 0;
        }
      }
      pomosToday = 0;
      lastDay = today;
      await _save();
    }
    final m = activeMode;
    sec = modeId == 'stopwatch' ? 0 : m.$4 * 60;
    _lastQuestionActivity = DateTime.now();
    notifyListeners();
  }

  String _todayStr() => DateTime.now().toIso8601String().substring(0, 10);

  (String, String, String, int, int, int) get activeMode =>
      modes.firstWhere((m) => m.$1 == modeId, orElse: () => modes.first);

  (String title, int nextTarget, int prevTarget) get rankInfo {
    if (xp >= 12000) return ('👑 Master Clinician', 20000, 12000);
    if (xp >= 6000) return ('🏆 Consultant Physician', 12000, 6000);
    if (xp >= 3000) return ('🎖️ Board Fellow', 6000, 3000);
    if (xp >= 1500) return ('⭐ Chief Resident', 3000, 1500);
    if (xp >= 750) return ('🏥 Senior Resident', 1500, 750);
    if (xp >= 250) return ('📋 Junior Resident', 750, 250);
    return ('🩺 Medical Intern', 250, 0);
  }

  Future<void> _save() async {
    if (!_inited) return;
    await _prefs.setString('pm_mode', modeId);
    await _prefs.setBool('pm_sound', soundOn);
    await _prefs.setInt('pm_xp', xp);
    await _prefs.setInt('pm_today', pomosToday);
    await _prefs.setInt('pm_goal', dailyGoal);
    await _prefs.setInt('pm_day_streak', dayStreak);
    await _prefs.setInt('pm_combo', combo);
    await _prefs.setInt('pm_best_combo', bestCombo);
    await _prefs.setInt('pm_qs_done', qsDone);
    await _prefs.setString('pm_last_day', lastDay);
    await _prefs.setString('pm_last_active_day', lastActiveDay);
    await _prefs.setString('pm_badges', jsonEncode(unlockedBadges.toList()));
    await _prefs.setBool('pm_floating', floatingEnabled);
    await _prefs.setBool('pm_pause_leave', pauseOnAppLeave);
    await _prefs.setBool('pm_reset_leave', resetOnAppLeave);
    await _prefs.setInt('pm_idle_mins', idleQuestionLimitMins);
    await _prefs.setBool('pm_reset_idle', resetOnIdle);
    await _prefs.setBool('pm_motivation_on', motivationEnabled);
    await _prefs.setInt('pm_shields', streakShields);
    await _prefs.setInt('pm_comebacks', comebacks);
  }

  int _initialSecForCurrentPhase() {
    return modeId == 'stopwatch' ? 0 : (isBreak ? activeMode.$5 : activeMode.$4) * 60;
  }

  // --- Floating & Auto-Stop Rule Setters ---

  void setFloatingEnabled(bool v) {
    if (floatingEnabled == v) return;
    floatingEnabled = v;
    _save();
    notifyListeners();
  }

  void toggleFloating() => setFloatingEnabled(!floatingEnabled);

  void setPauseOnAppLeave(bool v) {
    pauseOnAppLeave = v;
    if (v) resetOnAppLeave = false;
    _save();
    notifyListeners();
  }

  void setResetOnAppLeave(bool v) {
    resetOnAppLeave = v;
    if (v) pauseOnAppLeave = false;
    _save();
    notifyListeners();
  }

  void setIdleQuestionLimitMins(int mins) {
    final normalized = idleLimitChoices.contains(mins) ? mins : 0;
    if (idleQuestionLimitMins == normalized) return;
    idleQuestionLimitMins = normalized;
    _lastQuestionActivity = DateTime.now();
    _save();
    notifyListeners();
  }

  void setResetOnIdle(bool v) {
    if (resetOnIdle == v) return;
    resetOnIdle = v;
    _save();
    notifyListeners();
  }

  void clearAutoStopReason() {
    if (lastAutoStopReason == null) return;
    lastAutoStopReason = null;
    notifyListeners();
  }

  /// Resets the idle timer whenever the user navigates to a different question or answers.
  void notifyQuestionActivity(String qKey) {
    _lastQuestionKey = qKey;
    _lastQuestionActivity = DateTime.now();
  }

  /// Handles app foreground/background transitions.
  /// Pass `true` when the app moves to background (`paused` / `inactive` / `hidden`),
  /// and `false` when it resumes to foreground.
  void handleAppLifecycle(bool isPaused) {
    if (!isPaused) {
      // Refresh activity timestamp on resume so returning does not immediately trigger idle stop.
      _lastQuestionActivity = DateTime.now();
      return;
    }
    if (!running) return;
    if (resetOnAppLeave) {
      _timer?.cancel();
      running = false;
      sec = _initialSecForCurrentPhase();
      lastAutoStopReason = 'app_leave_reset';
      notifyListeners();
    } else if (pauseOnAppLeave) {
      _timer?.cancel();
      running = false;
      lastAutoStopReason = 'app_leave_pause';
      notifyListeners();
    }
  }

  void selectMode(String id) {
    _timer?.cancel();
    running = false;
    isBreak = false;
    lastAutoStopReason = null;
    modeId = id;
    sec = id == 'stopwatch' ? 0 : activeMode.$4 * 60;
    _lastQuestionActivity = DateTime.now();
    _save();
    notifyListeners();
  }

  void toggleSound(bool v) {
    soundOn = v;
    _save();
    notifyListeners();
  }

  void toggleRun() {
    if (running) {
      _timer?.cancel();
      running = false;
      notifyListeners();
      return;
    }
    running = true;
    lastAutoStopReason = null;
    _lastQuestionActivity = DateTime.now();
    notifyListeners();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!running) return;

      // Check idle question timeout (same question without changing/answering)
      if (idleQuestionLimitMins > 0 &&
          DateTime.now().difference(_lastQuestionActivity).inMinutes >= idleQuestionLimitMins) {
        _timer?.cancel();
        running = false;
        if (resetOnIdle) {
          sec = _initialSecForCurrentPhase();
          lastAutoStopReason = 'idle_reset';
        } else {
          lastAutoStopReason = 'idle_pause';
        }
        if (soundOn) {
          HapticFeedback.mediumImpact();
        }
        notifyListeners();
        return;
      }

      if (modeId == 'stopwatch') {
        sec++;
        if (sec > 0 && sec % 1500 == 0) {
          xp += activeMode.$6;
          _markActiveDay();
          _save();
        }
        notifyListeners();
      } else {
        if (sec > 1) {
          sec--;
          notifyListeners();
        } else {
          _completePhase();
        }
      }
    });
  }

  void switchBreak() {
    if (modeId == 'stopwatch') return;
    _timer?.cancel();
    running = false;
    lastAutoStopReason = null;
    isBreak = !isBreak;
    sec = (isBreak ? activeMode.$5 : activeMode.$4) * 60;
    _lastQuestionActivity = DateTime.now();
    notifyListeners();
  }

  void resetTimer() {
    _timer?.cancel();
    running = false;
    lastAutoStopReason = null;
    sec = _initialSecForCurrentPhase();
    _lastQuestionActivity = DateTime.now();
    notifyListeners();
  }

  void _markActiveDay() {
    final today = _todayStr();
    if (lastActiveDay != today) {
      final d1 = DateTime.tryParse(lastActiveDay);
      final d2 = DateTime.tryParse(today);
      final diff = (d1 != null && d2 != null) ? d2.difference(d1).inDays : 0;
      if (diff == 1) {
        dayStreak++;
        if (dayStreak % 3 == 0 && streakShields < 2) {
          streakShields++;
          unlockedBadges.add('shield_keeper');
        }
      } else if (diff == 2 && streakShields > 0) {
        streakShields--;
        dayStreak++;
        lastRewardMessage = '🛡️ On-Call Shield protected your $dayStreak-day streak!';
        lastRewardGold = true;
      } else {
        dayStreak = 1;
      }
      lastActiveDay = today;
      if (dayStreak >= 3) unlockedBadges.add('consistency');
    }
  }

  void _completePhase() {
    _timer?.cancel();
    running = false;
    lastAutoStopReason = null;
    final wasBreak = isBreak;
    HabitsService.showSystemNotification(
      notifId: 5401,
      title: wasBreak ? '🌿 Break Complete!' : '🍅 Focus Session Complete!',
      body: wasBreak
          ? 'Ready for your next focus block in MedBoard IM.'
          : 'Great job! +${activeMode.$6} XP earned. Time for a ${activeMode.$5}-min break.',
    );
    if (soundOn) {
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
    }
    if (!isBreak) {
      pomosToday++;
      xp += activeMode.$6;
      _markActiveDay();
      unlockedBadges.add('first_focus');
      if (pomosToday >= dailyGoal) unlockedBadges.add('daily_goal');
      if (modeId == 'deep') unlockedBadges.add('deep_flow');
      isBreak = true;
      sec = activeMode.$5 * 60;
    } else {
      isBreak = false;
      sec = activeMode.$4 * 60;
    }
    _lastQuestionActivity = DateTime.now();
    _save();
    notifyListeners();
  }

  Future<void> completeNeuralReset() async {
    await init();
    xp += 15;
    unlockedBadges.add('neural_reset');
    _markActiveDay();
    await _save();
    notifyListeners();
  }

  Future<String?> recordQuestionAnswer(bool isCorrect) async {
    await init();
    _lastQuestionActivity = DateTime.now();
    lastRewardMessage = null;
    lastRewardGold = false;
    if (!motivationEnabled) return null;
    final oldRank = rankInfo.$1;
    qsDone++;
    _markActiveDay();
    if (isCorrect) {
      final wasComeback = _lastWasWrong;
      _lastWasWrong = false;
      combo++;
      if (combo > bestCombo) bestCombo = combo;
      int gain = 10;
      String? msg;
      if (wasComeback) {
        gain += 5;
        comebacks++;
        if (comebacks >= 5) unlockedBadges.add('comeback_5');
        msg = S.t('💪 Comeback Bonus! +$gain XP', '💪 مكافأة العودة القوية! +$gain XP');
        lastRewardGold = true;
      }
      if (combo == 3) {
        gain += 5;
        msg = S.t('🔥 3-Streak! +$gain XP', '🔥 سلسلة 3 إجابات صحيحة! +$gain XP');
      } else if (combo == 5) {
        gain += 10;
        unlockedBadges.add('streak_5');
        msg = S.t('🔥 5-Streak Focus! +$gain XP', '🔥 تركيز رائع (5 متتالية)! +$gain XP');
        lastRewardGold = true;
      } else if (combo == 10) {
        gain += 20;
        unlockedBadges.add('streak_10');
        msg = S.t('⚡ 10-Streak Flow! +$gain XP', '⚡ تدفّق ذهني (10 متتالية)! +$gain XP');
        lastRewardGold = true;
      } else if (combo == 15) {
        gain += 25;
        unlockedBadges.add('streak_15');
        msg = S.t('🚀 15-Streak Unstoppable! +$gain XP', '🚀 لا يُقهر (15 متتالية)! +$gain XP');
        lastRewardGold = true;
      } else if (combo > 15 && combo % 5 == 0) {
        gain += 15;
        msg = S.t('⚡ $combo-Streak! +$gain XP', '⚡ سلسلة $combo متتالية! +$gain XP');
        lastRewardGold = true;
      }
      // Variable-ratio intermittent dopamine bonus (~18% on streaks >= 2)
      if (combo >= 2 && _rng.nextDouble() < 0.18) {
        final bonus = 15 + _rng.nextInt(3) * 5;
        gain += bonus;
        msg = S.t('✨ Clinical Insight Bonus! +$gain XP (Streak $combo×)', '✨ مكافأة البصيرة السريرية! +$gain XP (سلسلة $combo×)');
        lastRewardGold = true;
        if (soundOn) HapticFeedback.lightImpact();
      }
      xp += gain;
      lastRewardMessage ??= msg;
    } else {
      combo = 0;
      _lastWasWrong = true;
      xp += 4; // Growth-mindset effort XP (Huberman/Dweck)
      lastRewardMessage ??= '💡 +4 XP · Neural Rewiring — Error logged for mastery!';
    }
    if (qsDone >= 100) unlockedBadges.add('century');
    final newRank = rankInfo.$1;
    if (newRank != oldRank) {
      lastRewardMessage = '🎉 Rank Up! You are now $newRank';
      lastRewardGold = true;
      if (soundOn) HapticFeedback.mediumImpact();
    }
    await _save();
    notifyListeners();
    return lastRewardMessage;
  }

  String formatTime() {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Map<String, dynamic> toSyncMap() => {
        'xp': xp,
        'pomosToday': pomosToday,
        'dayStreak': dayStreak,
        'lastActiveDay': lastActiveDay,
        'bestCombo': bestCombo,
        'qsDone': qsDone,
        'streakShields': streakShields,
        'comebacks': comebacks,
        'dailyGoal': dailyGoal,
        'badges': unlockedBadges.toList(),
      };

  Future<void> mergeFromCloud(Map<String, dynamic> remote) async {
    await init();
    bool changed = false;
    int rInt(String k) => (remote[k] as num?)?.toInt() ?? 0;

    final rXp = rInt('xp');
    if (rXp > xp) { xp = rXp; changed = true; }
    final rBest = rInt('bestCombo');
    if (rBest > bestCombo) { bestCombo = rBest; changed = true; }
    final rQs = rInt('qsDone');
    if (rQs > qsDone) { qsDone = rQs; changed = true; }
    final rCb = rInt('comebacks');
    if (rCb > comebacks) { comebacks = rCb; changed = true; }

    final rDay = (remote['lastActiveDay'] ?? '').toString();
    final rStreak = rInt('dayStreak');
    if (rDay.isNotEmpty && rDay.compareTo(lastActiveDay) >= 0) {
      if (rDay.compareTo(lastActiveDay) > 0) {
        lastActiveDay = rDay;
        if (rStreak > 0) dayStreak = rStreak;
        changed = true;
      } else if (rStreak > dayStreak) {
        dayStreak = rStreak;
        changed = true;
      }
    } else if (rStreak > dayStreak && lastActiveDay.isEmpty) {
      dayStreak = rStreak;
      changed = true;
    }

    final rShields = rInt('streakShields');
    if (rShields > streakShields && rShields <= 2) {
      streakShields = rShields;
      changed = true;
    }

    final rBadges = remote['badges'];
    if (rBadges is List) {
      for (final b in rBadges) {
        final s = b.toString();
        if (s.isNotEmpty && unlockedBadges.add(s)) changed = true;
      }
    }

    if (changed) {
      await _save();
      notifyListeners();
    }
    if (dayStreak > 0) {
      HabitsService.instance.syncStreakFromCloud(dayStreak);
    }
  }
}
