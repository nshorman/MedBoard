import 'package:flutter/material.dart';
import '../data/db_service.dart';
import '../data/models.dart';
import '../services/app_strings.dart';
import '../services/firebase_service.dart';
import '../services/progress_service.dart';

class AdminScreen extends StatefulWidget {
  final ValueChanged<QuestionItem> onOpenQuestion;
  final VoidCallback? onPendingChanged;
  const AdminScreen({super.key, required this.onOpenQuestion, this.onPendingChanged});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  // Settings state
  late bool _trialEnabled;
  late TextEditingController _trialLimitCtrl;
  late bool _allowSignups;
  late bool _requireApproval;
  late int _maxDevices;
  late bool _maintMode;
  late TextEditingController _maintMsgCtrl;
  late TextEditingController _annCtrl;
  late TextEditingController _aiProxyCtrl;
  late TextEditingController _supportNoteCtrl;
  late String _annType;
  late bool _enableAI;
  late bool _enableExam;
  late bool _enableAnalytics;
  late bool _enableSearch;
  bool _savingCfg = false;

  // Users & Reports state
  bool _loadingUsers = true;
  List<Map<String, dynamic>> _users = [];
  final TextEditingController _userSearchCtrl = TextEditingController();
  String _userQuery = '';
  bool _approvingAll = false;
  String? _usersErr;

