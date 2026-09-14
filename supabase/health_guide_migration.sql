-- FeedSmart — Pig Health Guide.
-- Adds the panel-provided pig health guide catalog (reference only) and
-- per-pig / per-group health reminders. Nothing here administers
-- treatment; reminders only prompt a human action.
-- Idempotent: safe to run multiple times in the Supabase SQL Editor.
-- For existing databases, run this file. New databases get the same
-- additions from supabase/schema.sql.

do $$ begin
  create type public.health_reminder_status as enum ('upcoming', 'completed', 'skipped');
exception when duplicate_object then null;
end $$;

-- Reference catalog of the panel-provided guide "Para sa Palakihing Baboy".
-- title/dosage/instructions are the EXACT panel text (Tagalog).
-- Rows with NULL age_min/age_max (hg_04, hg_11) had no clear age in the
-- panel image; they are conditional instructions flagged for verification.
create table if not exists public.health_guides (
  id text primary key,
  title text not null check (length(trim(title)) > 0),
  action text,  -- reserved for a future short action key; always NULL in v1
  age_min integer,
  age_max integer,
  weight_min numeric(8, 2),
  weight_max numeric(8, 2),
  dosage text not null default '',
  instructions text not null default '',
  notes text not null default '',
  source text not null default 'Panel-provided pig health guide',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint health_guides_age_range_check
    check (age_min is null or age_max is null or age_min <= age_max),
  constraint health_guides_weight_range_check
    check (weight_min is null or weight_max is null or weight_min <= weight_max)
);

