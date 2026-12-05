import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../data/models.dart';
import 'progress_service.dart';
import 'pomodoro_service.dart';
import 'habits_service.dart';

class FirebaseService {
  static final FirebaseService instance = FirebaseService._();
  FirebaseService._();

  static const String _apiKey = 'AIzaSyB_gL1IQgBYpOkEDCh389dPMdyW-hIcQ-Y';
  static const String _projectId = 'imp2-5bd05';
  static const Duration _httpTimeout = Duration(seconds: 20);
  static const String _adminEmail = 'phoenix@imp2.app';
  static const int defaultDeviceLimit = 3;

  bool _syncing = false;
  bool _queued = false;
  bool _queuedForceOverwrite = false;
  Timer? _syncDebounce;
  Future<AuthSession?>? _tokenRefreshFuture;

  void scheduleSync({Duration delay = const Duration(seconds: 3)}) {
    if (ProgressService.instance.session == null) return;
    _syncDebounce?.cancel();
    _syncDebounce = Timer(delay, () {
      syncProgress();
    });
  }

  Map<String, dynamic>? _tryDecodeJsonMap(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  int pendingUsersCount = 0;
  int openReportsCount = 0;
  int _lastNotifiedPendingCount = 0;
  int _lastNotifiedReportsCount = 0;
  int _lastAdminReminderMs = 0;
  int get totalAdminAlerts => pendingUsersCount + openReportsCount;
  bool trialModePendingApproval = false;
  int currentSubMonths = 1;
  int currentSubExpiresAt = 0;

  bool _isCoAdmin = false;
  bool get isSuperAdmin => (ProgressService.instance.session?.email.toLowerCase() ?? '') == _adminEmail;
  bool get isAdmin => isSuperAdmin || _isCoAdmin;

  static (String email, String username) normalizeUsername(String raw) {
    final s = raw.trim().toLowerCase();
    if (s.isEmpty) return ('', '');
    if (s.contains('@')) {
      final parts = s.split('@');
      final prefix = parts.first.trim();
      final domain = parts.length > 1 ? parts.sublist(1).join('@').trim() : '';
      if (prefix.isEmpty || domain.isEmpty || !domain.contains('.')) {
        return ('', '');
      }
      return (s, prefix);
    }
    final clean = s.replaceAll(RegExp(r'[^a-z0-9._-]'), '');
    return (clean.isEmpty ? '' : '$clean@imp2.app', clean);
  }

  static bool isRealEmail(String email) {
    final e = email.trim().toLowerCase();
    return e.contains('@') && !e.endsWith('@imp2.app');
  }

  String _deviceLabel() {
    if (Platform.isAndroid) return 'Android · Native App';
    if (Platform.isIOS) return 'iOS · Native App';
    return 'Native App';
  }

  Uri _userDocUri(String uid, {String? query}) {
    final base = 'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/users/$uid';
    return Uri.parse(query == null ? base : '$base?$query');
  }

  Uri get _usersColUri => Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/users?pageSize=200',
      );

