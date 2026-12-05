import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/db_service.dart';
import '../data/models.dart';
import 'pomodoro_service.dart';
import 'progress_service.dart';

class CustomReminder {
  final String id;
  String label;
  int hour;
  int minute;
  bool enabled;

  CustomReminder({
    required this.id,
    required this.label,
    required this.hour,
    required this.minute,
    this.enabled = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'hour': hour,
        'minute': minute,
        'enabled': enabled,
      };

  factory CustomReminder.fromJson(Map<String, dynamic> m) => CustomReminder(
        id: (m['id'] ?? DateTime.now().millisecondsSinceEpoch.toString()).toString(),
        label: (m['label'] ?? 'Study Reminder').toString(),
        hour: (m['hour'] as num?)?.toInt() ?? 14,
        minute: (m['minute'] as num?)?.toInt() ?? 0,
        enabled: m['enabled'] != false,
      );
}

class HabitsService {
  static final HabitsService instance = HabitsService._();
  HabitsService._();

  static const _ch = MethodChannel('com.imp2.medicine/habits');
  Timer? _nativeSyncDebounce;

  void scheduleNativeSync({Duration delay = const Duration(seconds: 6)}) {
    _nativeSyncDebounce?.cancel();
    _nativeSyncDebounce = Timer(delay, () {
      syncNativeAll();
    });
  }

  static Future<void> showSystemNotification({
    required String title,
    required String body,
    required int notifId,
  }) async {
    try {
      await _ch.invokeMethod('showLocalNotification', {
        'title': title,
        'body': body,
        'notifId': notifId,
      });
    } catch (_) {}
  }
  late SharedPreferences _prefs;
  bool _inited = false;

  // Daily Goal & Streak
  int dailyGoal = 10;
  bool showReminderBar = true;
  int todaySolved = 0;
  int streakDays = 0;
  String _todayKey = '';
  String _lastStreakDay = '';

  // Home Widget Question Source (Visual style is picked directly in Android Launcher!)
  String widgetSource = 'all'; // all | wrong | chapter | bank
  String? widgetChapter;
  String? widgetBank;
  String widgetTopic = '__all__';
  bool widgetShortOnly = false;

  // Comprehensive Reminders (Morning + Evening + Custom Timed Alerts)
  bool morningEnabled = false;
  int morningHour = 7;
  int morningMinute = 0;
  String morningSource = 'all'; // all | wrong | chapter | bank
  String? morningChapter;
  String? morningBank;
  String alertTopic = '__all__';
  bool alertShortOnly = false;

  bool eveningEnabled = false;
  int eveningHour = 21;
  int eveningMinute = 0;

  List<CustomReminder> customReminders = [];

  // Unlock Study Gate (Android)
  bool gateEnabled = false;
  String gateFreq = 'always'; // morning | 2h | 4h | always
  bool quietEnabled = false;
  int quietStart = 23;
  int quietEnd = 6;
  String gateSource = 'all'; // all | wrong | chapter | bank
  String? gateChapter;
  String? gateBank;
  String gateTopic = '__all__';

  String _dateStr(DateTime dt) => '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  Future<void> init() async {
    if (_inited) return;
    _prefs = await SharedPreferences.getInstance();
    _inited = true;

    dailyGoal = _prefs.getInt('hb_daily_goal') ?? 10;
    showReminderBar = _prefs.getBool('hb_show_bar') ?? true;
    streakDays = _prefs.getInt('hb_streak') ?? 0;
    _lastStreakDay = _prefs.getString('hb_last_streak_day') ?? '';

    final today = _dateStr(DateTime.now());
    _todayKey = _prefs.getString('hb_today_key') ?? today;
    if (_todayKey != today) {
      todaySolved = 0;
      _todayKey = today;
      await _prefs.setString('hb_today_key', today);
      await _prefs.setInt('hb_today_solved', 0);
      final yest = _dateStr(DateTime.now().subtract(const Duration(days: 1)));
      if (_lastStreakDay.isNotEmpty && _lastStreakDay != yest && _lastStreakDay != today) {
        streakDays = 0;
        await _prefs.setInt('hb_streak', 0);
      }
    } else {
      todaySolved = _prefs.getInt('hb_today_solved') ?? 0;
    }

