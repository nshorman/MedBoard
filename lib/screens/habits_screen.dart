import 'package:flutter/material.dart';
import '../data/db_service.dart';
import '../data/models.dart';
import '../services/app_strings.dart';
import '../services/habits_service.dart';
import 'study_gate_screen.dart';

class HabitsScreen extends StatefulWidget {
  final List<BankInfo> banks;
  final VoidCallback onChanged;

  const HabitsScreen({super.key, required this.banks, required this.onChanged});

  @override
  State<HabitsScreen> createState() => _HabitsScreenState();
}

class _HabitsScreenState extends State<HabitsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _hb = HabitsService.instance;
  List<String> _chapters = [];
  final Map<String, List<String>> _bankTopicsCache = {};
  bool _overlayGranted = false;
  bool _batteryExempt = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _loadMeta();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _ensureTopicsForBank(String? bankKey) async {
    if (bankKey == null || bankKey.isEmpty || bankKey == '__all__') return;
    if (_bankTopicsCache.containsKey(bankKey)) return;
    final rows = await DbService.instance.getTopics([bankKey], null);
    final topics = rows
        .map((r) => (r['topic'] ?? '').toString().trim())
        .where((t) => t.isNotEmpty)
        .toList();
    if (mounted) {
      setState(() => _bankTopicsCache[bankKey] = topics);
    }
  }

  Future<void> _loadMeta() async {
    await _hb.init();
    final ch = await DbService.instance.getChapters(const []);
    final ov = await _hb.hasOverlayPermission();
    final bat = await _hb.isIgnoringBatteryOptimizations();
    final banksToLoad = <String>{
      if (_hb.widgetBank != null && _hb.widgetBank!.isNotEmpty && _hb.widgetBank != '__all__') _hb.widgetBank!,
      if (_hb.morningBank != null && _hb.morningBank!.isNotEmpty && _hb.morningBank != '__all__') _hb.morningBank!,
      if (_hb.gateBank != null && _hb.gateBank!.isNotEmpty && _hb.gateBank != '__all__') _hb.gateBank!,
    };
    for (final bk in banksToLoad) {
      final rows = await DbService.instance.getTopics([bk], null);
      _bankTopicsCache[bk] = rows
          .map((r) => (r['topic'] ?? '').toString().trim())
          .where((t) => t.isNotEmpty)
          .toList();
    }
    if (mounted) {
      setState(() {
        _chapters = ch.map((e) => e['chapter'].toString()).toList();
        _overlayGranted = ov;
        _batteryExempt = bat;
      });
    }
  }

  Future<void> _saveAndSync(String msg) async {
    setState(() => _busy = true);
    try {
      await _hb.saveSettings();
      await _hb.syncNativeAll();
      widget.onChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.t('Could not save settings. Please retry.', 'تعذر حفظ الإعدادات. حاول مجدداً.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _fmtTime(int h, int m) {
    final tod = TimeOfDay(hour: h, minute: m);
    return tod.format(context);
  }

  Future<void> _addCustomReminderDialog() async {
    final labelCtrl = TextEditingController(text: S.t('Study Break', 'مراجعة سريعة'));
    TimeOfDay pickedTime = const TimeOfDay(hour: 14, minute: 0);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(S.t('⏰ Add Custom Alert', '⏰ إضافة تنبيه مخصص'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: labelCtrl,
                decoration: InputDecoration(
                  labelText: S.t('Alert Label (e.g. Lunch Review)', 'اسم التنبيه (مثال: مراجعة الظهر)'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.access_time),
                title: Text(S.t('Time', 'الساعة')),
                trailing: FilledButton.tonal(
                  onPressed: () async {
                    final t = await showTimePicker(context: ctx, initialTime: pickedTime);
                    if (t != null) setD(() => pickedTime = t);
                  },
                  child: Text(pickedTime.format(ctx)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(S.t('Cancel', 'إلغاء'))),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(S.t('Add', 'إضافة'))),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      await _hb.requestNotificationPermission();
      setState(() {
        _hb.customReminders.add(CustomReminder(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          label: labelCtrl.text.trim().isEmpty ? 'Study Reminder' : labelCtrl.text.trim(),
          hour: pickedTime.hour,
          minute: pickedTime.minute,
          enabled: true,
        ));
      });
    }
    labelCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('🔥 ${S.get('habits_hub')}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: S.get('widgets_tab')),
            Tab(text: S.get('alerts_tab')),
            Tab(text: S.get('gate_tab')),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _buildWidgetTab(),
          _buildRemindersTab(),
          _buildGateTab(),
        ],
      ),
    );
  }

  Widget _buildWidgetTab() {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          elevation: 0,
          color: cs.primaryContainer.withValues(alpha: 0.45),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(S.t('📱 Pick Widget Style from Home Screen (Launcher)', '📱 اختيار شكل الويدجت من الشاشة الرئيسية'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  S.t('Long-press your Android Home Screen → Widgets → MedBoard IM to pick any of the 4 live styles directly:', 'اضغط مطوّلاً على الشاشة الرئيسية في أندرويد ← Widgets ← MedBoard IM وستظهر لك 4 أشكال جاهزة لتختار منها مباشرة:'),
                  style: const TextStyle(fontSize: 12.5, height: 1.45),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: const [
                    Chip(label: Text('📜 Full Q (Sepia)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)), visualDensity: VisualDensity.compact),
                    Chip(label: Text('🌑 Full Q (Dark)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)), visualDensity: VisualDensity.compact),
                    Chip(label: Text('☀️ Full Q (Light)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)), visualDensity: VisualDensity.compact),
                    Chip(label: Text('⚡ Compact Streak', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)), visualDensity: VisualDensity.compact),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        _buildSourceSelector(
          label: S.t('Widget Question Source', 'مصدر أسئلة الويدجت'),
          source: _hb.widgetSource,
          bank: _hb.widgetBank,
          chapter: _hb.widgetChapter,
          topic: _hb.widgetTopic,
          onChanged: (src, bk, ch, tp) {
            setState(() {
              _hb.widgetSource = src;
              _hb.widgetBank = bk;
              _hb.widgetChapter = ch;
              _hb.widgetTopic = tp;
            });
            _ensureTopicsForBank(bk);
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(S.t('⚡ Short Questions Only (≤ 320 chars)', '⚡ أسئلة قصيرة فقط (مناسبة للويدجت)'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          subtitle: Text(S.t('Picks concise stems that fit cleanly on the home screen widget', 'يختار الأسئلة القصيرة لتظهر كاملة بوضوح على الويدجت'), style: const TextStyle(fontSize: 11.5)),
          value: _hb.widgetShortOnly,
          onChanged: (v) => setState(() => _hb.widgetShortOnly = v),
        ),
        const Divider(height: 24),
        Text(S.t('In-App Smart Reminder Bar & Daily Goal', 'شريط التذكير الذكي والهدف اليومي'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(S.t('Show Smart Streak & Goal Bar at Top of Screen', 'إظهار شريط السلسلة والهدف أعلى الشاشة')),
          value: _hb.showReminderBar,
          onChanged: (v) => setState(() => _hb.showReminderBar = v),
        ),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(S.t('Daily Goal:', 'الهدف اليومي:'), style: const TextStyle(fontWeight: FontWeight.w700)),
            ...[5, 10, 20, 40].map((g) => ChoiceChip(
                  label: Text('$g Qs/day'),
                  selected: _hb.dailyGoal == g,
                  onSelected: (_) => setState(() => _hb.dailyGoal = g),
                )),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : () => _saveAndSync(S.t('Settings saved & Home Widgets refreshed!', 'تم حفظ الإعدادات وتحديث جميع الويدجت على الشاشة الرئيسية!')),
          icon: const Icon(Icons.widgets_outlined),
          label: Text(S.t('Save & Refresh Home Widgets', 'حفظ وتحديث الويدجت')),
        ),
      ],
    );
  }

  Widget _buildRemindersTab() {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // 1. Morning Alerts
        Text(S.t('☀️ Morning Question Alert', '☀️ التنبيه الصباحي'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(S.t('Enable Morning Alert', 'تفعيل التنبيه الصباحي')),
          subtitle: Text(S.t('Sends a customized board question every morning', 'يرسل سؤالاً طبياً مخصصاً عند الاستيقاظ')),
          value: _hb.morningEnabled,
          onChanged: (v) async {
            if (v) await _hb.requestNotificationPermission();
            setState(() => _hb.morningEnabled = v);
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.wb_sunny_outlined),
          title: Text(S.t('Morning Alert Time', 'ساعة التنبيه الصباحي')),
          trailing: FilledButton.tonal(
            onPressed: () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(hour: _hb.morningHour, minute: _hb.morningMinute),
              );
              if (picked != null) {
                setState(() {
                  _hb.morningHour = picked.hour;
                  _hb.morningMinute = picked.minute;
                });
              }
            },
            child: Text(_fmtTime(_hb.morningHour, _hb.morningMinute)),
          ),
        ),
        const SizedBox(height: 6),
        _buildSourceSelector(
          label: S.t('Alert Question Source', 'مصدر أسئلة التنبيهات'),
          source: _hb.morningSource,
          bank: _hb.morningBank,
          chapter: _hb.morningChapter,
          topic: _hb.alertTopic,
          onChanged: (src, bk, ch, tp) {
            setState(() {
              _hb.morningSource = src;
              _hb.morningBank = bk;
              _hb.morningChapter = ch;
              _hb.alertTopic = tp;
            });
            _ensureTopicsForBank(bk);
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(S.t('⚡ Short Questions Only (≤ 320 chars)', '⚡ أسئلة قصيرة فقط (مناسبة للتنبيهات)'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          subtitle: Text(S.t('Picks concise stems that fit cleanly inside notification alerts', 'يختار الأسئلة القصيرة لتظهر كاملة داخل إشعار التنبيه'), style: const TextStyle(fontSize: 11.5)),
          value: _hb.alertShortOnly,
          onChanged: (v) => setState(() => _hb.alertShortOnly = v),
        ),
        const Divider(height: 24),

        // 2. Evening Alerts
        Text(S.t('🌙 Evening Streak-Saver Alert', '🌙 التنبيه المسائي لحماية السلسلة'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(S.t('Enable Evening Alert', 'تفعيل التنبيه المسائي')),
          subtitle: Text(S.t('Nudges before midnight (auto-silences if daily goal is met)', 'يذكّرك قبل منتصف الليل (يصمت تلقائياً إذا أكملت هدفك اليومي)')),
          value: _hb.eveningEnabled,
          onChanged: (v) async {
            if (v) await _hb.requestNotificationPermission();
            setState(() => _hb.eveningEnabled = v);
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.nights_stay_outlined),
          title: Text(S.t('Evening Alert Time', 'ساعة التنبيه المسائي')),
          trailing: FilledButton.tonal(
            onPressed: () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(hour: _hb.eveningHour, minute: _hb.eveningMinute),
              );
              if (picked != null) {
                setState(() {
                  _hb.eveningHour = picked.hour;
                  _hb.eveningMinute = picked.minute;
                });
              }
            },
            child: Text(_fmtTime(_hb.eveningHour, _hb.eveningMinute)),
          ),
        ),
        const Divider(height: 24),

        // 3. Custom Extra Timed Alerts
        Row(
          children: [
            Expanded(
              child: Text(S.t('⏰ Custom Timed Alerts', '⏰ تنبيهات أخرى مخصصة'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
            ),
            FilledButton.tonalIcon(
              onPressed: _addCustomReminderDialog,
              icon: const Icon(Icons.add_alarm, size: 18),
              label: Text(S.t('Add Alert', 'إضافة تنبيه')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_hb.customReminders.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              S.t('No custom alerts yet — tap "Add Alert" to pick any time (e.g. 1:30 PM or 5:00 PM).', 'لا توجد تنبيهات إضافية بعد — اضغط "إضافة تنبيه" لاختيار أي ساعة (مثلاً الظهر 1:30 أو العصر 5:00).'),
              style: const TextStyle(fontSize: 12),
            ),
          )
        else
          ..._hb.customReminders.asMap().entries.map((entry) {
            final idx = entry.key;
            final rem = entry.value;
            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
              child: ListTile(
                dense: true,
                leading: Switch(
                  value: rem.enabled,
                  onChanged: (v) => setState(() => rem.enabled = v),
                ),
                title: Text(rem.label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                subtitle: InkWell(
                  onTap: () async {
                    final t = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(hour: rem.hour, minute: rem.minute),
                    );
                    if (t != null) {
                      setState(() {
                        rem.hour = t.hour;
                        rem.minute = t.minute;
                      });
                    }
                  },
                  child: Text('🕒 ${_fmtTime(rem.hour, rem.minute)} (${S.t('Tap to change time', 'اضغط لتغيير الساعة')})', style: TextStyle(color: cs.primary, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () => setState(() => _hb.customReminders.removeAt(idx)),
                ),
              ),
            );
          }),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : () => _saveAndSync(S.t('All alerts saved & scheduled!', 'تم حفظ وجدولة جميع التنبيهات بنجاح!')),
          icon: const Icon(Icons.notifications_active_outlined),
          label: Text(S.t('Save & Schedule All Alerts', 'حفظ وجدولة جميع التنبيهات')),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () async {
            await _hb.requestNotificationPermission();
            await _hb.saveSettings();
            await _hb.testMorningNotification();
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.t('Test notification sent!', 'تم إرسال إشعار تجريبي الآن!'))));
            }
          },
          icon: const Icon(Icons.send_outlined),
          label: Text(S.t('Send Test Notification Now', 'إرسال إشعار تجريبي الآن')),
        ),
      ],
    );
  }

  Widget _buildGateTab() {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          elevation: 0,
          color: _overlayGranted ? Colors.green.withValues(alpha: 0.12) : cs.errorContainer.withValues(alpha: 0.45),
          child: ListTile(
            leading: Icon(_overlayGranted ? Icons.check_circle : Icons.warning_amber_rounded),
            title: Text(
              _overlayGranted ? S.t('1. Overlay Permission Granted ✓', '1. إذن الظهور فوق التطبيقات مفعّل ✓') : S.t('1. Display Over Other Apps Required', '1. إذن الظهور فوق التطبيقات مطلوب'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            subtitle: Text(
              S.t('Allows showing the interactive MCQ popup immediately after phone unlock.', 'يسمح بعرض نافذة السؤال السريعة فور فتح قفل الهاتف بدون تعليق.'),
              style: const TextStyle(fontSize: 11.5),
            ),
            trailing: OutlinedButton(
              onPressed: () async {
                await _hb.requestOverlayPermission();
                await Future.delayed(const Duration(seconds: 1));
                final ok = await _hb.hasOverlayPermission();
                if (mounted) setState(() => _overlayGranted = ok);
              },
              child: Text(_overlayGranted ? S.t('Check', 'فحص') : S.t('Grant', 'تفعيل')),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Card(
          elevation: 0,
          color: _batteryExempt ? Colors.green.withValues(alpha: 0.12) : Colors.orange.withValues(alpha: 0.16),
          child: ListTile(
            leading: Icon(_batteryExempt ? Icons.battery_charging_full : Icons.battery_alert),
            title: Text(
              _batteryExempt ? S.t('2. Battery Unrestricted ✓', '2. استثناء البطارية مفعّل ✓') : S.t('2. Ignore Battery Optimization (Important)', '2. استثناء توفير البطارية (مهم جداً)'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            subtitle: Text(
              S.t('Prevents Android (Xiaomi/Samsung) from stopping the unlock service in the background.', 'يمنع نظام أندرويد (Xiaomi/Samsung) من إيقاف خدمة فتح القفل في الخلفية.'),
              style: const TextStyle(fontSize: 11.5),
            ),
            trailing: OutlinedButton(
              onPressed: () async {
                await _hb.requestIgnoreBatteryOptimizations();
                await Future.delayed(const Duration(seconds: 1));
                final ok = await _hb.isIgnoringBatteryOptimizations();
                if (mounted) setState(() => _batteryExempt = ok);
              },
              child: Text(_batteryExempt ? S.t('Check', 'فحص') : S.t('Allow', 'سماح')),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(S.t('🔓 Enable Unlock Study Gate', '🔓 تفعيل سؤال فتح القفل'), style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(S.t('Shows an interactive floating MCQ right after phone unlock', 'يعرض سؤالاً تفاعلياً عائماً فور فتح قفل الشاشة')),
          value: _hb.gateEnabled,
          onChanged: (v) async {
            if (v) await _hb.requestNotificationPermission();
            setState(() => _hb.gateEnabled = v);
          },
        ),
        const SizedBox(height: 8),
        Text(S.t('Trigger Frequency', 'تكرار الظهور'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ('morning', S.t('☀️ First Unlock Only', '☀️ أول فتح صباحاً')),
            ('2h', S.t('⏱️ Every 2 Hours', '⏱️ كل ساعتين')),
            ('4h', S.t('⏱️ Every 4 Hours', '⏱️ كل 4 ساعات')),
            ('always', S.t('🔥 Every Unlock', '🔥 كل فتح للشاشة')),
          ]
              .map((f) => ChoiceChip(
                    label: Text(f.$2, style: const TextStyle(fontSize: 12)),
                    selected: _hb.gateFreq == f.$1,
                    onSelected: (_) => setState(() => _hb.gateFreq = f.$1),
                  ))
              .toList(),
        ),
        const SizedBox(height: 12),
        _buildSourceSelector(
          label: S.t('Study Gate Question Source', 'مصدر أسئلة قفل الشاشة'),
          source: _hb.gateSource,
          bank: _hb.gateBank,
          chapter: _hb.gateChapter,
          topic: _hb.gateTopic,
          onChanged: (src, bk, ch, tp) {
            setState(() {
              _hb.gateSource = src;
              _hb.gateBank = bk;
              _hb.gateChapter = ch;
              _hb.gateTopic = tp;
            });
            _ensureTopicsForBank(bk);
          },
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(S.t('🌙 Enable Quiet Hours', '🌙 تفعيل ساعات الهدوء'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
          subtitle: Text(S.t('Pause unlock prompts during sleep hours', 'إيقاف السؤال تلقائياً خلال ساعات النوم المحددة')),
          value: _hb.quietEnabled,
          onChanged: (v) => setState(() => _hb.quietEnabled = v),
        ),
        if (_hb.quietEnabled) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: _hb.quietStart,
                  isDense: true,
                  decoration: InputDecoration(labelText: S.t('Quiet Start', 'بداية الهدوء'), border: const OutlineInputBorder()),
                  items: [21, 22, 23, 0, 1].map((h) => DropdownMenuItem(value: h, child: Text('$h:00'))).toList(),
                  onChanged: (v) => setState(() => _hb.quietStart = v ?? 23),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: _hb.quietEnd,
                  isDense: true,
                  decoration: InputDecoration(labelText: S.t('Quiet End', 'نهاية الهدوء'), border: const OutlineInputBorder()),
                  items: [5, 6, 7, 8, 9].map((h) => DropdownMenuItem(value: h, child: Text('$h:00'))).toList(),
                  onChanged: (v) => setState(() => _hb.quietEnd = v ?? 6),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : () => _saveAndSync(_hb.gateEnabled ? S.t('Unlock Study Gate enabled!', 'تم تفعيل خدمة فتح القفل بنجاح!') : S.t('Unlock Study Gate disabled.', 'تم إيقاف خدمة فتح القفل.')),
          icon: const Icon(Icons.lock_open_rounded),
          label: Text(S.t('Save & Start Unlock Gate', 'حفظ وتشغيل خدمة فتح القفل')),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () async {
            if (!_overlayGranted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.t('Please grant Overlay permission first.', 'فعّل إذن الظهور فوق التطبيقات أولاً'))));
              return;
            }
            await _hb.saveSettings();
            await _hb.testStudyGateOverlay();
          },
          icon: const Icon(Icons.layers_outlined),
          label: Text(S.t('⚡ Test Live Floating Overlay Now', '⚡ تجربة النافذة العائمة الحقيقية الآن')),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () async {
            final q = await _hb.pickQuestionForSource(
              source: _hb.gateSource,
              bankKey: _hb.gateBank,
              chapter: _hb.gateChapter,
              topic: _hb.gateTopic,
            );
            if (!mounted || q == null) return;
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => StudyGateScreen(question: q)));
          },
          icon: const Icon(Icons.visibility_outlined),
          label: Text(S.t('In-App Preview', 'معاينة داخل التطبيق')),
        ),
      ],
    );
  }

  Widget _buildSourceSelector({
    required String label,
    required String source,
    required String? bank,
    required String? chapter,
    required String topic,
    required void Function(String src, String? bk, String? ch, String tp) onChanged,
  }) {
    final validBank = (bank != null && bank.isNotEmpty && bank != '__all__' && widget.banks.any((b) => b.key == bank)) ? bank : null;
    final bankTopics = validBank != null ? (_bankTopicsCache[validBank] ?? const <String>[]) : const <String>[];
    final effectiveTopic = (topic == '__all__' || bankTopics.contains(topic)) ? topic : '__all__';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          value: source,
          isDense: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          items: [
            DropdownMenuItem(value: 'all', child: Text(S.t('All 14 Banks (Smart Unanswered)', 'كل البنوك الـ14 (غير المحلولة ذكياً)'))),
            DropdownMenuItem(value: 'wrong', child: Text('Wrong Questions Only (Spaced Review)')),
            DropdownMenuItem(value: 'chapter', child: Text('Specific Chapter / Specialty')),
            DropdownMenuItem(value: 'bank', child: Text('Specific Q-Bank')),
          ],
          onChanged: (v) => onChanged(v ?? 'all', bank, chapter, topic),
        ),
        if (source == 'chapter' && _chapters.isNotEmpty) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            value: _chapters.contains(chapter) ? chapter : null,
            isDense: true,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Select Chapter', border: OutlineInputBorder()),
            items: [
              const DropdownMenuItem(value: null, child: Text('Any Chapter')),
              ..._chapters.map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))),
            ],
            onChanged: (v) => onChanged(source, bank, v, topic),
          ),
        ],
        if (source == 'bank' && widget.banks.isNotEmpty) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            value: validBank,
            isDense: true,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Select Q-Bank', border: OutlineInputBorder()),
            items: [
              const DropdownMenuItem(value: null, child: Text('Any Bank')),
              ...widget.banks.map((b) => DropdownMenuItem(value: b.key, child: Text(b.name, overflow: TextOverflow.ellipsis))),
            ],
            onChanged: (v) => onChanged(source, v, chapter, '__all__'),
          ),
          if (validBank != null) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: effectiveTopic,
              isDense: true,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: S.t('Select Topic (Scoped to Bank)', 'اختر الموضوع (من هذا البنك فقط)'),
                border: const OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem(
                  value: '__all__',
                  child: Text(S.t('All Topics in Selected Bank', 'جميع مواضيع البنك المختار')),
                ),
                ...bankTopics.map((t) => DropdownMenuItem(value: t, child: Text(t, overflow: TextOverflow.ellipsis))),
              ],
              onChanged: (v) => onChanged(source, validBank, chapter, v ?? '__all__'),
            ),
          ],
        ],
      ],
    );
  }
}