  Uri get _configUri => Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/config/app',
      );

  Uri get _reportsUri => Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/reports',
      );

  Uri _reportDocUri(String docId, {String? query}) {
    final base = 'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/reports/$docId';
    return Uri.parse(query == null ? base : '$base?$query');
  }

  Uri _groupExamUri(String code, {String? query}) {
    final clean = code.trim().toUpperCase();
    final base = 'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/group_exams/$clean';
    return Uri.parse(query == null ? base : '$base?$query');
  }

  Future<Map<String, String>> _optionalAuthHeaders() async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    final s = ProgressService.instance.session;
    if (s != null) {
      try {
        final fresh = await ensureFreshToken();
        if (fresh != null) headers['Authorization'] = 'Bearer ${fresh.idToken}';
      } catch (_) {}
    }
    return headers;
  }

  Future<void> fetchRemoteConfig() async {
    try {
      final resp = await http.get(_configUri).timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return;
      final d = jsonDecode(resp.body) as Map<String, dynamic>;
      final f = (d['fields'] as Map<String, dynamic>?) ?? {};
      if (f.isEmpty) return;
      final parsedMaxDev = int.tryParse(f['maxDevices']?['integerValue']?.toString() ?? '');
      final cfg = SiteConfig(
        trialEnabled: f['trialEnabled']?['booleanValue'] != false,
        trialLimit: int.tryParse(f['trialLimit']?['integerValue']?.toString() ?? '') ?? 20,
        allowSignups: f['allowSignups']?['booleanValue'] != false,
        requireApproval: f['requireApproval']?['booleanValue'] == true,
        maxDevices: parsedMaxDev ?? defaultDeviceLimit,
        maintenanceMode: f['maintenanceMode']?['booleanValue'] == true,
        maintenanceMsg: (f['maintenanceMsg']?['stringValue'] ?? '').toString(),
        announcementText: (f['announcementText']?['stringValue'] ?? '').toString(),
        announcementType: (f['announcementType']?['stringValue'] ?? 'info').toString(),
        supportNote: (f['supportNote']?['stringValue'] ?? '').toString(),
        aiProxyUrl: ((f['aiProxyUrl']?['stringValue'] ?? '').toString().trim().isNotEmpty
            ? (f['aiProxyUrl']?['stringValue'] ?? '').toString().trim()
            : 'https://holy-boat-be37.n-shorman.workers.dev'),
        enableAI: f['enableAI']?['booleanValue'] != false,
        enableExam: f['enableExam']?['booleanValue'] != false,
        enableAnalytics: f['enableAnalytics']?['booleanValue'] != false,
        enableSearch: f['enableSearch']?['booleanValue'] != false,
      );
      await ProgressService.instance.saveConfig(cfg);
      if (isAdmin) {
        refreshPendingUsersCount();
      }
    } catch (_) {}
  }

  Future<AuthSession?> ensureFreshToken() async {
    final s = ProgressService.instance.session;
    if (s == null || s.refreshToken.isEmpty) return null;
    if (s.idToken.isNotEmpty && DateTime.now().millisecondsSinceEpoch < s.expiresAt - 60000) {
      return s;
    }
    return _tokenRefreshFuture ??= _refreshTokenInternal(s).whenComplete(() {
      _tokenRefreshFuture = null;
    });
  }

  Future<AuthSession?> _refreshTokenInternal(AuthSession s) async {
    final resp = await http.post(
      Uri.parse('https://securetoken.googleapis.com/v1/token?key=$_apiKey'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: 'grant_type=refresh_token&refresh_token=${Uri.encodeComponent(s.refreshToken)}',
    ).timeout(_httpTimeout);
    final d = _tryDecodeJsonMap(resp.body);
    if (resp.statusCode != 200 || d == null) {
      final errMsg = (d?['error']?['message'] ?? 'Token refresh failed (HTTP ${resp.statusCode})').toString();
      if (errMsg.contains('USER_DISABLED') || errMsg.contains('TOKEN_EXPIRED') || errMsg.contains('INVALID_REFRESH_TOKEN') || errMsg.contains('USER_NOT_FOUND')) {
        _isCoAdmin = false;
    await ProgressService.instance.saveSession(null);
        return null;
      }
      throw Exception(errMsg);
    }
    s.idToken = d['id_token'] as String;
    s.refreshToken = (d['refresh_token'] as String?) ?? s.refreshToken;
    s.expiresAt = DateTime.now().millisecondsSinceEpoch + (int.tryParse(d['expires_in'].toString()) ?? 3600) * 1000;
    await ProgressService.instance.saveSession(s);
    return s;
  }

  /// Removes duplicate device IDs and collapses same-label entries recorded within 24 hours
  /// so device lists never grow unboundedly across reinstalls or token refreshes.
  List<Map<String, dynamic>> deduplicateDevices(List<Map<String, dynamic>> raw) {
    const dayMs = 24 * 60 * 60 * 1000;
    final sorted = raw.map((e) => Map<String, dynamic>.from(e)).toList()
      ..sort((a, b) => ((b['lastSeen'] as num?) ?? 0).compareTo((a['lastSeen'] as num?) ?? 0));
    final seenIds = <String>{};
    final kept = <Map<String, dynamic>>[];
    for (final d in sorted) {
      final id = (d['id'] ?? '').toString().trim();
      if (id.isEmpty || seenIds.contains(id)) continue;
      final label = (d['label'] ?? '').toString().trim().toLowerCase();
      final lastSeen = (d['lastSeen'] as num?)?.toInt() ?? 0;
      final isDupWithin24h = label.isNotEmpty &&
          kept.any((k) {
            final kLabel = (k['label'] ?? '').toString().trim().toLowerCase();
            final kTs = (k['lastSeen'] as num?)?.toInt() ?? 0;
            return kLabel == label && (kTs - lastSeen).abs() < dayMs;
          });
      if (isDupWithin24h) continue;
      seenIds.add(id);
      kept.add(d);
    }
    return kept;
  }

  List<Map<String, dynamic>> _mergeDevice(List<Map<String, dynamic>> existing) {
    final myId = ProgressService.instance.getDeviceId();
    final now = DateTime.now().millisecondsSinceEpoch;
    final list = existing.where((e) => e['id'] != myId).toList();
    list.insert(0, {'id': myId, 'label': _deviceLabel(), 'lastSeen': now});
    final deduped = deduplicateDevices(list);
    final maxDev = ProgressService.instance.config.maxDevices;
    final effectiveCap = maxDev > 0 ? maxDev : defaultDeviceLimit;
    final cap = isAdmin ? 10 : (maxDev == 0 ? 10 : effectiveCap);
    return deduped.take(cap).toList();
  }

  bool _isSubscriptionExpired(Map<String, dynamic> doc, String email) {
    if (email.toLowerCase() == _adminEmail) return false;
    final subMonths = (doc['subMonths'] as int?) ?? 1;
    final subExp = (doc['subExpiresAt'] as int?) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (subMonths == 0) return true;
    if (subExp > 0 && now > subExp) return true;
    return false;
  }

  int _computeExpiryMs(int months) {
    if (months < 0) return 0; // Lifetime
    final now = DateTime.now();
    if (months == 0) return now.millisecondsSinceEpoch - 1000; // Immediately expired
    return DateTime(now.year, now.month + months, now.day, now.hour, now.minute).millisecondsSinceEpoch;
  }

  Future<Map<String, dynamic>?> _fetchUserDoc(AuthSession s) async {
    final resp = await http.get(
      _userDocUri(s.uid),
      headers: {'Authorization': 'Bearer ${s.idToken}'},
    ).timeout(_httpTimeout);
    if (resp.statusCode == 404) return null;
    if (resp.statusCode != 200) throw Exception('HTTP ${resp.statusCode}');
    final d = jsonDecode(resp.body) as Map<String, dynamic>;
    final f = (d['fields'] as Map<String, dynamic>?) ?? {};
    List<Map<String, dynamic>> devs = [];
    try {
      final parsed = jsonDecode((f['devicesJson']?['stringValue'] ?? '[]').toString());
      if (parsed is List) devs = parsed.whereType<Map<String, dynamic>>().toList();
    } catch (_) {}
    final subMonths = int.tryParse(f['subMonths']?['integerValue']?.toString() ?? '') ?? 1;
    final subExpiresAt = int.tryParse(f['subExpiresAt']?['integerValue']?.toString() ?? '') ?? 0;
    return {
      'role': (f['role']?['stringValue'] ?? 'user').toString(),
      'username': (f['username']?['stringValue'] ?? '').toString(),
      'active': f['active']?['booleanValue'] != false,
      'updatedAt': int.tryParse(f['updatedAt']?['integerValue']?.toString() ?? '0') ?? 0,
      'lastSeen': int.tryParse(f['lastSeen']?['integerValue']?.toString() ?? '') ?? (int.tryParse(f['updatedAt']?['integerValue']?.toString() ?? '0') ?? 0),
      'stateJson': (f['stateJson']?['stringValue'] ?? '').toString(),
      'devices': devs,
      'subMonths': subMonths,
      'subExpiresAt': subExpiresAt,
    };
  }

  Future<void> _saveUserDoc(AuthSession s, List<Map<String, dynamic>> devs, {bool? activeOverride}) async {
    final st = ProgressService.instance.state;
      st['pomo'] = PomodoroService.instance.toSyncMap();
    int ansCnt = 0;
    final ans = st['answers'];
    if (ans is Map) {
      for (final v in ans.values) {
        if (v is Map) ansCnt += v.length;
      }
    }
    final noteCnt = (st['notes'] is Map) ? (st['notes'] as Map).length : 0;
    final mergedDevs = _mergeDevice(devs);
    final allKeys = <String>{};
    final wrongKeys = <String>{};
    final ansMap = st['answers'];
    if (ansMap is Map) {
      for (final b in ansMap.entries) {
        if (b.value is Map) {
          for (final qk in (b.value as Map).keys) {
            allKeys.add('${b.key}::$qk');
          }
        }
      }
    }
    final wtMap = st['wrongTries'];
    if (wtMap is Map) {
      for (final b in wtMap.entries) {
        if (b.value is Map) {
          for (final qEntry in (b.value as Map).entries) {
            if (qEntry.value is List && (qEntry.value as List).isNotEmpty) {
              allKeys.add('${b.key}::${qEntry.key}');
              wrongKeys.add('${b.key}::${qEntry.key}');
            }
          }
        }
      }
    }
    final totalSolved = allKeys.isNotEmpty ? allKeys.length : ansCnt;
    final wrongCnt = wrongKeys.length;
    final correctCnt = (totalSolved - wrongCnt).clamp(0, totalSolved);
    final fields = <String, dynamic>{
      'username': {'stringValue': s.username},
      'email': {'stringValue': s.email},
      'answeredCount': {'integerValue': '$totalSolved'},
      'correctCount': {'integerValue': '$correctCnt'},
      'wrongCount': {'integerValue': '$wrongCnt'},
      'notesCount': {'integerValue': '$noteCnt'},
      'updatedAt': {'integerValue': '${(st['updatedAt'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch}'},
      'lastSeen': {'integerValue': '${DateTime.now().millisecondsSinceEpoch}'},
      'stateJson': {'stringValue': jsonEncode(st)},
      'devicesJson': {'stringValue': jsonEncode(mergedDevs)},
      'deviceCount': {'integerValue': '${mergedDevs.length}'},
    };
    String? mask;
    if (activeOverride != null) {
      fields['active'] = {'booleanValue': activeOverride};
      final isAdm = s.email.toLowerCase() == _adminEmail;
      final initMonths = isAdm ? -1 : 1;
      final initExp = isAdm ? 0 : _computeExpiryMs(1);
      fields['subMonths'] = {'integerValue': '$initMonths'};
      fields['subExpiresAt'] = {'integerValue': '$initExp'};
    } else {
      mask = 'updateMask.fieldPaths=username&updateMask.fieldPaths=answeredCount'
          '&updateMask.fieldPaths=correctCount&updateMask.fieldPaths=wrongCount'
          '&updateMask.fieldPaths=notesCount&updateMask.fieldPaths=updatedAt&updateMask.fieldPaths=lastSeen&updateMask.fieldPaths=stateJson'
          '&updateMask.fieldPaths=devicesJson&updateMask.fieldPaths=deviceCount';
    }
    final resp = await http.patch(
      _userDocUri(s.uid, query: mask),
      headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${s.idToken}'},
      body: jsonEncode({'fields': fields}),
    ).timeout(_httpTimeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Cloud save failed (${resp.statusCode})');
    }
  }

  Future<bool> _sendEmailVerification(String idToken) async {
    try {
      final resp = await http.post(
        Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$_apiKey'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'requestType': 'VERIFY_EMAIL', 'idToken': idToken}),
      ).timeout(_httpTimeout);
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<String?> sendPasswordReset(String rawEmailOrUser) async {
    final (email, _) = normalizeUsername(rawEmailOrUser);
    if (email.isEmpty) return 'Please enter your email address.';
    if (!isRealEmail(email)) {
      return 'Password reset emails require a real email address. Contact Admin for username-only accounts.';
    }
    try {
      final resp = await http.post(
        Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$_apiKey'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'requestType': 'PASSWORD_RESET', 'email': email}),
      ).timeout(_httpTimeout);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return null;
      }
      final d = jsonDecode(resp.body) as Map<String, dynamic>;
      final msg = (d['error']?['message'] ?? 'Reset failed').toString();
      if (msg.contains('EMAIL_NOT_FOUND')) return null; // Non-enumerating response
      if (msg.contains('INVALID_EMAIL')) return 'Please enter a valid email address.';
      return msg;
    } catch (e) {
      return 'Connection error: $e';
    }
  }

  Future<String?> authenticate({required String rawUser, required String password, required bool isSignUp, String? displayName}) async {
    final (email, derivedUser) = normalizeUsername(rawUser);
    final cleanDisplay = (displayName ?? '').trim();
    if (isSignUp && cleanDisplay.length < 3) {
      return 'Please enter a username (min 3 characters) to display in the app & group exams.';
    }
    var username = (isSignUp && cleanDisplay.isNotEmpty) ? cleanDisplay : derivedUser;
    if (email.isEmpty || username.length < 3) {
      return 'Please enter a valid email or username (min 3 characters).';
    }
    if (password.length < 6) return 'Password must be at least 6 characters.';
    final cfg = ProgressService.instance.config;
    if (isSignUp && !cfg.allowSignups && email != _adminEmail) {
      return 'New registrations are currently closed by the administrator.';
    }
    try {
      final ep = isSignUp ? 'accounts:signUp' : 'accounts:signInWithPassword';
      final resp = await http.post(
        Uri.parse('https://identitytoolkit.googleapis.com/v1/$ep?key=$_apiKey'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'password': password, 'returnSecureToken': true}),
      ).timeout(_httpTimeout);
      final d = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode != 200) {
        final msg = (d['error']?['message'] ?? 'Auth failed').toString();
        if (msg.contains('EMAIL_EXISTS')) return 'This email or username is already registered.';
        if (msg.contains('INVALID_EMAIL')) return 'Please enter a valid email address.';
        if (msg.contains('INVALID_LOGIN_CREDENTIALS') || msg.contains('INVALID_PASSWORD') || msg.contains('EMAIL_NOT_FOUND')) {
          return 'Invalid email/username or password.';
        }
        if (msg.contains('USER_DISABLED')) return 'Account disabled by administrator.';
        return msg;
      }

      final sess = AuthSession(
        uid: d['localId'] as String,
        username: username,
        email: email,
        idToken: d['idToken'] as String,
        refreshToken: d['refreshToken'] as String,
        expiresAt: DateTime.now().millisecondsSinceEpoch + (int.tryParse(d['expiresIn'].toString()) ?? 3600) * 1000,
      );

      // Send real verification email immediately on sign-up with a real email address
      if (isSignUp && isRealEmail(email)) {
        await _sendEmailVerification(sess.idToken);
      }

      final doc = await _fetchUserDoc(sess);
      if (!isSignUp && doc != null) {
        final savedName = (doc['username'] ?? '').toString().trim();
        if (savedName.isNotEmpty) username = savedName;
      }
      final finalSess = AuthSession(
        uid: sess.uid,
        username: username,
        email: sess.email,
        idToken: sess.idToken,
        refreshToken: sess.refreshToken,
        expiresAt: sess.expiresAt,
      );
      if (doc != null && doc['active'] == false) {
        trialModePendingApproval = true;
        ProgressService.instance.trialHardLocked = false;
        return 'Your account is pending administrator approval. You can continue studying in Trial Mode.';
      }
      if (doc != null && _isSubscriptionExpired(doc, email)) {
        return 'Your subscription has expired. Please contact the administrator to renew.';
      }

      final guestCopy = Map<String, dynamic>.from(ProgressService.instance.state);
      await ProgressService.instance.saveSession(finalSess);
      ProgressService.instance.loadState();

      _isCoAdmin = (doc?['role']?.toString() == 'admin');
      if (doc != null && (doc['stateJson'] as String).isNotEmpty) {
        currentSubMonths = (doc['subMonths'] as int?) ?? 1;
        currentSubExpiresAt = (doc['subExpiresAt'] as int?) ?? 0;
        final parsed = jsonDecode(doc['stateJson'] as String) as Map<String, dynamic>;
        if (parsed['version'] == 1) {
          final localTs = (ProgressService.instance.state['updatedAt'] as num?)?.toInt() ?? 0;
          final cloudResetAt = (parsed['resetAt'] as num?)?.toInt() ?? 0;
          if (cloudResetAt > localTs) {
            ProgressService.instance.state = parsed;
            if (parsed['pomo'] is Map) { await PomodoroService.instance.mergeFromCloud(Map<String, dynamic>.from(parsed['pomo'] as Map)); }
          } else {
            ProgressService.instance.mergeCloudState(parsed);
          }
          await ProgressService.instance.saveState(bumpTimestamp: false);
      if (ProgressService.instance.aiKey.isEmpty) { fetchPrivateAiKey(); }
        }
        await _saveUserDoc(finalSess, (doc['devices'] as List).cast<Map<String, dynamic>>());
      } else {
        final startActive = !(isSignUp && cfg.requireApproval && email != _adminEmail);
        if ((ProgressService.instance.state['answers'] as Map).isEmpty && (guestCopy['answers'] as Map).isNotEmpty) {
          ProgressService.instance.state = guestCopy;
          await ProgressService.instance.saveState();
        }
        await _saveUserDoc(finalSess, const [], activeOverride: startActive);
        if (!startActive) {
          await ProgressService.instance.saveSession(null);
          ProgressService.instance.loadState();
          trialModePendingApproval = true;
          ProgressService.instance.trialHardLocked = false;
          return isRealEmail(email)
              ? 'Verification email sent! You can study in Trial Mode while awaiting Admin approval.'
              : 'Account created! You can study in Trial Mode while awaiting Admin approval.';
        }
        currentSubMonths = email == _adminEmail ? -1 : 1;
        currentSubExpiresAt = email == _adminEmail ? 0 : _computeExpiryMs(1);
      }

      trialModePendingApproval = false;
      ProgressService.instance.trialHardLocked = false;
      if (isAdmin) {
        refreshPendingUsersCount();
      }
      return null;
    } catch (e) {
      return 'Connection error: $e';
    }
  }

  Future<String?> syncProgress({bool forceOverwriteCloud = false}) async {
    if (ProgressService.instance.session == null) return null;
    _syncDebounce?.cancel();
    if (_syncing) {
      _queued = true;
      if (forceOverwriteCloud) _queuedForceOverwrite = true;
      return null;
    }
    _syncing = true;
    try {
      final s = await ensureFreshToken();
      if (s == null) return null;
      final doc = await _fetchUserDoc(s);
      if (doc != null && doc['active'] == false) {
        _isCoAdmin = false;
        await ProgressService.instance.saveSession(null);
        ProgressService.instance.loadState();
        return 'Your account has been suspended by the administrator.';
      }
      if (doc != null && _isSubscriptionExpired(doc, s.email)) {
        _isCoAdmin = false;
        await ProgressService.instance.saveSession(null);
        ProgressService.instance.loadState();
        return 'Your subscription has expired. Please contact the administrator to renew.';
      }
      if (doc != null) {
        currentSubMonths = (doc['subMonths'] as int?) ?? 1;
        currentSubExpiresAt = (doc['subExpiresAt'] as int?) ?? 0;
        _isCoAdmin = (doc['role']?.toString() == 'admin');
      }

      final devs = deduplicateDevices((doc?['devices'] as List?)?.cast<Map<String, dynamic>>() ?? const []);
      final maxDev = ProgressService.instance.config.maxDevices;
      final myId = ProgressService.instance.getDeviceId();
      if (doc != null && maxDev > 0 && !isAdmin && devs.length >= maxDev && !devs.any((d) => d['id'] == myId)) {
        _isCoAdmin = false;
        await ProgressService.instance.saveSession(null);
        ProgressService.instance.loadState();
        return 'Signed out: this account reached the active device limit (limit: $maxDev).';
      }
      final localTs = (ProgressService.instance.state['updatedAt'] as num?)?.toInt() ?? 0;
      final localResetAt = (ProgressService.instance.state['resetAt'] as num?)?.toInt() ?? 0;
      final cloudTs = (doc?['updatedAt'] as int?) ?? 0;
      if (!forceOverwriteCloud && doc != null && (doc['stateJson'] as String).isNotEmpty) {
        final parsed = jsonDecode(doc['stateJson'] as String) as Map<String, dynamic>;
        if (parsed['version'] == 1) {
          final cloudResetAt = (parsed['resetAt'] as num?)?.toInt() ?? 0;
          if (cloudResetAt > localTs) {
            ProgressService.instance.state = parsed;
            if (parsed['pomo'] is Map) { await PomodoroService.instance.mergeFromCloud(Map<String, dynamic>.from(parsed['pomo'] as Map)); }
            await ProgressService.instance.saveState(bumpTimestamp: false);
          } else if (localResetAt > cloudTs) {
            // Keep locally reset state; do NOT resurrect old cloud answers
          } else {
            ProgressService.instance.mergeCloudState(parsed);
            await ProgressService.instance.saveState(bumpTimestamp: false);
          }
        }
      }
      if (doc == null && !isAdmin) {
        // Account was deleted by Admin — sign out instead of resurrecting!
        _isCoAdmin = false;
        await ProgressService.instance.saveSession(null);
        ProgressService.instance.loadState();
        return 'Your account was removed by Admin.';
      }
      final cloudLastSeen = (doc?['lastSeen'] as int?) ?? cloudTs;
      final needLastSeenPing = (DateTime.now().millisecondsSinceEpoch - cloudLastSeen) > 120000;
      if (forceOverwriteCloud || doc == null || localTs > cloudTs || localResetAt > cloudTs || needLastSeenPing || !devs.any((d) => d['id'] == myId)) {
        await _saveUserDoc(s, devs, activeOverride: (doc == null && isAdmin) ? true : null);
      }
      if (isAdmin) {
        refreshPendingUsersCount();
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      _syncing = false;
      if (_queued) {
        final nextForce = _queuedForceOverwrite;
        _queued = false;
        _queuedForceOverwrite = false;
        syncProgress(forceOverwriteCloud: nextForce);
      }
    }
  }

  Future<void> signOut() async {
    _isCoAdmin = false;
    currentSubMonths = 1;
    currentSubExpiresAt = 0;
    await ProgressService.instance.saveSession(null);
    ProgressService.instance.loadState();
  }

  Future<String?> submitReport(
    QuestionItem? q,
    String category,
    String message, {
    String type = 'report',
  }) async {
    if (message.trim().length < 3) return 'Please enter at least 3 characters.';
    try {
      final s = ProgressService.instance.session;
      if (s == null || s.uid.isEmpty) {
        return 'Please sign in first to submit a report.';
      }
      final headers = await _optionalAuthHeaders();
      final isSuggestion = type == 'suggestion';
      final payload = {
        'fields': {
          'type': {'stringValue': isSuggestion ? 'suggestion' : 'report'},
          'qId': {'stringValue': q?.qId ?? ''},
          'bankKey': {'stringValue': q?.bankKey ?? ''},
          'bankName': {'stringValue': q?.bankName ?? ''},
          'chapter': {'stringValue': q?.chapter ?? ''},
          'topic': {'stringValue': q?.topic ?? ''},
          'snippet': {'stringValue': q == null ? '' : (q.stem.length > 140 ? q.stem.substring(0, 140) : q.stem)},
          'category': {'stringValue': category.isNotEmpty ? category : (isSuggestion ? 'suggestion' : 'other')},
          'message': {'stringValue': message.trim()},
          'reporterUid': {'stringValue': s.uid},
          'reporter': {'stringValue': s.username},
          'reporterEmail': {'stringValue': s.email},
          'status': {'stringValue': 'open'},
          'createdAt': {'integerValue': '${DateTime.now().millisecondsSinceEpoch}'},
        }
      };
      final resp = await http.post(_reportsUri, headers: headers, body: jsonEncode(payload)).timeout(_httpTimeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return 'Failed to send (${resp.statusCode}).';
      }
      return null;
    } catch (e) {
      return 'Network error: $e';
    }
  }

  // ==================== GROUP EXAM CO-OP APIs ====================

  String _generateGroupCode() {
    const chars = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
    final r = Random();
    final suffix = List.generate(3, (_) => chars[r.nextInt(chars.length)]).join();
    return 'IMP$suffix';
  }

  Map<String, dynamic> _parseGroupExamDoc(String code, Map<String, dynamic> d) {
    final f = (d['fields'] as Map<String, dynamic>?) ?? {};
    List<Map<String, String>> qRefs = [];
    try {
      final parsed = jsonDecode((f['qRefsJson']?['stringValue'] ?? '[]').toString());
      if (parsed is List) {
        qRefs = parsed
            .whereType<Map>()
            .map((e) => {
                  'bankKey': (e['bankKey'] ?? '').toString(),
                  'qId': (e['qId'] ?? '').toString(),
                })
            .where((e) => e['qId']!.isNotEmpty)
            .toList();
      }
    } catch (_) {}

    List<Map<String, dynamic>> participants = [];
    try {
      final parsed = jsonDecode((f['participantsJson']?['stringValue'] ?? '[]').toString());
      if (parsed is List) {
        participants = parsed.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}

    return {
      'code': (f['code']?['stringValue'] ?? code).toString().toUpperCase(),
      'groupName': (f['groupName']?['stringValue'] ?? '').toString(),
      'title': (f['title']?['stringValue'] ?? 'Group Exam').toString(),
      'mode': (f['mode']?['stringValue'] ?? 'strict').toString(),
      'mins': int.tryParse(f['mins']?['integerValue']?.toString() ?? '60') ?? 60,
      'status': (f['status']?['stringValue'] ?? 'waiting').toString(),
      'hostName': (f['hostName']?['stringValue'] ?? 'Host').toString(),
      'hostUid': (f['hostUid']?['stringValue'] ?? '').toString(),
      'startAt': int.tryParse(f['startAt']?['integerValue']?.toString() ?? '0') ?? 0,
      'sameOrder': f['sameOrder']?['booleanValue'] != false,
      'createdAt': int.tryParse(f['createdAt']?['integerValue']?.toString() ?? '0') ?? 0,
      'qRefs': qRefs,
      'participants': participants,
    };
  }

  Future<Map<String, dynamic>?> createGroupExam({
    String groupName = '',
    required String title,
    required String mode,
    required int mins,
    required bool sameOrder,
    required List<Map<String, String>> qRefs,
  }) async {
    try {
      final headers = await _optionalAuthHeaders();
      final s = ProgressService.instance.session;
      final uid = s?.uid ?? ProgressService.instance.getDeviceId();
      final hostName = s?.username ?? 'Guest';
      final now = DateTime.now().millisecondsSinceEpoch;
      final code = _generateGroupCode();
      final participants = [
        {
          'uid': uid,
          'name': hostName,
          'isHost': true,
          'joinedAt': now,
          'finished': false,
          'scorePct': 0,
          'correct': 0,
          'total': qRefs.length,
        },
      ];
      final payload = {
        'fields': {
          'code': {'stringValue': code},
          'groupName': {'stringValue': groupName},
          'title': {'stringValue': title},
          'mode': {'stringValue': mode},
          'mins': {'integerValue': '$mins'},
          'status': {'stringValue': 'waiting'},
          'hostName': {'stringValue': hostName},
          'hostUid': {'stringValue': uid},
          'startAt': {'integerValue': '0'},
          'sameOrder': {'booleanValue': sameOrder},
          'createdAt': {'integerValue': '$now'},
          'qRefsJson': {'stringValue': jsonEncode(qRefs)},
          'participantsJson': {'stringValue': jsonEncode(participants)},
        },
      };
      final resp = await http
          .patch(_groupExamUri(code), headers: headers, body: jsonEncode(payload))
          .timeout(_httpTimeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final d = jsonDecode(resp.body) as Map<String, dynamic>;
      return _parseGroupExamDoc(code, d);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> fetchGroupExam(String code) async {
    final clean = code.trim().toUpperCase();
    if (clean.length < 4) return null;
    try {
      final headers = await _optionalAuthHeaders();
      final resp = await http.get(_groupExamUri(clean), headers: headers).timeout(_httpTimeout);
      if (resp.statusCode != 200) return null;
      final d = jsonDecode(resp.body) as Map<String, dynamic>;
      return _parseGroupExamDoc(clean, d);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> joinGroupExam(String code) async {
    final clean = code.trim().toUpperCase();
    final room = await fetchGroupExam(clean);
    if (room == null) return null;
    try {
      final headers = await _optionalAuthHeaders();
      final s = ProgressService.instance.session;
      final uid = s?.uid ?? ProgressService.instance.getDeviceId();
      final myName = s?.username ?? 'Guest';
      final now = DateTime.now().millisecondsSinceEpoch;
      final participants = (room['participants'] as List).cast<Map<String, dynamic>>().toList();
      final qRefs = (room['qRefs'] as List).cast<Map<String, String>>();
      final idx = participants.indexWhere((p) => p['uid'] == uid);
      if (idx == -1) {
        participants.add({
          'uid': uid,
          'name': myName,
          'isHost': false,
          'joinedAt': now,
          'finished': false,
          'scorePct': 0,
          'correct': 0,
          'total': qRefs.length,
        });
      } else {
        participants[idx]['name'] = myName;
      }
      final resp = await http
          .patch(
            _groupExamUri(clean, query: 'updateMask.fieldPaths=participantsJson'),
            headers: headers,
            body: jsonEncode({
              'fields': {
                'participantsJson': {'stringValue': jsonEncode(participants)},
              },
            }),
          )
          .timeout(_httpTimeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      room['participants'] = participants;
      return room;
    } catch (_) {
      return null;
    }
  }

  Future<bool> updateGroupExamMode(String code, String mode) async {
    try {
      final headers = await _optionalAuthHeaders();
      final cleanMode = mode == 'tutor' ? 'tutor' : 'strict';
      final resp = await http
          .patch(
            _groupExamUri(code, query: 'updateMask.fieldPaths=mode'),
            headers: headers,
            body: jsonEncode({
              'fields': {
                'mode': {'stringValue': cleanMode},
              },
            }),
          )
          .timeout(_httpTimeout);
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<String?> startGroupExamRoom(String code) async {
    final clean = code.trim().toUpperCase();
    try {
      final headers = await _optionalAuthHeaders();
      final startAt = DateTime.now().millisecondsSinceEpoch + 3000;
      final resp = await http
          .patch(
            _groupExamUri(clean, query: 'updateMask.fieldPaths=status&updateMask.fieldPaths=startAt'),
            headers: headers,
            body: jsonEncode({
              'fields': {
                'status': {'stringValue': 'started'},
                'startAt': {'integerValue': '$startAt'},
              },
            }),
          )
          .timeout(_httpTimeout);
      return (resp.statusCode >= 200 && resp.statusCode < 300) ? null : 'Failed to start room (${resp.statusCode})';
    } catch (e) {
      return 'Network error: $e';
    }
  }

  Future<void> submitGroupExamScore(String code, int scorePct, int correct, int total) async {
    final clean = code.trim().toUpperCase();
    final room = await fetchGroupExam(clean);
    if (room == null) return;
    try {
      final headers = await _optionalAuthHeaders();
      final s = ProgressService.instance.session;
      final uid = s?.uid ?? ProgressService.instance.getDeviceId();
      final myName = s?.username ?? 'Guest';
      final now = DateTime.now().millisecondsSinceEpoch;
      final participants = (room['participants'] as List).cast<Map<String, dynamic>>().toList();
      final idx = participants.indexWhere((p) => p['uid'] == uid);
      final entry = {
        'uid': uid,
        'name': myName,
        'isHost': idx >= 0 ? (participants[idx]['isHost'] == true) : false,
        'joinedAt': idx >= 0 ? (participants[idx]['joinedAt'] ?? now) : now,
        'finished': true,
        'finishedAt': now,
        'scorePct': scorePct,
        'correct': correct,
        'total': total,
      };
      if (idx == -1) {
        participants.add(entry);
      } else {
        participants[idx] = entry;
      }
      await http
          .patch(
            _groupExamUri(clean, query: 'updateMask.fieldPaths=participantsJson'),
            headers: headers,
            body: jsonEncode({
              'fields': {
                'participantsJson': {'stringValue': jsonEncode(participants)},
              },
            }),
          )
          .timeout(_httpTimeout);
    } catch (_) {}
  }

  // ==================== ADMIN PANEL APIs (Phoenix only) ====================

  int _lastPendingCheckMs = 0;

  Future<int> refreshPendingUsersCount({bool force = false}) async {
    if (!isAdmin) {
      pendingUsersCount = 0;
      return 0;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!force && (nowMs - _lastPendingCheckMs) < 300000) {
      return pendingUsersCount;
    }
    _lastPendingCheckMs = nowMs;
    try {
      final s = await ensureFreshToken();
      if (s == null) return pendingUsersCount;
      final maskedUri = Uri.parse('${_usersColUri.toString()}&mask.fieldPaths=active');
      final resp = await http.get(maskedUri, headers: {'Authorization': 'Bearer ${s.idToken}'}).timeout(_httpTimeout);
      if (resp.statusCode != 200) return pendingUsersCount;
      final d = jsonDecode(resp.body) as Map<String, dynamic>;
      final docs = (d['documents'] as List?) ?? const [];
      int count = 0;
      for (final item in docs) {
        if (item is! Map<String, dynamic>) continue;
        final f = (item['fields'] as Map<String, dynamic>?) ?? {};
        if (f['active']?['booleanValue'] == false) {
          count++;
        }
      }
      pendingUsersCount = count;
      if (count > 0 && count > _lastNotifiedPendingCount) {
        _lastNotifiedPendingCount = count;
        HabitsService.showSystemNotification(
          notifId: 5402,
          title: '🛡️ $count Pending User${count == 1 ? '' : 's'} · MedBoard IM Admin',
          body: '$count new account${count == 1 ? '' : 's'} awaiting approval in Admin Panel.',
        );
      } else if (count == 0) {
        _lastNotifiedPendingCount = 0;
      }
      // Also check open reports / support / complaints / suggestions so Admin never misses anything!
      try {
        final rRep = await http
            .get(Uri.parse('https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/reports?pageSize=200'), headers: {'Authorization': 'Bearer ${s.idToken}'})
            .timeout(const Duration(seconds: 10));
        if (rRep.statusCode >= 200 && rRep.statusCode < 300) {
          final repData = jsonDecode(rRep.body) as Map<String, dynamic>;
          final repDocs = (repData['documents'] as List?) ?? const [];
          int openReps = 0;
          int supportOpen = 0;
          int latestTs = 0;
          for (final item in repDocs) {
            if (item is! Map<String, dynamic>) continue;
            final rf = (item['fields'] as Map<String, dynamic>?) ?? const {};
            final st = rf['status']?['stringValue']?.toString() ?? 'open';
            if (st != 'resolved') {
              openReps++;
              final tp = rf['type']?['stringValue']?.toString() ?? '';
              final cat = rf['category']?['stringValue']?.toString() ?? '';
              if (tp == 'suggestion' || cat == 'support' || cat == 'complaint' || cat == 'suggestion' || cat == 'bug') {
                supportOpen++;
              }
              final ts = int.tryParse(rf['createdAt']?['integerValue']?.toString() ?? '0') ?? 0;
              if (ts > latestTs) latestTs = ts;
            }
          }
          openReportsCount = openReps;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          final sp = await SharedPreferences.getInstance();
          final savedTs = sp.getInt('imp2_adm_last_rep_ts') ?? 0;
          final savedRem = sp.getInt('imp2_adm_last_rem_ms') ?? 0;
          final hasNewRep = openReps > 0 && (latestTs > savedTs || openReps > _lastNotifiedReportsCount);
          final needSixHrReminder = (openReps + pendingUsersCount) > 0 && (nowMs - savedRem) > 6 * 3600 * 1000 && (nowMs - _lastAdminReminderMs) > 6 * 3600 * 1000;
          if (hasNewRep || needSixHrReminder) {
            _lastNotifiedReportsCount = openReps;
            _lastAdminReminderMs = nowMs;
            await sp.setInt('imp2_adm_last_rep_ts', latestTs);
            await sp.setInt('imp2_adm_last_rem_ms', nowMs);
            final parts = <String>[];
            if (supportOpen > 0) parts.add('$supportOpen دعم/شكاوى/اقتراحات');
            final qOpen = openReps - supportOpen;
            if (qOpen > 0) parts.add('$qOpen بلاغات أسئلة');
            if (pendingUsersCount > 0) parts.add('$pendingUsersCount طلبات موافقة');
            HabitsService.showSystemNotification(
              notifId: 5403,
              title: '🛡️ تنبيه إدارة MedBoard (${openReps + pendingUsersCount})',
              body: 'بانتظار مراجعتك: ${parts.join(' · ')}',
            );
          } else if (openReps == 0) {
            _lastNotifiedReportsCount = 0;
          }
        }
      } catch (_) {}
      return pendingUsersCount;
    } catch (_) {
      return pendingUsersCount;
    }
  }

  Future<String?> saveRemoteConfig(SiteConfig cfg) async {
    if (!isAdmin) return 'Admin privileges required.';
    try {
      final s = await ensureFreshToken();
      if (s == null) return 'Not signed in.';
      final payload = {
        'fields': {
          'trialEnabled': {'booleanValue': cfg.trialEnabled},
          'trialLimit': {'integerValue': '${cfg.trialLimit}'},
          'allowSignups': {'booleanValue': cfg.allowSignups},
          'requireApproval': {'booleanValue': cfg.requireApproval},
          'maxDevices': {'integerValue': '${cfg.maxDevices}'},
          'maintenanceMode': {'booleanValue': cfg.maintenanceMode},
          'maintenanceMsg': {'stringValue': cfg.maintenanceMsg},
          'announcementText': {'stringValue': cfg.announcementText},
          'announcementType': {'stringValue': cfg.announcementType},
          'supportNote': {'stringValue': cfg.supportNote},
          'aiProxyUrl': {'stringValue': cfg.aiProxyUrl},
          'enableAI': {'booleanValue': cfg.enableAI},
          'enableExam': {'booleanValue': cfg.enableExam},
          'enableAnalytics': {'booleanValue': cfg.enableAnalytics},
          'enableSearch': {'booleanValue': cfg.enableSearch},
        }
      };
      const cfgFields = [
        'trialEnabled', 'trialLimit', 'allowSignups', 'requireApproval', 'maxDevices',
        'maintenanceMode', 'maintenanceMsg', 'announcementText', 'announcementType',
        'supportNote', 'aiProxyUrl', 'enableAI', 'enableExam', 'enableAnalytics', 'enableSearch',
      ];
      final maskQ = cfgFields.map((f) => 'updateMask.fieldPaths=$f').join('&');
      final resp = await http.patch(
        Uri.parse('$_configUri?$maskQ'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${s.idToken}'},
        body: jsonEncode(payload),
      ).timeout(_httpTimeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return 'Save failed (${resp.statusCode}).';
      }
      await ProgressService.instance.saveConfig(cfg);
      return null;
    } catch (e) {
      return 'Error: $e';
    }
  }

  Future<List<Map<String, dynamic>>> fetchAllUsers() async {
    if (!isAdmin) throw Exception('Admin privileges required.');
    final s = await ensureFreshToken();
    if (s == null) throw Exception('Admin session expired — please sign in again.');
    const mask =
        'mask.fieldPaths=username&mask.fieldPaths=email&mask.fieldPaths=role&mask.fieldPaths=active'
        '&mask.fieldPaths=answeredCount&mask.fieldPaths=correctCount&mask.fieldPaths=wrongCount'
        '&mask.fieldPaths=notesCount&mask.fieldPaths=updatedAt&mask.fieldPaths=lastSeen'
        '&mask.fieldPaths=devicesJson&mask.fieldPaths=deviceCount'
        '&mask.fieldPaths=subMonths&mask.fieldPaths=subExpiresAt';
    final docs = <dynamic>[];
    String pageToken = '';
    for (int page = 0; page < 10; page++) {
      final base = '${_usersColUri.toString()}&$mask';
      final uri = Uri.parse(pageToken.isEmpty ? base : '$base&pageToken=${Uri.encodeComponent(pageToken)}');
      final resp = await http.get(uri, headers: {'Authorization': 'Bearer ${s.idToken}'}).timeout(_httpTimeout);
      if (resp.statusCode != 200) throw Exception('HTTP ${resp.statusCode}');
      final d = jsonDecode(resp.body) as Map<String, dynamic>;
      final batch = (d['documents'] as List?) ?? const [];
      docs.addAll(batch);
      pageToken = (d['nextPageToken'] ?? '').toString();
      if (pageToken.isEmpty) break;
    }
    final out = <Map<String, dynamic>>[];
    int pending = 0;
    for (final item in docs) {
      if (item is! Map<String, dynamic>) continue;
      final name = (item['name'] ?? '').toString();
      final uid = name.split('/').last;
      final f = (item['fields'] as Map<String, dynamic>?) ?? {};
      List<Map<String, dynamic>> devs = [];
      try {
        final parsed = jsonDecode((f['devicesJson']?['stringValue'] ?? '[]').toString());
        if (parsed is List) devs = deduplicateDevices(parsed.whereType<Map<String, dynamic>>().toList());
      } catch (_) {}
      final totalSolved = int.tryParse(f['answeredCount']?['integerValue']?.toString() ?? '0') ?? 0;
      final correctCnt = int.tryParse(f['correctCount']?['integerValue']?.toString() ?? '0') ?? 0;
      final wrongCnt = int.tryParse(f['wrongCount']?['integerValue']?.toString() ?? '0') ?? 0;
      final isActive = f['active']?['booleanValue'] != false;
      if (!isActive) pending++;
      final subMonths = int.tryParse(f['subMonths']?['integerValue']?.toString() ?? '') ?? 1;
      final subExpiresAt = int.tryParse(f['subExpiresAt']?['integerValue']?.toString() ?? '') ?? 0;
      out.add({
        'uid': uid,
        'username': (f['username']?['stringValue'] ?? uid).toString(),
        'email': (f['email']?['stringValue'] ?? '').toString(),
        'role': (f['role']?['stringValue'] ?? 'user').toString(),
        'active': isActive,
        'answeredCount': totalSolved,
        'correctCount': correctCnt,
        'wrongCount': wrongCnt,
        'notesCount': int.tryParse(f['notesCount']?['integerValue']?.toString() ?? '0') ?? 0,
        'updatedAt': int.tryParse(f['updatedAt']?['integerValue']?.toString() ?? '0') ?? 0,
        'lastSeen': int.tryParse(f['lastSeen']?['integerValue']?.toString() ?? '') ?? (int.tryParse(f['updatedAt']?['integerValue']?.toString() ?? '0') ?? 0),
        'devices': devs,
        'subMonths': subMonths,
        'subExpiresAt': subExpiresAt,
      });
    }
    // Backfill exact correctCount & wrongCount from stateJson for users whose doc predates those fields
    final needBackfill = out.where((u) =>
        ((u['answeredCount'] as int?) ?? 0) > 0 &&
        ((u['correctCount'] as int?) ?? 0) == 0 &&
        ((u['wrongCount'] as int?) ?? 0) == 0).toList();
    if (needBackfill.isNotEmpty) {
      for (int i = 0; i < needBackfill.length; i += 8) {
        final chunk = needBackfill.skip(i).take(8).toList();
        await Future.wait(chunk.map((u) async {
          try {
            final uid = u['uid'].toString();
            final r = await http.get(
              _userDocUri(uid, query: 'mask.fieldPaths=stateJson'),
              headers: {'Authorization': 'Bearer ${s.idToken}'},
            ).timeout(_httpTimeout);
            if (r.statusCode != 200) return;
            final jd = jsonDecode(r.body) as Map<String, dynamic>;
            final rawState = jd['fields']?['stateJson']?['stringValue']?.toString();
            if (rawState == null || rawState.isEmpty) return;
            final st = jsonDecode(rawState);
            if (st is! Map) return;
            final allKeys = <String>{};
            final wrongKeys = <String>{};
            final ansMap = st['answers'];
            if (ansMap is Map) {
              for (final b in ansMap.entries) {
                if (b.value is Map) {
                  for (final qk in (b.value as Map).keys) {
                    allKeys.add('${b.key}::$qk');
                  }
                }
              }
            }
            final wtMap = st['wrongTries'];
            if (wtMap is Map) {
              for (final b in wtMap.entries) {
                if (b.value is Map) {
                  for (final qEntry in (b.value as Map).entries) {
                    if (qEntry.value is List && (qEntry.value as List).isNotEmpty) {
                      allKeys.add('${b.key}::${qEntry.key}');
                      wrongKeys.add('${b.key}::${qEntry.key}');
                    }
                  }
                }
              }
            }
            final totalSolved = allKeys.isNotEmpty ? allKeys.length : ((u['answeredCount'] as int?) ?? 0);
            final wrongCnt = wrongKeys.length;
            final correctCnt = (totalSolved - wrongCnt).clamp(0, totalSolved);
            u['answeredCount'] = totalSolved;
            u['correctCount'] = correctCnt;
            u['wrongCount'] = wrongCnt;
          } catch (_) {}
        }));
      }
    }

    pendingUsersCount = pending;
    out.sort((a, b) => (b['lastSeen'] as int).compareTo(a['lastSeen'] as int));
    return out;
  }

  Future<String?> setUserActive(String uid, bool active) async {
    if (!isAdmin) return 'Admin privileges required.';
    final s = await ensureFreshToken();
    if (s == null) return 'Not signed in.';
    final resp = await http.patch(
      _userDocUri(uid, query: 'updateMask.fieldPaths=active'),
      headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${s.idToken}'},
      body: jsonEncode({
        'fields': {'active': {'booleanValue': active}}
      }),
    ).timeout(_httpTimeout);
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      refreshPendingUsersCount();
      return null;
    }
    return 'Failed (${resp.statusCode})';
  }

  /// Super-Admin only: appoint or remove a Co-Admin ('admin' or 'user').
  Future<String?> setUserRole(String uid, String role) async {
    if (!isSuperAdmin) return 'Only the primary Admin (Phoenix) can assign Co-Admins.';
    final s = await ensureFreshToken();
    if (s == null) return 'Not signed in.';
    final resp = await http.patch(
      _userDocUri(uid, query: 'updateMask.fieldPaths=role'),
      headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${s.idToken}'},
      body: jsonEncode({
        'fields': {'role': {'stringValue': role}}
      }),
    ).timeout(_httpTimeout);
    if (resp.statusCode >= 200 && resp.statusCode < 300) return null;
    return 'Failed (${resp.statusCode})';
  }

  /// Sets subscription duration per user:
  /// [months]: 1, 3, 6, 12, -1 (lifetime), or 0 (expired).
  Future<String?> setUserSubscription(String uid, int months) async {
    if (!isAdmin) return 'Admin privileges required.';
    final s = await ensureFreshToken();
    if (s == null) return 'Not signed in.';
    final expMs = _computeExpiryMs(months);
    final resp = await http.patch(
      _userDocUri(uid, query: 'updateMask.fieldPaths=subMonths&updateMask.fieldPaths=subExpiresAt'),
      headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${s.idToken}'},
      body: jsonEncode({
        'fields': {
          'subMonths': {'integerValue': '$months'},
          'subExpiresAt': {'integerValue': '$expMs'},
        }
      }),
    ).timeout(_httpTimeout);
    return (resp.statusCode >= 200 && resp.statusCode < 300) ? null : 'Failed (${resp.statusCode})';
  }


  Future<String?> deleteUser(String uid) async {
    if (!isAdmin) return 'Admin privileges required.';
    final s = await ensureFreshToken();
    if (s == null) return 'Not signed in.';
    try {
      final resp = await http.delete(
        _userDocUri(uid),
        headers: {'Authorization': 'Bearer ${s.idToken}'},
      ).timeout(_httpTimeout);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        refreshPendingUsersCount();
        return null;
      }
      return 'Delete failed (HTTP ${resp.statusCode})';
    } catch (e) {
      return 'Delete error: $e';
    }
  }

  Future<String?> clearUserDevices(String uid) async {
    if (!isAdmin) return 'Admin privileges required.';
    final s = await ensureFreshToken();
    if (s == null) return 'Not signed in.';
    final resp = await http.patch(
      _userDocUri(uid, query: 'updateMask.fieldPaths=devicesJson&updateMask.fieldPaths=deviceCount'),
      headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${s.idToken}'},
      body: jsonEncode({
        'fields': {
          'devicesJson': {'stringValue': '[]'},
          'deviceCount': {'integerValue': '0'},
        }
      }),
    ).timeout(_httpTimeout);
    return (resp.statusCode >= 200 && resp.statusCode < 300) ? null : 'Failed (${resp.statusCode})';
  }

  Future<List<Map<String, dynamic>>> fetchReports() async {
    if (!isAdmin) throw Exception('Admin privileges required.');
    final s = await ensureFreshToken();
    if (s == null) throw Exception('Admin session expired — please sign in again.');
    final docs = <dynamic>[];
    String pageToken = '';
    for (int page = 0; page < 10; page++) {
      final url = pageToken.isEmpty
          ? '$_reportsUri?pageSize=200'
          : '$_reportsUri?pageSize=200&pageToken=${Uri.encodeComponent(pageToken)}';
      final resp = await http.get(
        Uri.parse(url),
        headers: {'Authorization': 'Bearer ${s.idToken}'},
      ).timeout(_httpTimeout);
      if (resp.statusCode != 200) throw Exception('HTTP ${resp.statusCode}');
      final d = jsonDecode(resp.body) as Map<String, dynamic>;
      final batch = (d['documents'] as List?) ?? const [];
      docs.addAll(batch);
      pageToken = (d['nextPageToken'] ?? '').toString();
      if (pageToken.isEmpty) break;
    }
    final out = <Map<String, dynamic>>[];
    const suggCats = {'suggestion', 'site_suggestion', 'complaint', 'support', 'bug'};
    for (final item in docs) {
      if (item is! Map<String, dynamic>) continue;
      final docId = (item['name'] ?? '').toString().split('/').last;
      final f = (item['fields'] as Map<String, dynamic>?) ?? {};
      final cat = (f['category']?['stringValue'] ?? '').toString();
      final rawType = (f['type']?['stringValue'] ?? '').toString();
      final type = rawType.isNotEmpty ? rawType : (suggCats.contains(cat) ? 'suggestion' : 'report');
      out.add({
        'docId': docId,
        'type': type,
        'qId': (f['qId']?['stringValue'] ?? '').toString(),
        'bankKey': (f['bankKey']?['stringValue'] ?? '').toString(),
        'bankName': (f['bankName']?['stringValue'] ?? '').toString(),
        'chapter': (f['chapter']?['stringValue'] ?? '').toString(),
        'topic': (f['topic']?['stringValue'] ?? '').toString(),
        'snippet': (f['snippet']?['stringValue'] ?? '').toString(),
        'category': cat,
        'message': (f['message']?['stringValue'] ?? '').toString(),
        'reporter': (f['reporter']?['stringValue'] ?? 'Guest').toString(),
        'status': (f['status']?['stringValue'] ?? 'open').toString(),
        'createdAt': int.tryParse(f['createdAt']?['integerValue']?.toString() ?? '0') ?? 0,
      });
    }
    out.sort((a, b) => (b['createdAt'] as int).compareTo(a['createdAt'] as int));
    return out;
  }

  Future<String?> updateReportStatus(String docId, String status) async {
    if (!isAdmin) return 'Admin privileges required.';
    final s = await ensureFreshToken();
    if (s == null) return 'Not signed in.';
    final resp = await http.patch(
      _reportDocUri(docId, query: 'updateMask.fieldPaths=status'),
      headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${s.idToken}'},
      body: jsonEncode({
        'fields': {'status': {'stringValue': status}}
      }),
    ).timeout(_httpTimeout);
    return (resp.statusCode >= 200 && resp.statusCode < 300) ? null : 'Failed (${resp.statusCode})';
  }

  Future<String?> deleteReport(String docId) async {
    if (!isAdmin) return 'Admin privileges required.';
    final s = await ensureFreshToken();
    if (s == null) return 'Not signed in.';
    final resp = await http.delete(
      _reportDocUri(docId),
      headers: {'Authorization': 'Bearer ${s.idToken}'},
    ).timeout(_httpTimeout);
    return (resp.statusCode >= 200 && resp.statusCode < 300) ? null : 'Failed (${resp.statusCode})';
  }

  // --- Community Smart Question Difficulty Telemetry (question_stats/{qId}) ---
  final Map<String, Map<String, int>> _qStatCache = {};

  String _safeStatId(String qId) => qId.replaceAll('/', '_').trim();

  Uri _qStatDocUri(String qId) => Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/question_stats/${Uri.encodeComponent(_safeStatId(qId))}',
      );

  Map<String, int>? getCachedQuestionStat(String qId) => _qStatCache[_safeStatId(qId)];

  Future<Map<String, int>?> fetchQuestionStat(String qId) async {
    final safeId = _safeStatId(qId);
    if (safeId.isEmpty) return null;
    if (_qStatCache.containsKey(safeId)) return _qStatCache[safeId];
    try {
      final resp = await http.get(_qStatDocUri(safeId)).timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final d = jsonDecode(resp.body) as Map<String, dynamic>;
        final f = (d['fields'] as Map?) ?? const {};
        final stat = <String, int>{
          'attempts': int.tryParse(f['attempts']?['integerValue']?.toString() ?? '0') ?? 0,
          'wrong': int.tryParse(f['wrongCount']?['integerValue']?.toString() ?? '0') ?? 0,
          'aids': int.tryParse(f['aidCount']?['integerValue']?.toString() ?? '0') ?? 0,
        };
        _qStatCache[safeId] = stat;
        return stat;
      }
    } catch (_) {}
    return null;
  }

  Future<void> recordQuestionStat(String qId, {bool attempted = false, bool wrong = false, bool usedAid = false}) async {
    final safeId = _safeStatId(qId);
    if (safeId.isEmpty || (!attempted && !wrong && !usedAid)) return;
    final s = await ensureFreshToken();
    if (s == null) return;
    try {
      final transforms = <Map<String, dynamic>>[];
      final fieldOrder = <String>[];
      if (attempted) {
        transforms.add({'fieldPath': 'attempts', 'increment': {'integerValue': '1'}});
        fieldOrder.add('attempts');
      }
      if (wrong) {
        transforms.add({'fieldPath': 'wrongCount', 'increment': {'integerValue': '1'}});
        fieldOrder.add('wrong');
      }
      if (usedAid) {
        transforms.add({'fieldPath': 'aidCount', 'increment': {'integerValue': '1'}});
        fieldOrder.add('aids');
      }
      final commitUri = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents:commit',
      );
      final resp = await http.post(
        commitUri,
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${s.idToken}'},
        body: jsonEncode({
          'writes': [
            {
              'transform': {
                'document': 'projects/$_projectId/databases/(default)/documents/question_stats/$safeId',
                'fieldTransforms': transforms,
              }
            }
          ]
        }),
      ).timeout(const Duration(seconds: 6));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        // Parse server transformResults directly so cache reflects exact community totals!
        final body = jsonDecode(resp.body);
        final wr = (body is Map && body['writeResults'] is List && (body['writeResults'] as List).isNotEmpty)
            ? body['writeResults'][0]
            : null;
        final tr = (wr is Map && wr['transformResults'] is List) ? (wr['transformResults'] as List) : null;
        if (tr != null && tr.length == fieldOrder.length) {
          final cur = Map<String, int>.from(_qStatCache[safeId] ?? {'attempts': 0, 'wrong': 0, 'aids': 0});
          for (int i = 0; i < fieldOrder.length; i++) {
            final v = int.tryParse(tr[i]?['integerValue']?.toString() ?? '');
            if (v != null) cur[fieldOrder[i]] = v;
          }
          _qStatCache[safeId] = cur;
        }
      }
    } catch (_) {}
  }

  // --- Strictly Private User Secrets (users/{uid}/secrets/ai — unreadable even by Admin!) ---
  Uri _privateAiSecretUri(String uid) => Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/users/${Uri.encodeComponent(uid)}/secrets/ai',
      );

  Future<void> savePrivateAiKey(String apiKey) async {
    final s = await ensureFreshToken();
    if (s == null) return;
    try {
      await http.patch(
        _privateAiSecretUri(s.uid),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${s.idToken}'},
        body: jsonEncode({
          'fields': {
            'geminiKey': {'stringValue': apiKey.trim()},
            'updatedAt': {'integerValue': '${DateTime.now().millisecondsSinceEpoch}'},
          }
        }),
      ).timeout(_httpTimeout);
    } catch (_) {}
  }

  Future<String?> fetchPrivateAiKey() async {
    final s = await ensureFreshToken();
    if (s == null) return null;
    try {
      final resp = await http.get(
        _privateAiSecretUri(s.uid),
        headers: {'Authorization': 'Bearer ${s.idToken}'},
      ).timeout(_httpTimeout);
      if (resp.statusCode == 200) {
        final d = jsonDecode(resp.body) as Map<String, dynamic>;
        final k = (d['fields']?['geminiKey']?['stringValue'] ?? '').toString().trim();
        if (k.isNotEmpty) {
          await ProgressService.instance.setAiKey(k);
          return k;
        }
      }
    } catch (_) {}
    return null;
  }
}