    widgetSource = _prefs.getString('hb_w_source') ?? 'all';
    widgetChapter = _prefs.getString('hb_w_chap');
    widgetBank = _prefs.getString('hb_w_bank');
    widgetTopic = _prefs.getString('hb_w_topic') ?? '__all__';
    widgetShortOnly = _prefs.getBool('hb_w_short_only') ?? false;

    morningEnabled = _prefs.getBool('hb_m_on') ?? false;
    morningHour = _prefs.getInt('hb_m_h') ?? 7;
    morningMinute = _prefs.getInt('hb_m_m') ?? 0;
    morningSource = _prefs.getString('hb_m_source') ?? 'all';
    morningChapter = _prefs.getString('hb_m_chap');
    morningBank = _prefs.getString('hb_m_bank');
    alertTopic = _prefs.getString('hb_m_topic') ?? '__all__';
    alertShortOnly = _prefs.getBool('hb_m_short_only') ?? false;

    eveningEnabled = _prefs.getBool('hb_e_on') ?? false;
    eveningHour = _prefs.getInt('hb_e_h') ?? 21;
    eveningMinute = _prefs.getInt('hb_e_m') ?? 0;

    final rawCustom = _prefs.getString('hb_custom_reminders');
    if (rawCustom != null && rawCustom.isNotEmpty) {
      try {
        final list = jsonDecode(rawCustom) as List;
        customReminders = list.whereType<Map>().map((e) => CustomReminder.fromJson(e.cast<String, dynamic>())).toList();
      } catch (_) {
        customReminders = [];
      }
    }

    gateEnabled = _prefs.getBool('hb_g_on') ?? false;
    gateFreq = _prefs.getString('hb_g_freq') ?? 'always';
    quietEnabled = _prefs.getBool('hb_g_qon') ?? false;
    quietStart = _prefs.getInt('hb_g_qs') ?? 23;
    quietEnd = _prefs.getInt('hb_g_qe') ?? 6;
    gateSource = _prefs.getString('hb_g_source') ?? 'all';
    gateChapter = _prefs.getString('hb_g_chap');
    gateBank = _prefs.getString('hb_g_bank');
    gateTopic = _prefs.getString('hb_g_topic') ?? '__all__';
  }

  Future<void> saveSettings() async {
    await init();
    await _prefs.setInt('hb_daily_goal', dailyGoal);
    await _prefs.setBool('hb_show_bar', showReminderBar);
    await _prefs.setString('hb_w_source', widgetSource);
    if (widgetChapter == null) {
      await _prefs.remove('hb_w_chap');
    } else {
      await _prefs.setString('hb_w_chap', widgetChapter!);
    }
    if (widgetBank == null) {
      await _prefs.remove('hb_w_bank');
    } else {
      await _prefs.setString('hb_w_bank', widgetBank!);
    }
    await _prefs.setString('hb_w_topic', widgetTopic);
    await _prefs.setBool('hb_w_short_only', widgetShortOnly);

    await _prefs.setBool('hb_m_on', morningEnabled);
    await _prefs.setInt('hb_m_h', morningHour);
    await _prefs.setInt('hb_m_m', morningMinute);
    await _prefs.setString('hb_m_source', morningSource);
    if (morningChapter == null) {
      await _prefs.remove('hb_m_chap');
    } else {
      await _prefs.setString('hb_m_chap', morningChapter!);
    }
    if (morningBank == null) {
      await _prefs.remove('hb_m_bank');
    } else {
      await _prefs.setString('hb_m_bank', morningBank!);
    }
    await _prefs.setString('hb_m_topic', alertTopic);
    await _prefs.setBool('hb_m_short_only', alertShortOnly);

    await _prefs.setBool('hb_e_on', eveningEnabled);
    await _prefs.setInt('hb_e_h', eveningHour);
    await _prefs.setInt('hb_e_m', eveningMinute);
    await _prefs.setString('hb_custom_reminders', jsonEncode(customReminders.map((e) => e.toJson()).toList()));

    await _prefs.setBool('hb_g_on', gateEnabled);
    await _prefs.setString('hb_g_freq', gateFreq);
    await _prefs.setBool('hb_g_qon', quietEnabled);
    await _prefs.setInt('hb_g_qs', quietStart);
    await _prefs.setInt('hb_g_qe', quietEnd);
    await _prefs.setString('hb_g_source', gateSource);
    if (gateChapter == null) {
      await _prefs.remove('hb_g_chap');
    } else {
      await _prefs.setString('hb_g_chap', gateChapter!);
    }
    if (gateBank == null) {
      await _prefs.remove('hb_g_bank');
    } else {
      await _prefs.setString('hb_g_bank', gateBank!);
    }
    await _prefs.setString('hb_g_topic', gateTopic);
  }

