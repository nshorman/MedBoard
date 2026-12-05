import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'models.dart';
import 'clinical_updates.dart';

class DbService {
  static final DbService instance = DbService._();
  DbService._();

  Database? _db;
  Future<Database>? _initFuture;
  bool _fts5Available = true;
  static const int _dbVersion = 42;
  static const String _dbFileName = 'imp2_native_v$_dbVersion.db';
  static const Map<String, Map<String, int>> _chapterTopicOrder = {
    'Acute & Emergency Medicine': {
      'Cardiac Arrest, ALS / Resuscitation & Airway Management': 0,
      'Shock States, Sepsis, Anaphylaxis & Critical Care / Mechanical Ventilation': 1,
      'Trauma, Burns, Drowning, Hypothermia & Environmental Emergencies': 2,
      'Acute Poisoning, Overdose & Emergency Toxicology': 3,
    },
    'Cardiology': {
      'Cardiac Physiology, Syncope & General Cardiology': 0,
      'STEMI, NSTEMI & Acute Reperfusion': 1,
      'Chronic Stable Angina & Post-MI Secondary Prevention': 2,
      'ECG Interpretation & Inherited Channelopathies': 3,
      'Atrial Fibrillation & Atrial Flutter': 4,
      'Supraventricular & Ventricular Tachycardias': 5,
      'Bradyarrhythmias, Heart Block & Pacemakers': 6,
      'Acute & Chronic Heart Failure': 7,
      'Cardiac Devices (ICD/CRT), Mechanical Support & Transplant': 8,
      'Cardiomyopathies (HCM, DCM, Restrictive & ARVC)': 9,
      'Pericardial Disease & Myocarditis': 10,
      'Aortic & Mitral Valve Disease': 11,
      'Right-Sided, Prosthetic Valves & Cardiac Murmurs': 12,
      'Infective Endocarditis': 13,
      'Essential Hypertension & Antihypertensive Therapy': 14,
      'Secondary Hypertension & Hypertensive Emergencies': 15,
      'Aortic & Peripheral Vascular Disease': 16,
      'Adult Congenital Heart Disease & Pulmonary Hypertension': 17,
      'Lipids & Preventive Cardiology': 18,
      'Perioperative Cardiovascular & Surgical Risk': 19,
    },
    'Clinical Pharmacology & Toxicology': {
      'Pharmacokinetics, Clearance, Half-Life & Metabolism (Phase I/II)': 0,
      'Pharmacodynamics, Receptors & Autonomic Pharmacology': 1,
      'CYP450 Enzyme Inducers, Inhibitors & Drug-Drug Interactions': 2,
      'Prescribing in Special Populations, Pain / Palliative & Therapeutic Drug Monitoring': 3,
      'Cardiovascular, Anticoagulant & Renal Drug Pharmacology / ADRs': 4,
      'Antimicrobial, Immunosuppressant, Steroid & Endocrine Drug Pharmacology / ADRs': 5,
      'CNS, Psychotropic & Drug Hypersensitivity Reactions (SJS, DRESS, NMS, Serotonin)': 6,
      'Paracetamol (Acetaminophen) & Salicylate (Aspirin) Overdose': 7,
      'Cardiovascular & Psychotropic Overdose (TCA, Beta-Blocker, CCB, Digoxin, Lithium)': 8,
      'Opioids, Sedatives, Stimulants & Recreational Drug Toxicity': 9,
      'Toxic Alcohols, Carbon Monoxide, Cyanide & Gases': 10,
      'Heavy Metals, Pesticides (Organophosphates), Envenomation & Antidotes': 11,
    },
    'Dermatology': {
      'Psoriasis & Papulosquamous Disorders (Lichen Planus, Pityriasis Rosea)': 0,
      'Eczema, Contact Dermatitis, Pruritus & Seborrhoeic Dermatitis': 1,
      'Acne, Rosacea, Hidradenitis & Hair / Nail Disorders': 2,
      'Drug Eruptions (SJS/TEN, DRESS, EM) & Urticaria / Angioedema': 3,
      'Bullous & Autoimmune Skin Disorders (Pemphigus, Pemphigoid, DH)': 4,
      'Skin Infections & Infestations (Bacterial, Fungal, Viral, Scabies)': 5,
      'Cutaneous Signs of Systemic Disease (Pyoderma, EN, Acanthosis, Vasculitis)': 6,
      'Skin Cancers, Melanoma, Premalignant & Pigmented Lesions': 7,
    },
    'Endocrinology': {
      'Endocrine Physiology & General Endocrinology': 0,
      'Diabetes Screening, Diagnosis & Lifestyle': 1,
      'T2DM: Metformin, Sulfonylureas & Traditional Oral Agents': 2,
      'T2DM: SGLT2 Inhibitors, GLP-1 Agonists & Cardiorenal Therapy': 3,
      'Insulin Therapy & Perioperative/Inpatient Diabetes': 4,
      'DKA, HHS & Acute Hypoglycaemia': 5,
      'Diabetic Microvascular & Macrovascular Complications': 6,
      'Lipid Disorders, Obesity & Metabolic Syndrome': 7,
      'Hypothyroidism & Myxoedema Coma': 8,
      'Thyrotoxicosis: Graves Disease & Thyroid Eye Disease': 9,
      'Thyrotoxicosis: Thyroid Storm, Pregnancy & Antithyroid Drugs': 10,
      'Thyrotoxicosis: Thyroiditis, Amiodarone & Other Causes': 11,
      'Thyroid Nodules, Goitre & Thyroid Cancer': 12,
      'Pituitary Tumours, Prolactin & Acromegaly': 13,
      'Hypopituitarism, SIADH & Diabetes Insipidus': 14,
      'Adrenal Insufficiency & Congenital Adrenal Hyperplasia': 15,
      'Cushing Syndrome & Adrenal Incidentalomas': 16,
      'Primary Aldosteronism (Conn) & Phaeochromocytoma': 17,
      'Hyperparathyroidism & Hypercalcaemia': 18,
      'Hypocalcaemia, Vitamin D & Metabolic Bone Disease': 19,
      'PCOS, Amenorrhoea & Male/Female Hypogonadism': 20,
      'Contraception, Menopause, Pregnancy & Breast Disorders': 21,
      'MEN Syndromes, Insulinoma & Neuroendocrine Tumours': 22,
    },
    'GIT & Hepatology': {
      'GI Physiology & General Gastroenterology': 0,
      'Oesophageal Disorders (GORD, Barrett, Achalasia & Cancer)': 1,
      'Peptic Ulcer Disease, H. pylori & Gastric Cancer': 2,
      'Upper & Lower GI Bleeding & Endoscopy': 3,
      'Coeliac Disease & Small Bowel Malabsorption': 4,
      'Clinical Nutrition, Refeeding & Eating Disorders': 5,
      'IBS, Chronic Diarrhoea, C. difficile & Constipation': 6,
      'IBD: Diagnosis, Pathophysiology & Endoscopy': 7,
      'IBD: Induction & Maintenance Medical Therapy': 8,
      'IBD: Acute Severe Colitis, Fistulas & Complications': 9,
      'IBD: Extraintestinal, Surveillance & Special Situations': 10,
      'Diverticular & Ischaemic Bowel Disease': 11,
      'Colorectal Cancer, Polyps & Screening': 12,
      'Viral Hepatitis (A, B, C, D & E)': 13,
      'Autoimmune Liver Disease (AIH, PBC & PSC)': 14,
      'MASLD/NAFLD, Alcoholic Liver Disease & DILI': 15,
      'Genetic & Metabolic Liver Disease (Wilson, Haemochromatosis, A1AT & Gilbert)': 16,
      'Cirrhosis, Portal Hypertension, Ascites & Encephalopathy': 17,
      'Acute Liver Failure, HCC & Liver Transplantation': 18,
      'Gallstones, Cholangitis & Biliary Tract Disease': 19,
      'Acute Pancreatitis': 20,
      'Chronic Pancreatitis & Pancreatic Cancer': 21,
    },
    'Genetics & Metabolic': {
      'Mendelian Inheritance, Pedigrees & Hardy-Weinberg / Molecular Testing': 0,
      'Chromosomal, Triplet Repeat & Mitochondrial Disorders': 1,
      'Hereditary Multisystem & Connective Tissue Syndromes (Marfan, NF, VHL, Lynch)': 2,
      'Inborn Errors of Metabolism, Lysosomal Storage & Porphyrias': 3,
    },
    'Geriatrics': {
      'Comprehensive Geriatric Assessment, Frailty & Polypharmacy / Deprescribing': 0,
      'Delirium, Dementia & Cognitive / Capacity Assessment': 1,
      'Falls, Syncope, Gait Instability & Orthostatic Hypotension': 2,
      'Geriatric Stroke, Parkinsonism & Movement Disorders': 3,
      'Urinary & Faecal Incontinence, Constipation & Pressure Ulcers': 4,
      'Nutrition, Sarcopenia, Osteoporosis & Perioperative / Rehab Care': 5,
    },
    'Haematology': {
      'Blood Film, Bone Marrow & General Haematology': 0,
      'Iron, B12, Folate & Aplastic Anaemia': 1,
      'Haemoglobinopathies (Sickle Cell & Thalassaemia)': 2,
      'Haemolytic Anaemias (AIHA, G6PD, HS & PNH)': 3,
      'Platelet Disorders (ITP, TTP, HUS & HIT)': 4,
      'Coagulation Factor Deficiencies & DIC': 5,
      'Thrombosis, Thrombophilia & Anticoagulation': 6,
      'Transfusion Medicine & Blood Products': 7,
      'Acute Leukaemias (AML, APML & ALL)': 8,
      'Chronic Leukaemias (CML & CLL)': 9,
      'Myeloproliferative Neoplasms & MDS (PRV, ET, MF & MDS)': 10,
      'Hodgkin & Non-Hodgkin Lymphomas': 11,
      'Multiple Myeloma, MGUS & Plasma Cell Disorders': 12,
      'Immunodeficiency, Splenectomy & Stem Cell Transplant': 13,
    },
    'Infectious Disease': {
      'Antibiotic Stewardship, Mechanisms & Antimicrobial Resistance': 0,
      'Sepsis, Bacteraemia, Staph/Strep & Gram-Negative Infections': 1,
      'Infective Endocarditis & Intravascular Infections': 2,
      'CNS Infections (Meningitis, Encephalitis, Brain Abscess & Tetanus/Botulism)': 3,
      'Skin, Soft Tissue, Bone & Joint Infections': 4,
      'Urinary Tract Infections, Pyelonephritis & Prostatitis': 5,
      'Sexually Transmitted Infections (Syphilis, Gonorrhoea, Chlamydia & Genital Ulcers)': 6,
      'Gastrointestinal & Enteric Infections (C. difficile, Typhoid & Diarrhoeal Protozoa)': 7,
      'Tuberculosis & Non-Tuberculous Mycobacteria (NTM / Leprosy)': 8,
      'Fungal Infections & Antifungal Therapy': 9,
      'HIV Diagnosis, Virology, Antiretroviral Therapy & PrEP / PEP': 10,
      'HIV Opportunistic Infections & AIDS-Defining Conditions': 11,
      'Herpesviruses (HSV, VZV, EBV, CMV) & Viral Exanthems': 12,
      'Respiratory & Systemic Viruses (Influenza, COVID-19, Viral Haemorrhagic & Rabies)': 13,
      'Malaria & Vector-Borne Fevers (Dengue, Yellow Fever, Chikungunya, Zika)': 14,
      'Zoonoses & Tick-Borne Infections (Lyme, Rickettsia, Brucella, Leptospira)': 15,
      'Helminths & Tissue Parasites (Schistosoma, Cysticercosis, Strongyloides, Leishmania)': 16,
      'Vaccination, Travel Medicine, Post-Exposure Prophylaxis & Immunodeficiency': 17,
    },
    'Nephrology': {
      'Acute Kidney Injury, ATN, Contrast & Rhabdomyolysis': 0,
      'Tubulointerstitial Nephritis, Drug Nephrotoxicity & Myeloma Kidney': 1,
      'Sodium & Water Balance (Hyponatraemia, Hypernatraemia & SIADH)': 2,
      'Potassium, Magnesium & Tubular Transport (Bartter, Gitelman, Liddle)': 3,
      'Acid-Base Disorders & Renal Tubular Acidosis (RTA)': 4,
      'Nephrotic Syndrome (Minimal Change, Membranous, FSGS & Diabetic)': 5,
      'Nephritic Syndrome, IgA Nephropathy & RPGN / Goodpasture': 6,
      'Renal Vasculitis, Lupus Nephritis & TMA (HUS/TTP)': 7,
      'CKD Progression, Anaemia & Renal Bone Disease (CKD-MBD)': 8,
      'Haemodialysis & Peritoneal Dialysis': 9,
      'Renal Transplantation & Immunosuppression': 10,
      'Inherited & Cystic Kidney Disease (ADPKD, Alport) & Pregnancy': 11,
      'Kidney Stones (Nephrolithiasis) & Obstructive Uropathy': 12,
      'Urology, Haematuria & Men\'s Health (BPH, Prostate, RCC & ED)': 13,
    },
    'Neurology': {
      'Cranial Nerves, Pupils, Visual Fields & Vestibular Disorders': 0,
      'Cortical Localisation, Aphasias & Neurophysiology': 1,
      'Ischaemic Stroke, TIA, Thrombolysis & Secondary Prevention': 2,
      'Stroke Localisation Syndromes, Dissection & Cerebral Venous Thrombosis': 3,
      'Intracerebral Haemorrhage, Subarachnoid Haemorrhage & SDH / EDH': 4,
      'Epilepsy Classification, Seizures & Antiepileptic Drugs': 5,
      'Status Epilepticus, Syncope, Blackouts & Driving / Sleep Disorders': 6,
      'Primary Headaches (Migraine, Cluster, Tension) & Trigeminal Neuralgia': 7,
      'Raised ICP, IIH, Hydrocephalus, Coma & Head Trauma': 8,
      'Multiple Sclerosis, NMOSD & CNS Demyelinating / Autoimmune Disorders': 9,
      'CNS Infections (Meningitis, Encephalitis, Brain Abscess & Neurosyphilis)': 10,
      'Neuro-Oncology, Brain Tumours & Neurocutaneous / Paraneoplastic Syndromes': 11,
      'Dementia, Cognitive Disorders & Delirium': 12,
      'Parkinson Disease & Atypical Parkinsonism (MSA, PSP, CBD)': 13,
      'Hyperkinetic Movement Disorders & Ataxias (Tremor, Chorea, Dystonia, Wilson)': 14,
      'Spinal Cord Syndromes, Myelopathy & Cauda Equina': 15,
      'Guillain-Barré Syndrome (GBS), CIDP & Systemic Polyneuropathies': 16,
      'Focal Mononeuropathies, Nerve Entrapments & Plexopathies': 17,
      'Myasthenia Gravis, LEMS & Neuromuscular Junction Disorders': 18,
      'Myopathies, Muscular Dystrophies & Motor Neurone Disease (ALS)': 19,
    },
    'Oncology & Palliative': {
      'Cancer Screening, Prevention, Staging & Tumour Markers': 0,
      'Solid Tumours: Breast, Lung, GI, GU & Gynaecological Oncology': 1,
      'Systemic Therapy (Chemotherapy, Immunotherapy & Targeted Agents)': 2,
      'Oncological Emergencies (Febrile Neutropenia, MSCC, TLS, SVCO, Hypercalcaemia)': 3,
      'Palliative Care: Pain Management & Opioid Prescribing': 4,
      'Palliative Care: Non-Pain Symptoms, Syringe Drivers & End-of-Life Care': 5,
    },
    'Ophthalmology & ENT': {
      'Red Eye, Anterior Uveitis, Corneal Disease & Acute Glaucoma': 0,
      'Retinal, Macular & Vascular Eye Disease (DR, RAO/RVO, AMD, Detachment)': 1,
      'Optic Nerve, Pupils & Neuro-Ophthalmology': 2,
      'Ear, Hearing Loss, Vertigo & Vestibular Disorders (BPPV, Ménière, Otitis)': 3,
      'Nose, Sinus, Throat, Salivary & Upper Airway ENT Disorders': 4,
    },
    'Psychiatry': {
      'Depressive, Bipolar & Anxiety / OCD / PTSD Disorders': 0,
      'Schizophrenia, Psychosis & Antipsychotic Pharmacology': 1,
      'Substance Use Disorders, Alcohol Withdrawal & Smoking Cessation': 2,
      'Delirium, Organic Psychiatry, Eating & Somatoform Disorders': 3,
      'Suicide Risk, Mental Capacity, Legal Ethics & Psychopharmacology': 4,
    },
    'Respiratory': {
      'Pulmonary Function Tests (Spirometry, TLCO) & Respiratory Physiology': 0,
      'Asthma (Chronic, Acute Severe & Biologics)': 1,
      'COPD, Emphysema & Chronic Bronchitis': 2,
      'Bronchiectasis & Cystic Fibrosis': 3,
      'Community & Hospital-Acquired Pneumonia': 4,
      'Atypical, Fungal & Opportunistic Lung Infections (ABPA, Aspergillosis, PCP)': 5,
      'Pulmonary Tuberculosis & Non-Tuberculous Mycobacteria': 6,
      'Idiopathic Interstitial Pneumonias & Lung Fibrosis (IPF, NSIP, CTD-ILD)': 7,
      'Hypersensitivity Pneumonitis & Occupational Lung Disease': 8,
      'Sarcoidosis: Diagnosis, Pulmonary & Staging': 9,
      'Sarcoidosis: Extrapulmonary, Treatment & Prognosis': 10,
      'Pleural Effusion & Empyema (Light\'s Criteria & Drainage)': 11,
      'Pneumothorax, Chest Drains & Pleural Procedures': 12,
      'Pulmonary Embolism & Pulmonary Hypertension': 13,
      'Lung Cancer (NSCLC, SCLC & Paraneoplastic Syndromes)': 14,
      'Solitary Pulmonary Nodule, Mesothelioma & Mediastinal Masses': 15,
      'Acute Respiratory Failure, ARDS, NIV & Mechanical Ventilation': 16,
      'Sleep-Disordered Breathing (OSA, OHS & Sleep Medicine)': 17,
    },
    'Rheumatology': {
      'Rheumatoid Arthritis: Diagnosis, Clinical & Extra-Articular': 0,
      'Rheumatoid Arthritis: DMARDs, Biologics & Drug Toxicity': 1,
      'Axial Spondyloarthritis & Ankylosing Spondylitis': 2,
      'Psoriatic, Reactive & Enteropathic Arthritis': 3,
      'Gout, Pseudogout (CPPD) & Crystal Arthropathies': 4,
      'Septic Arthritis, Prosthetic Joint & Infectious Arthritis': 5,
      'SLE: Diagnosis, Serology & Organ Manifestations': 6,
      'SLE: Management, Drug-Induced Lupus & Pregnancy': 7,
      'Antiphospholipid Syndrome (APS)': 8,
      'Systemic Sclerosis (Scleroderma), Raynaud & MCTD': 9,
      'Sjögren Syndrome': 10,
      'Inflammatory Myopathies (Dermatomyositis, Polymyositis & IBM)': 11,
      'Large & Medium Vessel Vasculitis (GCA, PMR, Takayasu & PAN)': 12,
      'ANCA-Associated & Small Vessel Vasculitis (GPA, EGPA, MPA & IgA)': 13,
      'Behçet Disease, Autoinflammatory (FMF, AOSD) & IgG4 / Relapsing Polychondritis': 14,
      'Osteoarthritis, Mechanical Back Pain & Spinal Stenosis': 15,
      'Regional Soft Tissue, Entrapment Neuropathies & Fibromyalgia / CRPS': 16,
      'Osteoporosis & Fragility Fractures': 17,
      'Paget Disease, Osteomalacia, Osteonecrosis & Heritable Bone/CTD': 18,
    },
    'Statistics & Evidence': {
      'Study Design, Bias, Confounding & Clinical Trials': 0,
      'Diagnostic Testing (Sensitivity, Specificity, PPV/NPV, Likelihood Ratios & ROC)': 1,
      'Biostatistics (p-value, CI, NNT/ARR, Odds Ratio & Survival Analysis)': 2,
      'Preventive Medicine, Screening & Patient Safety / Quality Improvement': 3,
      'Medical Ethics, Consent, Capacity, Confidentiality & Law': 4,
    },
  };

