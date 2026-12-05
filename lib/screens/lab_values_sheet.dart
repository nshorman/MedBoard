import 'package:flutter/material.dart';
import '../services/app_strings.dart';

class _LabRef {
  final String cat;
  final String name;
  final String si;
  final String us;
  final String? pearl;

  const _LabRef(this.cat, this.name, this.si, this.us, [this.pearl]);
}

class LabValuesSheet extends StatefulWidget {
  const LabValuesSheet({super.key});

  @override
  State<LabValuesSheet> createState() => _LabValuesSheetState();
}

class _LabValuesSheetState extends State<LabValuesSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _cat = 'All';
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  static const _cats = [
    'All',
    'CBC & Coag',
    'Renal & Electrolytes',
    'Liver & GI',
    'ABG & Respiratory',
    'Endocrine & Lipids',
    'Cardiac & Inflammatory',
    'Rheum & Autoimmune',
    'Drug Levels & Tox',
    'Body Fluids & Formulas',
  ];

  static const _labs = <_LabRef>[
    // ── 1. CBC & Coag (13) ──
    _LabRef(
      'CBC & Coag',
      'Hemoglobin (Male / Female)',
      '135–175 / 120–155 g/L',
      '13.5–17.5 / 12.0–15.5 g/dL',
      'Critical <70 g/L (<7 g/dL); transfuse threshold <70 g/L (or <80 g/L in ACS/cardiac)',
    ),
    _LabRef(
      'CBC & Coag',
      'Hematocrit (Male / Female)',
      '0.40–0.52 / 0.36–0.46 L/L',
      '40–52% / 36–46%',
    ),
    _LabRef(
      'CBC & Coag',
      'WBC Count & Differential',
      '4.0–11.0 ×10⁹/L (Neut 2.0–7.5 · Lymph 1.0–4.0 · Eos <0.5)',
      '4,000–11,000 /µL (Neut 40–70% · Lymph 20–40%)',
      'Severe neutropenia (ANC <0.5 ×10⁹/L) + fever = immediate IV antipseudomonal β-lactam',
    ),
    _LabRef(
      'CBC & Coag',
      'Platelets (PLT)',
      '150–400 ×10⁹/L',
      '150,000–400,000 /µL',
      'Critical <20 ×10⁹/L; prophylactic transfusion <10 ×10⁹/L (<50 for surgery/active bleed)',
    ),
    _LabRef(
      'CBC & Coag',
      'MCV / MCH / RDW',
      'MCV 80–100 fL · MCH 27–32 pg · RDW 11.5–14.5%',
      'Same',
      'High RDW + low MCV = Iron deficiency; Normal RDW + low MCV = Thalassemia trait',
    ),
    _LabRef(
      'CBC & Coag',
      'Reticulocyte Count',
      '0.5–2.0% (25–85 ×10⁹/L)',
      '0.5–2.0% (RPI >2 = appropriate marrow response)',
    ),
    _LabRef(
      'CBC & Coag',
      'Ferritin (Male / Female)',
      '30–300 / 15–200 µg/L',
      '30–300 / 15–200 ng/mL',
      '<30 µg/L = iron deficiency; >1,000 = hemochromatosis, Still disease, or HLH',
    ),
    _LabRef(
      'CBC & Coag',
      'Serum Iron / TIBC / Transferrin Sat',
      'Fe 10–30 µmol/L · TIBC 45–72 µmol/L · TSAT 20–50%',
      'Fe 60–170 µg/dL · TIBC 250–400 µg/dL · TSAT 20–50%',
      'TSAT >45% screens for hereditary hemochromatosis; TSAT <20% supports IDA',
    ),
    _LabRef(
      'CBC & Coag',
      'Vitamin B12 / Serum Folate',
      'B12 190–900 ng/L · Folate >3.0 µg/L',
      'B12 190–900 pg/mL · Folate >3.0 ng/mL',
      'B12 def: ↑MMA + ↑Homocysteine; Folate def: Normal MMA + ↑Homocysteine',
    ),
    _LabRef(
      'CBC & Coag',
      'Haptoglobin / LDH (Hemolysis Panel)',
      'Haptoglobin 0.3–2.0 g/L · LDH 140–280 U/L',
      'Haptoglobin 30–200 mg/dL · LDH 140–280 U/L',
      'Intravascular hemolysis: ↓Haptoglobin, ↑LDH, ↑indirect bilirubin, ↑retics, hemoglobinuria',
    ),
    _LabRef(
      'CBC & Coag',
      'INR / PT / aPTT',
      'INR 0.9–1.2 · PT 11–13.5 s · aPTT 25–35 s',
      'Same',
      'Warfarin target INR 2.0–3.0 (2.5–3.5 mechanical mitral); mixing study corrects factor def, not inhibitor',
    ),
    _LabRef(
      'CBC & Coag',
      'Fibrinogen / D-dimer',
      'Fibrinogen 2.0–4.0 g/L · D-dimer <500 µg/L FEU',
      'Fibrinogen 200–400 mg/dL · D-dimer <0.5 µg/mL FEU',
      'DIC: ↓PLT, ↑PT/aPTT, ↓Fibrinogen (<1.5 g/L), markedly ↑D-dimer, schistocytes',
    ),
    _LabRef(
      'CBC & Coag',
      'Peripheral Smear / ADAMTS13',
      'ADAMTS13 activity >60%',
      'Same',
      'ADAMTS13 <10% confirms TTP (schistocytes + thrombocytopenia + MAHA); urgent plasma exchange',
    ),

    // ── 2. Renal & Electrolytes (13) ──
    _LabRef(
      'Renal & Electrolytes',
      'Sodium (Na⁺)',
      '135–145 mmol/L',
      '135–145 mEq/L',
      'Critical <120 or >160; limit correction to ≤6–8 mmol/L per 24 h to avoid ODS',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'Potassium (K⁺)',
      '3.5–5.0 mmol/L',
      '3.5–5.0 mEq/L',
      'Panic <2.5 or >6.5 mmol/L; >6.0 or ECG changes (peaked T, wide QRS) → IV Ca gluconate first',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'Chloride (Cl⁻) / Bicarbonate (HCO₃⁻)',
      'Cl⁻ 98–106 · HCO₃⁻ 22–28 mmol/L',
      'Cl⁻ 98–106 · HCO₃⁻ 22–28 mEq/L',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'Anion Gap (Na − [Cl + HCO₃])',
      '8–12 mmol/L',
      '8–12 mEq/L',
      'Adjust for albumin: +2.5 per 10 g/L (1 g/dL) albumin below 40 g/L; GOLD MARK for HAGMA',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'Urea / BUN',
      'Urea 2.5–7.8 mmol/L',
      'BUN 7–20 mg/dL',
      'BUN:Cr >20:1 (US) suggests prerenal AKI, GI bleed, steroids, or high-protein catabolism',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'Creatinine (Male / Female)',
      '62–106 / 44–80 µmol/L',
      '0.7–1.2 / 0.5–0.9 mg/dL',
      'KDIGO AKI: ↑Cr ≥26.5 µmol/L (0.3 mg/dL) in 48 h or ≥1.5× baseline in 7 days',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'eGFR (CKD-EPI)',
      '≥90 mL/min/1.73 m²',
      'Same',
      'CKD G3a 45–59 · G3b 30–44 · G4 15–29 · G5 <15 mL/min/1.73 m²',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'Total & Ionized Calcium (Ca²⁺)',
      'Total 2.15–2.55 · Ionized 1.15–1.32 mmol/L',
      'Total 8.5–10.2 · Ionized 4.6–5.3 mg/dL',
      'Panic <1.75 (<7.0) or >3.5 (>14.0); severe hypercalcemia → IV NS + calcitonin + bisphosphonate',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'Phosphate (PO₄³⁻) / Magnesium (Mg²⁺)',
      'PO₄ 0.80–1.45 · Mg 0.70–1.00 mmol/L',
      'PO₄ 2.5–4.5 · Mg 1.7–2.4 mg/dL',
      'Refractory hypokalemia or hypocalcemia → check & replete Mg²⁺ first',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'Serum Osmolality',
      '275–295 mOsm/kg',
      '275–295 mOsm/kg',
      'Urine Osm <100 = primary polydipsia / beer potomania; >100 in euvolemic hypoNa = SIADH',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'Uric Acid (Male / Female)',
      '210–420 / 150–360 µmol/L',
      '3.5–7.2 / 2.6–6.0 mg/dL',
      'Can be normal during acute gout flare; ULT target <360 µmol/L (<6.0 mg/dL)',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'FENa / FEUrea (AKI Differentiation)',
      'Prerenal: FENa <1% · FEUrea <35%',
      'Intrinsic ATN: FENa >2% · FEUrea >50%',
      'Use FEUrea when patient is on loop/thiazide diuretics',
    ),
    _LabRef(
      'Renal & Electrolytes',
      'Urine ACR / 24-h Protein',
      'ACR <3 mg/mmol · 24h Prot <0.15 g/day',
      'ACR <30 mg/g · 24h Prot <150 mg/day',
      'Nephrotic range: >3.5 g/day (PCR >300–350 mg/mmol)',
    ),

    // ── 3. Liver & GI (10) ──
    _LabRef(
      'Liver & GI',
      'ALT / AST',
      'ALT 7–45 · AST 8–40 U/L',
      'ALT 7–45 · AST 8–40 U/L',
      'AST:ALT >2 (both <300) = alcoholic hepatitis; >1,000 = ischemic, toxic (APAP), or acute viral',
    ),
    _LabRef(
      'Liver & GI',
      'ALP / GGT',
      'ALP 40–130 · GGT 8–60 U/L',
      'ALP 40–130 · GGT 8–60 U/L',
      'Elevated ALP + elevated GGT confirms hepatobiliary (cholestatic) source vs bone',
    ),
    _LabRef(
      'Liver & GI',
      'Total / Direct (Conjugated) Bilirubin',
      'Total <21 · Direct <5 µmol/L',
      'Total <1.2 · Direct <0.3 mg/dL',
      'Isolated indirect hyperbilirubinemia with normal CBC/retics = Gilbert syndrome',
    ),
    _LabRef(
      'Liver & GI',
      'Albumin / Total Protein',
      'Albumin 35–50 · Total Protein 60–80 g/L',
      'Albumin 3.5–5.0 · Total Protein 6.0–8.0 g/dL',
      'Protein gap (Total Prot − Albumin >40 g/L or >4 g/dL) → check SPEP for myeloma/HIV/cirrhosis',
    ),
    _LabRef(
      'Liver & GI',
      'Amylase / Lipase',
      'Amylase <100 · Lipase <60 U/L',
      'Amylase <100 · Lipase <60 U/L',
      'Acute pancreatitis requires ≥3× ULN (lipase more sensitive & specific than amylase)',
    ),
    _LabRef(
      'Liver & GI',
      'Ammonia (Venous / Arterial)',
      '11–35 µmol/L',
      '15–45 µg/dL',
      'Do NOT use serial ammonia to trend hepatic encephalopathy; high in urea cycle defects/valproate',
    ),
    _LabRef(
      'Liver & GI',
      'Ceruloplasmin / 24-h Urine Copper',
      'Ceruloplasmin 0.20–0.60 g/L · Urine Cu <0.6 µmol/d',
      'Ceruloplasmin 20–60 mg/dL · Urine Cu <40 µg/d',
      'Wilson disease: ↓Ceruloplasmin (<20 mg/dL), ↑24-h urine Cu (>100 µg/d), Kayser-Fleischer rings',
    ),
    _LabRef(
      'Liver & GI',
      'Alpha-1 Antitrypsin (A1AT)',
      '0.9–2.0 g/L',
      '90–200 mg/dL',
      'PiZZ deficiency: panacinar lower-lobe emphysema + PAS-positive hepatic globules',
    ),
    _LabRef(
      'Liver & GI',
      'Anti-tTG IgA / Total IgA (Celiac)',
      'Anti-tTG IgA <7–10 U/mL · Total IgA 0.7–4.0 g/L',
      'Anti-tTG IgA <10 U/mL · Total IgA 70–400 mg/dL',
      'Always check Total IgA; if IgA-deficient, order DGP-IgG or tTG-IgG',
    ),
    _LabRef(
      'Liver & GI',
      'Fecal Calprotectin / Stool Osmotic Gap',
      'Calprotectin <50 µg/g · Stool Osm Gap 50–100',
      'Same',
      'Calprotectin >200 = IBD flare; Stool Osm Gap >125 = osmotic diarrhea, <50 = secretory',
    ),

    // ── 4. ABG & Respiratory (8) ──
    _LabRef(
      'ABG & Respiratory',
      'Arterial pH',
      '7.35–7.45',
      '7.35–7.45',
      'Critical <7.20 or >7.60',
    ),
    _LabRef(
      'ABG & Respiratory',
      'PaO₂ (Room Air, FiO₂ 0.21)',
      '10.5–13.5 kPa',
      '80–100 mmHg',
      'Type 1 RF: PaO₂ <8.0 kPa (<60 mmHg); ARDS: PaO₂/FiO₂ ≤300 mmHg (severe ≤100)',
    ),
    _LabRef(
      'ABG & Respiratory',
      'PaCO₂',
      '4.7–6.0 kPa',
      '35–45 mmHg',
      'Type 2 RF: PaCO₂ >6.0 kPa (>45 mmHg); COPD exacerbation target SpO₂ 88–92%',
    ),
    _LabRef(
      'ABG & Respiratory',
      'HCO₃⁻ / Base Excess (ABG)',
      'HCO₃⁻ 22–26 mmol/L · BE −2 to +2 mmol/L',
      'HCO₃⁻ 22–26 mEq/L · BE −2 to +2 mEq/L',
    ),
    _LabRef(
      'ABG & Respiratory',
      'Lactate (Arterial / Venous)',
      '0.5–2.0 mmol/L',
      '4.5–18 mg/dL',
      'Panic >4.0 mmol/L (septic shock, mesenteric ischemia, metformin/cyanide, Type B)',
    ),
    _LabRef(
      'ABG & Respiratory',
      'A–a O₂ Gradient (Room Air)',
      '<1.3–2.0 kPa (Normal ≤ [Age/4] + 4 mmHg)',
      '5–15 mmHg (increases with age)',
      'Normal A–a = hypoventilation or high altitude; Elevated A–a = V/Q mismatch, shunt, diffusion',
    ),
    _LabRef(
      'ABG & Respiratory',
      'Spirometry (FEV₁/FVC)',
      '≥0.70 (or ≥LLN) · FEV₁ & FVC ≥80% pred',
      'Same',
      'Obstructive: FEV₁/FVC <0.70 (asthma: ≥12% & ≥200 mL post-BD reversibility)',
    ),
    _LabRef(
      'ABG & Respiratory',
      'DLCO (Transfer Factor)',
      '80–120% predicted',
      'Same',
      '↓DLCO: emphysema, ILD, PAH, anemia; ↑DLCO: alveolar hemorrhage, asthma, polycythemia',
    ),

    // ── 5. Endocrine & Lipids (13) ──
    _LabRef(
      'Endocrine & Lipids',
      'Fasting Glucose / 2-h OGTT',
      'FPG 3.9–5.5 · 2h OGTT <7.8 mmol/L',
      'FPG 70–99 · 2h OGTT <140 mg/dL',
      'DM: FPG ≥7.0 (≥126) or 2h OGTT ≥11.1 (≥200); Panic <3.0 (<54) or DKA/HHS',
    ),
    _LabRef(
      'Endocrine & Lipids',
      'HbA1c',
      '<42 mmol/mol (Prediabetes 42–47)',
      '<5.7% (Prediabetes 5.7–6.4%)',
      'Diabetes ≥48 mmol/mol (≥6.5%); falsely low in hemolysis/CKD/EPO',
    ),
    _LabRef(
      'Endocrine & Lipids',
      'TSH',
      '0.4–4.0 mIU/L',
      '0.4–4.0 µIU/mL',
      'Primary hypothyroidism: ↑TSH ↓fT4; Central: low/normal TSH + ↓fT4',
    ),
    _LabRef(
      'Endocrine & Lipids',
      'Free T4 / Free T3',
      'fT4 10–22 · fT3 3.1–6.8 pmol/L',
      'fT4 0.8–1.8 ng/dL · fT3 2.3–4.2 pg/mL',
    ),
    _LabRef(
      'Endocrine & Lipids',
      'Morning Cortisol (8–9 AM) / ACTH',
      'Cortisol 140–690 nmol/L · ACTH 2–11 pmol/L',
      'Cortisol 5–25 µg/dL · ACTH 10–50 pg/mL',
      '8 AM cortisol <100 nmol/L (<3.6 µg/dL) = adrenal insufficiency; Synacthen peak >500 nmol/L rules out',
    ),
    _LabRef(
      'Endocrine & Lipids',
      'PTH (Intact)',
      '1.6–6.9 pmol/L',
      '15–65 pg/mL',
      '↑Ca²⁺ + unsuppressed/↑PTH = Primary HPT or FHH (check urine Ca/Cr clearance <0.01)',
    ),
    _LabRef(
      'Endocrine & Lipids',
      '25-Hydroxy Vitamin D',
      '75–150 nmol/L (Deficiency <50)',
      '30–60 ng/mL (Deficiency <20)',
    ),
    _LabRef(
      'Endocrine & Lipids',
      'Prolactin (Male / Female)',
      '<400 / <500 mIU/L',
      '<20 / <25 ng/mL',
      '>200 ng/mL (>4,000 mIU/L) strongly indicates prolactinoma; 30–100 = stalk effect / drugs',
    ),
    _LabRef(
      'Endocrine & Lipids',
      'Aldosterone / Renin Ratio (ARR)',
      'ARR <70 pmol/mU (screen positive if ↑Aldo + suppressed renin)',
      'ARR <20–30 ng/dL per ng/mL/h',
      'Primary hyperaldosteronism: HTN + hypoK + metabolic alkalosis; confirm with saline suppression',
    ),
    _LabRef(
      'Endocrine & Lipids',
      'Plasma Free Metanephrines',
      'Metanephrine <0.50 · Normetanephrine <0.90 nmol/L',
      '<57 · <148 pg/mL',
      'First-line screen for pheochromocytoma (α-block with phenoxybenzamine/doxazosin BEFORE β-block)',
    ),
    _LabRef(
      'Endocrine & Lipids',
      'IGF-1 (Acromegaly Screen)',
      'Age-adjusted normal range',
      'Age-adjusted normal range',
      'Best initial screen for acromegaly; confirm with failure of GH suppression (<1 µg/L) on OGTT',
    ),
    _LabRef(
      'Endocrine & Lipids',
      'LDL / HDL / Total Cholesterol',
      'LDL <2.6 · HDL >1.0 (M)/>1.3 (F) · TC <5.2 mmol/L',
      'LDL <100 · HDL >40 (M)/>50 (F) · TC <200 mg/dL',
      'Very high ASCVD risk target LDL <1.4 mmol/L (<55 mg/dL)',
    ),
    _LabRef(
      'Endocrine & Lipids',
      'Triglycerides (Fasting)',
      '<1.7 mmol/L',
      '<150 mg/dL',
      'Panic >11.3 mmol/L (>1,000 mg/dL) = high risk of hypertriglyceridemic pancreatitis',
    ),

    // ── 6. Cardiac & Inflammatory (7) ──
    _LabRef(
      'Cardiac & Inflammatory',
      'hs-Troponin I / T',
      '<14–34 ng/L (assay/sex-specific 99th %ile)',
      '<14–34 ng/L',
      'Rises 2–4 h, peaks 24 h, stays ↑ 7–14 d; dynamic rise/fall differentiates acute MI from chronic injury',
    ),
    _LabRef(
      'Cardiac & Inflammatory',
      'BNP / NT-proBNP',
      'BNP <100 · NT-proBNP <125 pg/mL (acute <300)',
      'Same',
      'High NPV to rule out HF; falsely low in obesity, falsely elevated in CKD/AF/age',
    ),
    _LabRef(
      'Cardiac & Inflammatory',
      'Creatine Kinase (CK)',
      '40–200 U/L (M) · 30–150 U/L (F)',
      'Same',
      'Rhabdomyolysis: CK >5× ULN (often >5,000 U/L) + myoglobinuria (dipstick +blood, no RBCs)',
    ),
    _LabRef(
      'Cardiac & Inflammatory',
      'CRP (C-Reactive Protein)',
      '<5 mg/L',
      '<0.5 mg/dL',
      'Rises & falls rapidly (t½ ~19 h); SLE flare often has ↑ESR with normal/mildly ↑CRP unless serositis/infection',
    ),
    _LabRef(
      'Cardiac & Inflammatory',
      'ESR (Erythrocyte Sedimentation Rate)',
      'M <Age/2 · F <(Age+10)/2 mm/h',
      'Same',
      'ESR >100 mm/h: GCA/PMR, multiple myeloma, osteomyelitis, endocarditis, metastatic cancer',
    ),
    _LabRef(
      'Cardiac & Inflammatory',
      'Procalcitonin (PCT)',
      '<0.1 µg/L (Low bacterial risk <0.25)',
      '<0.1 ng/mL',
      'Guides antibiotic de-escalation in LRTI/sepsis; >2.0 strongly supports bacterial sepsis',
    ),
    _LabRef(
      'Cardiac & Inflammatory',
      'Serum ACE (Sarcoidosis)',
      '8–52 U/L',
      '8–52 U/L',
      'Elevated in ~60–75% of active sarcoidosis; neither sensitive nor specific enough alone',
    ),

    // ── 7. Rheum & Autoimmune (9) ──
    _LabRef(
      'Rheum & Autoimmune',
      'ANA (Antinuclear Antibody)',
      'Negative (<1:80)',
      'Negative (<1:80)',
      '98% sensitive for SLE (not specific); entry criterion for EULAR/ACR SLE classification',
    ),
    _LabRef(
      'Rheum & Autoimmune',
      'Anti-dsDNA / Anti-Smith (Sm)',
      'Negative',
      'Negative',
      'Both highly specific for SLE; anti-dsDNA titers correlate with lupus nephritis activity',
    ),
    _LabRef(
      'Rheum & Autoimmune',
      'Complement C3 / C4',
      'C3 0.9–1.8 · C4 0.1–0.4 g/L',
      'C3 90–180 · C4 10–40 mg/dL',
      'Low C3 & C4: active SLE, cryoglobulinemia, MPGN, endocarditis; Low C3 only: PSGN',
    ),
    _LabRef(
      'Rheum & Autoimmune',
      'RF / Anti-CCP Antibodies',
      'RF <14 IU/mL · Anti-CCP <20 U/mL',
      'Same',
      'Anti-CCP is >95% specific for Rheumatoid Arthritis and predicts erosive disease',
    ),
    _LabRef(
      'Rheum & Autoimmune',
      'c-ANCA (PR3) / p-ANCA (MPO)',
      'Negative',
      'Negative',
      'PR3 (c-ANCA) = GPA; MPO (p-ANCA) = MPA, EGPA, drug-induced (hydralazine/PTU)',
    ),
    _LabRef(
      'Rheum & Autoimmune',
      'Anti-Ro (SSA) / Anti-La (SSB)',
      'Negative',
      'Negative',
      'Sjögren syndrome, subacute cutaneous lupus, neonatal lupus / congenital heart block',
    ),
    _LabRef(
      'Rheum & Autoimmune',
      'Anti-Scl-70 / Anti-Centromere / Anti-RNA Pol III',
      'Negative',
      'Negative',
      'Scl-70 = diffuse SSc (ILD); Centromere = limited SSc (CREST/PAH); RNA Pol III = scleroderma renal crisis',
    ),
    _LabRef(
      'Rheum & Autoimmune',
      'Antiphospholipid Panel (LA / aCL / β2-GPI)',
      'Negative',
      'Negative',
      'APS requires persistent positivity on ≥2 occasions ≥12 weeks apart + thrombosis/pregnancy morbidity',
    ),
    _LabRef(
      'Rheum & Autoimmune',
      'Anti-GBM / Anti-PLA2R',
      'Negative',
      'Negative',
      'Anti-GBM = Goodpasture (linear IgG); Anti-PLA2R = primary membranous nephropathy (~70%)',
    ),

    // ── 8. Drug Levels & Tox (11) ──
    _LabRef(
      'Drug Levels & Tox',
      'Digoxin (Therapeutic)',
      '0.6–1.2 nmol/L (HF) · 1.0–2.6 nmol/L (AF)',
      '0.5–0.9 ng/mL (HF) · 0.8–2.0 ng/mL (AF)',
      'Toxicity >2.6 nmol/L (>2.0 ng/mL); precipitated by hypoK, hypoMg, hyperCa, AKI; antidote = Digoxin Fab',
    ),
    _LabRef(
      'Drug Levels & Tox',
      'Lithium (12-h Trough)',
      '0.6–1.0 mmol/L (acute mania up to 1.2)',
      '0.6–1.0 mEq/L',
      'Toxicity >1.5 mmol/L (coarse tremor, ataxia, NDI); precipitated by NSAIDs, ACEi, thiazides; HD if >4.0 or neuro',
    ),
    _LabRef(
      'Drug Levels & Tox',
      'Phenytoin (Total / Free)',
      'Total 40–80 · Free 4–8 µmol/L',
      'Total 10–20 · Free 1–2 µg/mL',
      'Correct for low albumin (Sheiner-Tozer): Total / [(0.2 × Alb g/dL) + 0.1]; toxicity → nystagmus, ataxia',
    ),
    _LabRef(
      'Drug Levels & Tox',
      'Valproic Acid (Valproate)',
      '350–700 µmol/L',
      '50–100 µg/mL',
      'Can cause hyperammonemic encephalopathy with normal LFTs; treat with L-carnitine',
    ),
    _LabRef(
      'Drug Levels & Tox',
      'Carbamazepine',
      '17–50 µmol/L',
      '4–12 µg/mL',
      'Toxicity >60 µmol/L (>15 µg/mL); causes SIADH, agranulocytosis, SJS/TEN (HLA-B*1502)',
    ),
    _LabRef(
      'Drug Levels & Tox',
      'Vancomycin Trough (or AUC/MIC)',
      '10–15 mg/L (15–20 mg/L severe MRSA)',
      '10–15 µg/mL (15–20 µg/mL severe MRSA)',
      'Modern IDSA target: AUC/MIC 400–600; nephrotoxicity increases with piperacillin-tazobactam',
    ),
    _LabRef(
      'Drug Levels & Tox',
      'Gentamicin (Trough / Peak)',
      'Trough <1.0 mg/L · Peak 5–10 mg/L',
      'Trough <1.0 µg/mL · Peak 5–10 µg/mL',
      'High trough (>2.0) → nephrotoxicity & irreversible vestibulo-/ototoxicity',
    ),
    _LabRef(
      'Drug Levels & Tox',
      'Theophylline',
      '55–110 µmol/L',
      '10–20 µg/mL',
      'Toxicity >110 µmol/L (>20 µg/mL): SVT/arrhythmias, seizures, hypokalemia, metabolic acidosis',
    ),
    _LabRef(
      'Drug Levels & Tox',
      'Paracetamol (Acetaminophen) Nomogram',
      '4-h treatment line: >1,000 µmol/L (UK 100 mg/L)',
      '4-h Rumack-Matthew line: >150 µg/mL',
      'Draw level at ≥4 h post-acute ingestion; give IV N-acetylcysteine (NAC) immediately if above line',
    ),
    _LabRef(
      'Drug Levels & Tox',
      'Salicylate (Aspirin)',
      'Therapeutic 1.1–2.2 · Toxic >2.9 mmol/L',
      'Therapeutic 15–30 · Toxic >40 mg/dL',
      'Mixed respiratory alkalosis + HAGMA; alkalinize urine (IV NaHCO₃) ± hemodialysis if >100 mg/dL/AMS',
    ),
    _LabRef(
      'Drug Levels & Tox',
      'Carboxyhemoglobin (COHb) / MetHb',
      'COHb <2% (<10% smokers) · MetHb <1.5%',
      'Same',
      'COHb >15–25% = CO poisoning (100% O₂ / hyperbaric); MetHb >20% (SpO₂ ~85%, chocolate blood) → methylene blue',
    ),

    // ── 9. Body Fluids & Formulas (11) ──
    _LabRef(
      'Body Fluids & Formulas',
      'CSF — Normal',
      'WBC <5 lymphs · Prot 0.15–0.45 g/L · Glu ≥60% serum',
      'WBC <5 · Prot 15–45 mg/dL · Glu ≥60% · OP 10–20 cmH₂O',
    ),
    _LabRef(
      'Body Fluids & Formulas',
      'CSF — Bacterial vs Viral vs TB',
      'Bact: >1,000 PMN, Prot >1.0, Glu <40% · Viral: 10–500 lymph, normal Glu',
      'TB/Fungal: 50–500 lymph, very ↑Prot (>1.5–5 g/L), ↓Glu, ↑OP',
      'HSV encephalitis: RBCs in CSF + temporal lobe MRI; give empiric IV acyclovir immediately',
    ),
    _LabRef(
      'Body Fluids & Formulas',
      'Synovial Fluid — Non-Inflam / Inflam / Septic',
      'Non-inflam (OA): <2,000 WBC · Inflam (RA/Gout): 2,000–50,000',
      'Septic: >50,000 WBC (>75–90% PMNs) · Gram stain/culture',
      'Gout: needle-shaped negatively birefringent; Pseudogout (CPPD): rhomboid positively birefringent',
    ),
    _LabRef(
      'Body Fluids & Formulas',
      'Light\'s Criteria (Pleural Exudate if ≥1)',
      'Prot ratio >0.5 · LDH ratio >0.6 · Fluid LDH >2/3 serum ULN',
      'Same',
      'Empyema/complicated parapneumonic: pH <7.20, Glu <2.2 mmol/L (<40 mg/dL), or pus → chest tube',
    ),
    _LabRef(
      'Body Fluids & Formulas',
      'SAAG (Ascites Serum–Ascites Albumin Gradient)',
      '≥11 g/L = Portal HTN · <11 g/L = Non-portal',
      '≥1.1 g/dL = Portal HTN · <1.1 g/dL = Non-portal',
      'SBP: ascitic PMN ≥250 cells/µL → IV cefotaxime/ceftriaxone + IV albumin (1.5 g/kg d1, 1 g/kg d3)',
    ),
    _LabRef(
      'Body Fluids & Formulas',
      'Winter\'s Formula (Metabolic Acidosis)',
      'Expected PaCO₂ = (1.5 × HCO₃⁻) + 8 ± 2 mmHg',
      'Same (divide mmHg by 7.5 for kPa)',
      'PaCO₂ higher than expected = concomitant respiratory acidosis; lower = respiratory alkalosis',
    ),
    _LabRef(
      'Body Fluids & Formulas',
      'Corrected Calcium (for Albumin)',
      'SI: Meas Ca + 0.02 × (40 − Alb g/L)',
      'US: Meas Ca + 0.8 × (4.0 − Alb g/dL)',
      'When in doubt (acidosis, ICU, myeloma), check direct Ionized Calcium',
    ),
    _LabRef(
      'Body Fluids & Formulas',
      'Corrected Sodium (for Hyperglycemia)',
      'SI: Meas Na + 0.3 × (Glucose − 5.5 mmol/L)',
      'US: Meas Na + 1.6 × ([Glucose − 100] / 100 mg/dL)',
      'Use +2.4 per 100 mg/dL when glucose >400 mg/dL (>22 mmol/L)',
    ),
    _LabRef(
      'Body Fluids & Formulas',
      'Osmolar Gap (Toxic Alcohols)',
      'SI Calc = 2(Na) + Glucose + Urea · Normal Gap <10',
      'US Calc = 2(Na) + Glu/18 + BUN/2.8 · Normal Gap <10',
      'Gap >10–15 + HAGMA = methanol, ethylene glycol, or propylene glycol → fomepizole ± HD',
    ),
    _LabRef(
      'Body Fluids & Formulas',
      'Delta–Delta Ratio (ΔAG / ΔHCO₃⁻)',
      'ΔAG = (AG − 12) · ΔHCO₃⁻ = (24 − HCO₃⁻)',
      '<1 = HAGMA + NAGMA · 1–2 = Pure HAGMA · >2 = HAGMA + Met Alk',
    ),
    _LabRef(
      'Body Fluids & Formulas',
      'Corrected QTc (Bazett Formula)',
      'QTc = QT / √RR · Normal M <450 ms · F <460 ms',
      'Same',
      'QTc >500 ms = high risk of Torsades de Pointes → stop offending drugs, IV MgSO₄, replete K⁺',
    ),
  ];

  static String _norm(String s) => s
      .toLowerCase().replaceAll('µ', 'u').replaceAll('μ', 'u')
      .replaceAll('⁺', '+')
      .replaceAll('⁻', '-')
      .replaceAll('−', '-')
      .replaceAll('–', '-')
      .replaceAll('²', '2')
      .replaceAll('³', '3')
      .replaceAll('₁', '1')
      .replaceAll('₂', '2')
      .replaceAll('₃', '3')
      .replaceAll('₄', '4')
      .replaceAll('⁹', '9');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = _norm(_query.trim());
    final items = _labs.where((l) {
      if (_cat != 'All' && l.cat != _cat) return false;
      if (q.isNotEmpty) {
        final matchName = _norm(l.name).contains(q);
        final matchSi = _norm(l.si).contains(q);
        final matchUs = _norm(l.us).contains(q);
        final matchCat = _norm(l.cat).contains(q);
        final matchPearl = l.pearl != null && _norm(l.pearl!).contains(q);
        if (!matchName && !matchSi && !matchUs && !matchCat && !matchPearl) {
          return false;
        }
      }
      return true;
    }).toList();

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.88,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          8,
          12,
          MediaQuery.of(context).viewInsets.bottom + 10,
        ),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    S.t(
                      '🧪 Board Lab Values & Formulas (SI & US)',
                      '🧪 القيم المخبرية والمعادلات (SI & US)',
                    ),
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${items.length}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: cs.onSecondaryContainer,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: S.t(
                  'Search lab, drug, or formula (e.g. K+, Winter, SAAG, Digoxin, CSF)…',
                  'ابحث عن فحص أو دواء أو معادلة (مثل K+, Winter, SAAG, Digoxin)…',
                ),
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _cats.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final c = _cats[i];
                  return ChoiceChip(
                    label: Text(
                      c,
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                    selected: _cat == c,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _cat = c),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        S.t('No matching lab values found.', 'لا توجد قيم مخبرية مطابقة.'),
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                    )
                  : ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final l = items[i];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      l.name,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: cs.primaryContainer.withValues(alpha: 0.55),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      l.cat,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: cs.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'SI (MRCP): ${l.si}',
                                style: TextStyle(fontSize: 12, color: cs.onSurface),
                              ),
                              if (l.us != 'Same')
                                Text(
                                  'US (ABIM): ${l.us}',
                                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                                ),
                              if (l.pearl != null && l.pearl!.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: cs.tertiaryContainer.withValues(alpha: 0.45),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '⚡ ${l.pearl!}',
                                    style: TextStyle(
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w600,
                                      color: cs.onTertiaryContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
