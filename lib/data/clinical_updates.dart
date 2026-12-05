/// Non-destructive clinical guideline update pearls (2024–2026),
/// render-time OCR typo repairs, and normalized stem deduplication helpers.
class ClinicalGuidelinePearl {
  final String title;
  final String body;
  final String source;

  const ClinicalGuidelinePearl({
    required this.title,
    required this.body,
    required this.source,
  });
}

class ClinicalUpdates {
  ClinicalUpdates._();

  static const Map<String, ClinicalGuidelinePearl> _pearls = {
    'brig-710': ClinicalGuidelinePearl(
      title: '2024–2026 Guideline Update · Emergency Hyperkalemia (ESRD)',
      body:
          'Give IV calcium gluconate first for immediate cardiac membrane stabilization when peaked T waves or ECG changes are present, followed by temporizing intracellular shift (IV regular insulin + dextrose, nebulized albuterol) and urgent hemodialysis for definitive K⁺ elimination. Avoid sodium polystyrene sulfonate (Kayexalate) due to colonic necrosis risk; newer K⁺ binders (sodium zirconium cyclosilicate or patiromer) are preferred when GI elimination is needed.',
      source: 'KDIGO Acute Hyperkalemia Guidance',
    ),
    'brig-1220': ClinicalGuidelinePearl(
      title: '2023 ACC/AHA & 2024 ESC Update · Atrial Fibrillation in CKD',
      body:
          'For non-valvular AF with CKD (Cr 2.6 mg/dL; CrCl ~20–25 mL/min), direct oral anticoagulants — specifically apixaban (or renally dose-adjusted rivaroxaban/edoxaban per CrCl) — are now preferred over warfarin in eligible patients with CrCl ≥15 mL/min. Dabigatran 150 mg BID remains avoided in severe CKD.',
      source: '2023 ACC/AHA & 2024 ESC AF Guidelines',
    ),
    'brig-357': ClinicalGuidelinePearl(
      title: '2023 ACC/AHA & 2024 ESC Update · Atrial Fibrillation in CKD',
      body:
          'For non-valvular AF with CKD (Cr 2.6 mg/dL; CrCl ~20–25 mL/min), direct oral anticoagulants — specifically apixaban (or renally dose-adjusted rivaroxaban/edoxaban per CrCl) — are now preferred over warfarin in eligible patients with CrCl ≥15 mL/min. Dabigatran 150 mg BID remains avoided in severe CKD.',
      source: '2023 ACC/AHA & 2024 ESC AF Guidelines',
    ),
    'abim-8220': ClinicalGuidelinePearl(
      title: 'ASCO / ASH / NCCN Update · Cancer-Associated VTE',
      body:
          'Oral Factor Xa inhibitors (apixaban, edoxaban, or rivaroxaban) are now first-line alongside LMWH (enoxaparin) for cancer-associated VTE. LMWH or apixaban is preferred over edoxaban/rivaroxaban in patients with intact luminal GI/GU malignancies or high GI bleeding risk; among the listed options here, enoxaparin remains the best answer.',
      source: 'ASCO / ASH / NCCN VTE Guidelines',
    ),
    'dav1k-14-44': ClinicalGuidelinePearl(
      title: 'All-False MTF Resolution · Anticonvulsants',
      body:
          'Every listed statement in this Davidson\'s item is FALSE: (1) routine plasma level monitoring is NOT useful for sodium valproate due to poor level-effect correlation, (2) primidone is associated with folate-deficiency megaloblastic anaemia rather than sideroblastic anaemia, and (3) ethosuximide (or valproate) — not clonazepam — is first-line therapy for absence seizures.',
      source: 'Davidson\'s Principles & Practice / NICE Epilepsy Guidance',
    ),
  };

  /// Returns a non-destructive clinical guideline update pearl for [qId], if available.
  static ClinicalGuidelinePearl? guidelinePearlFor(String qId) => _pearls[qId];

  /// Repairs verified OCR typos at render time without mutating stored database records.
  static String cleanOcr(String qId, String text) {
    if (text.isEmpty) return text;
    if (qId == 'brig-357') {
      return text
          .replaceAll('insuiciency', 'insufficiency')
          .replaceAll('indeinitely', 'indefinitely')
          .replaceAll('iibrillation', 'fibrillation')
          .replaceAll('here is a soft left carotid bruit', 'There is a soft left carotid bruit')
          .replaceAll('his patient presents with', 'This patient presents with');
    }
    if (qId == 'brig-1220') {
      return text.replaceAll(
        'baseline creatinine of She underwent',
        'baseline creatinine of 2.6 mg/dL. She underwent',
      );
    }
    return text;
  }

  /// Computes a normalized 120-character alphanumeric stem key for near-duplicate detection.
  static String normalizeStemKey(String stem) {
    final cleaned = stem
        .toLowerCase()
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'^\s*\d+\s*[-.)]\s*'), '')
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (cleaned.length <= 120) return cleaned;
    return cleaned.substring(0, 120);
  }
}