  Future<bool> recordDailySolve({bool triggerNativeSync = true}) async {
    await init();
    final today = _dateStr(DateTime.now());
    if (_todayKey != today) {
      _todayKey = today;
      todaySolved = 0;
    }
    final wasBelow = todaySolved < dailyGoal;
    todaySolved++;
    await _prefs.setString('hb_today_key', today);
    await _prefs.setInt('hb_today_solved', todaySolved);

    if (_lastStreakDay != today) {
      final yest = _dateStr(DateTime.now().subtract(const Duration(days: 1)));
      streakDays = (_lastStreakDay == yest) ? streakDays + 1 : 1;
      _lastStreakDay = today;
      await _prefs.setInt('hb_streak', streakDays);
      await _prefs.setString('hb_last_streak_day', today);
    }
    if (triggerNativeSync) scheduleNativeSync();
    return wasBelow && todaySolved >= dailyGoal;
  }

  Future<QuestionItem?> pickQuestionForSource({
    required String source,
    String? bankKey,
    String? chapter,
    String? topic,
    bool shortOnly = false,
  }) async {
    final ps = ProgressService.instance;
    if (source == 'wrong') {
      final dueIds = ps.getDueSrsQuestionIds();
      if (dueIds.isNotEmpty) {
        for (final id in dueIds.take(shortOnly ? 15 : 1)) {
          final q = await DbService.instance.getQuestionById(id);
          if (q != null && (!shortOnly || q.stem.length <= 320)) return q;
        }
      }
      final wt = ps.state['wrongTries'];
      final ids = <String>{};
      if (wt is Map) {
        for (final bm in wt.values) {
          if (bm is Map) {
            for (final e in bm.entries) {
              if (e.value is List && (e.value as List).isNotEmpty) ids.add(e.key.toString());
            }
          }
        }
      }
      if (ids.isNotEmpty) {
        final list = ids.toList()..shuffle(Random());
        QuestionItem? shortestFallback;
        for (final pickId in list.take(shortOnly ? 18 : 1)) {
          final q = await DbService.instance.getQuestionById(pickId);
          if (q == null) continue;
          if (!shortOnly || q.stem.length <= 320) return q;
          if (shortestFallback == null || q.stem.length < shortestFallback.stem.length) {
            shortestFallback = q;
          }
        }
        if (shortestFallback != null) return shortestFallback;
      }
    }

    final hasSpecificBank = source == 'bank' && bankKey != null && bankKey.isNotEmpty && bankKey != '__all__';
    final effectiveTopic = (hasSpecificBank && topic != null && topic.isNotEmpty && topic != '__all__') ? topic : null;
    final metas = await DbService.instance.getQuestionMetas(
      bankKeys: hasSpecificBank ? [bankKey] : const [],
      chapter: (source == 'chapter' && chapter != null) ? chapter : null,
      topic: effectiveTopic,
    );
    if (metas.isEmpty) return null;
    final gradable = metas.where((m) => !m.missingAnswer).toList();
    final base = gradable.isNotEmpty ? gradable : metas;
    var filteredBase = base;
    if (shortOnly) {
      final shortPks = await DbService.instance.getShortQuestionPks(maxLen: 320);
      final shortList = base.where((m) => shortPks.contains(m.pk)).toList();
      if (shortList.isNotEmpty) filteredBase = shortList;
    }
    final unanswered = filteredBase.where((m) => ps.getAnswerByKeys(m.bankKey, m.qId) == null).toList();
    final pool = unanswered.isNotEmpty ? unanswered : filteredBase;
    final picked = pool[Random().nextInt(pool.length)];
    return DbService.instance.getQuestionByPk(picked.pk);
  }

