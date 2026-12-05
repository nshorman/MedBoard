import 'package:flutter/foundation.dart';
import 'progress_service.dart';

/// Centralized bilingual UI strings (English / Arabic) for MedBoard IM.
/// Medical terminology, Q-Bank names, specialties, and clinical terms are intentionally kept in English.
class S {
  static final ValueNotifier<String> langNotifier = ValueNotifier<String>('en');

  static bool get isAr => langNotifier.value == 'ar';

  static void init() {
    langNotifier.value = ProgressService.instance.appLang;
  }

  static Future<void> setLang(String code) async {
    final normalized = code == 'ar' ? 'ar' : 'en';
    langNotifier.value = normalized;
    await ProgressService.instance.setAppLang(normalized);
  }

  static String t(String en, String ar) => isAr ? ar : en;

  static const Map<String, (String en, String ar)> _dict = {
    // Drawer & Navigation
    'wrong_hub': ('Wrong Questions Hub', 'مركز الأسئلة الخاطئة'),
    'notes_hub': ('Notes & Pearls Hub', 'الملاحظات و Pearls'),
    'pomodoro': ('Pomodoro Focus Timer', 'مؤقت التركيز (Pomodoro)'),
    'habits_hub': ('Habits, Widgets & Alerts', 'العادات والويدجت والتنبيهات'),
    'analytics_hub': ('Analytics & Weak Areas', 'الإحصائيات ونقاط الضعف'),
    'theme': ('Theme', 'المظهر'),
    'language': ('Language', 'اللغة'),
    'help_manual': ('Help & User Manual', 'دليل الاستخدام'),
    'admin_panel': ('Admin Control Panel', 'لوحة التحكم (Admin)'),
    'guest_mode': ('Guest Mode', 'وضع الزائر'),
    'sign_in': ('Sign In', 'تسجيل الدخول'),
    'today': ('today', 'اليوم'),
    'study': ('Study', 'الدراسة'),
    'wrong': ('Wrong', 'الأخطاء'),
    'notes': ('Notes', 'الملاحظات'),
    'habits': ('Habits', 'العادات'),
    'stats': ('Stats', 'الإحصائيات'),

    // Home Screen & Question Controls
    'search_tooltip': ('Search Questions & Topics', 'بحث في الأسئلة والمواضيع'),
    'exam_tooltip': ('Timed Exam Simulator', 'بدء اختبار مؤقت (Exam)'),
    'filter_tooltip': ('Filter Banks, Chapters & Topics', 'تصفية Q-Banks والتخصصات'),
    'prev': ('Previous', 'السابق'),
    'next': ('Next', 'التالي'),
    'clues': ('Clues', 'Clues'),
    'hint': ('Hint', 'تلميح'),
    'ai_tutor': ('AI Tutor', 'AI Tutor'),
    'note': ('Note', 'ملاحظة'),
    'report': ('Report', 'إبلاغ'),
    'explain': ('Explain', 'الشرح'),
    'concise': ('⚡ Concise', '⚡ مختصر'),
    'full': ('📖 Full', '📖 الشرح الكامل'),
    'all_banks': ('All Banks', 'جميع البنوك'),
    'all_chapters': ('All Chapters', 'جميع التخصصات'),
    'all_topics': ('All Topics', 'جميع المواضيع'),
    'apply_filters': ('Apply Filters', 'تطبيق التصفية'),
    'reset_filters': ('Reset', 'إعادة ضبط'),
    'search_hint': ('Search topics, diseases, drugs, or stem…', 'ابحث عن topic أو مرض أو دواء أو نص السؤال…'),
    'matching_topics': ('Matching Topics', 'المواضيع المطابقة'),
    'matching_questions': ('Matching Questions', 'الأسئلة المطابقة'),

    // Tabs & Sub-screens
    'widgets_tab': ('🏠 Widgets', '🏠 الويدجت'),
    'alerts_tab': ('🔔 Alerts', '🔔 التنبيهات'),
    'gate_tab': ('🔓 Study Gate', '🔓 قفل الشاشة'),
    'start_exam': ('Start Timed Exam', 'بدء الاختبار المؤقت'),
    'exam_setup': ('Timed Exam Simulator', 'إعداد الاختبار المؤقت'),
    'question_count': ('Number of Questions', 'عدد الأسئلة'),
    'time_limit': ('Time Limit (Minutes)', 'الوقت (بالدقائق)'),
    'wrong_only': ('Wrong Questions Only', 'الأسئلة الخاطئة فقط'),
    'unanswered_only': ('Unanswered Only', 'الأسئلة غير المحلولة فقط'),
    'all_questions': ('All Questions', 'جميع الأسئلة'),
    'practice_wrong': ('Practice Wrong Questions', 'تدرب على الأسئلة الخاطئة'),
    'no_wrong_yet': ('No wrong questions recorded yet — great job!', 'لا توجد أسئلة خاطئة مسجلة بعد — أحسنت!'),
    'no_notes_yet': ('No saved notes or Pearls yet.', 'لا توجد ملاحظات أو Pearls محفوظة بعد.'),
    'overall_accuracy': ('Overall Accuracy', 'الدقة الإجمالية'),
    'questions_solved': ('Questions Solved', 'الأسئلة المحلولة'),
    'weakest_chapters': ('Weakest Chapters', 'أضعف التخصصات'),
    'weakest_topics': ('Weakest Topics', 'أضعف المواضيع'),
    'drill_weak': ('Drill Weak Areas', 'تدريب على نقاط الضعف'),
    'save_settings': ('Save Settings', 'حفظ الإعدادات'),
  };

  static String get(String key) {
    final pair = _dict[key];
    if (pair == null) return key;
    return isAr ? pair.$2 : pair.$1;
  }
}
