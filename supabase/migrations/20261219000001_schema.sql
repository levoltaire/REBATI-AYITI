-- =====================================================================
-- BATI-HAÏTI — Migration 1 : tables (Supabase / PostgreSQL + PostGIS)
-- Les comptes sont gérés par Supabase Auth (auth.users) ; public.profiles
-- en est le prolongement. Aucune écriture directe sur les tables métier
-- sensibles : elles passent par les fonctions de la migration 2.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;
create extension if not exists postgis with schema extensions;

-- ---------------------------------------------------------------- territoire
create table public.departments (
  id       smallint primary key,
  code     text unique not null,
  name_fr  text not null,
  name_ht  text not null
);

create table public.municipalities (
  id            uuid primary key default gen_random_uuid(),
  department_id smallint not null references public.departments(id),
  code          text unique not null,          -- code provisoire, à aligner sur l'IHSI
  name          text not null,
  is_active     boolean not null default false,
  settings      jsonb not null default '{}',     -- délais, options : voir docs/00-points-a-confirmer.md
  created_at    timestamptz not null default now()
);

create table public.organizations (
  id              uuid primary key default gen_random_uuid(),
  type            text not null check (type in ('municipality','ministry','public_agency',
                    'architecture_firm','engineering_firm','construction_company','platform')),
  name            text not null,
  legal_id        text,
  municipality_id uuid references public.municipalities(id),
  ref_prefix      text,                          -- préfixe des références de correspondance
  service_name    text,
  address         text,
  phone           text,
  email           text,
  logo_path       text,
  is_verified     boolean not null default false,
  created_at      timestamptz not null default now(),
  check (type <> 'municipality' or municipality_id is not null)
);
create unique index organizations_one_mairie on public.organizations (municipality_id)
  where type = 'municipality';

create table public.institutions (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid unique not null references public.organizations(id),
  acronym         text,
  competence      text,
  is_active       boolean not null default true
);

-- ---------------------------------------------------------------- comptes
create table public.profiles (
  id                uuid primary key references auth.users(id) on delete cascade,
  first_name        text not null default '',
  last_name         text not null default '',
  email             text,
  phone             text,
  birth_date        date,
  address           text,
  secondary_contact text,
  account_type      text not null default 'owner'
                    check (account_type in ('owner','architect','engineer','contractor','public_agent')),
  preferred_lang    text not null default 'fr' check (preferred_lang in ('fr','ht')),
  created_at        timestamptz not null default now()
);

create table public.roles (
  code         text primary key,
  name_fr      text not null,
  name_ht      text not null,
  org_type     text,              -- null = rôle personnel (propriétaire, professionnel)
  requires_2fa boolean not null default false
);

create table public.permissions (
  code        text primary key,
  description text not null
);

create table public.role_permissions (
  role_code       text not null references public.roles(code) on delete cascade,
  permission_code text not null references public.permissions(code) on delete cascade,
  primary key (role_code, permission_code)
);

create table public.user_roles (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references public.profiles(id) on delete cascade,
  role_code       text not null references public.roles(code),
  organization_id uuid references public.organizations(id),
  job_title       text,
  granted_by      uuid references public.profiles(id),
  granted_at      timestamptz not null default now(),
  revoked_at      timestamptz
);
create unique index user_roles_active_uq on public.user_roles
  (user_id, role_code, coalesce(organization_id, '00000000-0000-0000-0000-000000000000'::uuid))
  where revoked_at is null;
create index user_roles_org_idx on public.user_roles (organization_id) where revoked_at is null;

create table public.professionals (
  id                  uuid primary key default gen_random_uuid(),
  user_id             uuid unique not null references public.profiles(id) on delete cascade,
  organization_id     uuid references public.organizations(id),
  profession          text not null check (profession in ('architect','engineer','contractor','technician','design_office')),
  company_name        text,
  specialty           text,
  registration_body   text,
  registration_no     text,
  legal_id            text,
  qualifications      text,
  references_text     text,
  verification_status text not null default 'pending'
                      check (verification_status in ('pending','verified','rejected','expired')),
  verified_by         uuid references public.profiles(id),
  verified_at         timestamptz,
  created_at          timestamptz not null default now()
);

