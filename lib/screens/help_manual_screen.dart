import 'package:flutter/material.dart';
import '../services/app_strings.dart';

class HelpManualScreen extends StatefulWidget {
  const HelpManualScreen({super.key});

  @override
  State<HelpManualScreen> createState() => _HelpManualScreenState();
}

class _HelpManualScreenState extends State<HelpManualScreen> {
  late bool _isAr;

  @override
  void initState() {
    super.initState();
    _isAr = S.isAr;
  }

  static const _sections = <({String arTitle, String enTitle, String arBody, String enBody})>[
    (
      arTitle: '1. البنوك الـ14 و18 فصلاً و223 موضوعاً (29,113 سؤالاً)',
      enTitle: '1. 14 Q-Banks, 18 Chapters & 223 Topics (29,113 Qs)',
      arBody: '• يضم التطبيق 29,113 سؤالاً في الطب الباطني عبر 14 بنكاً عالمياً (Part 1 وPart 2 وGULF Prometric وCecil+MayoClinic وMRCP Pastpapers P2 2024-2026) بالأسماء المحدّثة: Passmedicine P2 2025، Pastest P2 2025، Onexamination P2 2026، Passmedicine P1 2026، Pastest P1 2025، Brigham 1-3ed، ABIM، Harrison 20e، Harrison 19e، MKSAP 19، Arab Board P2، وDavidson.\n• جميع الأسئلة مصنّفة بشكل موحّد عبر 18 فصلاً طبياً و223 موضوع سريري موحّد (Canonical Topics)، وتعمل دون إنترنت بالكامل (Offline-First) مع 2,508 صورة سريرية محسّنة وعالية الوضوح.',
      enBody: '• Includes 29,113 Internal Medicine questions across 14 updated global Q-banks (including Part 1, Part 2, GULF Prometric, Cecil+MayoClinic & MRCP Pastpapers P2 2024-2026): Passmedicine P2 2025, Pastest P2 2025, Onexamination P2 2026, Passmedicine P1 2026, Pastest P1 2025, Brigham 1-3ed, ABIM, Harrison 20e, Harrison 19e, MKSAP 19, Arab Board P2, and Davidson.\n• All questions are standardized across 18 medical chapters and 223 canonical clinical topics, with 2,508 optimized, high-resolution clinical images, running 100% offline-first.',
    ),
    (
      arTitle: '2. الدلائل الاستشارية (v2.0)، التلميحات المتدرّجة، شطب المشتتات والشرح السريري',
      enTitle: '2. Consultant v2.0 Clues, 3-Step Hints, Strike-Through & Clinical Breakdown',
      arBody: '• 🖍️ Clues: تظلّل الدلائل السريرية الفارقة حرفياً داخل نص السؤال، بما في ذلك العلامات السلبية الفارقة (Pertinent Negatives، مثل afebrile وno rash وintact sensation)، مع حماية حدود الكلمات للاختصارات الطبية.\n• 💡 Smart Hints (3 خطوات): سلّم تفكير استشاري متدرّج (1. التأطير السريري ← 2. المميّز التحليلي دون كشف الإجابة ← 3. الخلاصة السريرية)، ويُقفَل تلقائياً في وضع Strict Exam.\n• شطب المشتتات (Strike-Through): اضغط مطوّلاً على أي خيار مستبعَد لشطبه بخط واضح (بأسلوب UWorld/AMBOSS).\n• الشرح السريري (⚡ Concise | 📖 Full): عرض مختصر أو كامل للشروحات مع جداول مخبرية متكيّفة مع شاشات الهاتف (حتى 360dp) والجهاز اللوحي بأرقام جدولية منتظمة.',
      enBody: '• 🖍️ Clues: Highlights high-signal verbatim clinical cues in the stem—including decisive Pertinent Negatives (e.g., afebrile, no rash, intact sensation)—with word-boundary protection for medical acronyms.\n• 💡 3-Step Smart Hints: Progressive Attending Ladder (Step 1 Clinical Framing → Step 2 Spoiler-Free Analytic Discriminator → Step 3 Clinical Pearl), automatically locked during Strict Exam mode.\n• Distractor Strike-Through: Long-press any ruled-out option to cross it out cleanly (UWorld/AMBOSS workflow).\n• Clinical Breakdown (⚡ Concise | 📖 Full): Concise or full explanations with adaptive lab tables (down to 360dp) and tabular numerals on both phone and tablet.',
    ),
    (
      arTitle: '3. البحث الفوري الموزون (FTS5) والفلاتر الذكية',
      enTitle: '3. Instant Weighted FTS5 Search & Smart Filters',
      arBody: '• محرك بحث فوري على جهازك (SQLite FTS5) يُبنى تلقائياً بترتيب BM25 الموزون، ويعطي الأولوية لتطابق الموضوع ونص السؤال قبل الشرح.\n• يمكنك البحث بأي مرض أو دواء أو قيمة مخبرية عبر جميع الأسئلة (29,113 سؤالاً)، مع دمج التصفية حسب البنك والفصل والموضوع وحالة الحل (غير المحلولة، الأخطاء، المقيّمة بالنجوم، الملاحظات).',
      enBody: '• Instant on-device SQLite FTS5 search engine built automatically with weighted BM25 ranking, prioritizing Topic and Stem matches ahead of explanations.\n• Search any disease, drug, or lab value across all 29,113 questions and combine with Bank, Chapter, Topic, and Status filters (Unanswered, Wrong, Starred, Notes).',
    ),
    (
      arTitle: '4. محاكي الامتحان المؤقّت وغرف الامتحانات الجماعية',
      enTitle: '4. Timed Exam Simulator & Group Exam Rooms',
      arBody: '• يدعم وضع Strict (دون كشف الإجابات أو الدلائل أو التلميحات حتى التسليم) ووضع Tutor (مراجعة فورية)، مع قوالب جاهزة مثل Board P2 Mock (100 سؤال · 180 دقيقة).\n• يشمل الإيقاف المؤقت والاستئناف (Pause/Resume) مع إخفاء نص السؤال، وعلامة Flag للمراجعة، والتصحيح الدقيق بنظام المطابقة التامة لأسئلة الصواب والخطأ المتعددة (MTF)، وتقارير نتائج تفصيلية (حدّ النجاح ≥ 65%)، وغرف امتحانات جماعية متزامنة مع زملائك.',
      enBody: '• Supports Strict Mode (no answers, Clues, or Hints until submission) and Tutor Mode (instant review), with presets like Board P2 Mock (100 Qs · 180 min).\n• Includes Pause/Resume (hiding the vignette), Flag for review, exact-set Multiple True/False (MTF) grading, detailed score reports (≥ 65% pass threshold), and real-time Group Exam Rooms with colleagues.',
    ),
    (
      arTitle: '5. العلامة المتوقعة القابلة للطي والتحليلات الإحصائية',
      enTitle: '5. Collapsible Predicted Exam Score & Analytics',
      arBody: '• تظهر بطاقة العلامة المتوقعة (Predicted Exam Score) مطويةً افتراضياً (لعرض العلامة المتوقعة ±% واحتمال النجاح) لإبقاء قائمة التخصصات والمواضيع واضحةً؛ اضغط (▾ التفاصيل) لتوسيعها وعرض إتقان المنهج، وقوة التذكّر FSRS R(t)، وخيار التبديل بين IM Core (2k) وكامل البنك، وملاحظة المعايرة، وزر التدريب السريع بضغطة واحدة (Drill 20 Qs).\n• تشمل التحليلات فترات الثقة الإحصائية (Wilson 95% CI) عبر جميع الفصول الـ18 والمواضيع الـ200، والتدريب على نقاط الضعف (Weak Areas Drill)، وتصدير البيانات بصيغة CSV.',
      enBody: '• The Predicted Exam Score card starts collapsed by default (showing your predicted score ±% and pass probability) to keep your Specialties & Topics list clear; tap (▾ Details) to expand Blueprint Mastery, FSRS Memory R(t), the IM Core (2k) vs. Full Bank toggle, Calibration Note, and 1-tap Drill 20 Qs.\n• Includes Wilson 95% Confidence Intervals across all 18 chapters and 200 topics, Weak Areas Drill, and CSV export.',
    ),
    (
      arTitle: '6. المعلّم الطبي الذكي (AI Medical Tutor — EN / AR / AR+)',
      enTitle: '6. AI Medical Tutor (EN / AR / AR+)',
      arBody: '• يدعم 3 أنماط لغوية (EN، AR، AR+) و3 شخصيات تعليمية (المعلّم السقراطي، والاستشاري السريري، ومراجعة 30 ثانية)، مع أزرار سريرية سريعة للتشخيص التفريقي وتحليل الخيارات الخاطئة.\n• يعمل مباشرةً عبر الذكاء الاصطناعي السحابي المجاني متعدد النماذج أو بمفتاح Gemini API الخاص بك (مع مزامنته تلقائياً وبأمان بين الموقع وتطبيق الأندرويد)، مع إمكانية حفظ أي فائدة في ملاحظاتك بضغطة واحدة (+ Save to Note).',
      enBody: '• Supports 3 language modes (EN, AR, AR+) and 3 teaching personas (Socratic Tutor, Bedside Attending, and 30-Sec Cram), with quick clinical prompts for differential diagnosis and wrong options.\n• Works out of the box via multi-model Free Cloud AI or your own Gemini API key (synced automatically and securely between Web and Android), with 1-tap saving of any pearl to your notes (+ Save to Note).',
    ),
    (
      arTitle: '7. مراكز المراجعة (Wrong & Notes) والحذف الدائم بين الأجهزة',
      enTitle: '7. Study Hubs (Wrong & Notes) & Cross-Device Deletion',
      arBody: '• راجع جميع أخطائك (Wrong) وملاحظاتك المحفوظة (Notes) مع التصفية حسب الوسوم السريرية (High-Yield، Guideline، Pharm) وتقييم الصعوبة بالنجوم (1–5★).\n• حذف أي ملاحظة يزيل نصّها ووسومها نهائياً، ويسجّل الحذف سحابياً (deletedNotes) فلا تعود للظهور أبداً عند المزامنة مع أي جهاز آخر.',
      enBody: '• Review all Wrong answers and saved Notes, filtered by clinical tags (High-Yield, Guideline, Pharm) and 1–5★ difficulty ratings.\n• Deleting a note permanently removes both its text and tags, recording a cloud deletion marker (deletedNotes) so it never reappears when syncing across devices.',
    ),
    (
      arTitle: '8. القيم المخبرية (SI & US) وبحث الأرقام العربية والإنجليزية',
      enTitle: '8. Lab Values Drawer (SI & US Units) & Arabic/English Digit Search',
      arBody: '• افتح مرجع القيم المخبرية الفوري في أي وقت للمقارنة بين النطاقات المرجعية بالوحدات الدولية (SI/MRCP) والأمريكية التقليدية (US/ABIM) مع فوائد سريرية سريعة.\n• يدعم البحث بالأسماء والاختصارات والأرقام الإنجليزية (0–9) والعربية (٠–٩) مع محاذاة دقيقة للقيم.',
      enBody: '• Open the instant Lab Values reference drawer anytime to compare UK SI (MRCP) and US conventional (ABIM) reference ranges with clinical pearls.\n• Supports searching by name, symbol, or both Western (0–9) and Arabic-Indic (٠–٩) digits, with cleanly aligned values.',
    ),
    (
      arTitle: '9. بومودورو، الويدجت، التذكيرات، وبوابة الدراسة (Study Gate)',
      enTitle: '9. Pomodoro, Home Widgets, Reminders & Study Gate',
      arBody: '• مؤقت تركيز Pomodoro مدمج بـ 4 أنماط، مع نقاط XP وسلسلة الإنجاز اليومية (Daily Streak) وبطاقة عائمة أثناء الحل.\n• 4 ويدجت تفاعلية للشاشة الرئيسية (Sepia، Dark، Light، Compact) لحل الأسئلة وتفعيل Clues مباشرةً، مع تذكيرات ذكية وبوابة الدراسة (Study Gate) المتوافقة مع Android 14–16.',
      enBody: '• Built-in Pomodoro focus timer (4 modes) with XP, daily streaks, and a floating timer pill while solving questions.\n• 4 interactive Android home-screen widgets (Sepia, Dark, Light, Compact) with direct answering and Clues, plus smart reminders and Study Gate, fully compatible with Android 14–16.',
    ),
    (
      arTitle: '10. الثيمات الأربعة (WCAG AA)، المزامنة السحابية، والنسخ الاحتياطي وإعادة التعيين',
      enTitle: '10. 4 WCAG AA Themes, Cloud Sync & Backup/Reset',
      arBody: '• 4 ثيمات دراسة معايرة عالية التباين (WCAG AA) ومريحة للعين: ☀️ Light، 🌙 Dark، 📖 Sepia (ببطاقات ورقية عاجية بارزة)، و🕯️ Night.\n• مزامنة سحابية تلقائية عبر Firebase تعمل دون إنترنت أولاً (Offline-First) بين الموقع وتطبيق الأندرويد بحساب واحد (Username + Password)، وتحترم أوامر إعادة التعيين (resetAt) وحذف الملاحظات، مع إمكانية النسخ الاحتياطي والاستعادة الكاملة بصيغة JSON.',
      enBody: '• 4 calibrated, eye-friendly WCAG AA study themes: ☀️ Light, 🌙 Dark, 📖 Sepia (elevated ivory paper cards), and 🕯️ Night.\n• Automatic offline-first Firebase cloud sync between Web and Android using one account (Username + Password), honoring resets (resetAt) and note deletions, plus full JSON backup and restore.',
    ),
    (
      arTitle: '11. صدقة جارية ورجاء الدعاء',
      enTitle: '11. Free Medical Resource (Sadaqah Jariyah) & Prayer Request',
      arBody: 'يُقدَّم هذا التطبيق والموقع مجاناً بالكامل صدقةً جاريةً لوجه الله تعالى لجميع أطباء الأمراض الباطنية والمتقدمين لامتحانات البورد؛ فلا تنسَ مطوّر هذا العمل ووالدَيه من صالح دعائك.',
      enBody: 'This Q-bank app and website are offered completely free as an ongoing charity (Sadaqah Jariyah) for all Internal Medicine physicians and board candidates. Please keep the creator and his parents in your prayers.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: _isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _isAr ? '📖 دليل الاستخدام والمساعدة' : '📖 Help & User Manual',
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment<bool>(value: true, label: Text('عربي', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800))),
                  ButtonSegment<bool>(value: false, label: Text('EN', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800))),
                ],
                selected: {_isAr},
                showSelectedIcon: false,
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onSelectionChanged: (v) => setState(() => _isAr = v.first),
              ),
            ),
          ],
        ),
        body: ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: _sections.length,
          itemBuilder: (_, i) {
            final sec = _sections[i];
            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: cs.outlineVariant),
              ),
              child: ExpansionTile(
                initiallyExpanded: i == 0,
                title: Text(
                  _isAr ? sec.arTitle : sec.enTitle,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SelectableText(
                      _isAr ? sec.arBody : sec.enBody,
                      textDirection: _isAr ? TextDirection.rtl : TextDirection.ltr,
                      style: const TextStyle(fontSize: 13.2, height: 1.65),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
