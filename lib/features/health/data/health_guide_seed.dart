import '../domain/health_guide_entry.dart';

/// Offline / mock catalog of the panel-provided pig health guide.
///
/// This list MUST mirror the catalog INSERTs in
/// supabase/schema.sql and supabase/health_guide_migration.sql exactly —
/// same rows, same text, same ages. The database is the source of
/// truth when Supabase is configured; this list powers offline mode and
/// serves as the instant-loading fallback.
const List<HealthGuideEntry> seedHealthGuideCatalog = [
  HealthGuideEntry(
    id: 'hg_01',
    title:
        'Purgahin ng LATIGO-1000 upang maalis ang mga bulate na nagpapabagal sa paglaki',
    ageMin: 35,
    ageMax: 35,
    dosage: '1 sachet bawat 10 biik',
    instructions: 'Ihalo sa tamang dami ng tubig o pakain',
  ),
  HealthGuideEntry(
    id: 'hg_02',
    title:
        'VETRACIN GOLD pulse medication upang maiwasan ang pagkakaroon ng pneumonia',
    ageMin: 36,
    ageMax: 42,
    dosage: '2 kutsarita kada galon ng tubig at ipainom',
  ),
  HealthGuideEntry(
    id: 'hg_03',
    title:
        'Bakunahan laban sa Hog Cholera (Booster Shot) — Gumamit ng COGLAPEST',
    ageMin: 42,
    ageMax: 42,
    dosage: '2 mL kada ulo',
  ),
  HealthGuideEntry(
    id: 'hg_04',
    title: 'Turukan ng BACTERID kapag may sintomas ng matinding pagtatae',
    dosage: '1 mL kada 20 kg na timbang',
    notes:
        'Age/weight window not clear in the panel image — for verification; '
        'follow veterinarian advice',
  ),
  HealthGuideEntry(
    id: 'hg_05',
    title: 'Turukan ng BEXAN SP upang makatulong sa mabilis na paglaki',
    ageMin: 60,
    ageMax: 60,
    dosage: '3 mL kada ulo',
  ),
  HealthGuideEntry(
    id: 'hg_06',
    title: 'Turukan ng SUSTALIN LA kapag may sintomas ng matinding pneumonia',
    ageMin: 60,
    ageMax: 60,
    dosage: '1 mL kada 10 kg na timbang',
  ),
  HealthGuideEntry(
    id: 'hg_07',
    title: 'VETRACIN GOLD pulse medication upang maiwasan ang pneumonia',
    ageMin: 66,
    ageMax: 72,
    dosage: '2 kutsarita kada galon ng tubig at ipainom',
  ),
  HealthGuideEntry(
    id: 'hg_08',
    title:
        'Purgahin ng LATIGO-1000 upang maalis ang mga bulate na nagpapabagal sa paglaki',
    ageMin: 66,
    ageMax: 72,
    dosage: '1 sachet kada 3 grower',
    instructions: 'Ihalo sa tamang dami ng tubig o pakain',
  ),
  HealthGuideEntry(
    id: 'hg_09',
    title: 'VETRACIN GOLD pulse medication upang maiwasan ang pneumonia',
    ageMin: 96,
    ageMax: 102,
    dosage: '2 kutsarita kada galon ng tubig at ipainom',
  ),
  HealthGuideEntry(
    id: 'hg_10',
    title: 'VETRACIN GOLD pulse medication upang maiwasan ang pneumonia',
    ageMin: 115,
    ageMax: 120,
    dosage: '2 kutsarita kada galon ng tubig at ipainom',
  ),
  HealthGuideEntry(
    id: 'hg_11',
    title:
        'Bigyan ng VETRACIN ULTIMA kung may malalang impeksyon at komplikasyon '
        'dulot ng pneumonia',
    dosage:
        'Maghalo ng isang sachet sa 1 galon ng inuming tubig at ipainom sa '
        'loob ng 5–7 araw',
    notes:
        'No age given — conditional/additional instruction; follow '
        'veterinarian advice',
  ),
  HealthGuideEntry(
    id: 'hg_12',
    title:
        'Pulbuhan ng MISTRAL ang buong katawan ng bagong silang na biik upang mabilis matuyo',
    ageMin: 0,
    ageMax: 0,
    dosage: '1 pouch bawat 10 biik',
    instructions: 'Ilagay sa malinis at tuyong palanggana',
    source: 'Source: Panel-provided piglet health guide',
  ),
  HealthGuideEntry(
    id: 'hg_13',
    title:
        'Linisin ang biik, pasusuhin ng colostrum, putulan ng ngipin, pusod at buntot; bigyan ng APRALYTE upang maiwasan ang pagtatae sa mga bagong silang na biik',
    ageMin: 1,
    ageMax: 3,
    dosage:
        'Maghalo ng 2 kutsarang APRALYTE sa 40 mL na tubig; ipainom ang 1 mL bawat biik o 1 mL kada kg na timbang kung malala ang pagtatae',
    source: 'Source: Panel-provided piglet health guide',
  ),
  HealthGuideEntry(
    id: 'hg_14',
    title:
        'Turukan ng JECTRAN PREMIUM with ZINC ang mga biik upang maiwasan ang anemia, pagkabansot at tumibay ang resistensya',
    ageMin: 3,
    ageMax: 3,
    dosage: '1 mL bawat biik',
    instructions: 'Intramuscular injection',
    source: 'Source: Panel-provided piglet health guide',
  ),
  HealthGuideEntry(
    id: 'hg_15',
    title:
        'Turukan ng BEXAN SP upang makatulong sa mabilis na paglaki ng mga biik',
    ageMin: 10,
    ageMax: 10,
    dosage: '1 mL bawat biik',
    instructions: 'Intramuscular injection',
    source: 'Source: Panel-provided piglet health guide',
  ),
  HealthGuideEntry(
    id: 'hg_16',
    title:
        'Maghalo ng VETRACIN PREMIUM sa tubig upang mapalakas ang resistensya ng mga biik at makaiwas sa sakit; kapunin ang mga biik',
    ageMin: 10,
    ageMax: 14,
    dosage: '2 kutsarita kada galon ng tubig at ipainom',
    source: 'Source: Panel-provided piglet health guide',
  ),
  HealthGuideEntry(
    id: 'hg_17',
    title:
        'Mag-booster shot ng JECTRAN PREMIUM with ZINC upang maiwasan ang anemia at tumibay ang resistensya',
    ageMin: 14,
    ageMax: 14,
    dosage: '1 mL bawat biik',
    instructions: 'Intramuscular injection',
    source: 'Source: Panel-provided piglet health guide',
  ),
  HealthGuideEntry(
    id: 'hg_18',
    title:
        'Bakunahan ng COGLAPEST ang mga biik upang magkaroon ng proteksyon laban sa Hog Cholera',
    ageMin: 21,
    ageMax: 21,
    dosage: '2 mL bawat biik',
    source: 'Source: Panel-provided piglet health guide',
  ),
  HealthGuideEntry(
    id: 'hg_19',
    title:
        'Maghalo ng DIGESTIAIDE 4X sa tubig upang mabawasan ang stress sa pagwawalay; kailangan ng mga biik ang probiotics, acidifiers, electrolytes at enzymes',
    ageMin: 23,
    ageMax: 33,
    dosage: '2 kutsarita kada galon ng tubig at ipainom',
    source: 'Source: Panel-provided piglet health guide',
  ),
  HealthGuideEntry(
    id: 'hg_20',
    title: 'Mag-booster shot ng BEXAN SP upang maihanda sa pagwawalay',
    ageMin: 25,
    ageMax: 25,
    dosage: '1 mL bawat biik',
    instructions: 'Intramuscular injection',
    source: 'Source: Panel-provided piglet health guide',
  ),
  HealthGuideEntry(
    id: 'hg_21',
    title:
        'DUMALAGA / JR. BOAR: Bakunahan ng COGLAPEST, proteksyon kontra Hog Cholera; bigyan din ng bakuna laban sa mga sakit na umiiral sa lugar (Parvo-Lepto, Pseudorabies, etc.)',
    dosage: '2 mL kada ulo',
    notes: 'Timing: 6 - 7.5 na buwan',
    source: 'Source: Panel-provided breeder health guide',
  ),
  HealthGuideEntry(
    id: 'hg_22',
    title:
        'DUMALAGA / JR. BOAR: Purgahin ng Latigo-1000 upang maalis ang bulate o turukan ng GenVet IVERMEC kung may problema sa galis',
    dosage:
        '1 sachet kada ulo, ihalo sa tubig o pakain; 1 mL kada 33 kg na timbang',
    notes: 'Timing: 7.5 na buwan',
    source: 'Source: Panel-provided breeder health guide',
  ),
  HealthGuideEntry(
    id: 'hg_23',
    title:
        'SENIOR BOAR: Bakunahan ng COGLAPEST, proteksyon kontra Hog Cholera; bigyan din ng bakuna laban sa mga sakit na talamak sa lugar',
    dosage: '2 mL kada ulo',
    notes: 'Timing: kada 6 na buwan',
    source: 'Source: Panel-provided breeder health guide',
  ),
  HealthGuideEntry(
    id: 'hg_24',
    title:
        'SENIOR BOAR: Purgahin ng Latigo-1000 upang maalis ang bulate o turukan ng GenVet IVERMEC kung may problema sa galis',
    dosage:
        '1 sachet kada ulo, ihalo sa tubig o pakain; 1 mL kada 33 kg na timbang',
    notes: 'Timing: kada 4 na buwan',
    source: 'Source: Panel-provided breeder health guide',
  ),
  HealthGuideEntry(
    id: 'hg_25',
    title:
        'SENIOR BOAR: Turukan ng BEXAN SP upang mapanatili ang sigla ng katawan',
    dosage: '5 mL kada ulo',
    notes: 'Timing: kada buwan',
    source: 'Source: Panel-provided breeder health guide',
  ),
  HealthGuideEntry(
    id: 'hg_26',
    title: 'INAHIN: Turukan ng BEXAN SP upang madaling mabuntis ang inahin',
    dosage: '5 mL kada ulo',
    notes: 'Timing: bago pakastahan',
    source: 'Source: Panel-provided breeder health guide',
  ),
  HealthGuideEntry(
    id: 'hg_27',
    title:
        'INAHIN: Purgahin ang inahin ng LATIGO-1000 upang maalis ang mga bulate',
    dosage: '1 sachet kada ulo, ihalo sa tubig o pakain',
    notes: 'Timing: bago pakastahan at bago manganak',
    source: 'Source: Panel-provided breeder health guide',
  ),
  HealthGuideEntry(
    id: 'hg_28',
    title:
        'INAHIN: Turukan ng GenVet OXYN kung nahihirapan ang inahing manganak at tulong upang lumakas ang gatas; turukan ng Pen-Strep upang maiwasan ang mga komplikasyon pagkatapos manganak',
    dosage: '2 mL kada ulo',
    notes: 'Timing: habang nanganganak',
    source: 'Source: Panel-provided breeder health guide',
  ),
  HealthGuideEntry(
    id: 'hg_29',
    title:
        'INAHIN: Turukan ng BEXAN SP upang madaling manumbalik ang masiglang pangangatawan ng inahin',
    dosage: '5 mL kada ulo',
    notes: 'Timing: araw ng panganganak',
    source: 'Source: Panel-provided breeder health guide',
  ),
  HealthGuideEntry(
    id: 'hg_30',
    title:
        'INAHIN: Bakunahan ng COGLAPEST, proteksyon kontra Hog Cholera; turukan ng BEXAN SP upang madaling mabuntis ang inahin',
    dosage: 'COGLAPEST: 2 mL kada ulo; BEXAN SP: 5 mL kada ulo',
    notes: 'Timing: ika-21 na araw ng pagpapasuso',
    source: 'Source: Panel-provided breeder health guide',
  ),
  HealthGuideEntry(
    id: 'hg_31',
    title:
        'INAHIN: Purgahin ng Latigo-1000 upang maalis ang bulate o turukan ng GenVet IVERMEC kung may problema sa galis',
    dosage:
        '1 sachet kada ulo, ihalo sa tubig o pakain; 1 mL kada 33 kg na timbang',
    notes: 'Timing: araw ng walay',
    source: 'Source: Panel-provided breeder health guide',
  ),
];