  static const int _maxCache = 80;
  final LinkedHashMap<int, QuestionItem> _qCache = LinkedHashMap();
  List<QuestionMeta>? _allMetasCache;
  List<QuestionMeta>? _dedupMetasCache;
  final Map<int, Set<int>> _shortPksCache = {};

  /// Returns cached primary keys of gradable questions with short stems (<= maxLen chars).
  Future<Set<int>> getShortQuestionPks({int maxLen = 320}) async {
    final hit = _shortPksCache[maxLen];
    if (hit != null) return hit;
    final db = await init();
    final rows = await db.rawQuery(
      'SELECT pk FROM questions WHERE missing_answer = 0 AND length(stem) > 0 AND length(stem) <= ?',
      [maxLen],
    );
    final set = rows.map((r) => (r['pk'] as num).toInt()).toSet();
    _shortPksCache[maxLen] = set;
    return set;
  }

  Future<Database> init() {
    if (_db != null) return Future.value(_db!);
    return _initFuture ??= _initInternal().catchError((Object e) {
      _initFuture = null;
      throw e;
    });
  }

  Future<Database> _initInternal() async {
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, _dbFileName);
    final file = File(dbPath);

    if (!await file.exists() || await file.length() < 1024 * 1024) {
      // Pre-delete legacy DBs (v < _dbVersion) before extraction to avoid storage spike
      try {
        for (var v = 1; v < _dbVersion; v++) {
          final legacyDb = File(p.join(dbDir, 'imp2_native_v$v.db'));
          if (await legacyDb.exists()) await legacyDb.delete();
        }
      } catch (_) {}
      final gzData = await rootBundle.load('assets/db/imp2.db.gz');
      final gzBytes = gzData.buffer.asUint8List(gzData.offsetInBytes, gzData.lengthInBytes);
      final transferable = TransferableTypedData.fromList([gzBytes]);
      final tmpPath = '$dbPath.tmp';
      await file.parent.create(recursive: true);

      // Stream-decompress directly to .tmp inside isolate (avoids ~130 MB RAM spike)
      await Isolate.run(() async {
        final bytes = transferable.materialize().asUint8List();
        final tmpFile = File(tmpPath);
        if (await tmpFile.exists()) await tmpFile.delete();
        await Stream<List<int>>.value(bytes).transform(gzip.decoder).pipe(tmpFile.openWrite());
      });

      // Build FTS5 index on .tmp BEFORE atomic rename so crashes never leave a partial DB
      Database? rwDb;
      try {
        rwDb = await openDatabase(tmpPath, readOnly: false);
        await rwDb.execute("CREATE INDEX IF NOT EXISTS idx_q_bank_chap_top ON questions(bank_key, chapter, topic)");
        await rwDb.execute("CREATE INDEX IF NOT EXISTS idx_q_chap_top ON questions(chapter, topic)");
        await rwDb.execute("CREATE INDEX IF NOT EXISTS idx_q_qid ON questions(q_id)");
        await rwDb.execute(
          "CREATE VIRTUAL TABLE IF NOT EXISTS questions_fts USING fts5("
          "stem, options_json, gen_exp, chapter, topic, bank_name, clues_json, q_id, "
          "content='questions', content_rowid='pk', "
          "tokenize='unicode61 remove_diacritics 2')",
        );
        await rwDb.execute("INSERT INTO questions_fts(questions_fts) VALUES('rebuild')");
      } catch (_) {
        _fts5Available = false;
      } finally {
        await rwDb?.close();
      }

      final tmpFile = File(tmpPath);
      if (await file.exists()) await file.delete();
      await tmpFile.rename(dbPath);

    }