  Future<void> syncNativeAll() async {
    if (!Platform.isAndroid) return;
    await init();
    try {
      final wQueue = <Map<String, dynamic>>[];
      for (int i = 0; i < 6; i++) {
        final item = await pickQuestionForSource(
          source: widgetSource,
          bankKey: widgetBank,
          chapter: widgetChapter,
          topic: widgetTopic,
          shortOnly: widgetShortOnly,
        );
        if (item == null) break;
        if (wQueue.any((e) => e['qId'] == item.qId)) continue;
        final optsLines = List.generate(
          item.options.length,
          (idx) => '${String.fromCharCode(65 + idx)}. ${item.options[idx]}',
        ).join('\n');
        final fullBody = '${item.stem}\n\n$optsLines';
        final clueList = item.clues.isNotEmpty ? item.clues : item.smartHints;
        final clueText = jsonEncode(clueList);
        wQueue.add({
          'title': '${item.bankName} · ${item.topic}',
          'subtitle': item.chapter,
          'body': fullBody,
          'clues': clueText,
          'qId': item.qId,
          'bankKey': item.bankKey,
          'options': item.options,
          'correctIdx': item.correctIdx ?? (item.correctMulti.isNotEmpty ? item.correctMulti.first : -1),
        });
      }
      final first = wQueue.isNotEmpty ? wQueue.first : null;
      await _ch.invokeMethod('updateWidget', {
        'title': first?['title'] ?? 'MedBoard IM Daily Study',
        'subtitle': first?['subtitle'] ?? 'Tap to solve a question',
        'body': first?['body'] ?? 'Tap to start today\'s board review!',
        'clues': first?['clues'] ?? '',
        'streak': '$streakDays',
        'progress': '$todaySolved/$dailyGoal',
        'qId': first?['qId'] ?? '',
        'bankKey': first?['bankKey'] ?? '',
        'optionsJson': jsonEncode(first?['options'] ?? []),
        'correctIdx': first?['correctIdx'] ?? -1,
        'queueJson': jsonEncode(wQueue),
      });

      final mq = await pickQuestionForSource(
        source: morningSource,
        bankKey: morningBank,
        chapter: morningChapter,
        topic: alertTopic,
        shortOnly: alertShortOnly,
      );
      final mqClueList = mq == null
          ? const <String>[]
          : (mq.clues.isNotEmpty ? mq.clues : mq.smartHints);
      final alertCluesPayload = mqClueList.join('||');
      // Persist in FlutterSharedPreferences so Imp2ReminderReceiver can read it directly too
      await _prefs.setString('alert_clues', alertCluesPayload);

      await _ch.invokeMethod('scheduleReminders', {
        'morningEnabled': morningEnabled,
        'morningHour': morningHour,
        'morningMinute': morningMinute,
        'eveningEnabled': eveningEnabled,
        'eveningHour': eveningHour,
        'eveningMinute': eveningMinute,
        'customRemindersJson': jsonEncode(customReminders.map((e) => e.toJson()).toList()),
        'morningTitle': mq != null ? '☀️ Morning Q · ${mq.topic}' : '☀️ Morning Board Question',
        'morningBody': mq != null
            ? (mq.stem.length > 220 ? '${mq.stem.substring(0, 220)}…' : mq.stem)
            : 'Start your morning with 1 quick Internal Medicine question!',
        'morningQId': mq?.qId ?? '',
        'morningBankKey': mq?.bankKey ?? '',
        'alert_clues': alertCluesPayload,
        'goalMetToday': todaySolved >= dailyGoal,
      });

      final gq = await pickQuestionForSource(
        source: gateSource,
        bankKey: gateBank,
        chapter: gateChapter,
        topic: gateTopic,
      );
      final gqClueList = gq == null
          ? const <String>[]
          : (gq.clues.isNotEmpty
              ? gq.clues
              : (gq.smartHints.isNotEmpty ? gq.smartHints : ['Focus on: ${gq.topic} (${gq.chapter})']));
      await _ch.invokeMethod('configureStudyGate', {
        'gateEnabled': gateEnabled,
        'gateFreq': gateFreq,
        'quietEnabled': quietEnabled,
        'quietStart': quietStart,
        'quietEnd': quietEnd,
        'gateQId': gq?.qId ?? '',
        'gateBankKey': gq?.bankKey ?? '',
        'gateTitle': gq != null ? '${gq.bankName} · ${gq.topic}' : 'MedBoard IM Unlock Question',
        'gateSubtitle': gq?.chapter ?? 'MedBoard IM',
        'gateBody': gq?.stem ?? '',
        'gateOptionsJson': jsonEncode(gq?.options ?? []),
        'gateCorrectIdx': gq?.correctIdx ?? (gq != null && gq.correctMulti.isNotEmpty ? gq.correctMulti.first : -1),
        'gateClues': gq == null ? '' : jsonEncode(gqClueList),
      });
    } catch (_) {}
  }