create table public.signatories (
  id                  uuid primary key default gen_random_uuid(),
  organization_id     uuid not null references public.organizations(id),
  user_id             uuid not null references public.profiles(id),
  title               text not null,
  template_codes      text[] not null default '{*}',   -- '*' = tous les modèles
  can_issue_decisions boolean not null default false,
  delegation_ref      text,                            -- référence de l'acte de délégation
  valid_from          date not null default current_date,
  valid_to            date,
  created_at          timestamptz not null default now()
);

-- ---------------------------------------------------------------- configuration
create table public.project_types (
  code    text primary key,
  name_fr text not null,
  name_ht text not null
);

create table public.document_categories (
  code            text primary key,
  name_fr         text not null,
  name_ht         text not null,
  confidentiality text not null default 'project'
                  check (confidentiality in ('project','confidential_owner','institution_only')),
  allowed_mime    text[] not null default '{application/pdf,image/jpeg,image/png}',
  max_size_mb     int not null default 25,
  position        int not null default 100
);

create table public.regulations (
  id              uuid primary key default gen_random_uuid(),
  municipality_id uuid references public.municipalities(id),
  reference       text not null,
  title           text not null,
  source_url      text,
  verified_by     uuid references public.profiles(id),
  verified_at     timestamptz,
  notes           text,
  created_at      timestamptz not null default now()
);

create table public.requirements (
  id                     uuid primary key default gen_random_uuid(),
  municipality_id        uuid references public.municipalities(id),   -- null = toutes
  project_type_code      text references public.project_types(code),   -- null = tous
  document_category_code text not null references public.document_categories(code),
  regulation_id          uuid references public.regulations(id),
  is_mandatory           boolean not null default true,
  responsible_role       text not null default 'owner',
  status                 text not null default 'draft' check (status in ('draft','published','retired')),
  created_at             timestamptz not null default now()
);

create table public.forms (
  id                uuid primary key default gen_random_uuid(),
  code              text not null,
  version           int not null default 1,
  municipality_id   uuid references public.municipalities(id),
  project_type_code text references public.project_types(code),
  title_fr          text not null,
  title_ht          text not null,
  description_fr    text,
  description_ht    text,
  step_order        int not null,
  filled_by         text[] not null,
  status            text not null default 'published' check (status in ('draft','published','retired')),
  unique nulls not distinct (code, version, municipality_id, project_type_code)
);

create table public.form_fields (
  id        uuid primary key default gen_random_uuid(),
  form_id   uuid not null references public.forms(id) on delete cascade,
  key       text not null,
  type      text not null check (type in ('text','textarea','number','date','select','checkbox',
              'radio','phone','email','geo_point','section_title','municipality')),
  label_fr  text not null,
  label_ht  text not null,
  help_fr   text,
  help_ht   text,
  required  boolean not null default false,
  options   jsonb,
  validation jsonb,
  position  int not null,
  unique (form_id, key)
);

-- ---------------------------------------------------------------- projets & dossiers
create table public.parcels (
  id              uuid primary key default gen_random_uuid(),
  municipality_id uuid not null references public.municipalities(id),
  communal_section text,
  locality        text,
  address         text,
  cadastral_ref   text,
  area_m2         numeric(12,2) check (area_m2 > 0),
  dimensions      text,
  land_nature     text,
  lat             double precision check (lat between -90 and 90),
  lng             double precision check (lng between -180 and 180),
  location        extensions.geometry(Point, 4326),
  created_by      uuid not null references public.profiles(id),
  created_at      timestamptz not null default now()
);
create index parcels_location_gix on public.parcels using gist (location);