-- A reminder targets EITHER one pig (pigs.rfid) OR one group (cages.id),
-- never both, and references one guide item.
create table if not exists public.health_reminders (
  id text primary key,
  pig_rfid text references public.pigs(rfid) on delete cascade,
  cage_id text references public.cages(id) on delete cascade,
  health_guide_id text references public.health_guides(id) on delete set null,
  reminder_date date not null,
  status public.health_reminder_status not null default 'upcoming',
  notes text not null default '',
  completed_at timestamptz,
  created_by uuid references public.profiles(id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint health_reminders_target_check
    check ((pig_rfid is null) <> (cage_id is null))
);

create index if not exists health_reminders_status_date_idx
  on public.health_reminders (status, reminder_date);
create index if not exists health_reminders_pig_rfid_idx
  on public.health_reminders (pig_rfid);
create index if not exists health_reminders_cage_id_idx
  on public.health_reminders (cage_id);
create index if not exists health_reminders_guide_id_idx
  on public.health_reminders (health_guide_id);
create index if not exists health_reminders_created_by_idx
  on public.health_reminders (created_by);

alter table public.health_guides enable row level security;
alter table public.health_reminders enable row level security;

drop policy if exists "Authenticated users read health guides" on public.health_guides;
create policy "Authenticated users read health guides"
  on public.health_guides for select
  to authenticated
  using (true);

drop policy if exists "Admins manage health guides" on public.health_guides;
create policy "Admins manage health guides"
  on public.health_guides for all
  to authenticated
  using (public.current_user_role() = 'admin')
  with check (public.current_user_role() = 'admin');

drop policy if exists "Authenticated users read health reminders" on public.health_reminders;
create policy "Authenticated users read health reminders"
  on public.health_reminders for select
  to authenticated
  using (true);

drop policy if exists "Authenticated users manage health reminders" on public.health_reminders;
create policy "Authenticated users manage health reminders"
  on public.health_reminders for all
  to authenticated
  using (public.current_user_role() in ('admin', 'caretaker'))
  with check (public.current_user_role() in ('admin', 'caretaker'));

drop trigger if exists health_guides_set_updated_at on public.health_guides;
create trigger health_guides_set_updated_at
  before update on public.health_guides
  for each row execute function public.set_updated_at();

drop trigger if exists health_reminders_set_updated_at on public.health_reminders;
create trigger health_reminders_set_updated_at
  before update on public.health_reminders
  for each row execute function public.set_updated_at();

-- ── Required reference data: panel-provided guide catalog (EXACT text) ──────
insert into public.health_guides (
  id, title, age_min, age_max, dosage, instructions, notes
) values
  ('hg_01', 'Purgahin ng LATIGO-1000 upang maalis ang mga bulate na nagpapabagal sa paglaki',
   35, 35, '1 sachet bawat 10 biik', 'Ihalo sa tamang dami ng tubig o pakain', ''),
  ('hg_02', 'VETRACIN GOLD pulse medication upang maiwasan ang pagkakaroon ng pneumonia',
   36, 42, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
  ('hg_03', 'Bakunahan laban sa Hog Cholera (Booster Shot) — Gumamit ng COGLAPEST',
   42, 42, '2 mL kada ulo', '', ''),
  ('hg_04', 'Turukan ng BACTERID kapag may sintomas ng matinding pagtatae',
   null, null, '1 mL kada 20 kg na timbang', '',
   'Age/weight window not clear in the panel image — for verification; follow veterinarian advice'),
  ('hg_05', 'Turukan ng BEXAN SP upang makatulong sa mabilis na paglaki',
   60, 60, '3 mL kada ulo', '', ''),
  ('hg_06', 'Turukan ng SUSTALIN LA kapag may sintomas ng matinding pneumonia',
   60, 60, '1 mL kada 10 kg na timbang', '', ''),
  ('hg_07', 'VETRACIN GOLD pulse medication upang maiwasan ang pneumonia',
   66, 72, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
  ('hg_08', 'Purgahin ng LATIGO-1000 upang maalis ang mga bulate na nagpapabagal sa paglaki',
   66, 72, '1 sachet kada 3 grower', 'Ihalo sa tamang dami ng tubig o pakain', ''),
  ('hg_09', 'VETRACIN GOLD pulse medication upang maiwasan ang pneumonia',
   96, 102, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
  ('hg_10', 'VETRACIN GOLD pulse medication upang maiwasan ang pneumonia',
   115, 120, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
  ('hg_11', 'Bigyan ng VETRACIN ULTIMA kung may malalang impeksyon at komplikasyon dulot ng pneumonia',
   null, null, 'Maghalo ng isang sachet sa 1 galon ng inuming tubig at ipainom sa loob ng 5–7 araw', '',
   'No age given — conditional/additional instruction; follow veterinarian advice'),
  ('hg_12', 'Pulbuhan ng MISTRAL ang buong katawan ng bagong silang na biik upang mabilis matuyo',
   0, 0, '1 pouch bawat 10 biik', 'Ilagay sa malinis at tuyong palanggana', ''),
  ('hg_13', 'Linisin ang biik, pasusuhin ng colostrum, putulan ng ngipin, pusod at buntot; bigyan ng APRALYTE upang maiwasan ang pagtatae sa mga bagong silang na biik',
   1, 3, 'Maghalo ng 2 kutsarang APRALYTE sa 40 mL na tubig; ipainom ang 1 mL bawat biik o 1 mL kada kg na timbang kung malala ang pagtatae', '', ''),
  ('hg_14', 'Turukan ng JECTRAN PREMIUM with ZINC ang mga biik upang maiwasan ang anemia, pagkabansot at tumibay ang resistensya',
   3, 3, '1 mL bawat biik', 'Intramuscular injection', ''),
  ('hg_15', 'Turukan ng BEXAN SP upang makatulong sa mabilis na paglaki ng mga biik',
   10, 10, '1 mL bawat biik', 'Intramuscular injection', ''),
  ('hg_16', 'Maghalo ng VETRACIN PREMIUM sa tubig upang mapalakas ang resistensya ng mga biik at makaiwas sa sakit; kapunin ang mga biik',
   10, 14, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
  ('hg_17', 'Mag-booster shot ng JECTRAN PREMIUM with ZINC upang maiwasan ang anemia at tumibay ang resistensya',
   14, 14, '1 mL bawat biik', 'Intramuscular injection', ''),
  ('hg_18', 'Bakunahan ng COGLAPEST ang mga biik upang magkaroon ng proteksyon laban sa Hog Cholera',
   21, 21, '2 mL bawat biik', '', ''),
  ('hg_19', 'Maghalo ng DIGESTIAIDE 4X sa tubig upang mabawasan ang stress sa pagwawalay; kailangan ng mga biik ang probiotics, acidifiers, electrolytes at enzymes',
   23, 33, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
  ('hg_20', 'Mag-booster shot ng BEXAN SP upang maihanda sa pagwawalay',
   25, 25, '1 mL bawat biik', 'Intramuscular injection', ''),
  ('hg_21', 'DUMALAGA / JR. BOAR: Bakunahan ng COGLAPEST, proteksyon kontra Hog Cholera; bigyan din ng bakuna laban sa mga sakit na umiiral sa lugar (Parvo-Lepto, Pseudorabies, etc.)',
   null, null, '2 mL kada ulo', '', 'Timing: 6 - 7.5 na buwan'),
  ('hg_22', 'DUMALAGA / JR. BOAR: Purgahin ng Latigo-1000 upang maalis ang bulate o turukan ng GenVet IVERMEC kung may problema sa galis',
   null, null, '1 sachet kada ulo, ihalo sa tubig o pakain; 1 mL kada 33 kg na timbang', '', 'Timing: 7.5 na buwan'),
  ('hg_23', 'SENIOR BOAR: Bakunahan ng COGLAPEST, proteksyon kontra Hog Cholera; bigyan din ng bakuna laban sa mga sakit na talamak sa lugar',
   null, null, '2 mL kada ulo', '', 'Timing: kada 6 na buwan'),
  ('hg_24', 'SENIOR BOAR: Purgahin ng Latigo-1000 upang maalis ang bulate o turukan ng GenVet IVERMEC kung may problema sa galis',
   null, null, '1 sachet kada ulo, ihalo sa tubig o pakain; 1 mL kada 33 kg na timbang', '', 'Timing: kada 4 na buwan'),
  ('hg_25', 'SENIOR BOAR: Turukan ng BEXAN SP upang mapanatili ang sigla ng katawan',
   null, null, '5 mL kada ulo', '', 'Timing: kada buwan'),
  ('hg_26', 'INAHIN: Turukan ng BEXAN SP upang madaling mabuntis ang inahin',
   null, null, '5 mL kada ulo', '', 'Timing: bago pakastahan'),
  ('hg_27', 'INAHIN: Purgahin ang inahin ng LATIGO-1000 upang maalis ang mga bulate',
   null, null, '1 sachet kada ulo, ihalo sa tubig o pakain', '', 'Timing: bago pakastahan at bago manganak'),
  ('hg_28', 'INAHIN: Turukan ng GenVet OXYN kung nahihirapan ang inahing manganak at tulong upang lumakas ang gatas; turukan ng Pen-Strep upang maiwasan ang mga komplikasyon pagkatapos manganak',
   null, null, '2 mL kada ulo', '', 'Timing: habang nanganganak'),
  ('hg_29', 'INAHIN: Turukan ng BEXAN SP upang madaling manumbalik ang masiglang pangangatawan ng inahin',
   null, null, '5 mL kada ulo', '', 'Timing: araw ng panganganak'),
  ('hg_30', 'INAHIN: Bakunahan ng COGLAPEST, proteksyon kontra Hog Cholera; turukan ng BEXAN SP upang madaling mabuntis ang inahin',
   null, null, 'COGLAPEST: 2 mL kada ulo; BEXAN SP: 5 mL kada ulo', '', 'Timing: ika-21 na araw ng pagpapasuso'),
  ('hg_31', 'INAHIN: Purgahin ng Latigo-1000 upang maalis ang bulate o turukan ng GenVet IVERMEC kung may problema sa galis',
   null, null, '1 sachet kada ulo, ihalo sa tubig o pakain; 1 mL kada 33 kg na timbang', '', 'Timing: araw ng walay')
on conflict (id) do update set
  title = excluded.title,
  age_min = excluded.age_min,
  age_max = excluded.age_max,
  dosage = excluded.dosage,
  instructions = excluded.instructions,
  notes = excluded.notes,
  updated_at = now();
