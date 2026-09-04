import '../domain/health_guide_entry.dart';

/// Offline / mock catalog of the panel-provided pig health guide.
///
/// This list MUST mirror the catalog INSERTs in
/// supabase/schema.sql and supabase/health_guide_migration.sql exactly —
/// same 11 rows, same text, same ages. The database is the source of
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
    title:
        'Turukan ng SUSTALIN LA kapag may sintomas ng matinding pneumonia',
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
];