create table public.projects (
  id                uuid primary key default gen_random_uuid(),
  name              text not null,
  parcel_id         uuid references public.parcels(id),
  project_type_code text references public.project_types(code),
  works_nature      text,
  usage             text,
  floors            int check (floors >= 0),
  land_area_m2      numeric(12,2),
  built_area_m2     numeric(12,2),
  height_m          numeric(6,2),
  description       text,
  budget_estimate   numeric(14,2),
  budget_currency   text default 'HTG',
  planned_start     date,
  duration_months   int,
  created_by        uuid not null references public.profiles(id),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

create table public.project_members (
  id               uuid primary key default gen_random_uuid(),
  project_id       uuid not null references public.projects(id) on delete cascade,
  user_id          uuid references public.profiles(id),
  invited_email    text,
  role             text not null check (role in ('owner','co_owner','representative','architect','engineer','contractor','consultant')),
  responsibilities text,
  status           text not null default 'invited' check (status in ('invited','active','declined','removed')),
  invited_by       uuid references public.profiles(id),
  invited_at       timestamptz not null default now(),
  responded_at     timestamptz,
  check (user_id is not null or invited_email is not null)
);
create index project_members_user_idx on public.project_members (user_id, status);
create index project_members_email_idx on public.project_members (lower(invited_email)) where user_id is null;

create sequence public.application_seq;
create sequence public.correspondence_seq;

create table public.applications (
  id                 uuid primary key default gen_random_uuid(),
  project_id         uuid not null references public.projects(id) on delete cascade,
  municipality_id    uuid not null references public.municipalities(id),
  reference          text unique,
  status             text not null default 'draft' check (status in (
    'draft','submitted','received','under_verification','incomplete','documents_requested',
    'waiting_owner','waiting_architect','waiting_contractor','technical_analysis',
    'forwarded_to_ministry','waiting_institutional_opinion','inspection_to_schedule',
    'inspection_done','waiting_decision','approved_by_authority','refused_by_authority','archived')),
  applicant_capacity text,
  submitted_by       uuid references public.profiles(id),
  submitted_at       timestamptz,
  response_due_at    timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  check (status = 'draft' or reference is not null)
);
create index applications_muni_status_idx on public.applications (municipality_id, status);
create index applications_project_idx on public.applications (project_id);

create table public.application_assignments (
  id                uuid primary key default gen_random_uuid(),
  application_id    uuid not null references public.applications(id) on delete cascade,
  organization_id   uuid not null references public.organizations(id),
  assignee_id       uuid references public.profiles(id),
  purpose           text not null check (purpose in ('instruction','technical_review','inspection','decision','information')),
  shared_categories text[],
  comment           text,
  assigned_by       uuid not null references public.profiles(id),
  assigned_at       timestamptz not null default now(),
  due_at            timestamptz,
  closed_at         timestamptz
);
create index assignments_org_idx on public.application_assignments (organization_id) where closed_at is null;
create index assignments_app_idx on public.application_assignments (application_id);

create table public.form_submissions (
  id             uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.applications(id) on delete cascade,
  form_code      text not null,
  data           jsonb not null default '{}',
  is_complete    boolean not null default false,
  version        int not null default 1,
  updated_by     uuid references public.profiles(id),
  updated_at     timestamptz not null default now(),
  unique (application_id, form_code)
);

-- ---------------------------------------------------------------- documents
create table public.documents (
  id              uuid primary key default gen_random_uuid(),
  project_id      uuid not null references public.projects(id) on delete cascade,
  application_id  uuid references public.applications(id) on delete cascade,
  category_code   text not null references public.document_categories(code),
  title           text not null,
  current_version int not null default 1,
  uploaded_by     uuid not null references public.profiles(id),
  uploader_org_id uuid references public.organizations(id),
  created_at      timestamptz not null default now(),
  deleted_at      timestamptz
);
create index documents_app_idx on public.documents (application_id) where deleted_at is null;

create table public.document_versions (
  id            uuid primary key default gen_random_uuid(),
  document_id   uuid not null references public.documents(id) on delete cascade,
  version_no    int not null,
  storage_path  text unique not null,
  original_name text not null,
  mime_type     text not null,
  size_bytes    bigint not null check (size_bytes > 0),
  scan_status   text not null default 'pending' check (scan_status in ('pending','clean','infected','error')),
  comment       text,
  uploaded_by   uuid not null references public.profiles(id),
  uploaded_at   timestamptz not null default now(),
  unique (document_id, version_no)
);

-- ---------------------------------------------------------------- workflow
create table public.workflow_transitions (
  id                uuid primary key default gen_random_uuid(),
  municipality_id   uuid references public.municipalities(id),
  from_status       text not null,
  to_status         text not null,
  permission_code   text not null references public.permissions(code),
  comment_required  boolean not null default false,
  document_required boolean not null default false,
  via_rpc           boolean not null default false,  -- action dédiée (soumission, décision…)
  label_fr          text not null,
  label_ht          text not null,
  unique nulls not distinct (municipality_id, from_status, to_status)
);

create table public.status_history (
  id             bigserial primary key,
  application_id uuid not null references public.applications(id) on delete cascade,
  from_status    text,
  to_status      text not null,
  changed_by     uuid not null references public.profiles(id),
  acting_org_id  uuid references public.organizations(id),
  comment        text,
  document_ids   uuid[] not null default '{}',
  changed_at     timestamptz not null default now()
);
create index status_history_app_idx on public.status_history (application_id, changed_at);

create table public.technical_reviews (
  id                 uuid primary key default gen_random_uuid(),
  application_id     uuid not null references public.applications(id) on delete cascade,
  organization_id    uuid not null references public.organizations(id),
  author_id          uuid not null references public.profiles(id),
  opinion            text check (opinion in ('favorable','favorable_with_conditions','unfavorable','not_competent')),
  summary            text,
  conditions         text,
  report_document_id uuid references public.documents(id),
  signed_by          uuid references public.profiles(id),
  signed_at          timestamptz,
  created_at         timestamptz not null default now(),
  check (signed_at is null or (opinion is not null and signed_by is not null))
);

create table public.inspections (
  id                 uuid primary key default gen_random_uuid(),
  application_id     uuid not null references public.applications(id) on delete cascade,
  organization_id    uuid not null references public.organizations(id),
  inspector_id       uuid references public.profiles(id),
  scheduled_at       timestamptz,
  done_at            timestamptz,
  findings           text,
  report_document_id uuid references public.documents(id),
  status             text not null default 'scheduled' check (status in ('scheduled','done','cancelled')),
  created_at         timestamptz not null default now()
);

create table public.decisions (
  id                 uuid primary key default gen_random_uuid(),
  application_id     uuid unique not null references public.applications(id) on delete cascade,
  organization_id    uuid not null references public.organizations(id),
  outcome            text not null check (outcome in ('approved','refused')),
  reasons            text not null check (length(trim(reasons)) > 0),
  conditions         text,
  official_number    text,
  signed_document_id uuid not null references public.documents(id),
  signatory_id       uuid not null references public.signatories(id),
  decided_at         date not null,
  recorded_by        uuid not null references public.profiles(id),
  recorded_at        timestamptz not null default now()
);

-- ---------------------------------------------------------------- correspondances
create table public.correspondence_templates (
  id                    uuid primary key default gen_random_uuid(),
  code                  text not null,
  organization_id       uuid references public.organizations(id),
  kind                  text not null check (kind in ('private','institutional','official')),
  lang                  text not null default 'fr' check (lang in ('fr','ht')),
  title                 text not null,
  subject               text not null,
  body                  text not null,
  requires_response     boolean not null default false,
  default_response_days int,
  is_active             boolean not null default true,
  unique nulls not distinct (code, organization_id, lang)
);

create table public.correspondences (
  id                uuid primary key default gen_random_uuid(),
  reference         text unique not null,
  application_id    uuid references public.applications(id) on delete cascade,
  project_id        uuid references public.projects(id) on delete cascade,
  thread_id         uuid references public.correspondences(id),
  in_reply_to_id    uuid references public.correspondences(id),
  forwarded_from_id uuid references public.correspondences(id),
  template_code     text,
  kind              text not null check (kind in ('private','institutional','official')),
  sender_id         uuid not null references public.profiles(id),
  sender_org_id     uuid references public.organizations(id),
  signatory_id      uuid references public.signatories(id),
  subject           text not null,
  body              text not null,
  action_required   boolean not null default false,
  response_due_at   timestamptz,
  status            text not null default 'sent' check (status in ('pending_signature','sent')),
  sent_at           timestamptz,
  created_at        timestamptz not null default now(),
  check (kind = 'private' or sender_org_id is not null),
  check (kind <> 'official' or status <> 'sent' or signatory_id is not null),
  check (kind <> 'private' or sender_org_id is null)
);
create index correspondences_app_idx on public.correspondences (application_id, created_at);
create index correspondences_thread_idx on public.correspondences (thread_id);

create table public.correspondence_recipients (
  id                uuid primary key default gen_random_uuid(),
  correspondence_id uuid not null references public.correspondences(id) on delete cascade,
  recipient_user_id uuid references public.profiles(id),
  recipient_org_id  uuid references public.organizations(id),
  type              text not null default 'to' check (type in ('to','cc')),
  delivered_at      timestamptz,
  first_read_at     timestamptz,
  read_by           uuid references public.profiles(id),
  acknowledged_at   timestamptz,
  responded_at      timestamptz,
  check (recipient_user_id is not null or recipient_org_id is not null)
);
create index corr_rcpt_user_idx on public.correspondence_recipients (recipient_user_id);
create index corr_rcpt_org_idx on public.correspondence_recipients (recipient_org_id);
create index corr_rcpt_corr_idx on public.correspondence_recipients (correspondence_id);

create table public.correspondence_attachments (
  correspondence_id uuid not null references public.correspondences(id) on delete cascade,
  document_id       uuid not null references public.documents(id),
  primary key (correspondence_id, document_id)
);

create table public.correspondence_reads (
  id                bigserial primary key,
  correspondence_id uuid not null references public.correspondences(id) on delete cascade,
  user_id           uuid not null references public.profiles(id),
  read_at           timestamptz not null default now()
);

-- ---------------------------------------------------------------- traçabilité
create table public.signatures (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null references public.profiles(id),
  signatory_id   uuid references public.signatories(id),
  subject_type   text not null check (subject_type in ('application_declaration','correspondence','review','decision')),
  subject_id     uuid not null,
  method         text not null default 'consent_checkbox',
  statement      text not null,
  content_sha256 text not null,
  signed_at      timestamptz not null default now()
);

create table public.notifications (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null references public.profiles(id) on delete cascade,
  type           text not null,
  title          text not null,
  body           text,
  link           text,
  application_id uuid references public.applications(id) on delete cascade,
  read_at        timestamptz,
  created_at     timestamptz not null default now()
);
create index notifications_user_idx on public.notifications (user_id, created_at desc);

create table public.audit_logs (
  id             bigserial primary key,
  occurred_at    timestamptz not null default now(),
  actor_id       uuid,
  action         text not null,
  entity_type    text not null,
  entity_id      text,
  application_id uuid,
  details        jsonb not null default '{}'
);
create index audit_logs_app_idx on public.audit_logs (application_id, occurred_at desc);
create index audit_logs_actor_idx on public.audit_logs (actor_id, occurred_at desc);

-- Tables d'historique : insertion seule
create function public.forbid_mutation() returns trigger language plpgsql as $$
begin
  raise exception 'Table % : modification interdite (insertion seule)', tg_table_name;
end $$;
create trigger audit_logs_immutable before update or delete on public.audit_logs
  for each row execute function public.forbid_mutation();
create trigger status_history_immutable before update on public.status_history
  for each row execute function public.forbid_mutation();
create trigger signatures_immutable before update or delete on public.signatures
  for each row execute function public.forbid_mutation();
create trigger correspondence_reads_immutable before update on public.correspondence_reads
  for each row execute function public.forbid_mutation();
