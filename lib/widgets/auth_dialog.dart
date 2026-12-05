import 'package:flutter/material.dart';
import '../services/app_strings.dart';
import '../services/firebase_service.dart';
import '../services/progress_service.dart';

class AuthDialog extends StatefulWidget {
  final bool mandatoryLock;
  final VoidCallback onAuthChanged;

  const AuthDialog({super.key, required this.mandatoryLock, required this.onAuthChanged});

  @override
  State<AuthDialog> createState() => _AuthDialogState();
}

class _AuthDialogState extends State<AuthDialog> {
  bool _isSignUp = false;
  bool _busy = false;
  String? _error;
  String? _info;
  final _displayNameCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  @override
  void dispose() {
    _displayNameCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSignUp) {
      final em = _userCtrl.text.trim();
      final parts = em.split('@');
      if (parts.length != 2 || parts[0].isEmpty || !parts[1].contains('.') || parts[1].startsWith('.') || parts[1].endsWith('.')) {
        setState(() {
          _error = S.t('Please enter a valid email address.', 'يرجى إدخال بريد إلكتروني صحيح.');
          _info = null;
        });
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final err = await FirebaseService.instance.authenticate(
      rawUser: _userCtrl.text,
      password: _passCtrl.text,
      isSignUp: _isSignUp,
      displayName: _isSignUp ? _displayNameCtrl.text : null,
    );
    if (!mounted) return;
    if (err != null) {
      final isPendingTrial = FirebaseService.instance.trialModePendingApproval;
      setState(() {
        _busy = false;
        if (isPendingTrial) {
          _info = err;
          _error = null;
        } else {
          _error = err;
          _info = null;
        }
      });
      if (isPendingTrial) {
        widget.onAuthChanged();
      }
    } else {
      widget.onAuthChanged();
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _forgotPassword() async {
    final raw = _userCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _error = S.t(
          'Enter your email address above first, then tap Forgot Password.',
          'أدخل بريدك الإلكتروني أعلاه أولاً ثم اضغط نسيت كلمة المرور.',
        );
        _info = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final err = await FirebaseService.instance.sendPasswordReset(raw);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (err != null) {
        _error = err;
      } else {
        _info = S.t(
          'Password reset link sent! Check your email inbox (and spam folder).',
          'تم إرسال رابط إعادة تعيين كلمة المرور! تحقّق من بريدك الإلكتروني (ومجلد الرسائل غير المرغوب فيها).',
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ProgressService.instance.session;
    final cfg = ProgressService.instance.config;
    final cs = Theme.of(context).colorScheme;
    final canDismiss = !widget.mandatoryLock || FirebaseService.instance.trialModePendingApproval;

    return PopScope(
      canPop: canDismiss,
      child: AlertDialog(
        title: Row(
          children: [
            Expanded(
              child: Text(
                S.t('Account & Cloud Sync', 'الحساب والمزامنة السحابية'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
            if (canDismiss)
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => Navigator.of(context).pop(),
              ),
          ],
        ),
        content: SingleChildScrollView(
          child: s != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            S.t('Signed in as: ${s.username}', 'مسجّل الدخول باسم: ${s.username}'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (FirebaseService.isRealEmail(s.email)) ...[
                            const SizedBox(height: 2),
                            Text(s.email, style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                          ],
                          const SizedBox(height: 4),
                          Text(
                            S.t(
                              'Offline-first + Firestore Cloud Sync active',
                              'العمل دون إنترنت + المزامنة السحابية مفعّلة',
                            ),
                            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () async {
                                    setState(() => _busy = true);
                                    final msg = await FirebaseService.instance.syncProgress();
                                    if (!mounted) return;
                                    setState(() {
                                      _busy = false;
                                      _error = msg;
                                    });
                                    widget.onAuthChanged();
                                  },
                            icon: const Icon(Icons.cloud_sync, size: 18),
                            label: Text(S.t('Sync Now', 'مزامنة الآن')),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: cs.error),
                            onPressed: () async {
                              await FirebaseService.instance.signOut();
                              widget.onAuthChanged();
                              if (context.mounted) Navigator.of(context).pop();
                            },
                            icon: const Icon(Icons.logout, size: 18),
                            label: Text(S.t('Log Out', 'تسجيل الخروج')),
                          ),
                        ),
                      ],
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!, style: TextStyle(color: cs.error, fontSize: 12)),
                    ],
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.mandatoryLock && !FirebaseService.instance.trialModePendingApproval)
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          S.t(
                            '🔒 Free trial limit (${cfg.trialLimit} questions) reached — sign in or create an account to unlock all 29,113 questions.',
                            '🔒 انتهت الفترة التجريبية (${cfg.trialLimit} سؤالاً) — سجّل الدخول أو أنشئ حساباً لإكمال الدراسة وفتح 29,113 سؤالاً.',
                          ),
                          textDirection: S.isAr ? TextDirection.rtl : TextDirection.ltr,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cs.onPrimaryContainer),
                        ),
                      ),
                    SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(value: false, label: Text(S.t('Sign In', 'تسجيل الدخول'))),
                        ButtonSegment(value: true, label: Text(S.t('Create Account', 'إنشاء حساب'))),
                      ],
                      selected: {_isSignUp},
                      onSelectionChanged: (v) => setState(() {
                        _isSignUp = v.first;
                        _error = null;
                        _info = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                    if (_isSignUp) ...[
                      TextField(
                        controller: _displayNameCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: S.t('Username (shown in app & Group Exams)', 'اسم المستخدم (يظهر في التطبيق والمجموعات)'),
                          hintText: S.t('e.g. Dr. Ahmad', 'مثال: Dr. Ahmad'),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: _userCtrl,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: _isSignUp
                            ? S.t('Email', 'البريد الإلكتروني')
                            : S.t('Email or Username', 'البريد الإلكتروني أو اسم المستخدم'),
                        hintText: _isSignUp
                            ? S.t('e.g. dr.name@gmail.com', 'مثال: dr.name@gmail.com')
                            : S.t('Email or username', 'البريد الإلكتروني أو اسم المستخدم'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _passCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: S.t('Password (min 6 chars)', 'كلمة المرور (6 أحرف على الأقل)'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                    if (!_isSignUp)
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: _busy ? null : _forgotPassword,
                          child: Text(
                            S.t('Forgot Password?', 'نسيت كلمة المرور؟'),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    if (_isSignUp) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: cs.secondaryContainer.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          S.t(
                            '📧 Use your real email to receive a verification link and enable password reset. Trial Mode stays active while awaiting Admin approval.',
                            '📧 استخدم بريدك الإلكتروني الحقيقي لاستلام رابط التفعيل وإمكانية استعادة كلمة المرور. يبقى الوضع التجريبي فعّالاً لحين موافقة الإدارة.',
                          ),
                          textDirection: S.isAr ? TextDirection.rtl : TextDirection.ltr,
                          style: TextStyle(fontSize: 11.5, color: cs.onSecondaryContainer, height: 1.35),
                        ),
                      ),
                    ],
                    if (cfg.supportNote.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(cfg.supportNote, style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
                    ],
                    if (_info != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.green.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.green.shade600.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          _info!,
                          style: TextStyle(color: Colors.green.shade800, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!, style: TextStyle(color: cs.error, fontSize: 12, fontWeight: FontWeight.w600)),
                    ],
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_isSignUp ? S.t('Create Account', 'إنشاء حساب') : S.t('Sign In', 'تسجيل الدخول')),
                    ),
                    if (FirebaseService.instance.trialModePendingApproval) ...[
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: Text(S.t('Continue in Trial Mode', 'المتابعة في الوضع التجريبي')),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
