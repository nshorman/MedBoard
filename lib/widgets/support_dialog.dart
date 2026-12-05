import 'package:flutter/material.dart';
import '../services/app_strings.dart';
import '../services/firebase_service.dart';

class SupportDialog extends StatefulWidget {
  const SupportDialog({super.key});

  @override
  State<SupportDialog> createState() => _SupportDialogState();
}

class _SupportDialogState extends State<SupportDialog> {
  String _category = 'suggestion';
  final TextEditingController _msgCtrl = TextEditingController();
  final TextEditingController _contactCtrl = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _msgCtrl.dispose();
    _contactCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final msg = _msgCtrl.text.trim();
    if (msg.length < 3) {
      setState(() => _error = S.t('Please enter at least 3 characters.', 'يرجى كتابة 3 أحرف على الأقل.'));
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final contact = _contactCtrl.text.trim();
    final fullMsg = contact.isNotEmpty ? '$msg\n[Contact: $contact]' : msg;
    final err = await FirebaseService.instance.submitReport(
      null,
      _category,
      fullMsg,
      type: 'suggestion',
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _sending = false;
        _error = err;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cats = <(String, String)>[
      ('suggestion', S.t('💡 Suggestion', '💡 اقتراح تطوير')),
      ('complaint', S.t('⚠️ Complaint', '⚠️ شكوى')),
      ('support', S.t('🎧 Contact Admin', '🎧 تواصل مع الإدارة')),
      ('bug', S.t('🐛 Technical Bug', '🐛 مشكلة تقنية')),
    ];
    return AlertDialog(
      title: Text(
        S.t('🎧 Support & Contact Admin', '🎧 الدعم والشكاوى والاقتراحات'),
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              S.t(
                'Send suggestions, complaints, or support requests directly to the Admin team.',
                'أرسل اقتراحاتك أو شكواك أو استفسارك مباشرة إلى الإدارة، وستصلهم فوراً في صفحة التقارير.',
              ),
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: cats.map((c) {
                final sel = _category == c.$1;
                return ChoiceChip(
                  label: Text(c.$2, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  selected: sel,
                  visualDensity: VisualDensity.compact,
                  onSelected: _sending ? null : (_) => setState(() => _category = c.$1),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _msgCtrl,
              maxLines: 4,
              maxLength: 1200,
              decoration: InputDecoration(
                labelText: S.t('Your Message', 'الرسالة'),
                hintText: S.t('Write your suggestion, complaint, or question...', 'اكتب اقتراحك أو شكواك أو استفسارك بالتفصيل...'),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _contactCtrl,
              maxLength: 100,
              decoration: InputDecoration(
                labelText: S.t('Contact for reply (Optional)', 'وسيلة تواصل للرد (اختياري)'),
                hintText: S.t('Email or WhatsApp', 'بريد إلكتروني أو واتساب'),
                border: const OutlineInputBorder(),
                isDense: true,
                counterText: '',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(fontSize: 12, color: cs.error, fontWeight: FontWeight.w700)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.of(context).pop(false),
          child: Text(S.t('Cancel', 'إلغاء')),
        ),
        FilledButton.icon(
          onPressed: _sending ? null : _submit,
          icon: _sending
              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.send_rounded, size: 16),
          label: Text(S.t('Send', 'إرسال')),
        ),
      ],
    );
  }
}