  Future<bool> hasOverlayPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      return (await _ch.invokeMethod<bool>('hasOverlayPermission')) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestOverlayPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('requestOverlayPermission');
    } catch (_) {}
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    if (!Platform.isAndroid) return true;
    try {
      return (await _ch.invokeMethod<bool>('isIgnoringBatteryOptimizations')) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  Future<void> requestNotificationPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('requestNotificationPermission');
    } catch (_) {}
  }

  Future<void> testMorningNotification() async {
    if (!Platform.isAndroid) return;
    await syncNativeAll();
    try {
      await _ch.invokeMethod('testMorningNotification');
    } catch (_) {}
  }

  Future<bool> testStudyGateOverlay() async {
    if (!Platform.isAndroid) return false;
    await syncNativeAll();
    try {
      return (await _ch.invokeMethod<bool>('testStudyGateOverlay')) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> snoozeStudyGate(int mins) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('snoozeStudyGate', mins);
    } catch (_) {}
  }

  Future<int> syncPendingNativeAnswers() async {
    if (!Platform.isAndroid) return 0;
    await init();
    try {
      final raw = await _ch.invokeMethod<String>('drainPendingAnswers');
      if (raw == null || raw.isEmpty || raw == '[]') return 0;
      final list = jsonDecode(raw) as List;
      int synced = 0;
      for (final item in list) {
        if (item is! Map) continue;
        final qId = (item['qId'] ?? '').toString();
        final bankKey = (item['bankKey'] ?? '').toString();
        final picked = (item['pickedIdx'] as num?)?.toInt() ?? -1;
        final isCorrect = item['isCorrect'] == true;
        if (qId.isEmpty || picked < 0) continue;
        final q = await DbService.instance.getQuestionById(qId, bankKey: bankKey.isEmpty ? null : bankKey);
        if (q == null) continue;
        if (isCorrect) {
          await ProgressService.instance.recordCorrect(q, picked);
        } else {
          await ProgressService.instance.recordWrong(q, picked);
        }
        await PomodoroService.instance.recordQuestionAnswer(isCorrect);
        await recordDailySolve(triggerNativeSync: false);
        synced++;
      }
      return synced;
    } catch (_) {
      return 0;
    }
  }

  Future<Map<String, String>?> getLaunchAction() async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _ch.invokeMethod<Map>('getLaunchAction');
      if (raw == null) return null;
      return raw.map((k, v) => MapEntry(k.toString(), v.toString()));
    } catch (_) {
      return null;
    }
  }

  void setNativeActionListener(void Function(Map<String, String> payload) onAction) {
    if (!Platform.isAndroid) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'onNativeAction' && call.arguments is Map) {
        final raw = call.arguments as Map;
        onAction(raw.map((k, v) => MapEntry(k.toString(), v.toString())));
      }
    });
  }

  Future<void> syncStreakFromCloud(int remoteStreak) async {
    await init();
    if (remoteStreak > streakDays) {
      streakDays = remoteStreak;
      await _prefs.setInt('hb_streak', streakDays);
      notifyListeners();
      try {
        await syncNativeAll();
      } catch (_) {}
    }
  }
}