    _db = await openDatabase(dbPath, readOnly: true);
    return _db!;
  }

  void cacheQuestion(QuestionItem q) {
    _qCache.remove(q.pk);
    _qCache[q.pk] = q;
    while (_qCache.length > _maxCache) {
      _qCache.remove(_qCache.keys.first);
    }
  }

  QuestionItem? getCachedQuestion(int pk) => _qCache[pk];

  Future<List<BankInfo>> getBanks() async {
    final db = await init();
    final rows = await db.query('banks', orderBy: 'sort_order ASC');
    return rows.map(BankInfo.fromMap).toList();
  }

  Future<List<Map<String, Object?>>> getChapters(List<String> bankKeys) async {
    final db = await init();
    if (bankKeys.isEmpty) {
      return db.rawQuery(
        'SELECT chapter, COUNT(*) AS cnt FROM questions GROUP BY chapter ORDER BY chapter ASC',
      );
    }
    final ph = List.filled(bankKeys.length, '?').join(',');
    return db.rawQuery(
      'SELECT chapter, COUNT(*) AS cnt FROM questions WHERE bank_key IN ($ph) GROUP BY chapter ORDER BY chapter ASC',
      bankKeys,
    );
  }

  /// Canonical dual-mode topic sorter:
  /// - Single chapter selected -> medical/clinical adjacency order.
  /// - All / multiple chapters -> alphabetical A->Z (case-insensitive).
  static int topicOrderIndex(String? chapter, String topic) {
    if (chapter == null || chapter.isEmpty || chapter == '__all__' || chapter == 'all') return 99999;
    return _chapterTopicOrder[chapter]?[topic] ?? 99999;
  }

  static void sortTopicEntries(List<MapEntry<String, int>> list, String? chapter) {
    final orderMap = (chapter != null && chapter.isNotEmpty && chapter != '__all__')
        ? _chapterTopicOrder[chapter]
        : null;
    if (orderMap != null) {
      list.sort((a, b) {
        final oa = orderMap[a.key] ?? 99999;
        final ob = orderMap[b.key] ?? 99999;
        if (oa != ob) return oa.compareTo(ob);
        return a.key.toLowerCase().compareTo(b.key.toLowerCase());
      });
    } else {
      list.sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
    }
  }

  static void sortTopicMaps(List<Map<String, Object?>> list, String? chapter) {
    final orderMap = (chapter != null && chapter.isNotEmpty && chapter != '__all__')
        ? _chapterTopicOrder[chapter]
        : null;
    if (orderMap != null) {
      list.sort((a, b) {
        final ta = (a['topic'] ?? '').toString();
        final tb = (b['topic'] ?? '').toString();
        final oa = orderMap[ta] ?? 99999;
        final ob = orderMap[tb] ?? 99999;
        if (oa != ob) return oa.compareTo(ob);
        return ta.toLowerCase().compareTo(tb.toLowerCase());
      });
    } else {
      list.sort((a, b) => (a['topic'] ?? '').toString().toLowerCase().compareTo((b['topic'] ?? '').toString().toLowerCase()));
    }
  }

  Future<List<Map<String, Object?>>> getTopics(List<String> bankKeys, String? chapter) async {
    final db = await init();
    final where = <String>[];
    final args = <Object?>[];
    if (bankKeys.isNotEmpty) {
      where.add('bank_key IN (${List.filled(bankKeys.length, '?').join(',')})');
      args.addAll(bankKeys);
    }
    if (chapter != null && chapter.isNotEmpty && chapter != '__all__') {
      where.add('chapter = ?');
      args.add(chapter);
    }
    final wSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final rows = await db.rawQuery(
      'SELECT topic, COUNT(*) AS cnt FROM questions $wSql GROUP BY topic ORDER BY LOWER(topic) ASC',
      args,
    );
    final sorted = List<Map<String, Object?>>.from(rows);
    sortTopicMaps(sorted, chapter);
    return sorted;
  }

  /// Ultra-fast metadata-only query (~25 ms for all 29,113 Qs).
  Future<List<QuestionMeta>> getQuestionMetas({
    List<String> bankKeys = const [],
    String? chapter,
    String? topic,
    bool deduplicate = false,
  }) async {
    final db = await init();
    final hasBankFilter = bankKeys.isNotEmpty;
    final hasChapFilter = chapter != null && chapter.isNotEmpty && chapter != '__all__';
    final hasTopicFilter = topic != null && topic.isNotEmpty && topic != '__all__';

    if (!deduplicate) {
      if (_allMetasCache == null) {
        final rows = await db.query(
          'questions',
          columns: const [
            'pk', 'q_id', 'bank_key', 'bank_name', 'chapter', 'topic',
            'qtype', 'correct_idx', 'correct_multi_json', 'missing_answer',
          ],
          orderBy: 'pk ASC',
        );
        _allMetasCache = rows.map(QuestionMeta.fromMap).toList(growable: false);
      }
      final all = _allMetasCache!;
      if (!hasBankFilter && !hasChapFilter && !hasTopicFilter) return all;
      final bankSet = hasBankFilter ? bankKeys.toSet() : null;
      return all.where((m) {
        if (bankSet != null && !bankSet.contains(m.bankKey)) return false;
        if (hasChapFilter && m.chapter != chapter) return false;
        if (hasTopicFilter && m.topic != topic) return false;
        return true;
      }).toList();
    }

    if (_dedupMetasCache == null) {
      final rows = await db.query(
        'questions',
        columns: const [
          'pk', 'q_id', 'bank_key', 'bank_name', 'chapter', 'topic',
          'qtype', 'correct_idx', 'correct_multi_json', 'missing_answer',
          'substr(stem, 1, 180) AS stem_head',
        ],
        orderBy: 'pk ASC',
      );
      final seen = <String>{};
      final dedup = <QuestionMeta>[];
      for (final r in rows) {
        final key = ClinicalUpdates.normalizeStemKey((r['stem_head'] ?? '').toString());
        if (key.length >= 28 && !seen.add(key)) continue;
        dedup.add(QuestionMeta.fromMap(r));
      }
      _dedupMetasCache = dedup;
    }
    final allDedup = _dedupMetasCache!;
    if (!hasBankFilter && !hasChapFilter && !hasTopicFilter) return allDedup;
    final bankSet = hasBankFilter ? bankKeys.toSet() : null;
    return allDedup.where((m) {
      if (bankSet != null && !bankSet.contains(m.bankKey)) return false;
      if (hasChapFilter && m.chapter != chapter) return false;
      if (hasTopicFilter && m.topic != topic) return false;
      return true;
    }).toList();
  }

  /// Loads a single full QuestionItem by primary key (~0.2 ms with LRU cache).
  Future<QuestionItem?> getQuestionByPk(int pk) async {
    final cached = _qCache[pk];
    if (cached != null) return cached;
    final db = await init();
    final rows = await db.query('questions', where: 'pk = ?', whereArgs: [pk], limit: 1);
    if (rows.isEmpty) return null;
    final item = QuestionItem.fromMap(rows.first);
    cacheQuestion(item);
    return item;
  }

  /// Loads a specific list of full QuestionItems by PKs (preserves input order).
  Future<List<QuestionItem>> getQuestionsByPks(List<int> pks) async {
    if (pks.isEmpty) return const [];
    final db = await init();
    final found = <int, QuestionItem>{};
    final missing = <int>[];
    for (final pk in pks) {
      final c = _qCache[pk];
      if (c != null) {
        found[pk] = c;
      } else {
        missing.add(pk);
      }
    }
    const chunk = 400;
    for (int i = 0; i < missing.length; i += chunk) {
      final slice = missing.sublist(i, i + chunk > missing.length ? missing.length : i + chunk);
      final ph = List.filled(slice.length, '?').join(',');
      final rows = await db.query('questions', where: 'pk IN ($ph)', whereArgs: slice);
      for (final r in rows) {
        final q = QuestionItem.fromMap(r);
        found[q.pk] = q;
        cacheQuestion(q);
      }
    }
    return pks.where(found.containsKey).map((pk) => found[pk]!).toList();
  }

  /// Loads specific QuestionItems by q_id set (instant Study Hub loading!).
  Future<List<QuestionItem>> getQuestionsByIds(Iterable<String> qIds) async {
    final ids = qIds.toSet().toList();
    if (ids.isEmpty) return const [];
    final db = await init();
    final out = <QuestionItem>[];
    const chunk = 400;
    for (int i = 0; i < ids.length; i += chunk) {
      final slice = ids.sublist(i, i + chunk > ids.length ? ids.length : i + chunk);
      final ph = List.filled(slice.length, '?').join(',');
      final rows = await db.query('questions', where: 'q_id IN ($ph)', whereArgs: slice, orderBy: 'pk ASC');
      for (final r in rows) {
        final q = QuestionItem.fromMap(r);
        cacheQuestion(q);
        out.add(q);
      }
    }
    return out;
  }

  Future<QuestionItem?> getQuestionById(String qId, {String? bankKey}) async {
    final db = await init();
    final where = <String>['q_id = ?'];
    final args = <Object?>[qId];
    if (bankKey != null && bankKey.isNotEmpty) {
      where.add('bank_key = ?');
      args.add(bankKey);
    }
    final rows = await db.query('questions', where: where.join(' AND '), whereArgs: args, limit: 1);
    if (rows.isEmpty) return null;
    final q = QuestionItem.fromMap(rows.first);
    cacheQuestion(q);
    return q;
  }

  /// Fast Topic-first search (~8 ms) shown at the top of search results!
  static String _escapeLike(String raw) =>
      raw.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

  Future<List<Map<String, Object?>>> searchTopics(
    String rawQuery, {
    List<String> bankKeys = const [],
    String? chapter,
    int limit = 12,
  }) async {
    final db = await init();
    final cleaned = rawQuery.replaceAll(RegExp(r'["*^:]'), ' ').trim();
    if (cleaned.isEmpty) return const [];
    final tokens = cleaned.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return const [];

    final where = <String>[];
    final args = <Object?>[];
    if (bankKeys.isNotEmpty) {
      where.add('bank_key IN (${List.filled(bankKeys.length, '?').join(',')})');
      args.addAll(bankKeys);
    }
    if (chapter != null && chapter.isNotEmpty && chapter != '__all__') {
      where.add('chapter = ?');
      args.add(chapter);
    }
    for (final t in tokens) {
      final esc = '%${_escapeLike(t)}%';
      where.add(r"(topic LIKE ? ESCAPE '\' OR chapter LIKE ? ESCAPE '\')");
      args.addAll([esc, esc]);
    }
    args.add(limit);
    return db.rawQuery(
      'SELECT topic, chapter, COUNT(*) AS cnt FROM questions '
      'WHERE ${where.join(' AND ')} '
      'GROUP BY topic, chapter ORDER BY cnt DESC, topic ASC LIMIT ?',
      args,
    );
  }

  /// UK <-> US medical spelling equivalence pairs for instant cross-bank recall.
  static const List<(String, String)> _ukUsMedPairs = [
    ('anemia', 'anaemia'), ('anemic', 'anaemic'), ('edema', 'oedema'), ('edematous', 'oedematous'),
    ('esophag', 'oesophag'), ('diarrhea', 'diarrhoea'), ('celiac', 'coeliac'), ('hemorrhag', 'haemorrhag'),
    ('leukemi', 'leukaemi'), ('hematolog', 'haematolog'), ('hemoglobin', 'haemoglobin'),
    ('hematuria', 'haematuria'), ('hemoptysis', 'haemoptysis'), ('hematemesis', 'haematemesis'),
    ('hemolysis', 'haemolysis'), ('hemolytic', 'haemolytic'), ('hemochromatosis', 'haemochromatosis'),
    ('natremia', 'natraemia'), ('kalemia', 'kalaemia'), ('calcemia', 'calcaemia'),
    ('glycemia', 'glycaemia'), ('uricemia', 'uricaemia'), ('lipidemia', 'lipidaemia'),
    ('pheochromocytoma', 'phaeochromocytoma'), ('myxedema', 'myxoedema'), ('papilledema', 'papilloedema'),
    ('apnea', 'apnoea'), ('dyspnea', 'dyspnoea'), ('orthopnea', 'orthopnoea'),
    ('amenorrhea', 'amenorrhoea'), ('galactorrhea', 'galactorrhoea'), ('steatorrhea', 'steatorrhoea'),
    ('melena', 'melaena'), ('anesthesia', 'anaesthesia'), ('paresthesia', 'paraesthesia'),
    ('goiter', 'goitre'), ('tumor', 'tumour'), ('estrogen', 'oestrogen'), ('fetus', 'foetus'),
    ('pediatric', 'paediatric'), ('gynecomastia', 'gynaecomastia'), ('leukopenia', 'leucopenia'),
    ('leukocytosis', 'leucocytosis'), ('sulfasalazine', 'sulphasalazine'),
  ];

  static List<String> _tokenizeSearchQuery(String rawQuery) {
    final cleaned = rawQuery
        .replaceAll(RegExp(r"['’]s\b", caseSensitive: false), '')
        .replaceAll(RegExp(r'["*^:(){}\[\]\\/;,]'), ' ')
        .trim();
    if (cleaned.isEmpty) return const [];
    return cleaned
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty && RegExp(r'[A-Za-z0-9\u0600-\u06FF]').hasMatch(t))
        .toList();
  }

  /// High-yield clinical abbreviation expansions for FTS5 search recall.
  static const Map<String, List<String>> _medAbbrevMap = {
    'af': ['atrial fibrillation'],
    'afib': ['atrial fibrillation'],
    'sob': ['dyspnoea', 'dyspnea', 'shortness of breath'],
    'dka': ['diabetic ketoacidosis'],
    'hhs': ['hyperosmolar hyperglycaemic'],
    'aki': ['acute kidney injury'],
    'ckd': ['chronic kidney disease'],
    'pe': ['pulmonary embolism'],
    'dvt': ['deep vein thrombosis'],
    'mi': ['myocardial infarction'],
    'stemi': ['st-elevation myocardial infarction'],
    'nstemi': ['non-st-elevation myocardial infarction'],
    'hf': ['heart failure'],
    'chf': ['heart failure'],
    'copd': ['chronic obstructive pulmonary disease'],
    'sle': ['systemic lupus erythematosus'],
    'ra': ['rheumatoid arthritis'],
    'ibd': ['inflammatory bowel disease'],
    'uc': ['ulcerative colitis'],
    'gord': ['gastro-oesophageal reflux', 'gerd'],
    'gerd': ['gastroesophageal reflux', 'gord'],
    'uti': ['urinary tract infection'],
    'cap': ['community-acquired pneumonia'],
    'tb': ['tuberculosis'],
    'ms': ['multiple sclerosis'],
    'gbs': ['guillain-barre'],
    'mg': ['myasthenia gravis'],
    'itp': ['immune thrombocytopenia'],
    'ttp': ['thrombotic thrombocytopenic purpura'],
    'dic': ['disseminated intravascular coagulation'],
    'hit': ['heparin-induced thrombocytopenia'],
    'aiha': ['autoimmune haemolytic anaemia', 'autoimmune hemolytic anemia'],
    'pnh': ['paroxysmal nocturnal haemoglobinuria', 'paroxysmal nocturnal hemoglobinuria'],
    'tls': ['tumour lysis syndrome', 'tumor lysis syndrome'],
    'cml': ['chronic myeloid leukaemia', 'chronic myeloid leukemia'],
    'cll': ['chronic lymphocytic leukaemia', 'chronic lymphocytic leukemia'],
    'aml': ['acute myeloid leukaemia', 'acute myeloid leukemia'],
    'bph': ['benign prostatic hyperplasia'],
    'htn': ['hypertension'],
    'svt': ['supraventricular tachycardia'],
    'vt': ['ventricular tachycardia'],
    'vf': ['ventricular fibrillation'],
    'cpr': ['cardiopulmonary resuscitation'],
    'als': ['advanced life support'],
    'siadh': ['inappropriate antidiuretic hormone'],
    'pbc': ['primary biliary cholangitis'],
    'psc': ['primary sclerosing cholangitis'],
    'hcm': ['hypertrophic cardiomyopathy'],
  };

  static String _buildFts5MatchExpr(List<String> tokens) {
    final clauses = <String>[];
    for (final raw in tokens) {
      final low = raw.toLowerCase();
      final variants = <String>{raw};
      final exp = _medAbbrevMap[low];
      if (exp != null) {
        variants.addAll(exp);
      }
      for (final pair in _ukUsMedPairs) {
        if (low.contains(pair.$1)) {
          variants.add(low.replaceAll(pair.$1, pair.$2));
        } else if (low.contains(pair.$2)) {
          variants.add(low.replaceAll(pair.$2, pair.$1));
        }
      }
      if (variants.length == 1) {
        clauses.add('"${variants.first}"*');
      } else {
        clauses.add('(${variants.map((v) => '"$v"*').join(' OR ')})');
      }
    }
    return clauses.join(' AND ');
  }

  /// Ultra-fast PK-only search (~2–8 ms) for status-filtered queries, avoiding heavy full-row JSON deserialization!
  Future<List<({int pk, String bankKey, String qId})>> searchFtsPks(
    String rawQuery, {
    List<String> bankKeys = const [],
    String? chapter,
    String? topic,
    int limit = 2500,
  }) async {
    final db = await init();
    final rawTokens = _tokenizeSearchQuery(rawQuery);
    if (rawTokens.isEmpty) return const [];

    if (_fts5Available) {
      try {
        final ftsExpr = _buildFts5MatchExpr(rawTokens);
        final where = <String>['questions_fts MATCH ?'];
        final args = <Object?>[ftsExpr];
        if (bankKeys.isNotEmpty) {
          where.add('q.bank_key IN (${List.filled(bankKeys.length, '?').join(',')})');
          args.addAll(bankKeys);
        }
        if (chapter != null && chapter.isNotEmpty && chapter != '__all__') {
          where.add('q.chapter = ?');
          args.add(chapter);
        }
        if (topic != null && topic.isNotEmpty && topic != '__all__') {
          where.add('q.topic = ?');
          args.add(topic);
        }
        args.add(limit);
        final rows = await db.rawQuery(
          'SELECT q.pk, q.bank_key, q.q_id FROM questions_fts JOIN questions q ON q.pk = questions_fts.rowid '
          'WHERE ${where.join(' AND ')} ORDER BY bm25(questions_fts, 4.0, 2.0, 1.0, 3.0, 6.0, 1.0, 4.5, 5.0) LIMIT ?',
          args,
        );
        return rows
            .map((r) => (
                  pk: (r['pk'] as num).toInt(),
                  bankKey: r['bank_key']?.toString() ?? '',
                  qId: r['q_id']?.toString() ?? '',
                ))
            .toList();
      } catch (e) {
        final msg = e.toString().toLowerCase();
        if (msg.contains('no such table') || msg.contains('no such module')) {
          _fts5Available = false;
        }
      }
    }

    final fallback = await searchFts(rawQuery, bankKeys: bankKeys, chapter: chapter, topic: topic, limit: limit);
    return fallback.map((q) => (pk: q.pk, bankKey: q.bankKey, qId: q.qId)).toList();
  }

  /// Searches across all 29,113 questions with optional Bank, Chapter, and Topic filters.
  /// Prioritizes Topic/Clues/Stem/ID matches first, then options & explanations (with UK<->US spelling expansion).
  Future<List<QuestionItem>> searchFts(
    String rawQuery, {
    List<String> bankKeys = const [],
    String? chapter,
    String? topic,
    int limit = 80,
  }) async {
    final db = await init();
    final rawTokens = _tokenizeSearchQuery(rawQuery);
    if (rawTokens.isEmpty) return const [];

    if (_fts5Available) {
      try {
        final ftsExpr = _buildFts5MatchExpr(rawTokens);
        final where = <String>['questions_fts MATCH ?'];
        final args = <Object?>[ftsExpr];
        if (bankKeys.isNotEmpty) {
          where.add('q.bank_key IN (${List.filled(bankKeys.length, '?').join(',')})');
          args.addAll(bankKeys);
        }
        if (chapter != null && chapter.isNotEmpty && chapter != '__all__') {
          where.add('q.chapter = ?');
          args.add(chapter);
        }
        if (topic != null && topic.isNotEmpty && topic != '__all__') {
          where.add('q.topic = ?');
          args.add(topic);
        }
        args.add(limit);
        final rows = await db.rawQuery(
          'SELECT q.* FROM questions_fts JOIN questions q ON q.pk = questions_fts.rowid '
          'WHERE ${where.join(' AND ')} ORDER BY bm25(questions_fts, 4.0, 2.0, 1.0, 3.0, 6.0, 1.0, 4.5, 5.0) LIMIT ?',
          args,
        );
        return rows.map((r) {
          final q = QuestionItem.fromMap(r);
          cacheQuestion(q);
          return q;
        }).toList();
      } catch (e) {
        final msg = e.toString().toLowerCase();
        if (msg.contains('no such table') || msg.contains('no such module')) {
          _fts5Available = false;
        }
      }
    }

    final where = <String>[];
    final args = <Object?>[];
    if (bankKeys.isNotEmpty) {
      where.add('bank_key IN (${List.filled(bankKeys.length, '?').join(',')})');
      args.addAll(bankKeys);
    }
    if (chapter != null && chapter.isNotEmpty && chapter != '__all__') {
      where.add('chapter = ?');
      args.add(chapter);
    }
    if (topic != null && topic.isNotEmpty && topic != '__all__') {
      where.add('topic = ?');
      args.add(topic);
    }
    for (final t in rawTokens) {
      final pat = '%${_escapeLike(t)}%';
      where.add(
        r"(topic LIKE ? ESCAPE '\' OR stem LIKE ? ESCAPE '\' OR clues_json LIKE ? ESCAPE '\' OR options_json LIKE ? ESCAPE '\' OR chapter LIKE ? ESCAPE '\' "
        r"OR gen_exp LIKE ? ESCAPE '\' OR exp_json LIKE ? ESCAPE '\' OR q_id LIKE ? ESCAPE '\' OR bank_name LIKE ? ESCAPE '\')",
      );
      args.addAll([pat, pat, pat, pat, pat, pat, pat, pat, pat]);
    }
    final firstPat = '%${_escapeLike(rawTokens.first)}%';
    args.addAll([firstPat, firstPat, limit]);
    final rows = await db.rawQuery(
      'SELECT * FROM questions WHERE ${where.join(' AND ')} '
      r"ORDER BY (CASE WHEN topic LIKE ? ESCAPE '\' THEN 0 WHEN stem LIKE ? ESCAPE '\' THEN 1 ELSE 2 END), pk ASC LIMIT ?",
      args,
    );
    return rows.map((r) {
      final q = QuestionItem.fromMap(r);
      cacheQuestion(q);
      return q;
    }).toList();
  }

  /// Loads questions matching saved exam qRefs ([{b: bankKey, id: qId}, ...]) in exact saved order.
  Future<List<QuestionItem>> getQuestionsByRefs(List<Map<String, dynamic>> refs) async {
    if (refs.isEmpty) return const [];
    final ids = refs.map((r) => r['id']?.toString() ?? '').where((s) => s.isNotEmpty).toSet();
    if (ids.isEmpty) return const [];
    final loaded = await getQuestionsByIds(ids);
    final byBankAndId = <String, QuestionItem>{};
    final byId = <String, QuestionItem>{};
    for (final q in loaded) {
      byBankAndId['${q.bankKey}::${q.qId}'] = q;
      byId.putIfAbsent(q.qId, () => q);
    }
    final out = <QuestionItem>[];
    for (final r in refs) {
      final b = r['b']?.toString() ?? '';
      final id = r['id']?.toString() ?? '';
      final q = byBankAndId['$b::$id'] ?? byId[id];
      if (q != null) out.add(q);
    }
    return out;
  }

  Future<Uint8List?> getAssetBytes(String key) async {
    final db = await init();
    final rows = await db.query('assets', columns: ['data'], where: 'asset_key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    final data = rows.first['data'];
    return data is Uint8List ? data : null;
  }
}