  bool _loadingReports = true;
  List<Map<String, dynamic>> _reports = [];
  String _reportFilter = 'open'; // open | all | reports | suggestions | wrong_topic | resolved
  String? _reportsErr;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    final c = ProgressService.instance.config;
    _trialEnabled = c.trialEnabled;
    _trialLimitCtrl = TextEditingController(text: '${c.trialLimit}');
    _allowSignups = c.allowSignups;
    _requireApproval = c.requireApproval;
    _maxDevices = [0, 1, 2, 3].contains(c.maxDevices) ? c.maxDevices : 3;
    _maintMode = c.maintenanceMode;
    _maintMsgCtrl = TextEditingController(text: c.maintenanceMsg);
    _annCtrl = TextEditingController(text: c.announcementText);
    _aiProxyCtrl = TextEditingController(text: c.aiProxyUrl);
    _supportNoteCtrl = TextEditingController(text: c.supportNote);
    _annType = ['info', 'success', 'warn'].contains(c.announcementType) ? c.announcementType : 'info';
    _enableAI = c.enableAI;
    _enableExam = c.enableExam;
    _enableAnalytics = c.enableAnalytics;
    _enableSearch = c.enableSearch;
    _loadUsers();
    _loadReports();
  }

  @override
  void dispose() {
    _userSearchCtrl.dispose();
    _tabs.dispose();
    _trialLimitCtrl.dispose();
    _maintMsgCtrl.dispose();
    _annCtrl.dispose();
    _aiProxyCtrl.dispose();
    _supportNoteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadUsers() async {
    setState(() {
      _loadingUsers = true;
      _usersErr = null;
    });
    try {
      final list = await FirebaseService.instance.fetchAllUsers();
      if (mounted) {
        setState(() {
          _users = list;
      FirebaseService.instance.pendingUsersCount = list.where((u) => u['active'] != true).length;
      widget.onPendingChanged?.call();
          _loadingUsers = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _usersErr = '$e';
          _loadingUsers = false;
        });
      }
    }
  }

  Future<void> _loadReports() async {
    setState(() {
      _loadingReports = true;
      _reportsErr = null;
    });
    try {
      final list = await FirebaseService.instance.fetchReports();
      if (mounted) {
        setState(() {
          _reports = list;
          _loadingReports = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _reportsErr = '$e';
          _loadingReports = false;
        });
      }
    }
  }

  Future<void> _saveConfig() async {
    setState(() => _savingCfg = true);
    final cfg = SiteConfig(
      trialEnabled: _trialEnabled,
      trialLimit: int.tryParse(_trialLimitCtrl.text.trim()) ?? 20,
      allowSignups: _allowSignups,
      requireApproval: _requireApproval,
      maxDevices: _maxDevices,
      maintenanceMode: _maintMode,
      maintenanceMsg: _maintMsgCtrl.text.trim(),
      announcementText: _annCtrl.text.trim(),
      announcementType: _annType,
      supportNote: _supportNoteCtrl.text.trim(),
      aiProxyUrl: _aiProxyCtrl.text.trim(),
      enableAI: _enableAI,
      enableExam: _enableExam,
      enableAnalytics: _enableAnalytics,
      enableSearch: _enableSearch,
    );
    final err = await FirebaseService.instance.saveRemoteConfig(cfg);
    if (!mounted) return;
    setState(() => _savingCfg = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err ?? S.t('Site configuration saved & synced to cloud.', 'تم حفظ إعدادات الموقع ومزامنتها.'))),
    );
  }

  String _formatLastSeen(int ms, int now) {
    if (ms <= 0) return S.t('Never seen', 'لم يظهر بعد');
    final diffSec = ((now - ms) / 1000).floor();
    if (diffSec < 300) return S.t('Online now', 'متصل الآن');
    if (diffSec < 3600) return S.t('Last seen ${(diffSec / 60).floor()}m ago', 'آخر ظهور قبل ${(diffSec / 60).floor()} د');
    if (diffSec < 86400) return S.t('Last seen ${(diffSec / 3600).floor()}h ago', 'آخر ظهور قبل ${(diffSec / 3600).floor()} س');
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mi = dt.minute.toString().padLeft(2, '0');
    return S.t('Last seen ${dt.year}-$mm-$dd $hh:$mi', 'آخر ظهور ${dt.year}-$mm-$dd $hh:$mi');
  }

  String _formatDate(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final openCnt = _reports.where((r) => r['status'] != 'resolved').length;
    final pendingCnt = _users.where((u) => u['active'] != true).length;
    final usersTabText = pendingCnt > 0
        ? S.t('Users (${_users.length} · $pendingCnt pending)', 'المستخدمون (${_users.length} · $pendingCnt معلق)')
        : S.t('Users (${_users.length})', 'المستخدمون (${_users.length})');

    return Scaffold(
      appBar: AppBar(
        title: Text(
          S.t('🛡️ Admin Panel (${FirebaseService.instance.isSuperAdmin ? 'Phoenix' : 'Co-Admin'})', '🛡️ لوحة التحكم (Admin)'),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: false,
          tabs: [
            Tab(text: S.t('Settings', 'الإعدادات')),
            Tab(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text(usersTabText, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                  if (pendingCnt > 0) ...[
                    const SizedBox(width: 4),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                    ),
                  ],
                ],
              ),
            ),
            Tab(text: S.t('🚩 Reports ($openCnt)', '🚩 البلاغات ($openCnt)')),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _buildSettingsTab(),
          _buildUsersTab(pendingCnt),
          _buildReportsTab(),
        ],
      ),
    );
  }

  Widget _buildSettingsTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        SwitchListTile(
          title: Text(S.t('Free Trial Gate Enabled', 'تفعيل الفترة التجريبية'), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(S.t('Require sign-in after guest views trial limit questions', 'طلب تسجيل الدخول بعد انتهاء عدد الأسئلة التجريبية')),
          value: _trialEnabled,
          onChanged: (v) => setState(() => _trialEnabled = v),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: TextField(
            controller: _trialLimitCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: S.t('Guest Free Trial Question Limit', 'حد الأسئلة التجريبية للزائر'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        SwitchListTile(
          title: Text(S.t('Allow New Sign-Ups', 'السماح بالتسجيل الجديد'), style: const TextStyle(fontWeight: FontWeight.w700)),
          value: _allowSignups,
          onChanged: (v) => setState(() => _allowSignups = v),
        ),
        SwitchListTile(
          title: Text(S.t('Require Admin Approval', 'يتطلب موافقة الإدارة'), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(S.t('New accounts stay in Trial Mode until approved here', 'يبقى الحساب الجديد في الوضع التجريبي لحين التفعيل هنا')),
          value: _requireApproval,
          onChanged: (v) => setState(() => _requireApproval = v),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: DropdownButtonFormField<int>(
            value: [0, 1, 2, 3].contains(_maxDevices) ? _maxDevices : 3,
            decoration: InputDecoration(
              labelText: S.t('Active Device Limit per Account', 'الحد الأقصى للأجهزة النشطة لكل حساب'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              DropdownMenuItem(value: 0, child: Text(S.t('Unlimited Devices', 'أجهزة غير محدودة'))),
              DropdownMenuItem(value: 1, child: Text(S.t('1 Device Only', 'جهاز واحد فقط'))),
              DropdownMenuItem(value: 2, child: Text(S.t('2 Devices Max', 'جهازان كحد أقصى'))),
              DropdownMenuItem(value: 3, child: Text(S.t('3 Devices Max (Recommended Default)', '3 أجهزة كحد أقصى (الافتراضي الموصى به)'))),
            ],
            onChanged: (v) => setState(() => _maxDevices = v ?? 3),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            controller: _annCtrl,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: S.t('Global Announcement Banner (leave empty to hide)', 'إعلان عام للتطبيق (اتركه فارغاً للإخفاء)'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            controller: _aiProxyCtrl,
            decoration: InputDecoration(
              labelText: S.t('Default AI Proxy URL (Cloudflare Worker)', 'رابط خادم AI الافتراضي (Cloudflare Worker)'),
              hintText: 'https://imp2-ai.yourname.workers.dev',
              helperText: S.t('Enables zero-key AI Tutor for all users (personal key still supported)', 'يفعّل AI Tutor لجميع المستخدمين بدون مفتاح'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: DropdownButtonFormField<String>(
            value: _annType,
            decoration: InputDecoration(
              labelText: S.t('Announcement Style', 'نمط الإعلان'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              DropdownMenuItem(value: 'info', child: Text(S.t('ℹ️ Info', 'ℹ️ معلومة'))),
              DropdownMenuItem(value: 'success', child: Text(S.t('✅ Success', '✅ نجاح'))),
              DropdownMenuItem(value: 'warn', child: Text(S.t('⚠️ Warning', '⚠️ تنبيه'))),
            ],
            onChanged: (v) => setState(() => _annType = v ?? 'info'),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: TextField(
            controller: _supportNoteCtrl,
            decoration: InputDecoration(
              labelText: S.t('Contact / Support Note (Sign-In & Trial Lock)', 'ملاحظة التواصل والدعم'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        const Divider(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            S.t('🧩 Site Modules (Enable / Disable)', '🧩 أقسام الموقع (تفعيل / إيقاف للمستخدمين)'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        SwitchListTile(title: Text(S.t('🤖 AI Medical Tutor', '🤖 المساعد الذكي AI Tutor')), value: _enableAI, onChanged: (v) => setState(() => _enableAI = v)),
        SwitchListTile(title: Text(S.t('⏱️ Timed Exam Simulator', '⏱️ محاكي الاختبار المؤقت')), value: _enableExam, onChanged: (v) => setState(() => _enableExam = v)),
        SwitchListTile(title: Text(S.t('📊 Analytics & Weak Areas', '📊 الإحصائيات ونقاط الضعف')), value: _enableAnalytics, onChanged: (v) => setState(() => _enableAnalytics = v)),
        SwitchListTile(title: Text(S.t('🔍 Instant Search', '🔍 البحث الفوري')), value: _enableSearch, onChanged: (v) => setState(() => _enableSearch = v)),
        const Divider(height: 18),
        SwitchListTile(
          title: Text(S.t('Maintenance Mode', 'وضع الصيانة'), style: const TextStyle(fontWeight: FontWeight.w700)),
          value: _maintMode,
          onChanged: (v) => setState(() => _maintMode = v),
        ),
        if (_maintMode)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: TextField(
              controller: _maintMsgCtrl,
              decoration: InputDecoration(
                labelText: S.t('Maintenance Message', 'رسالة الصيانة'),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: FilledButton.icon(
            onPressed: _savingCfg ? null : _saveConfig,
            icon: _savingCfg
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.cloud_upload_outlined),
            label: Text(S.t('Save Site Configuration', 'حفظ إعدادات الموقع')),
          ),
        ),
      ],
    );
  }

  Widget _statPill(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color)),
      );

  Future<void> _approveAllPending(List<Map<String, dynamic>> pendingList) async {
    if (_approvingAll || pendingList.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.t('Approve All Pending Users?', 'قبول جميع المستخدمين المعلقين؟')),
        content: Text(S.t(
          'Activate all ${pendingList.length} pending account(s) now?',
          'تفعيل جميع الحسابات المعلقة (${pendingList.length} حساب) دفعة واحدة الآن؟',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(S.t('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(S.t('Approve All', 'قبول الكل'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _approvingAll = true);
    try {
      for (final u in pendingList) {
        final uid = u['uid']?.toString() ?? '';
        if (uid.isEmpty) continue;
        final err = await FirebaseService.instance.setUserActive(uid, true);
        if (err == null) u['active'] = true;
      }
      FirebaseService.instance.pendingUsersCount = _users.where((u) => u['active'] != true).length;
      widget.onPendingChanged?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.t('All ${pendingList.length} pending users approved!', 'تم قبول جميع المستخدمين المعلقين (${pendingList.length})!'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _approvingAll = false);
    }
  }

  Widget _buildUsersTab(int pendingCnt) {
    if (_loadingUsers) return const Center(child: CircularProgressIndicator());
    if (_usersErr != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(S.t('Error loading users: $_usersErr', 'خطأ في تحميل المستخدمين: $_usersErr')),
            const SizedBox(height: 8),
            FilledButton(onPressed: _loadUsers, child: Text(S.t('Retry', 'إعادة المحاولة'))),
          ],
        ),
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final qLow = _userQuery.trim().toLowerCase();
    final filtered = qLow.isEmpty
        ? _users
        : _users.where((u) {
            final uname = (u['username'] ?? '').toString().toLowerCase();
            final uemail = (u['email'] ?? '').toString().toLowerCase();
            final uid = (u['uid'] ?? '').toString().toLowerCase();
            return uname.contains(qLow) || uemail.contains(qLow) || uid.contains(qLow);
          }).toList();
    final pendingList = filtered.where((u) => u['active'] != true).toList();
    final activeList = filtered.where((u) => u['active'] == true).toList();
    final ordered = [...pendingList, ...activeList];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: TextField(
            controller: _userSearchCtrl,
            decoration: InputDecoration(
              hintText: S.t('Search users by name or email…', 'ابحث عن مستخدم بالاسم أو البريد…'),
              prefixIcon: const Icon(Icons.search, size: 19),
              suffixIcon: _userQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _userSearchCtrl.clear();
                        setState(() => _userQuery = '');
                      },
                    )
                  : null,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _userQuery = v),
          ),
        ),
        if (pendingList.isNotEmpty)
          Container(
            margin: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.red.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                const Icon(Icons.pending_actions, color: Colors.red, size: 19),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    S.t(
                      'Pending Approval (${pendingList.length})',
                      'بانتظار الموافقة (${pendingList.length})',
                    ),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.red.shade800),
                  ),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: _approvingAll ? null : () => _approveAllPending(pendingList),
                  icon: _approvingAll
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.done_all, size: 16),
                  label: Text(S.t('Approve All', 'قبول الكل'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadUsers,
            child: ordered.isEmpty
                ? Center(child: Text(S.t('No users match your search.', 'لا يوجد مستخدمون مطابقون للبحث.')))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                    itemCount: ordered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final u = ordered[idx];
          final active = u['active'] == true;
          final devs = (u['devices'] as List).cast<Map<String, dynamic>>();
          final email = (u['email'] as String? ?? '').toLowerCase();
          final isPhoenix = email == 'phoenix@imp2.app';
          final subMonthsRaw = (u['subMonths'] as int?) ?? 1;
          final subMonths = [1, 3, 6, 12, -1, 0].contains(subMonthsRaw) ? subMonthsRaw : 1;
          final subExp = (u['subExpiresAt'] as int?) ?? 0;
          final isExpired = !isPhoenix && (subMonths == 0 || (subExp > 0 && now > subExp));
          final isLifetime = isPhoenix || subMonths == -1 || (subMonths > 0 && subExp == 0);

          final String expiryLabel;
          final Color expiryColor;
          if (isLifetime) {
            expiryLabel = S.t('∞ Lifetime', '∞ مدى الحياة');
            expiryColor = Colors.teal.shade700;
          } else if (isExpired) {
            expiryLabel = subExp > 0
                ? S.t('Expired (${_formatDate(subExp)})', 'منتهي (${_formatDate(subExp)})')
                : S.t('Expired', 'منتهي');
            expiryColor = Colors.red.shade800;
          } else {
            expiryLabel = S.t('Expires: ${_formatDate(subExp)}', 'ينتهي: ${_formatDate(subExp)}');
            expiryColor = Colors.indigo.shade700;
          }

          return Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${u['username']}${isPhoenix ? ' 🛡️' : (u['role'] == 'admin' ? ' 🛡️ Co-Admin' : '')}',
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                            ),
                            if (FirebaseService.isRealEmail(email))
                              Text(
                                email,
                                style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: active ? Colors.green.withValues(alpha: 0.15) : Colors.red.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          active ? S.t('Approved', 'مقبول') : S.t('Pending / Suspended', 'معلق / موقوف'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: active ? Colors.green.shade800 : Colors.red.shade800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _statPill('📊 ${u['answeredCount']}', Colors.blue.shade800),
                      _statPill('✅ ${u['correctCount'] ?? 0}', Colors.green.shade800),
                      _statPill('❌ ${u['wrongCount'] ?? 0}', Colors.red.shade800),
                      _statPill('📝 ${u['notesCount']}', Theme.of(context).colorScheme.onSurfaceVariant),
                      _statPill('📱 ${devs.length}', Colors.deepPurple.shade700),
                      _statPill(expiryLabel, expiryColor),
                      Builder(builder: (_) {
                        final ls = (u['lastSeen'] as int?) ?? (u['updatedAt'] as int?) ?? 0;
                        final isOnline = ls > 0 && (now - ls) < 300000;
                        return _statPill(
                          '${isOnline ? '🟢' : '🕒'} ${_formatLastSeen(ls, now)}',
                          isOnline ? Colors.green.shade800 : Theme.of(context).colorScheme.onSurfaceVariant,
                        );
                      }),
                    ],
                  ),
                  if (devs.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      title: Text(
                        S.t('📱 Devices (${devs.length})', '📱 الأجهزة (${devs.length})'),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: devs
                                .map((d) => Chip(
                                      label: Text('${d['label'] ?? 'Device'}', style: const TextStyle(fontSize: 10.5)),
                                      visualDensity: VisualDensity.compact,
                                    ))
                                .toList(),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (!isPhoenix && (FirebaseService.instance.isSuperAdmin || u['role'] != 'admin')) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      value: subMonths,
                      isDense: true,
                      decoration: InputDecoration(
                        labelText: S.t('Subscription Duration', 'مدة الاشتراك'),
                        border: const OutlineInputBorder(),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      items: [
                        DropdownMenuItem(value: 1, child: Text(S.t('1 Month (Default)', 'شهر واحد (افتراضي)'))),
                        DropdownMenuItem(value: 3, child: Text(S.t('3 Months', '3 أشهر'))),
                        DropdownMenuItem(value: 6, child: Text(S.t('6 Months', '6 أشهر'))),
                        DropdownMenuItem(value: 12, child: Text(S.t('12 Months', '12 شهراً'))),
                        DropdownMenuItem(value: -1, child: Text(S.t('Lifetime (∞)', 'مدى الحياة (∞)'))),
                        DropdownMenuItem(value: 0, child: Text(S.t('Expired (Block Access)', 'منتهي (إيقاف الوصول)'))),
                      ],
                      onChanged: (v) async {
                        if (v == null) return;
                        final err = await FirebaseService.instance.setUserSubscription(u['uid'] as String, v);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(err ?? S.t('Subscription updated.', 'تم تحديث مدة الاشتراك.'))),
                          );
                          _loadUsers();
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                          onPressed: () async {
                            final err = await FirebaseService.instance.setUserActive(u['uid'] as String, !active);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    err ??
                                        (active
                                            ? S.t('User suspended.', 'تم إيقاف المستخدم.')
                                            : S.t('User approved & activated.', 'تمت الموافقة وتفعيل المستخدم.')),
                                  ),
                                ),
                              );
                              _loadUsers();
                            }
                          },
                          child: Text(
                            active ? S.t('Suspend', 'إيقاف') : S.t('Approve / Activate', 'موافقة / تفعيل'),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                          onPressed: () async {
                            final err = await FirebaseService.instance.clearUserDevices(u['uid'] as String);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(err ?? S.t('User devices reset.', 'تم تصفير أجهزة المستخدم.'))),
                              );
                              _loadUsers();
                            }
                          },
                          icon: const Icon(Icons.devices_other, size: 15),
                          label: Text(
                            S.t('Reset Devices (${devs.length})', 'تصفير الأجهزة (${devs.length})'),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        if (FirebaseService.instance.isSuperAdmin && !isPhoenix)
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              foregroundColor: u['role'] == 'admin' ? Colors.deepOrange : Theme.of(context).colorScheme.primary,
                            ),
                            onPressed: () async {
                              final isCo = u['role'] == 'admin';
                              final nextRole = isCo ? 'user' : 'admin';
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  title: Text(isCo ? S.t('Remove Co-Admin?', 'إزالة صلاحية الأدمن المساعد؟') : S.t('Appoint Co-Admin?', 'تعيين كأدمن مساعد؟')),
                                  content: Text(
                                    isCo
                                        ? S.t('Remove Admin Panel access from ${u['username']}?', 'إلغاء صلاحية لوحة الإدارة عن ${u['username']}؟')
                                        : S.t('Grant ${u['username']} Co-Admin access to approve users, manage subscriptions, and review reports? (Cannot delete Phoenix or appoint other admins.)',
                                            'منح ${u['username']} صلاحية أدمن مساعد لقبول المستخدمين وإدارة الاشتراكات والبلاغات؟ (لا يمكنه حذف Phoenix أو تعيين أدمن آخر.)'),
                                  ),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.t('Cancel', 'إلغاء'))),
                                    FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(S.t('Confirm', 'تأكيد'))),
                                  ],
                                ),
                              );
                              if (ok != true) return;
                              final err = await FirebaseService.instance.setUserRole(u['uid'].toString(), nextRole);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      err ?? (isCo ? S.t('Co-Admin removed.', 'تمت إزالة صلاحية الأدمن المساعد.') : S.t('Appointed as Co-Admin.', 'تم تعيينه كأدمن مساعد.')),
                                    ),
                                  ),
                                );
                                _loadUsers();
                              }
                            },
                            icon: Icon(u['role'] == 'admin' ? Icons.remove_moderator_outlined : Icons.admin_panel_settings_outlined, size: 15),
                            label: Text(
                              u['role'] == 'admin' ? S.t('Remove Admin', 'إزالة الأدمن') : S.t('Make Admin', 'تعيين أدمن'),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: Theme.of(context).colorScheme.error,
                            side: BorderSide(color: Theme.of(context).colorScheme.error.withValues(alpha: 0.5)),
                          ),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (dCtx) => AlertDialog(
                                title: Text(S.t('Delete User?', 'حذف المستخدم؟')),
                                content: Text(S.t(
                                  'Permanently delete ${u['username']} and remove their access?',
                                  'هل تريد حذف حساب ${u['username']} نهائياً وإزالة وصوله للتطبيق؟',
                                )),
                                actions: [
                                  TextButton(onPressed: () => Navigator.of(dCtx).pop(false), child: Text(S.t('Cancel', 'إلغاء'))),
                                  FilledButton(
                                    style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
                                    onPressed: () => Navigator.of(dCtx).pop(true),
                                    child: Text(S.t('Delete', 'حذف')),
                                  ),
                                ],
                              ),
                            );
                            if (ok != true) return;
                            final err = await FirebaseService.instance.deleteUser(u['uid'] as String);
                            if (mounted) {
                              if (err == null) {
                                _users.removeWhere((x) => x['uid'] == u['uid']);
                                FirebaseService.instance.pendingUsersCount = _users.where((x) => x['active'] != true).length;
                                widget.onPendingChanged?.call();
                                setState(() {});
                              }
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(err ?? S.t('User deleted.', 'تم حذف المستخدم نهائياً.'))),
                              );
                            }
                          },
                          icon: const Icon(Icons.delete_outline, size: 15),
                          label: Text(S.t('Delete', 'حذف'), style: const TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildReportsTab() {
    if (_loadingReports) return const Center(child: CircularProgressIndicator());
    if (_reportsErr != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(S.t('Error loading reports: $_reportsErr', 'خطأ في تحميل البلاغات: $_reportsErr')),
            const SizedBox(height: 8),
            FilledButton(onPressed: _loadReports, child: Text(S.t('Retry', 'إعادة المحاولة'))),
          ],
        ),
      );
    }

    final suggestionsCnt = _reports.where((r) => (r['type'] == 'suggestion' || const {'suggestion', 'site_suggestion', 'complaint', 'support', 'bug'}.contains(r['category']))).length;
    final wrongTopicCnt = _reports.where((r) => r['category'] == 'wrong_topic').length;
    final reportsOnlyCnt = _reports.where((r) => (r['type'] != 'suggestion' && !const {'suggestion', 'site_suggestion', 'complaint', 'support', 'bug'}.contains(r['category']))).length;

    final visible = _reports.where((r) {
      final isSuggestion = (r['type'] == 'suggestion' || const {'suggestion', 'site_suggestion', 'complaint', 'support', 'bug'}.contains(r['category']));
      if (_reportFilter == 'open') return r['status'] != 'resolved';
      if (_reportFilter == 'resolved') return r['status'] == 'resolved';
      if (_reportFilter == 'reports') return !isSuggestion;
      if (_reportFilter == 'suggestions') return isSuggestion;
      if (_reportFilter == 'wrong_topic') return r['category'] == 'wrong_topic';
      return true;
    }).toList();

    final filters = [
      ('open', S.t('Open', 'مفتوح')),
      ('all', S.t('All (${_reports.length})', 'الكل (${_reports.length})')),
      ('reports', S.t('🚩 Reports ($reportsOnlyCnt)', '🚩 بلاغات ($reportsOnlyCnt)')),
      ('suggestions', S.t('💡 Suggestions ($suggestionsCnt)', '💡 اقتراحات ($suggestionsCnt)')),
      ('wrong_topic', S.t('🏷️ Wrong Topic ($wrongTopicCnt)', '🏷️ Wrong Topic ($wrongTopicCnt)')),
      ('resolved', S.t('Resolved', 'مغلق')),
    ];

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            children: filters
                .map((f) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(f.$2, style: const TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        selected: _reportFilter == f.$1,
                        onSelected: (_) => setState(() => _reportFilter = f.$1),
                      ),
                    ))
                .toList(),
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? Center(child: Text(S.t('No items in this view.', 'لا توجد عناصر في هذا التصنيف.')))
              : RefreshIndicator(
                  onRefresh: _loadReports,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: visible.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final r = visible[i];
                      final isResolved = r['status'] == 'resolved';
                      final isSuggestion = (r['type'] == 'suggestion' || const {'suggestion', 'site_suggestion', 'complaint', 'support', 'bug'}.contains(r['category']));
                      final qId = (r['qId'] ?? '').toString();
                      return Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      isSuggestion
                                          ? S.t('💡 Suggestion for Admin', '💡 اقتراح لإدارة الموقع')
                                          : '${r['bankName']} · ${r['topic']}',
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  Chip(
                                    label: Text(
                                      isSuggestion ? S.t('Suggestion', 'اقتراح') : '${r['category']}',
                                      style: const TextStyle(fontSize: 10.5),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ],
                              ),
                              Text(
                                qId.isNotEmpty
                                    ? 'By ${r['reporter']} · QID: $qId'
                                    : 'By ${r['reporter']}',
                                style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                              const SizedBox(height: 6),
                              Text('${r['message']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              if ((r['snippet'] as String).isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '${r['snippet']}…',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                children: [
                                  if (qId.isNotEmpty)
                                    FilledButton.tonal(
                                      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                                      onPressed: () async {
                                        final q = await DbService.instance.getQuestionById(
                                          qId,
                                          bankKey: (r['bankKey'] ?? '').toString(),
                                        );
                                        if (!mounted) return;
                                        if (q == null) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(content: Text(S.t('Question not found in local DB.', 'السؤال غير موجود في قاعدة البيانات المحلية.'))),
                                          );
                                          return;
                                        }
                                        Navigator.of(context).pop();
                                        widget.onOpenQuestion(q);
                                      },
                                      child: Text(S.t('Open Q', 'فتح السؤال'), style: const TextStyle(fontSize: 11.5)),
                                    ),
                                  OutlinedButton(
                                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                    onPressed: () async {
                                      final err = await FirebaseService.instance.updateReportStatus(
                                        r['docId'] as String,
                                        isResolved ? 'open' : 'resolved',
                                      );
                                      if (err != null && mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                                      }
                                      _loadReports();
                                    },
                                    child: Text(
                                      isResolved ? S.t('Reopen', 'إعادة فتح') : S.t('Mark Resolved', 'تمت المعالجة'),
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      foregroundColor: Theme.of(context).colorScheme.error,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    onPressed: () async {
                                      final err = await FirebaseService.instance.deleteReport(r['docId'] as String);
                                      if (err != null && mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                                      }
                                      _loadReports();
                                    },
                                    child: Text(S.t('Delete', 'حذف'), style: const TextStyle(fontSize: 11.5)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}
