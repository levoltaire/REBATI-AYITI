-- BATI-HAÏTI — installation complète en une fois (concaténation des migrations 1 à 4)
-- À coller dans Supabase > SQL Editor > New query, puis Run.

-- >>> supabase/migrations/20261219000001_schema.sql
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

-- >>> supabase/migrations/20261219000002_security.sql
-- =====================================================================
-- BATI-HAÏTI — Migration 2 : fonctions d'autorisation et Row-Level Security
-- =====================================================================

-- ---------------------------------------------------------------- utilitaires d'accès
create or replace function public.is_platform_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from user_roles
    where user_id = auth.uid() and role_code = 'platform_admin' and revoked_at is null);
$$;

-- Permission dans une organisation donnée (org null = rôle personnel, sans organisation)
create or replace function public.has_perm(p text, org uuid default null) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from user_roles ur
    join role_permissions rp on rp.role_code = ur.role_code
    where ur.user_id = auth.uid() and ur.revoked_at is null and rp.permission_code = p
      and ur.organization_id is not distinct from org);
$$;

create or replace function public.my_org_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select distinct organization_id from user_roles
  where user_id = auth.uid() and revoked_at is null and organization_id is not null;
$$;

create or replace function public.mairie_of(muni uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select id from organizations where type = 'municipality' and municipality_id = muni;
$$;

create or replace function public.member_roles(pid uuid) returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(role), '{}') from project_members
  where project_id = pid and user_id = auth.uid() and status = 'active';
$$;

create or replace function public.is_project_member(pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from project_members
    where project_id = pid and user_id = auth.uid() and status = 'active');
$$;

-- Organisations publiques ayant accès à un dossier (mairie après dépôt + institutions saisies)
create or replace function public.application_orgs(aid uuid) returns setof uuid
language sql stable security definer set search_path = public as $$
  select mairie_of(a.municipality_id) from applications a where a.id = aid and a.status <> 'draft'
  union
  select aa.organization_id from application_assignments aa where aa.application_id = aid;
$$;

create or replace function public.is_agent_for(aid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from application_orgs(aid) o where o in (select my_org_ids()));
$$;

create or replace function public.can_access_application(aid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from applications a where a.id = aid and is_project_member(a.project_id))
      or is_agent_for(aid);
$$;

create or replace function public.can_access_project(pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_project_member(pid)
      or exists (select 1 from applications a where a.project_id = pid and is_agent_for(a.id));
$$;

-- Le constructeur ne voit pas les pièces confidentielles du propriétaire ; une institution
-- saisie ne voit que les catégories partagées par la mairie.
create or replace function public.can_read_document(did uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare d record; conf text; roles text[]; muni_org uuid;
begin
  select doc.*, dc.confidentiality into d
    from documents doc join document_categories dc on dc.code = doc.category_code
    where doc.id = did and doc.deleted_at is null;
  if not found then return false; end if;
  conf := d.confidentiality;
  roles := member_roles(d.project_id);
  if array_length(roles, 1) is not null then
    if conf = 'confidential_owner' then
      return roles && array['owner','co_owner','representative','architect','engineer'] or d.uploaded_by = auth.uid();
    elsif conf = 'institution_only' then
      return d.uploaded_by = auth.uid();
    end if;
    return true;
  end if;
  if d.application_id is null then return false; end if;
  select mairie_of(a.municipality_id) into muni_org from applications a where a.id = d.application_id and a.status <> 'draft';
  if muni_org is not null and muni_org in (select my_org_ids()) then return true; end if;
  return exists (select 1 from application_assignments aa
    where aa.application_id = d.application_id and aa.organization_id in (select my_org_ids())
      and (d.uploader_org_id = aa.organization_id
           or (conf <> 'confidential_owner' and (aa.shared_categories is null or d.category_code = any (aa.shared_categories)))));
end $$;

create or replace function public.can_see_correspondence(cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from correspondences c where c.id = cid and (
      c.sender_id = auth.uid()
      or (c.sender_org_id is not null and c.sender_org_id in (select my_org_ids()))))
  or exists (select 1 from correspondence_recipients r join correspondences c on c.id = r.correspondence_id
    where r.correspondence_id = cid and c.status = 'sent' and (
      r.recipient_user_id = auth.uid() or r.recipient_org_id in (select my_org_ids())));
$$;

-- Signataire valide de l'organisation
create or replace function public.my_signatory(org uuid, tpl text default null, for_decision boolean default false)
returns uuid language sql stable security definer set search_path = public as $$
  select id from signatories
  where organization_id = org and user_id = auth.uid()
    and valid_from <= current_date and (valid_to is null or valid_to >= current_date)
    and (tpl is null or '*' = any (template_codes) or tpl = any (template_codes))
    and (not for_decision or can_issue_decisions)
  order by valid_from desc limit 1;
$$;

-- Noms affichables (sans coordonnées) des personnes avec qui on est en relation
create or replace function public.display_names(ids uuid[])
returns table (id uuid, full_name text, account_type text)
language sql stable security definer set search_path = public as $$
  select p.id, trim(p.first_name || ' ' || p.last_name), p.account_type
  from profiles p where p.id = any (ids) and auth.uid() is not null;
$$;

-- ---------------------------------------------------------------- RLS
alter table public.departments enable row level security;
alter table public.municipalities enable row level security;
alter table public.organizations enable row level security;
alter table public.institutions enable row level security;
alter table public.profiles enable row level security;
alter table public.roles enable row level security;
alter table public.permissions enable row level security;
alter table public.role_permissions enable row level security;
alter table public.user_roles enable row level security;
alter table public.professionals enable row level security;
alter table public.signatories enable row level security;
alter table public.project_types enable row level security;
alter table public.document_categories enable row level security;
alter table public.regulations enable row level security;
alter table public.requirements enable row level security;
alter table public.forms enable row level security;
alter table public.form_fields enable row level security;
alter table public.parcels enable row level security;
alter table public.projects enable row level security;
alter table public.project_members enable row level security;
alter table public.applications enable row level security;
alter table public.application_assignments enable row level security;
alter table public.form_submissions enable row level security;
alter table public.documents enable row level security;
alter table public.document_versions enable row level security;
alter table public.workflow_transitions enable row level security;
alter table public.status_history enable row level security;
alter table public.technical_reviews enable row level security;
alter table public.inspections enable row level security;
alter table public.decisions enable row level security;
alter table public.correspondence_templates enable row level security;
alter table public.correspondences enable row level security;
alter table public.correspondence_recipients enable row level security;
alter table public.correspondence_attachments enable row level security;
alter table public.correspondence_reads enable row level security;
alter table public.signatures enable row level security;
alter table public.notifications enable row level security;
alter table public.audit_logs enable row level security;

-- Référentiels : lecture publique (page d'accueil) ou authentifiée ; écriture admin
create policy read_all on public.departments for select using (true);
create policy read_all on public.municipalities for select using (true);
create policy read_all on public.project_types for select using (true);
create policy read_auth on public.organizations for select to authenticated using (true);
create policy read_auth on public.institutions for select to authenticated using (true);
create policy read_auth on public.roles for select to authenticated using (true);
create policy read_auth on public.permissions for select to authenticated using (true);
create policy read_auth on public.role_permissions for select to authenticated using (true);
create policy read_auth on public.document_categories for select to authenticated using (true);
create policy read_auth on public.regulations for select to authenticated using (true);
create policy read_auth on public.requirements for select to authenticated using (status = 'published' or is_platform_admin());
create policy read_auth on public.forms for select to authenticated using (status = 'published' or is_platform_admin());
create policy read_auth on public.form_fields for select to authenticated using (true);
create policy read_auth on public.workflow_transitions for select to authenticated using (true);
create policy read_auth on public.correspondence_templates for select to authenticated using (true);

do $$
declare t text;
begin
  foreach t in array array['departments','municipalities','organizations','institutions','roles',
    'permissions','role_permissions','project_types','document_categories','regulations',
    'requirements','forms','form_fields','workflow_transitions','correspondence_templates','signatories']
  loop
    execute format('create policy admin_write on public.%I for all to authenticated
      using (public.is_platform_admin()) with check (public.is_platform_admin())', t);
  end loop;
end $$;

-- Profils : soi-même, administrateur, co-membres d'un projet
create policy profiles_select on public.profiles for select to authenticated using (
  id = auth.uid() or is_platform_admin()
  or exists (select 1 from project_members a join project_members b on a.project_id = b.project_id
             where a.user_id = auth.uid() and a.status = 'active' and b.user_id = profiles.id));
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- Rôles des utilisateurs : les siens, ceux de ses collègues, ou admin. Écriture par fonctions admin.
create policy user_roles_select on public.user_roles for select to authenticated using (
  user_id = auth.uid() or is_platform_admin() or organization_id in (select my_org_ids()));

-- Professionnels
create policy professionals_select on public.professionals for select to authenticated using (
  user_id = auth.uid() or is_platform_admin()
  or exists (select 1 from project_members a join project_members b on a.project_id = b.project_id
             where a.user_id = auth.uid() and a.status = 'active' and b.user_id = professionals.user_id));
create policy professionals_insert on public.professionals for insert to authenticated
  with check (user_id = auth.uid() and verification_status = 'pending');
create policy professionals_update on public.professionals for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy signatories_select on public.signatories for select to authenticated using (
  user_id = auth.uid() or organization_id in (select my_org_ids()) or is_platform_admin());

-- Projets, parcelles, membres
create policy projects_select on public.projects for select to authenticated using (can_access_project(id));
create policy parcels_select on public.parcels for select to authenticated using (
  created_by = auth.uid() or exists (select 1 from projects p where p.parcel_id = parcels.id and can_access_project(p.id)));
create policy members_select on public.project_members for select to authenticated using (
  user_id = auth.uid() or can_access_project(project_id));

-- Dossiers et éléments liés
create policy applications_select on public.applications for select to authenticated using (can_access_application(id));
create policy assignments_select on public.application_assignments for select to authenticated using (
  is_agent_for(application_id) or (is_project_member((select project_id from applications where id = application_id))));
create policy submissions_select on public.form_submissions for select to authenticated using (can_access_application(application_id));
create policy history_select on public.status_history for select to authenticated using (can_access_application(application_id));
create policy reviews_select on public.technical_reviews for select to authenticated using (
  organization_id in (select my_org_ids())
  or (signed_at is not null and can_access_application(application_id)));
create policy inspections_select on public.inspections for select to authenticated using (can_access_application(application_id));
create policy decisions_select on public.decisions for select to authenticated using (can_access_application(application_id));

create policy documents_select on public.documents for select to authenticated using (can_read_document(id));
create policy doc_versions_select on public.document_versions for select to authenticated using (can_read_document(document_id));

-- Correspondances
create policy corr_select on public.correspondences for select to authenticated using (can_see_correspondence(id));
create policy corr_rcpt_select on public.correspondence_recipients for select to authenticated using (can_see_correspondence(correspondence_id));
create policy corr_att_select on public.correspondence_attachments for select to authenticated using (can_see_correspondence(correspondence_id));
create policy corr_reads_select on public.correspondence_reads for select to authenticated using (
  exists (select 1 from correspondences c where c.id = correspondence_id
          and (c.sender_id = auth.uid() or c.sender_org_id in (select my_org_ids()))));

-- Notifications, signatures, audit
create policy notif_select on public.notifications for select to authenticated using (user_id = auth.uid());
create policy notif_update on public.notifications for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy signatures_select on public.signatures for select to authenticated using (user_id = auth.uid() or is_platform_admin());
create policy audit_select on public.audit_logs for select to authenticated using (is_platform_admin());

-- Un utilisateur ne peut modifier que ses champs « métier » : la vérification d'un professionnel
-- reste réservée à l'administrateur.
create or replace function public.protect_professional() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not is_platform_admin() then
    new.verification_status := old.verification_status;
    new.verified_by := old.verified_by;
    new.verified_at := old.verified_at;
    new.user_id := old.user_id;
  end if;
  return new;
end $$;
create trigger professionals_protect before update on public.professionals
  for each row execute function public.protect_professional();

create or replace function public.protect_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not is_platform_admin() then
    new.account_type := old.account_type;   -- le type de compte ne change pas seul
    new.id := old.id;
  end if;
  return new;
end $$;
create trigger profiles_protect before update on public.profiles
  for each row execute function public.protect_profile();

-- ---------------------------------------------------------------- stockage (Supabase Storage)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('documents', 'documents', false, 52428800,
        array['application/pdf','image/jpeg','image/png','image/webp',
              'application/acad','image/vnd.dwg','application/dxf','image/vnd.dxf','application/octet-stream'])
on conflict (id) do nothing;

create or replace function public.try_uuid(t text) returns uuid
language plpgsql immutable as $$
begin return t::uuid; exception when others then return null; end $$;

-- Chemin imposé : <project_id>/<uuid>-<nom de fichier>
create policy documents_upload on storage.objects for insert to authenticated with check (
  bucket_id = 'documents' and public.can_access_project(public.try_uuid((storage.foldername(name))[1])));
create policy documents_read on storage.objects for select to authenticated using (
  bucket_id = 'documents' and (owner = auth.uid() or exists (
    select 1 from public.document_versions v
    where v.storage_path = storage.objects.name and public.can_read_document(v.document_id))));

-- >>> supabase/migrations/20261219000003_functions.sql
-- =====================================================================
-- BATI-HAÏTI — Migration 3 : fonctions métier (appelées par l'API RPC)
-- Toutes les écritures sensibles passent ici : chaque fonction vérifie
-- l'identité (auth.uid()), la permission, le périmètre et l'état du dossier.
-- =====================================================================

create table public.status_labels (
  status    text primary key,
  position  int not null,
  label_fr  text not null,
  label_ht  text not null,
  public_fr text not null,
  public_ht text not null
);
alter table public.status_labels enable row level security;
create policy read_all on public.status_labels for select using (true);

-- ---------------------------------------------------------------- utilitaires internes
create or replace function public.try_numeric(t text) returns numeric
language plpgsql immutable as $$
begin return nullif(trim(t), '')::numeric; exception when others then return null; end $$;

create or replace function public.try_date(t text) returns date
language plpgsql immutable as $$
begin return nullif(trim(t), '')::date; exception when others then return null; end $$;

create or replace function public._audit(p_action text, p_entity text, p_id text, p_app uuid, p_details jsonb default '{}')
returns void language sql security definer set search_path = public as $$
  insert into audit_logs (actor_id, action, entity_type, entity_id, application_id, details)
  values (auth.uid(), p_action, p_entity, p_id, p_app, coalesce(p_details, '{}'));
$$;

create or replace function public._notify(p_user uuid, p_type text, p_title text, p_body text, p_link text, p_app uuid)
returns void language sql security definer set search_path = public as $$
  insert into notifications (user_id, type, title, body, link, application_id)
  select p_user, p_type, p_title, p_body, p_link, p_app
  where p_user is not null and p_user is distinct from auth.uid();
$$;

create or replace function public._notify_members(p_app uuid, p_type text, p_title text, p_body text)
returns void language sql security definer set search_path = public as $$
  insert into notifications (user_id, type, title, body, link, application_id)
  select distinct pm.user_id, p_type, p_title, p_body, '#/dossier/' || p_app, p_app
  from applications a join project_members pm on pm.project_id = a.project_id
  where a.id = p_app and pm.status = 'active' and pm.user_id is distinct from auth.uid();
$$;

create or replace function public._notify_org(p_org uuid, p_perm text, p_type text, p_title text, p_body text, p_app uuid)
returns void language sql security definer set search_path = public as $$
  insert into notifications (user_id, type, title, body, link, application_id)
  select distinct ur.user_id, p_type, p_title, p_body,
         case when p_app is null then '#/correspondances' else '#/dossier/' || p_app end, p_app
  from user_roles ur join role_permissions rp on rp.role_code = ur.role_code
  where ur.organization_id = p_org and ur.revoked_at is null
    and (p_perm is null or rp.permission_code = p_perm)
    and ur.user_id is distinct from auth.uid();
$$;

create or replace function public._status_label(s text) returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select public_fr from status_labels where status = s), s);
$$;

create or replace function public._set_status(p_app uuid, p_to text, p_comment text, p_docs uuid[], p_org uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_from text;
begin
  select status into v_from from applications where id = p_app for update;
  update applications set status = p_to, updated_at = now() where id = p_app;
  insert into status_history (application_id, from_status, to_status, changed_by, acting_org_id, comment, document_ids)
  values (p_app, v_from, p_to, auth.uid(), p_org, nullif(trim(p_comment), ''), coalesce(p_docs, '{}'));
  perform _notify_members(p_app, 'status_changed', 'Statut du dossier : ' || _status_label(p_to), p_comment);
  perform _audit('status.change', 'application', p_app::text, p_app,
                 jsonb_build_object('from', v_from, 'to', p_to, 'org', p_org));
end $$;

create or replace function public._render(p_text text, p_vars jsonb) returns text
language plpgsql immutable as $$
declare k text; v text; r text := p_text;
begin
  for k, v in select key, value from jsonb_each_text(coalesce(p_vars, '{}')) loop
    r := replace(r, '{{' || k || '}}', coalesce(v, ''));
  end loop;
  return r;
end $$;

create or replace function public._insert_correspondence(
  p_app uuid, p_project uuid, p_kind text, p_sender_org uuid, p_signatory uuid,
  p_subject text, p_body text, p_to_users uuid[], p_cc_users uuid[], p_to_orgs uuid[],
  p_template text, p_action boolean, p_due timestamptz, p_status text,
  p_thread uuid, p_reply uuid, p_fwd uuid, p_attachments uuid[])
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid := gen_random_uuid(); v_ref text; v_prefix text; v_sent boolean := p_status = 'sent';
        u uuid; o uuid;
begin
  select coalesce(ref_prefix, 'BH-COR') into v_prefix from organizations where id = p_sender_org;
  v_ref := coalesce(v_prefix, 'BH-COR') || '-' || to_char(now(), 'YYYY') || '-'
           || lpad(nextval('correspondence_seq')::text, 6, '0');
  insert into correspondences (id, reference, application_id, project_id, thread_id, in_reply_to_id,
    forwarded_from_id, template_code, kind, sender_id, sender_org_id, signatory_id, subject, body,
    action_required, response_due_at, status, sent_at)
  values (v_id, v_ref, p_app, p_project, coalesce(p_thread, v_id), p_reply, p_fwd, p_template, p_kind,
    auth.uid(), p_sender_org, p_signatory, trim(p_subject), p_body, coalesce(p_action, false), p_due,
    p_status, case when v_sent then now() end);

  insert into correspondence_recipients (correspondence_id, recipient_user_id, type, delivered_at)
    select v_id, x, 'to', case when v_sent then now() end from unnest(coalesce(p_to_users, '{}')) x;
  insert into correspondence_recipients (correspondence_id, recipient_user_id, type, delivered_at)
    select v_id, x, 'cc', case when v_sent then now() end from unnest(coalesce(p_cc_users, '{}')) x;
  insert into correspondence_recipients (correspondence_id, recipient_org_id, type, delivered_at)
    select v_id, x, 'to', case when v_sent then now() end from unnest(coalesce(p_to_orgs, '{}')) x;
  insert into correspondence_attachments (correspondence_id, document_id)
    select distinct v_id, x from unnest(coalesce(p_attachments, '{}')) x;

  if v_sent then
    foreach u in array coalesce(p_to_users, '{}') || coalesce(p_cc_users, '{}') loop
      perform _notify(u, 'correspondence', 'Nouvelle correspondance : ' || trim(p_subject), v_ref, '#/correspondance/' || v_id, p_app);
    end loop;
    foreach o in array coalesce(p_to_orgs, '{}') loop
      perform _notify_org(o, null, 'correspondence', 'Nouvelle correspondance : ' || trim(p_subject), v_ref, p_app);
    end loop;
  elsif p_sender_org is not null then
    insert into notifications (user_id, type, title, body, link, application_id)
      select s.user_id, 'to_sign', 'Correspondance à signer : ' || trim(p_subject), v_ref, '#/correspondance/' || v_id, p_app
      from signatories s where s.organization_id = p_sender_org and s.user_id is distinct from auth.uid()
        and s.valid_from <= current_date and (s.valid_to is null or s.valid_to >= current_date);
  end if;
  perform _audit('correspondence.create', 'correspondence', v_id::text, p_app,
                 jsonb_build_object('reference', v_ref, 'kind', p_kind, 'status', p_status));
  return v_id;
end $$;

-- ---------------------------------------------------------------- inscription
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  m jsonb := coalesce(new.raw_user_meta_data, '{}');
  v_type text := coalesce(m->>'account_type', 'owner');
begin
  if v_type not in ('owner','architect','engineer','contractor','public_agent') then v_type := 'owner'; end if;
  insert into profiles (id, email, phone, first_name, last_name, account_type, preferred_lang)
  values (new.id, lower(new.email), m->>'phone', coalesce(m->>'first_name', ''), coalesce(m->>'last_name', ''),
          v_type, case when m->>'lang' in ('fr','ht') then m->>'lang' else 'fr' end);
  -- Les agents publics n'ont aucun droit tant que l'administrateur ne les a pas habilités.
  if v_type <> 'public_agent' then
    insert into user_roles (user_id, role_code) values (new.id, v_type);
  end if;
  if v_type in ('architect','engineer','contractor') then
    insert into professionals (user_id, profession, company_name) values (new.id, v_type, m->>'company_name');
  end if;
  update project_members set user_id = new.id
   where user_id is null and lower(invited_email) = lower(new.email);
  insert into notifications (user_id, type, title, link)
    select new.id, 'invitation', 'Vous avez été invité(e) à participer à un projet', '#/tableau-de-bord'
    where exists (select 1 from project_members where user_id = new.id and status = 'invited');
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------- contexte de l'utilisateur
create or replace function public.my_context() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'profile', to_jsonb(p),
    'roles', coalesce((select jsonb_agg(jsonb_build_object(
        'id', ur.id, 'role_code', ur.role_code, 'role_fr', r.name_fr, 'role_ht', r.name_ht,
        'organization_id', ur.organization_id, 'org_name', o.name, 'org_type', o.type,
        'municipality_id', o.municipality_id, 'job_title', ur.job_title))
      from user_roles ur join roles r on r.code = ur.role_code
      left join organizations o on o.id = ur.organization_id
      where ur.user_id = auth.uid() and ur.revoked_at is null), '[]'),
    'permissions', coalesce((select jsonb_agg(distinct rp.permission_code)
      from user_roles ur join role_permissions rp on rp.role_code = ur.role_code
      where ur.user_id = auth.uid() and ur.revoked_at is null), '[]'),
    'signatory_orgs', coalesce((select jsonb_agg(jsonb_build_object('organization_id', organization_id,
        'title', title, 'can_issue_decisions', can_issue_decisions))
      from signatories where user_id = auth.uid() and valid_from <= current_date
        and (valid_to is null or valid_to >= current_date)), '[]'),
    'professional', (select to_jsonb(pr) from professionals pr where pr.user_id = auth.uid()),
    'admin_exists', exists (select 1 from user_roles where role_code = 'platform_admin' and revoked_at is null))
  from profiles p where p.id = auth.uid();
$$;

-- ---------------------------------------------------------------- projets
create or replace function public.create_project(p jsonb) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare v_uid uuid := auth.uid(); v_muni uuid := try_uuid(p->>'municipality_id');
        v_parcel uuid; v_proj uuid; v_app uuid; v_role text;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  if not has_perm('project.create') then raise exception 'Votre profil ne permet pas de créer un projet'; end if;
  if not exists (select 1 from municipalities where id = v_muni and is_active) then
    raise exception 'Cette commune n''est pas encore ouverte sur BATI-HAÏTI';
  end if;
  if coalesce(trim(p->>'name'), '') = '' then raise exception 'Le nom du projet est obligatoire'; end if;

  insert into parcels (municipality_id, created_by) values (v_muni, v_uid) returning id into v_parcel;
  insert into projects (name, parcel_id, project_type_code, created_by)
  values (trim(p->>'name'), v_parcel,
          (select code from project_types where code = p->>'project_type_code'), v_uid)
  returning id into v_proj;
  select case account_type when 'architect' then 'architect' when 'engineer' then 'engineer' else 'owner' end
    into v_role from profiles where id = v_uid;
  insert into project_members (project_id, user_id, role, status, invited_by, responded_at)
  values (v_proj, v_uid, v_role, 'active', v_uid, now());
  insert into applications (project_id, municipality_id) values (v_proj, v_muni) returning id into v_app;
  perform _audit('project.create', 'project', v_proj::text, v_app, jsonb_build_object('name', p->>'name'));
  return jsonb_build_object('project_id', v_proj, 'application_id', v_app);
end $$;

create or replace function public.invite_member(p_project uuid, p_email text, p_role text, p_responsibilities text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_email text := lower(trim(p_email)); v_user uuid; v_id uuid; v_name text;
begin
  if not (member_roles(p_project) && array['owner','co_owner','representative','architect'])
     or not has_perm('project.invite') then
    raise exception 'Seuls le propriétaire et l''architecte du projet peuvent inviter des intervenants';
  end if;
  if p_role not in ('co_owner','representative','architect','engineer','contractor','consultant') then
    raise exception 'Rôle d''intervenant invalide';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Adresse électronique invalide'; end if;
  select id into v_user from profiles where lower(email) = v_email;
  if v_user = auth.uid() then raise exception 'Vous participez déjà à ce projet'; end if;
  if exists (select 1 from project_members where project_id = p_project and role = p_role
             and status in ('invited','active')
             and (user_id = v_user or lower(invited_email) = v_email)) then
    raise exception 'Cette personne est déjà invitée avec ce rôle';
  end if;
  insert into project_members (project_id, user_id, invited_email, role, responsibilities, invited_by)
  values (p_project, v_user, v_email, p_role, p_responsibilities, auth.uid()) returning id into v_id;
  select name into v_name from projects where id = p_project;
  perform _notify(v_user, 'invitation', 'Invitation au projet « ' || v_name || ' »', null, '#/tableau-de-bord', null);
  perform _audit('member.invite', 'project', p_project::text, null, jsonb_build_object('email', v_email, 'role', p_role));
  return v_id;
end $$;

create or replace function public.respond_invitation(p_member uuid, p_accept boolean)
returns void language plpgsql security definer set search_path = public as $$
declare m record; v_type text;
begin
  select * into m from project_members where id = p_member and user_id = auth.uid() and status = 'invited';
  if not found then raise exception 'Invitation introuvable'; end if;
  select account_type into v_type from profiles where id = auth.uid();
  if p_accept and m.role in ('architect','engineer','contractor') and v_type <> m.role then
    raise exception 'Ce rôle nécessite un compte professionnel de type « % »', m.role;
  end if;
  update project_members set status = case when p_accept then 'active' else 'declined' end, responded_at = now()
   where id = p_member;
  perform _notify(m.invited_by, 'invitation_answer',
    case when p_accept then 'Invitation acceptée' else 'Invitation refusée' end, null,
    '#/projet/' || m.project_id, null);
  perform _audit('member.respond', 'project', m.project_id::text, null, jsonb_build_object('accept', p_accept));
end $$;

create or replace function public.remove_member(p_member uuid)
returns void language plpgsql security definer set search_path = public as $$
declare m record;
begin
  select * into m from project_members where id = p_member;
  if not found or not (member_roles(m.project_id) && array['owner','co_owner','representative']) then
    raise exception 'Permission refusée';
  end if;
  if m.role = 'owner' then raise exception 'Le propriétaire ne peut pas être retiré'; end if;
  update project_members set status = 'removed', responded_at = now() where id = p_member;
  perform _audit('member.remove', 'project', m.project_id::text, null, jsonb_build_object('member', p_member));
end $$;

-- ---------------------------------------------------------------- formulaires
create or replace function public.applicable_forms(p_app uuid) returns setof public.forms
language sql stable security definer set search_path = public as $$
  select * from (
    select distinct on (f.code) f.* from forms f
    join applications a on a.id = p_app
    join projects pr on pr.id = a.project_id
    where f.status = 'published'
      and (f.municipality_id is null or f.municipality_id = a.municipality_id)
      and (f.project_type_code is null or f.project_type_code = pr.project_type_code)
      and can_access_application(p_app)
    order by f.code, f.municipality_id nulls last, f.project_type_code nulls last, f.version desc) x
  order by step_order;
$$;

create or replace function public.save_form(p_app uuid, p_form text, p_data jsonb, p_version int default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare a record; f record; cur record; v_missing int; v_ver int; v_lat float8; v_lng float8; v_muni uuid;
begin
  select * into a from applications where id = p_app for update;
  if not found or not is_project_member(a.project_id) then raise exception 'Dossier introuvable'; end if;
  if a.status not in ('draft','incomplete','documents_requested','waiting_owner','waiting_architect','waiting_contractor') then
    raise exception 'Le dossier n''est plus modifiable à ce stade de la procédure';
  end if;
  if not has_perm('application.edit_draft') then raise exception 'Permission refusée'; end if;
  select * into f from applicable_forms(p_app) where code = p_form;
  if not found then raise exception 'Formulaire inconnu'; end if;
  if not (member_roles(a.project_id) && f.filled_by) then
    raise exception 'Votre rôle dans le projet ne permet pas de remplir ce formulaire';
  end if;
  select * into cur from form_submissions where application_id = p_app and form_code = p_form;
  if found and p_version is not null and cur.version <> p_version then
    raise exception 'CONFLIT : ce formulaire a été modifié entre-temps par un autre intervenant (version %). Rechargez-le.', cur.version
      using errcode = '40001';
  end if;

  select count(*) into v_missing from form_fields ff
   where ff.form_id = f.id and ff.required and ff.type <> 'section_title'
     and not case when ff.type = 'checkbox' then coalesce(p_data->>ff.key, '') = 'true'
                  else coalesce(trim(p_data->>ff.key), '') not in ('', '{}', 'null') end;

  insert into form_submissions (application_id, form_code, data, is_complete, updated_by)
  values (p_app, p_form, coalesce(p_data, '{}'), v_missing = 0, auth.uid())
  on conflict (application_id, form_code) do update
    set data = excluded.data, is_complete = excluded.is_complete,
        version = form_submissions.version + 1, updated_by = excluded.updated_by, updated_at = now()
  returning version into v_ver;

  -- Synchronisation des colonnes structurées (recherche, carte, statistiques)
  if p_form = 'parcel' then
    v_lat := try_numeric(p_data->'location'->>'lat'); v_lng := try_numeric(p_data->'location'->>'lng');
    v_muni := try_uuid(p_data->>'municipality_id');
    if a.status = 'draft' and v_muni is not null and v_muni <> a.municipality_id
       and exists (select 1 from municipalities where id = v_muni and is_active) then
      update applications set municipality_id = v_muni where id = p_app;
    else
      v_muni := a.municipality_id;
    end if;
    update parcels set municipality_id = v_muni,
      communal_section = p_data->>'communal_section', locality = p_data->>'locality',
      address = p_data->>'address', cadastral_ref = p_data->>'cadastral_ref',
      area_m2 = case when try_numeric(p_data->>'area_m2') > 0 then try_numeric(p_data->>'area_m2') end,
      dimensions = p_data->>'dimensions', land_nature = p_data->>'land_nature',
      lat = case when v_lat between -90 and 90 then v_lat end,
      lng = case when v_lng between -180 and 180 then v_lng end,
      location = case when v_lat between -90 and 90 and v_lng between -180 and 180
                      then ST_SetSRID(ST_MakePoint(v_lng, v_lat), 4326) end
    where id = (select parcel_id from projects where id = a.project_id);
  elsif p_form = 'project_description' then
    update projects set
      name = coalesce(nullif(trim(p_data->>'project_name'), ''), name),
      project_type_code = coalesce((select code from project_types where code = p_data->>'project_type'), project_type_code),
      works_nature = p_data->>'works_nature', usage = p_data->>'usage',
      floors = case when try_numeric(p_data->>'floors') >= 0 then try_numeric(p_data->>'floors')::int end,
      land_area_m2 = try_numeric(p_data->>'land_area_m2'), built_area_m2 = try_numeric(p_data->>'built_area_m2'),
      height_m = try_numeric(p_data->>'height_m'), description = p_data->>'description',
      budget_estimate = try_numeric(p_data->>'budget_estimate'),
      budget_currency = coalesce(nullif(p_data->>'budget_currency', ''), 'HTG'),
      planned_start = try_date(p_data->>'planned_start'),
      duration_months = try_numeric(p_data->>'duration_months')::int,
      updated_at = now()
    where id = a.project_id;
  end if;
  perform _audit('form.save', 'form_submission', p_form, p_app, jsonb_build_object('version', v_ver));
  return jsonb_build_object('version', v_ver, 'is_complete', v_missing = 0, 'missing', v_missing);
end $$;

-- ---------------------------------------------------------------- documents
create or replace function public.missing_documents(p_app uuid)
returns table (category_code text, name_fr text, name_ht text, responsible_role text,
               is_mandatory boolean, provided boolean)
language sql stable security definer set search_path = public as $$
  select dc.code, dc.name_fr, dc.name_ht, min(r.responsible_role), bool_or(r.is_mandatory),
         exists (select 1 from documents d where d.application_id = p_app
                 and d.category_code = dc.code and d.deleted_at is null)
  from applications a
  join projects pr on pr.id = a.project_id
  join requirements r on r.status = 'published'
       and (r.municipality_id is null or r.municipality_id = a.municipality_id)
       and (r.project_type_code is null or r.project_type_code = pr.project_type_code)
  join document_categories dc on dc.code = r.document_category_code
  where a.id = p_app and can_access_application(p_app)
  group by dc.code, dc.name_fr, dc.name_ht, dc.position
  order by dc.position;
$$;

create or replace function public.register_document(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_proj uuid := try_uuid(p->>'project_id'); v_app uuid := try_uuid(p->>'application_id');
  v_doc uuid := try_uuid(p->>'document_id'); v_path text := p->>'storage_path';
  v_mime text := p->>'mime_type'; v_size bigint := (p->>'size_bytes')::bigint;
  v_cat record; v_org uuid; v_ver int;
begin
  if v_proj is null or v_path is null or position(v_proj::text || '/' in v_path) <> 1 then
    raise exception 'Chemin de fichier invalide';
  end if;
  if not exists (select 1 from storage.objects where bucket_id = 'documents' and name = v_path and owner = auth.uid()) then
    raise exception 'Fichier introuvable dans le stockage';
  end if;
  if v_app is not null and not exists (select 1 from applications where id = v_app and project_id = v_proj) then
    raise exception 'Dossier et projet incohérents';
  end if;
  if is_project_member(v_proj) and has_perm('document.upload') then
    v_org := null;
  elsif v_app is not null then
    select x into v_org from application_orgs(v_app) x
     where x in (select my_org_ids()) and has_perm('document.upload', x) limit 1;
    if v_org is null then raise exception 'Permission refusée'; end if;
  else
    raise exception 'Permission refusée';
  end if;

  select * into v_cat from document_categories where code = p->>'category_code';
  if not found then raise exception 'Catégorie de document inconnue'; end if;
  if not (v_mime = any (v_cat.allowed_mime)) then
    raise exception 'Format non accepté pour « % » (formats admis : %)', v_cat.name_fr, array_to_string(v_cat.allowed_mime, ', ');
  end if;
  if v_size is null or v_size <= 0 or v_size > v_cat.max_size_mb::bigint * 1048576 then
    raise exception 'Taille de fichier invalide (maximum % Mo)', v_cat.max_size_mb;
  end if;

  if v_doc is not null then
    if not exists (select 1 from documents where id = v_doc and project_id = v_proj) or not can_read_document(v_doc) then
      raise exception 'Document introuvable';
    end if;
    update documents set current_version = current_version + 1 where id = v_doc returning current_version into v_ver;
  else
    insert into documents (project_id, application_id, category_code, title, uploaded_by, uploader_org_id)
    values (v_proj, v_app, v_cat.code, coalesce(nullif(trim(p->>'title'), ''), p->>'original_name'), auth.uid(), v_org)
    returning id into v_doc;
    v_ver := 1;
  end if;
  insert into document_versions (document_id, version_no, storage_path, original_name, mime_type, size_bytes, comment, uploaded_by)
  values (v_doc, v_ver, v_path, coalesce(p->>'original_name', 'fichier'), v_mime, v_size, p->>'comment', auth.uid());
  perform _audit('document.upload', 'document', v_doc::text, v_app,
                 jsonb_build_object('version', v_ver, 'category', v_cat.code, 'size', v_size));
  return v_doc;
end $$;

-- Journalise la consultation puis renvoie le chemin à signer par le client
create or replace function public.open_document(p_version uuid) returns text
language plpgsql security definer set search_path = public as $$
declare v record;
begin
  select dv.*, d.application_id into v from document_versions dv join documents d on d.id = dv.document_id
   where dv.id = p_version;
  if not found or not can_read_document(v.document_id) then raise exception 'Document introuvable'; end if;
  if v.scan_status = 'infected' then raise exception 'Fichier bloqué : menace détectée'; end if;
  perform _audit('document.open', 'document', v.document_id::text, v.application_id, jsonb_build_object('version', v.version_no));
  return v.storage_path;
end $$;

-- ---------------------------------------------------------------- soumission
create or replace function public.submit_application(p_app uuid, p_capacity text, p_statement text, p_accept_terms boolean)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare a record; v_settings jsonb; v_roles text[]; v_missing text; v_ref text; v_code text; v_mairie uuid;
        v_vars jsonb; t record; v_owner_name text; v_proj_name text; v_muni_name text;
begin
  select * into a from applications where id = p_app for update;
  if not found or not is_project_member(a.project_id) then raise exception 'Dossier introuvable'; end if;
  if a.status <> 'draft' then raise exception 'Ce dossier a déjà été soumis'; end if;
  select settings, code, name into v_settings, v_code, v_muni_name from municipalities where id = a.municipality_id;
  v_roles := member_roles(a.project_id);
  if not ((v_roles && array['owner','co_owner','representative'] and has_perm('application.submit'))
          or (coalesce((v_settings->>'allow_professional_submission')::boolean, false)
              and v_roles && array['architect','engineer'])) then
    raise exception 'Seul le propriétaire ou son représentant peut soumettre la demande';
  end if;
  if p_capacity not in ('owner','representative','agent') then raise exception 'Qualité du demandeur invalide'; end if;
  if not coalesce(p_accept_terms, false) or coalesce(trim(p_statement), '') = '' then
    raise exception 'La déclaration d''exactitude et l''acceptation des conditions sont obligatoires';
  end if;
  v_mairie := mairie_of(a.municipality_id);
  if v_mairie is null then raise exception 'Aucune mairie n''est configurée pour cette commune'; end if;

  select string_agg(f.title_fr, ', ' order by f.step_order) into v_missing
    from applicable_forms(p_app) f
   where exists (select 1 from form_fields ff where ff.form_id = f.id and ff.required)
     and not exists (select 1 from form_submissions s where s.application_id = p_app
                     and s.form_code = f.code and s.is_complete);
  if v_missing is not null then raise exception 'Formulaires incomplets : %', v_missing; end if;

  select string_agg(m.name_fr, ', ') into v_missing from missing_documents(p_app) m
   where m.is_mandatory and not m.provided;
  if v_missing is not null then raise exception 'Pièces obligatoires manquantes : %', v_missing; end if;

  v_ref := 'BH-' || v_code || '-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('application_seq')::text, 6, '0');
  update applications set reference = v_ref, applicant_capacity = p_capacity,
         submitted_by = auth.uid(), submitted_at = now() where id = p_app;
  perform _set_status(p_app, 'submitted', 'Dossier soumis par le demandeur', '{}', null);

  insert into signatures (user_id, subject_type, subject_id, method, statement, content_sha256)
  values (auth.uid(), 'application_declaration', p_app, 'consent_checkbox', p_statement,
          encode(digest(v_ref || coalesce((select jsonb_agg(data order by form_code)::text
                 from form_submissions where application_id = p_app), ''), 'sha256'), 'hex'));

  select trim(first_name || ' ' || last_name) into v_owner_name from profiles where id = auth.uid();
  select name into v_proj_name from projects where id = a.project_id;
  v_vars := jsonb_build_object('reference', v_ref, 'projet', v_proj_name, 'commune', v_muni_name,
                               'demandeur', v_owner_name, 'date', to_char(now(), 'DD/MM/YYYY'));
  select * into t from correspondence_templates where code = 'permit_request' and organization_id is null and lang = 'fr';
  perform _insert_correspondence(p_app, a.project_id, 'private', null, null,
    _render(coalesce(t.subject, 'Demande de permis de construire — {{reference}}'), v_vars),
    _render(coalesce(t.body, 'Demande déposée pour le projet {{projet}}.'), v_vars),
    '{}', '{}', array[v_mairie], 'permit_request', false, null, 'sent', null, null, null, '{}');
  perform _notify_org(v_mairie, 'muni.inbox.read', 'new_application', 'Nouveau dossier ' || v_ref, v_proj_name, p_app);
  return v_ref;
end $$;

-- ---------------------------------------------------------------- workflow
create or replace function public.available_transitions(p_app uuid)
returns table (to_status text, label_fr text, label_ht text, comment_required boolean,
               document_required boolean, acting_org uuid)
language sql stable security definer set search_path = public as $$
  select t.to_status, t.label_fr, t.label_ht, t.comment_required, t.document_required, o.org
  from applications a
  cross join lateral (
    select distinct on (wt.to_status) wt.* from workflow_transitions wt
    where wt.from_status = a.status and (wt.municipality_id = a.municipality_id or wt.municipality_id is null)
    order by wt.to_status, wt.municipality_id nulls last) t
  left join lateral (
    select x as org from application_orgs(a.id) x
    where x in (select my_org_ids()) and has_perm(t.permission_code, x) limit 1) o on true
  where a.id = p_app and can_access_application(a.id) and not t.via_rpc
    and (o.org is not null
         or (t.permission_code = 'application.respond' and is_project_member(a.project_id)
             and has_perm('application.respond')));
$$;

create or replace function public.change_status(p_app uuid, p_to text, p_comment text default null, p_docs uuid[] default '{}')
returns void language plpgsql security definer set search_path = public as $$
declare t record; a record; v_days int;
begin
  select * into a from applications where id = p_app for update;
  if not found then raise exception 'Dossier introuvable'; end if;
  select * into t from available_transitions(p_app) x where x.to_status = p_to;
  if not found then raise exception 'Changement de statut non autorisé pour votre profil ou à cette étape'; end if;
  if t.comment_required and coalesce(trim(p_comment), '') = '' then raise exception 'Un commentaire explicatif est obligatoire'; end if;
  if t.document_required and coalesce(array_length(p_docs, 1), 0) = 0 then raise exception 'Un document justificatif est obligatoire'; end if;
  if exists (select x from unnest(coalesce(p_docs, '{}')) x
             except select id from documents where application_id = p_app and deleted_at is null) then
    raise exception 'Document non rattaché à ce dossier';
  end if;
  if p_to in ('documents_requested','waiting_owner','waiting_architect','waiting_contractor','incomplete') then
    select (settings->>'documents_response_days')::int into v_days from municipalities where id = a.municipality_id;
    update applications set response_due_at = case when v_days is not null then now() + make_interval(days => v_days) end
     where id = p_app;
  elsif p_to = 'under_verification' then
    update applications set response_due_at = null where id = p_app;
  end if;
  perform _set_status(p_app, p_to, p_comment, p_docs, t.acting_org);
  if t.acting_org is null then
    perform _notify_org(mairie_of(a.municipality_id), 'muni.inbox.read', 'applicant_response',
      'Réponse du demandeur — ' || a.reference, p_comment, p_app);
  end if;
end $$;

create or replace function public.assign_application(p_app uuid, p_assignee uuid, p_comment text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_org uuid; v_id uuid;
begin
  select x into v_org from application_orgs(p_app) x
   where x in (select my_org_ids()) and has_perm('application.assign', x) limit 1;
  if v_org is null then raise exception 'Permission refusée'; end if;
  if not exists (select 1 from user_roles where user_id = p_assignee and organization_id = v_org and revoked_at is null) then
    raise exception 'Cet agent n''appartient pas à votre institution';
  end if;
  update application_assignments set closed_at = now()
   where application_id = p_app and organization_id = v_org and purpose = 'instruction' and closed_at is null;
  insert into application_assignments (application_id, organization_id, assignee_id, purpose, comment, assigned_by)
  values (p_app, v_org, p_assignee, 'instruction', p_comment, auth.uid()) returning id into v_id;
  perform _notify(p_assignee, 'assignment', 'Dossier affecté', p_comment, '#/dossier/' || p_app, p_app);
  perform _audit('application.assign', 'application', p_app::text, p_app, jsonb_build_object('assignee', p_assignee));
  return v_id;
end $$;

create or replace function public.forward_to_institution(p_app uuid, p_org uuid, p_comment text,
  p_categories text[] default null, p_due_days int default null)
returns void language plpgsql security definer set search_path = public as $$
declare a record; v_mairie uuid;
begin
  select * into a from applications where id = p_app for update;
  if not found then raise exception 'Dossier introuvable'; end if;
  v_mairie := mairie_of(a.municipality_id);
  if not (v_mairie in (select my_org_ids()) and has_perm('application.forward', v_mairie)) then
    raise exception 'Permission refusée';
  end if;
  if not exists (select 1 from institutions where organization_id = p_org and is_active) then
    raise exception 'Institution non configurée ou inactive';
  end if;
  if a.status not in ('technical_analysis','forwarded_to_ministry','waiting_institutional_opinion') then
    raise exception 'Le dossier doit être en analyse technique pour être transmis';
  end if;
  if coalesce(trim(p_comment), '') = '' then raise exception 'Un commentaire de transmission est obligatoire'; end if;
  insert into application_assignments (application_id, organization_id, purpose, shared_categories, comment, assigned_by, due_at)
  values (p_app, p_org, 'technical_review', nullif(p_categories, '{}'), p_comment, auth.uid(),
          case when p_due_days > 0 then now() + make_interval(days => p_due_days) end);
  if a.status = 'technical_analysis' then
    perform _set_status(p_app, 'forwarded_to_ministry', p_comment, '{}', v_mairie);
  end if;
  perform _notify_org(p_org, 'ministry.inbox.read', 'forwarded', 'Dossier transmis : ' || a.reference, p_comment, p_app);
end $$;

-- ---------------------------------------------------------------- avis techniques
create or replace function public.save_review(p_app uuid, p_opinion text, p_summary text,
  p_conditions text default null, p_report_doc uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_org uuid; v_id uuid;
begin
  select x into v_org from application_orgs(p_app) x
   where x in (select my_org_ids()) and (has_perm('review.write', x) or has_perm('review.record', x)) limit 1;
  if v_org is null then raise exception 'Permission refusée'; end if;
  if p_opinion is not null and p_opinion not in ('favorable','favorable_with_conditions','unfavorable','not_competent') then
    raise exception 'Conclusion invalide';
  end if;
  if p_report_doc is not null and not exists (select 1 from documents where id = p_report_doc and application_id = p_app) then
    raise exception 'Rapport non rattaché au dossier';
  end if;
  select id into v_id from technical_reviews where application_id = p_app and organization_id = v_org and signed_at is null;
  if v_id is null then
    insert into technical_reviews (application_id, organization_id, author_id, opinion, summary, conditions, report_document_id)
    values (p_app, v_org, auth.uid(), p_opinion, p_summary, p_conditions, p_report_doc) returning id into v_id;
  else
    update technical_reviews set opinion = p_opinion, summary = p_summary, conditions = p_conditions,
           report_document_id = coalesce(p_report_doc, report_document_id) where id = v_id;
  end if;
  perform _audit('review.save', 'technical_review', v_id::text, p_app, '{}');
  return v_id;
end $$;

create or replace function public.sign_review(p_review uuid)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare r record; v_sig uuid; v_status text; v_mairie uuid;
begin
  select * into r from technical_reviews where id = p_review for update;
  if not found or r.signed_at is not null then raise exception 'Avis introuvable ou déjà signé'; end if;
  if not (r.organization_id in (select my_org_ids()) and has_perm('review.sign', r.organization_id)) then
    raise exception 'Permission refusée';
  end if;
  v_sig := my_signatory(r.organization_id, null);
  if v_sig is null then raise exception 'Vous n''êtes pas désigné comme signataire de votre institution'; end if;
  if r.opinion is null or coalesce(trim(r.summary), '') = '' then raise exception 'La conclusion et la synthèse sont obligatoires'; end if;
  update technical_reviews set signed_by = auth.uid(), signed_at = now() where id = p_review;
  insert into signatures (user_id, signatory_id, subject_type, subject_id, statement, content_sha256)
  values (auth.uid(), v_sig, 'review', p_review, 'Avis technique émis au nom de l''institution',
          encode(digest(coalesce(r.opinion, '') || coalesce(r.summary, '') || coalesce(r.conditions, ''), 'sha256'), 'hex'));
  update application_assignments set closed_at = now()
   where application_id = r.application_id and organization_id = r.organization_id
     and purpose = 'technical_review' and closed_at is null;
  select status, mairie_of(municipality_id) into v_status, v_mairie from applications where id = r.application_id;
  if v_status in ('forwarded_to_ministry','waiting_institutional_opinion')
     and not exists (select 1 from application_assignments where application_id = r.application_id
                     and purpose = 'technical_review' and closed_at is null) then
    perform _set_status(r.application_id, 'technical_analysis', 'Avis technique reçu : ' || r.opinion,
                        array_remove(array[r.report_document_id], null), r.organization_id);
  end if;
  perform _notify_org(v_mairie, 'muni.inbox.read', 'review_signed', 'Avis technique émis', r.opinion, r.application_id);
end $$;

-- ---------------------------------------------------------------- inspections
create or replace function public.schedule_inspection(p_app uuid, p_when timestamptz, p_inspector uuid default null, p_comment text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare a record; v_mairie uuid; v_id uuid;
begin
  select * into a from applications where id = p_app for update;
  v_mairie := mairie_of(a.municipality_id);
  if not (v_mairie in (select my_org_ids()) and has_perm('inspection.schedule', v_mairie)) then raise exception 'Permission refusée'; end if;
  if a.status not in ('technical_analysis','inspection_to_schedule') then raise exception 'Inspection impossible à cette étape'; end if;
  if p_inspector is not null and not exists (select 1 from user_roles where user_id = p_inspector and organization_id = v_mairie and revoked_at is null) then
    raise exception 'Inspecteur hors de votre institution';
  end if;
  insert into inspections (application_id, organization_id, inspector_id, scheduled_at)
  values (p_app, v_mairie, coalesce(p_inspector, auth.uid()), p_when) returning id into v_id;
  if a.status = 'technical_analysis' then
    perform _set_status(p_app, 'inspection_to_schedule',
      coalesce(p_comment, 'Visite prévue le ' || to_char(p_when at time zone 'America/Port-au-Prince', 'DD/MM/YYYY HH24:MI')), '{}', v_mairie);
  else
    perform _notify_members(p_app, 'inspection', 'Visite du terrain programmée',
      to_char(p_when at time zone 'America/Port-au-Prince', 'DD/MM/YYYY HH24:MI'));
  end if;
  return v_id;
end $$;

create or replace function public.report_inspection(p_inspection uuid, p_findings text, p_report_doc uuid)
returns void language plpgsql security definer set search_path = public as $$
declare i record; v_status text;
begin
  select * into i from inspections where id = p_inspection for update;
  if not found or i.status <> 'scheduled' then raise exception 'Inspection introuvable'; end if;
  if not (i.organization_id in (select my_org_ids()) and has_perm('inspection.report', i.organization_id)) then
    raise exception 'Permission refusée';
  end if;
  if coalesce(trim(p_findings), '') = '' then raise exception 'Les constats sont obligatoires'; end if;
  if not exists (select 1 from documents where id = p_report_doc and application_id = i.application_id) then
    raise exception 'Le rapport de visite doit être joint au dossier';
  end if;
  update inspections set status = 'done', done_at = now(), findings = p_findings, report_document_id = p_report_doc
   where id = p_inspection;
  select status into v_status from applications where id = i.application_id;
  if v_status = 'inspection_to_schedule' then
    perform _set_status(i.application_id, 'inspection_done', p_findings, array[p_report_doc], i.organization_id);
  end if;
end $$;

-- ---------------------------------------------------------------- décision (autorité habilitée uniquement)
create or replace function public.record_decision(p_app uuid, p_outcome text, p_reasons text, p_conditions text,
  p_official_number text, p_decided_at date, p_doc uuid)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare a record; v_settings jsonb; v_org uuid; v_sig uuid; v_id uuid; v_to uuid[]; v_tpl record;
        v_vars jsonb; v_proj text; v_code text;
begin
  select * into a from applications where id = p_app for update;
  if not found then raise exception 'Dossier introuvable'; end if;
  if a.status <> 'waiting_decision' then raise exception 'Le dossier n''est pas en attente de décision'; end if;
  select settings into v_settings from municipalities where id = a.municipality_id;
  v_org := coalesce(try_uuid(v_settings->>'decision_org_id'), mairie_of(a.municipality_id));
  if not (v_org in (select my_org_ids()) and has_perm('decision.issue', v_org)) then
    raise exception 'Seule l''autorité habilitée peut enregistrer une décision';
  end if;
  v_sig := my_signatory(v_org, null, true);
  if v_sig is null then raise exception 'Vous n''êtes pas désigné comme signataire habilité à décider'; end if;
  if p_outcome not in ('approved','refused') then raise exception 'Issue invalide'; end if;
  if coalesce(trim(p_reasons), '') = '' then raise exception 'La motivation de la décision est obligatoire'; end if;
  if p_decided_at is null then raise exception 'La date de la décision est obligatoire'; end if;
  if not exists (select 1 from documents where id = p_doc and application_id = p_app and category_code = 'decision' and deleted_at is null) then
    raise exception 'Le document de décision signé doit être joint au dossier (catégorie « Décision »)';
  end if;

  insert into decisions (application_id, organization_id, outcome, reasons, conditions, official_number,
                         signed_document_id, signatory_id, decided_at, recorded_by)
  values (p_app, v_org, p_outcome, p_reasons, p_conditions, p_official_number, p_doc, v_sig, p_decided_at, auth.uid())
  returning id into v_id;
  insert into signatures (user_id, signatory_id, subject_type, subject_id, statement, content_sha256)
  values (auth.uid(), v_sig, 'decision', v_id, 'Décision enregistrée au nom de l''autorité compétente',
          encode(digest(p_outcome || p_reasons || coalesce(p_conditions, '') || p_doc::text, 'sha256'), 'hex'));
  perform _set_status(p_app, case when p_outcome = 'approved' then 'approved_by_authority' else 'refused_by_authority' end,
                      p_reasons, array[p_doc], v_org);

  select array_agg(user_id) into v_to from project_members
   where project_id = a.project_id and status = 'active' and user_id is not null;
  v_code := case when p_outcome = 'approved' then 'authorization_notice' else 'refusal_notice' end;
  select * into v_tpl from correspondence_templates
   where code = v_code and lang = 'fr' and (organization_id = v_org or organization_id is null)
   order by organization_id nulls last limit 1;
  select name into v_proj from projects where id = a.project_id;
  v_vars := jsonb_build_object('reference', a.reference, 'projet', v_proj, 'motifs', p_reasons,
                               'conditions', coalesce(p_conditions, ''), 'numero', coalesce(p_official_number, ''),
                               'date', to_char(p_decided_at, 'DD/MM/YYYY'));
  perform _insert_correspondence(p_app, a.project_id, 'official', v_org, v_sig,
    _render(coalesce(v_tpl.subject, 'Notification de décision — {{reference}}'), v_vars),
    _render(coalesce(v_tpl.body, '{{motifs}}'), v_vars),
    v_to, '{}', '{}', v_code, false, null, 'sent', null, null, null, array[p_doc]);
  perform _audit('decision.record', 'decision', v_id::text, p_app, jsonb_build_object('outcome', p_outcome));
  return v_id;
end $$;

-- ---------------------------------------------------------------- correspondances
create or replace function public.correspondence_contacts(p_app uuid)
returns table (kind text, id uuid, name text, detail text)
language sql stable security definer set search_path = public as $$
  select 'user', pm.user_id, trim(p.first_name || ' ' || p.last_name), pm.role
    from applications a join project_members pm on pm.project_id = a.project_id and pm.status = 'active'
    join profiles p on p.id = pm.user_id
   where a.id = p_app and can_access_application(p_app) and pm.user_id <> auth.uid()
  union
  select 'org', o.id, o.name, o.type from application_orgs(p_app) x join organizations o on o.id = x
   where can_access_application(p_app);
$$;

create or replace function public.send_correspondence(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_app uuid := try_uuid(p->>'application_id'); v_proj uuid := try_uuid(p->>'project_id');
  v_kind text := coalesce(p->>'kind', 'private');
  v_to uuid[] := array(select try_uuid(x) from jsonb_array_elements_text(coalesce(p->'to_users', '[]')) x);
  v_cc uuid[] := array(select try_uuid(x) from jsonb_array_elements_text(coalesce(p->'cc_users', '[]')) x);
  v_orgs uuid[] := array(select try_uuid(x) from jsonb_array_elements_text(coalesce(p->'to_orgs', '[]')) x);
  v_att uuid[] := array(select try_uuid(x) from jsonb_array_elements_text(coalesce(p->'attachments', '[]')) x);
  v_reply uuid := try_uuid(p->>'in_reply_to'); v_fwd uuid := try_uuid(p->>'forwarded_from');
  v_tpl text := nullif(p->>'template_code', '');
  v_org uuid; v_sig uuid; v_status text := 'sent'; v_thread uuid; v_parent record; v_id uuid; v_due timestamptz;
begin
  if auth.uid() is null then raise exception 'Authentification requise'; end if;
  if coalesce(trim(p->>'subject'), '') = '' or coalesce(trim(p->>'body'), '') = '' then
    raise exception 'L''objet et le contenu sont obligatoires';
  end if;
  if coalesce(array_length(v_to, 1), 0) + coalesce(array_length(v_orgs, 1), 0) = 0 then
    raise exception 'Au moins un destinataire est obligatoire';
  end if;
  if array_position(v_to || v_cc || v_orgs, null) is not null then raise exception 'Destinataire invalide'; end if;

  if v_app is not null then
    if not can_access_application(v_app) then raise exception 'Dossier introuvable'; end if;
    select project_id into v_proj from applications where id = v_app;
  elsif v_proj is null or not is_project_member(v_proj) then
    raise exception 'La correspondance doit être rattachée à un projet ou à un dossier';
  end if;

  -- Destinataires : uniquement les intervenants du dossier (ou du projet)
  if exists (select x from unnest(v_to || v_cc) x
             except (select user_id from project_members where project_id = v_proj and status = 'active'
                     union select ur.user_id from user_roles ur
                       where v_app is not null and ur.revoked_at is null
                         and ur.organization_id in (select application_orgs(v_app)))) then
    raise exception 'Un destinataire n''est pas autorisé pour ce dossier';
  end if;
  if exists (select x from unnest(v_orgs) x except select application_orgs(v_app)) then
    raise exception 'Cette institution n''est pas saisie de ce dossier';
  end if;

  if v_kind in ('official','institutional') then
    v_org := try_uuid(p->>'as_org');
    if v_org is null or not (v_org in (select my_org_ids()) and has_perm('correspondence.send_official', v_org))
       or (v_app is not null and not v_org in (select application_orgs(v_app))) then
      raise exception 'Vous ne pouvez pas écrire au nom de cette institution';
    end if;
    if v_kind = 'official' then
      v_sig := my_signatory(v_org, v_tpl);
      if v_sig is null then v_status := 'pending_signature'; end if;
    end if;
  elsif v_kind = 'private' then
    if not has_perm('correspondence.send_private') or not is_project_member(v_proj) then
      raise exception 'Permission refusée';
    end if;
    -- Un ministère ne peut être contacté par un acteur privé que s'il a ouvert l'échange
    if exists (select 1 from organizations o where o.type <> 'municipality'
                 and (o.id = any (v_orgs) or o.id in (select ur.organization_id from user_roles ur
                      where ur.user_id = any (v_to || v_cc) and ur.revoked_at is null
                        and not exists (select 1 from project_members pm where pm.project_id = v_proj
                                        and pm.user_id = ur.user_id and pm.status = 'active')))
                 and not exists (select 1 from correspondences c where c.application_id = v_app
                                 and c.sender_org_id = o.id and c.status = 'sent')) then
      raise exception 'Cette institution ne peut être contactée directement que si elle a ouvert l''échange';
    end if;
  else
    raise exception 'Type de correspondance invalide';
  end if;

  if v_reply is not null then
    if not can_see_correspondence(v_reply) then raise exception 'Correspondance introuvable'; end if;
    select * into v_parent from correspondences where id = v_reply;
    v_thread := coalesce(v_parent.thread_id, v_parent.id);
    update correspondence_recipients set responded_at = now()
     where correspondence_id = v_reply and responded_at is null
       and (recipient_user_id = auth.uid() or recipient_org_id in (select my_org_ids()));
  end if;
  if v_fwd is not null and not can_see_correspondence(v_fwd) then raise exception 'Correspondance introuvable'; end if;
  if exists (select x from unnest(v_att) x where x is null or not can_read_document(x)
             or not exists (select 1 from documents d where d.id = x and d.project_id = v_proj)) then
    raise exception 'Pièce jointe non autorisée';
  end if;
  begin v_due := nullif(p->>'response_due_at', '')::timestamptz; exception when others then v_due := null; end;

  v_id := _insert_correspondence(v_app, v_proj, v_kind, v_org, v_sig, p->>'subject', p->>'body', v_to, v_cc, v_orgs,
            coalesce(v_tpl, 'free'), coalesce((p->>'action_required')::boolean, false), v_due, v_status,
            v_thread, v_reply, v_fwd, v_att);
  return v_id;
end $$;

create or replace function public.sign_correspondence(p_id uuid)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare c record; v_sig uuid; r record;
begin
  select * into c from correspondences where id = p_id for update;
  if not found or c.status <> 'pending_signature' then raise exception 'Correspondance introuvable ou déjà envoyée'; end if;
  v_sig := my_signatory(c.sender_org_id, c.template_code);
  if v_sig is null then raise exception 'Vous n''êtes pas signataire habilité pour ce modèle'; end if;
  update correspondences set status = 'sent', signatory_id = v_sig, sent_at = now() where id = p_id;
  update correspondence_recipients set delivered_at = now() where correspondence_id = p_id;
  insert into signatures (user_id, signatory_id, subject_type, subject_id, statement, content_sha256)
  values (auth.uid(), v_sig, 'correspondence', p_id, 'Correspondance signée au nom de l''institution',
          encode(digest(c.subject || c.body, 'sha256'), 'hex'));
  for r in select * from correspondence_recipients where correspondence_id = p_id loop
    if r.recipient_user_id is not null then
      perform _notify(r.recipient_user_id, 'correspondence', 'Nouvelle correspondance : ' || c.subject, c.reference, '#/correspondance/' || p_id, c.application_id);
    else
      perform _notify_org(r.recipient_org_id, null, 'correspondence', 'Nouvelle correspondance : ' || c.subject, c.reference, c.application_id);
    end if;
  end loop;
  perform _notify(c.sender_id, 'signed', 'Votre correspondance a été signée et envoyée', c.reference, '#/correspondance/' || p_id, c.application_id);
  perform _audit('correspondence.sign', 'correspondence', p_id::text, c.application_id, '{}');
end $$;

create or replace function public.mark_correspondence_read(p_id uuid, p_acknowledge boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not can_see_correspondence(p_id) then raise exception 'Correspondance introuvable'; end if;
  update correspondence_recipients
     set first_read_at = coalesce(first_read_at, now()), read_by = coalesce(read_by, auth.uid()),
         acknowledged_at = case when p_acknowledge then coalesce(acknowledged_at, now()) else acknowledged_at end
   where correspondence_id = p_id
     and (recipient_user_id = auth.uid() or recipient_org_id in (select my_org_ids()));
  if found then
    insert into correspondence_reads (correspondence_id, user_id) values (p_id, auth.uid());
  end if;
end $$;

-- ---------------------------------------------------------------- statistiques
create or replace function public.institution_stats(p_org uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o record; ids uuid[];
begin
  if not (is_platform_admin() or (p_org in (select my_org_ids()) and has_perm('stats.institution', p_org))) then
    raise exception 'Permission refusée';
  end if;
  select * into o from organizations where id = p_org;
  if o.type = 'municipality' then
    ids := array(select id from applications where municipality_id = o.municipality_id and status <> 'draft');
  else
    ids := array(select distinct application_id from application_assignments where organization_id = p_org);
  end if;
  return jsonb_build_object(
    'total', coalesce(array_length(ids, 1), 0),
    'by_status', coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from applications
                  where id = any (ids) group by status) s), '{}'),
    'overdue', (select count(*) from applications where id = any (ids) and response_due_at < now()),
    'by_month', coalesce((select jsonb_agg(jsonb_build_object('month', m, 'n', n) order by m) from (
                  select to_char(date_trunc('month', submitted_at), 'YYYY-MM') m, count(*) n from applications
                  where id = any (ids) and submitted_at > now() - interval '12 months' group by 1) s), '[]'),
    'workload', coalesce((select jsonb_agg(jsonb_build_object('user_id', w.assignee_id, 'name', w.name, 'open', w.n))
                  from (select aa.assignee_id, trim(p.first_name || ' ' || p.last_name) as name, count(*) n
                        from application_assignments aa join profiles p on p.id = aa.assignee_id
                        where aa.organization_id = p_org and aa.closed_at is null and aa.assignee_id is not null
                        group by aa.assignee_id, p.first_name, p.last_name) w), '[]'));
end $$;

create or replace function public.admin_stats() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_platform_admin() then raise exception 'Permission refusée'; end if;
  return jsonb_build_object(
    'users', (select count(*) from profiles),
    'users_by_type', (select jsonb_object_agg(account_type, n) from (select account_type, count(*) n from profiles group by 1) s),
    'projects', (select count(*) from projects),
    'applications', (select count(*) from applications),
    'submitted', (select count(*) from applications where status <> 'draft'),
    'by_status', coalesce((select jsonb_object_agg(status, n) from (select status, count(*) n from applications group by 1) s), '{}'),
    'by_municipality', coalesce((select jsonb_agg(jsonb_build_object('name', m.name, 'n', n)) from (
        select municipality_id, count(*) n from applications where status <> 'draft' group by 1) s
        join municipalities m on m.id = s.municipality_id), '[]'),
    'institution_activity', coalesce((select jsonb_agg(jsonb_build_object('name', o.name, 'correspondences', n)) from (
        select sender_org_id, count(*) n from correspondences where sender_org_id is not null group by 1) s
        join organizations o on o.id = s.sender_org_id), '[]'));
end $$;

-- ---------------------------------------------------------------- administration
create or replace function public.bootstrap_admin() returns void
language plpgsql security definer set search_path = public as $$
declare v_org uuid;
begin
  if auth.uid() is null then raise exception 'Authentification requise'; end if;
  if exists (select 1 from user_roles where role_code = 'platform_admin' and revoked_at is null) then
    raise exception 'Un administrateur existe déjà';
  end if;
  select id into v_org from organizations where type = 'platform' limit 1;
  if v_org is null then
    insert into organizations (type, name, is_verified) values ('platform', 'BATI-HAÏTI', true) returning id into v_org;
  end if;
  insert into user_roles (user_id, role_code, organization_id, job_title, granted_by)
  values (auth.uid(), 'platform_admin', v_org, 'Administrateur', auth.uid());
  perform _audit('admin.bootstrap', 'user', auth.uid()::text, null, '{}');
end $$;

create or replace function public.admin_grant_role(p_email text, p_role text, p_org uuid, p_job_title text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_user uuid; r record; o record; v_id uuid;
begin
  if not is_platform_admin() then raise exception 'Permission refusée'; end if;
  select id into v_user from profiles where lower(email) = lower(trim(p_email));
  if v_user is null then raise exception 'Aucun compte avec cette adresse : la personne doit d''abord s''inscrire'; end if;
  select * into r from roles where code = p_role;
  if not found then raise exception 'Rôle inconnu'; end if;
  if r.org_type is not null then
    select * into o from organizations where id = p_org;
    if not found or o.type <> r.org_type then raise exception 'Ce rôle doit être attribué dans une organisation de type %', r.org_type; end if;
  else
    p_org := null;
  end if;
  insert into user_roles (user_id, role_code, organization_id, job_title, granted_by)
  values (v_user, p_role, p_org, p_job_title, auth.uid()) returning id into v_id;
  if r.org_type in ('municipality','ministry','public_agency') then
    update profiles set account_type = 'public_agent' where id = v_user;
  end if;
  perform _notify(v_user, 'role', 'Nouveau rôle attribué : ' || r.name_fr, coalesce(o.name, ''), '#/tableau-de-bord', null);
  perform _audit('admin.grant_role', 'user', v_user::text, null, jsonb_build_object('role', p_role, 'org', p_org));
  return v_id;
end $$;

create or replace function public.admin_revoke_role(p_user_role uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_platform_admin() then raise exception 'Permission refusée'; end if;
  update user_roles set revoked_at = now() where id = p_user_role and revoked_at is null;
  perform _audit('admin.revoke_role', 'user_role', p_user_role::text, null, '{}');
end $$;

create or replace function public.admin_set_signatory(p_email text, p_org uuid, p_title text,
  p_can_decide boolean, p_delegation_ref text, p_valid_to date default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_user uuid; v_id uuid;
begin
  if not is_platform_admin() then raise exception 'Permission refusée'; end if;
  select id into v_user from profiles where lower(email) = lower(trim(p_email));
  if v_user is null or not exists (select 1 from user_roles where user_id = v_user and organization_id = p_org and revoked_at is null) then
    raise exception 'Le signataire doit d''abord avoir un rôle dans cette institution';
  end if;
  if coalesce(trim(p_delegation_ref), '') = '' then raise exception 'La référence de l''acte de délégation est obligatoire'; end if;
  insert into signatories (organization_id, user_id, title, can_issue_decisions, delegation_ref, valid_to)
  values (p_org, v_user, p_title, coalesce(p_can_decide, false), p_delegation_ref, p_valid_to) returning id into v_id;
  perform _audit('admin.set_signatory', 'signatory', v_id::text, null, jsonb_build_object('org', p_org, 'decide', p_can_decide));
  return v_id;
end $$;

create or replace function public.admin_verify_professional(p_user uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_platform_admin() then raise exception 'Permission refusée'; end if;
  if p_status not in ('pending','verified','rejected','expired') then raise exception 'Statut invalide'; end if;
  update professionals set verification_status = p_status, verified_by = auth.uid(), verified_at = now() where user_id = p_user;
  perform _notify(p_user, 'verification', 'Profil professionnel : ' || p_status, null, '#/profil', null);
  perform _audit('admin.verify_professional', 'user', p_user::text, null, jsonb_build_object('status', p_status));
end $$;

-- ---------------------------------------------------------------- droits d'exécution
-- Les fonctions internes (préfixe _) et les déclencheurs ne sont pas appelables par l'API.
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and (p.proname like '\_%' or p.proname in
             ('handle_new_user','forbid_mutation','protect_professional','protect_profile'))
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
  end loop;
end $$;

-- Notifications en temps réel
alter publication supabase_realtime add table public.notifications;

-- >>> supabase/migrations/20261219000004_seed.sql
-- =====================================================================
-- BATI-HAÏTI — Migration 4 : données de départ
-- Ne contient AUCUNE exigence réglementaire : la table requirements est
-- volontairement vide. Les listes (types de pièces d'identité, etc.) sont
-- des valeurs de départ modifiables par l'administrateur.
-- =====================================================================

-- ---------------------------------------------------------------- permissions
insert into public.permissions (code, description) values
('project.create','Créer un projet'), ('project.invite','Inviter des intervenants'),
('application.edit_draft','Remplir les formulaires du dossier'), ('application.submit','Soumettre la demande'),
('application.respond','Répondre à une demande de pièces'), ('document.upload','Téléverser une pièce'),
('document.read','Consulter une pièce'), ('correspondence.send_private','Écrire en son nom propre'),
('muni.inbox.read','Voir les dossiers de la commune'), ('application.acknowledge','Accuser réception'),
('application.check_completeness','Contrôler la complétude'), ('application.request_documents','Demander des pièces'),
('application.assign','Affecter un dossier'), ('application.observe','Émettre des observations'),
('application.forward','Transmettre à une institution'), ('application.archive','Archiver'),
('inspection.schedule','Programmer une inspection'), ('inspection.report','Rédiger un rapport de visite'),
('review.record','Enregistrer une vérification'), ('review.write','Rédiger un avis technique'),
('review.sign','Émettre un avis au nom de l''institution'), ('decision.prepare','Préparer la décision'),
('decision.issue','Enregistrer la décision de l''autorité'), ('correspondence.send_official','Écrire au nom de l''institution'),
('ministry.inbox.read','Voir les dossiers transmis'), ('stats.institution','Statistiques de l''institution'),
('workload.read','Charge de travail'), ('admin.all','Administration de la plateforme'), ('stats.global','Statistiques globales');

insert into public.roles (code, name_fr, name_ht, org_type, requires_2fa) values
('owner','Propriétaire / demandeur','Pwopriyetè / moun k ap fè demann',null,false),
('architect','Architecte','Achitèk',null,false),
('engineer','Ingénieur / bureau d''études','Enjenyè / biwo etid',null,false),
('contractor','Constructeur / entrepreneur','Kontraktè / antreprenè',null,false),
('muni_reception','Agent de réception','Ajan resepsyon','municipality',true),
('muni_instructor','Agent instructeur','Ajan enstriksyon','municipality',true),
('muni_tech_lead','Responsable technique','Responsab teknik','municipality',true),
('muni_admin_lead','Responsable administratif','Responsab administratif','municipality',true),
('muni_director','Directeur / responsable municipal','Direktè / responsab nan meri','municipality',true),
('muni_authority','Autorité habilitée à décider','Otorite ki gen dwa deside','municipality',true),
('ministry_agent','Agent ministériel','Ajan ministè','ministry',true),
('ministry_lead','Responsable ministériel','Responsab ministè','ministry',true),
('agency_agent','Agent d''organisme public','Ajan òganis piblik','public_agency',true),
('agency_lead','Responsable d''organisme public','Responsab òganis piblik','public_agency',true),
('platform_admin','Administrateur BATI-HAÏTI','Administratè BATI-HAÏTI','platform',true);

insert into public.role_permissions (role_code, permission_code)
select r, p from (values
  ('owner', array['project.create','project.invite','application.edit_draft','application.submit','application.respond','document.upload','document.read','correspondence.send_private']),
  ('architect', array['project.create','project.invite','application.edit_draft','application.respond','document.upload','document.read','correspondence.send_private']),
  ('engineer', array['project.create','project.invite','application.edit_draft','application.respond','document.upload','document.read','correspondence.send_private']),
  ('contractor', array['application.edit_draft','application.respond','document.upload','document.read','correspondence.send_private']),
  ('muni_reception', array['muni.inbox.read','application.acknowledge','application.check_completeness','application.request_documents','document.upload','document.read','correspondence.send_official']),
  ('muni_instructor', array['muni.inbox.read','application.check_completeness','application.request_documents','application.observe','application.forward','inspection.schedule','inspection.report','review.record','document.upload','document.read','correspondence.send_official']),
  ('muni_tech_lead', array['muni.inbox.read','application.check_completeness','application.request_documents','application.observe','application.forward','application.assign','inspection.schedule','inspection.report','review.record','review.sign','decision.prepare','document.upload','document.read','correspondence.send_official','stats.institution','workload.read']),
  ('muni_admin_lead', array['muni.inbox.read','application.acknowledge','application.check_completeness','application.request_documents','application.assign','application.observe','application.forward','application.archive','decision.prepare','document.upload','document.read','correspondence.send_official','stats.institution','workload.read']),
  ('muni_director', array['muni.inbox.read','application.assign','application.observe','application.forward','decision.prepare','document.read','correspondence.send_official','stats.institution','workload.read']),
  ('muni_authority', array['muni.inbox.read','decision.prepare','decision.issue','document.upload','document.read','correspondence.send_official','stats.institution']),
  ('ministry_agent', array['ministry.inbox.read','review.write','application.request_documents','application.observe','document.upload','document.read','correspondence.send_official']),
  ('ministry_lead', array['ministry.inbox.read','review.write','review.sign','application.request_documents','application.observe','application.assign','document.upload','document.read','correspondence.send_official','stats.institution','workload.read']),
  ('agency_agent', array['ministry.inbox.read','review.write','application.observe','document.upload','document.read','correspondence.send_official']),
  ('agency_lead', array['ministry.inbox.read','review.write','review.sign','application.observe','application.assign','document.upload','document.read','correspondence.send_official','stats.institution']),
  ('platform_admin', array['admin.all','stats.global'])
) v(r, ps), unnest(ps) p;

-- ---------------------------------------------------------------- territoire (pilote)
insert into public.departments (id, code, name_fr, name_ht) values
(1,'AR','Artibonite','Latibonit'), (2,'CE','Centre','Sant'), (3,'GA','Grand''Anse','Grandans'),
(4,'NI','Nippes','Nip'), (5,'ND','Nord','Nò'), (6,'NE','Nord-Est','Nòdès'), (7,'NO','Nord-Ouest','Nòdwès'),
(8,'OU','Ouest','Lwès'), (9,'SD','Sud','Sid'), (10,'SE','Sud-Est','Sidès');

-- Codes provisoires (à aligner sur la codification officielle IHSI)
insert into public.municipalities (department_id, code, name, is_active, settings) values
(8,'PAP','Port-au-Prince',true,'{}'), (8,'PV','Pétion-Ville',true,'{}'), (8,'DEL','Delmas',true,'{}'),
(8,'TAB','Tabarre',true,'{}'), (8,'CAR','Carrefour',true,'{}'), (8,'KEN','Kenscoff',true,'{}');

insert into public.organizations (type, name, municipality_id, ref_prefix)
select 'municipality', 'Mairie de ' || name, id, 'M' || code from public.municipalities;

-- ---------------------------------------------------------------- référentiels
insert into public.project_types (code, name_fr, name_ht) values
('residential','Résidentiel','Rezidansyèl'), ('commercial','Commercial','Komèsyal'),
('industrial','Industriel','Endistriyèl'), ('institutional','Institutionnel','Enstitisyonèl'),
('mixed','Mixte','Melanje'), ('other','Autre','Lòt');

insert into public.document_categories (code, name_fr, name_ht, confidentiality, position, allowed_mime, max_size_mb) values
('identity','Pièce d''identité','Pyès idantite','confidential_owner',10,'{application/pdf,image/jpeg,image/png}',10),
('applicant_proof','Justificatif de qualité du demandeur (procuration…)','Prèv kalite moun k ap fè demann','confidential_owner',20,'{application/pdf,image/jpeg,image/png}',10),
('property_title','Justificatif de propriété ou de droit d''occupation','Papye pwopriyete oswa dwa okipasyon','confidential_owner',30,'{application/pdf,image/jpeg,image/png}',25),
('location_plan','Plan de localisation','Plan lokalizasyon','project',40,'{application/pdf,image/jpeg,image/png}',25),
('site_plan','Plan de situation','Plan sitiyasyon','project',50,'{application/pdf,image/jpeg,image/png}',50),
('mass_plan','Plan de masse','Plan mas','project',60,'{application/pdf,image/jpeg,image/png}',50),
('architectural_plans','Plans architecturaux','Plan achitekti','project',70,'{application/pdf,image/jpeg,image/png}',50),
('foundation_plans','Plans de fondation','Plan fondasyon','project',80,'{application/pdf,image/jpeg,image/png}',50),
('structure_plans','Plans de structure','Plan estrikti','project',90,'{application/pdf,image/jpeg,image/png}',50),
('electrical_plans','Plans électriques','Plan elektrik','project',100,'{application/pdf,image/jpeg,image/png}',50),
('plumbing_plans','Plans sanitaires','Plan sanitè','project',110,'{application/pdf,image/jpeg,image/png}',50),
('technical_studies','Études techniques','Etid teknik','project',120,'{application/pdf}',50),
('calculation_notes','Notes de calcul','Nòt kalkil','project',130,'{application/pdf}',50),
('environmental','Documents environnementaux','Dokiman anviwònman','project',140,'{application/pdf}',50),
('professional_proof','Justificatif professionnel','Prèv pwofesyonèl','project',150,'{application/pdf,image/jpeg,image/png}',10),
('works_info','Documents relatifs aux travaux','Dokiman sou travay yo','project',160,'{application/pdf,image/jpeg,image/png}',25),
('other_requested','Autre pièce demandée par l''autorité','Lòt pyès otorite a mande','project',170,'{application/pdf,image/jpeg,image/png}',25),
('review_report','Rapport d''avis technique','Rapò avi teknik','project',200,'{application/pdf}',25),
('inspection_report','Rapport de visite','Rapò vizit','project',210,'{application/pdf,image/jpeg,image/png}',25),
('decision','Décision signée de l''autorité','Desizyon otorite a siyen','project',220,'{application/pdf}',25),
('internal_note','Note interne de l''institution','Nòt entèn','institution_only',230,'{application/pdf,image/jpeg,image/png}',25),
('correspondence_attachment','Pièce jointe à une correspondance','Dokiman ki tache ak yon lèt','project',240,'{application/pdf,image/jpeg,image/png}',25);

insert into public.status_labels (status, position, label_fr, label_ht, public_fr, public_ht) values
('draft',1,'Brouillon','Bouyon','Brouillon — pas encore envoyé','Bouyon — poko voye'),
('submitted',2,'Dossier soumis','Dosye soumèt','Envoyé à la mairie','Voye bay meri a'),
('received',3,'Dossier reçu','Dosye resevwa','Reçu par la mairie','Meri a resevwa l'),
('under_verification',4,'En cours de vérification','Ap verifye','La mairie vérifie votre dossier','Meri a ap verifye dosye w'),
('incomplete',5,'Dossier incomplet','Dosye pa konplè','Des pièces manquent','Gen dokiman ki manke'),
('documents_requested',6,'Pièces complémentaires demandées','Yo mande lòt dokiman','Des pièces vous sont demandées','Yo mande w lòt dokiman'),
('waiting_owner',7,'En attente du propriétaire','Ap tann pwopriyetè a','Action attendue de votre part','Y ap tann ou aji'),
('waiting_architect',8,'En attente de l''architecte','Ap tann achitèk la','En attente de votre architecte','Y ap tann achitèk ou'),
('waiting_contractor',9,'En attente du constructeur','Ap tann kontraktè a','En attente de votre constructeur','Y ap tann kontraktè w'),
('technical_analysis',10,'En cours d''analyse technique','Analiz teknik','Étude technique en cours','Etid teknik ap fèt'),
('forwarded_to_ministry',11,'Transmis à un ministère','Voye bay yon ministè','Avis demandé à une institution','Yo mande yon enstitisyon bay avi'),
('waiting_institutional_opinion',12,'En attente d''avis institutionnel','Ap tann avi enstitisyon','En attente de l''avis d''une institution','Y ap tann avi yon enstitisyon'),
('inspection_to_schedule',13,'Inspection à programmer','Enspeksyon pou pwograme','Une visite du terrain est prévue','Gen yon vizit sou tè a ki pwograme'),
('inspection_done',14,'Inspection effectuée','Enspeksyon fèt','Visite effectuée','Vizit la fèt'),
('waiting_decision',15,'En attente de décision','Ap tann desizyon','En attente de la décision de l''autorité','Y ap tann desizyon otorite a'),
('approved_by_authority',16,'Approuvé par l''autorité compétente','Otorite a apwouve','Approuvé par l''autorité compétente','Otorite a apwouve l'),
('refused_by_authority',17,'Refusé par l''autorité compétente','Otorite a refize','Refusé par l''autorité compétente','Otorite a refize l'),
('archived',18,'Archivé','Achive','Archivé','Achive');

-- ---------------------------------------------------------------- circuit par défaut
insert into public.workflow_transitions (from_status, to_status, permission_code, comment_required, document_required, via_rpc, label_fr, label_ht) values
('draft','submitted','application.submit',false,false,true,'Soumettre','Soumèt'),
('submitted','received','application.acknowledge',false,false,false,'Accuser réception','Bay resi'),
('received','under_verification','application.check_completeness',false,false,false,'Commencer la vérification','Kòmanse verifye'),
('under_verification','incomplete','application.check_completeness',true,false,false,'Déclarer incomplet','Deklare pa konplè'),
('under_verification','documents_requested','application.request_documents',true,false,false,'Demander des pièces','Mande dokiman'),
('under_verification','technical_analysis','application.check_completeness',false,false,false,'Dossier complet : analyse technique','Dosye konplè : analiz teknik'),
('incomplete','documents_requested','application.request_documents',true,false,false,'Demander des pièces','Mande dokiman'),
('incomplete','waiting_owner','application.request_documents',true,false,false,'Attendre le propriétaire','Tann pwopriyetè a'),
('documents_requested','waiting_owner','application.request_documents',false,false,false,'Attendre le propriétaire','Tann pwopriyetè a'),
('documents_requested','waiting_architect','application.request_documents',false,false,false,'Attendre l''architecte','Tann achitèk la'),
('documents_requested','waiting_contractor','application.request_documents',false,false,false,'Attendre le constructeur','Tann kontraktè a'),
('documents_requested','under_verification','application.respond',false,false,false,'J''ai fourni les pièces','Mwen bay dokiman yo'),
('waiting_owner','under_verification','application.respond',false,false,false,'J''ai fourni les pièces','Mwen bay dokiman yo'),
('waiting_architect','under_verification','application.respond',false,false,false,'Plans corrigés déposés','Plan korije yo depoze'),
('waiting_contractor','under_verification','application.respond',false,false,false,'Pièces déposées','Dokiman yo depoze'),
('technical_analysis','documents_requested','application.request_documents',true,false,false,'Demander des pièces','Mande dokiman'),
('technical_analysis','waiting_architect','application.request_documents',true,false,false,'Demander une correction des plans','Mande korije plan yo'),
('technical_analysis','forwarded_to_ministry','application.forward',true,false,true,'Transmettre à une institution','Voye bay yon enstitisyon'),
('forwarded_to_ministry','waiting_institutional_opinion','review.write',false,false,false,'Accuser réception de la transmission','Bay resi transmisyon an'),
('waiting_institutional_opinion','technical_analysis','review.sign',false,false,true,'Émettre l''avis','Bay avi a'),
('technical_analysis','inspection_to_schedule','inspection.schedule',false,false,true,'Programmer une inspection','Pwograme yon enspeksyon'),
('inspection_to_schedule','inspection_done','inspection.report',false,true,true,'Enregistrer le rapport de visite','Anrejistre rapò vizit'),
('technical_analysis','waiting_decision','decision.prepare',true,false,false,'Transmettre pour décision','Voye pou desizyon'),
('inspection_done','waiting_decision','decision.prepare',true,false,false,'Transmettre pour décision','Voye pou desizyon'),
('inspection_done','technical_analysis','decision.prepare',true,false,false,'Reprendre l''analyse','Rekòmanse analiz'),
('waiting_decision','technical_analysis','decision.prepare',true,false,false,'Renvoyer en analyse','Retounen nan analiz'),
('waiting_decision','approved_by_authority','decision.issue',true,true,true,'Approuver','Apwouve'),
('waiting_decision','refused_by_authority','decision.issue',true,true,true,'Refuser','Refize'),
('approved_by_authority','archived','application.archive',false,false,false,'Archiver','Achive'),
('refused_by_authority','archived','application.archive',false,false,false,'Archiver','Achive');

-- ---------------------------------------------------------------- formulaires 1 à 4 (+ travaux)
insert into public.forms (code, title_fr, title_ht, description_fr, description_ht, step_order, filled_by) values
('owner_identification','Identification du demandeur','Idantifikasyon moun k ap fè demann',
 'Vos informations d''identité et de contact.','Enfòmasyon sou idantite w ak kijan pou kontakte w.',1,'{owner,co_owner,representative}'),
('parcel','Identification du terrain','Idantifikasyon tè a',
 'Où se trouve le terrain ? Placez-le sur la carte si possible.','Ki kote tè a ye ? Mete l sou kat la si w kapab.',2,'{owner,co_owner,representative,architect,engineer}'),
('project_description','Description du projet','Deskripsyon pwojè a',
 'Ce que vous voulez construire.','Sa w vle bati.',3,'{owner,co_owner,representative,architect,engineer}'),
('professionals','Architecte et ingénieurs','Achitèk ak enjenyè',
 'Les professionnels qui interviennent sur le projet.','Pwofesyonèl k ap travay sou pwojè a.',4,'{owner,co_owner,representative,architect,engineer}'),
('works_info','Informations sur les travaux','Enfòmasyon sou travay yo',
 'À remplir par le constructeur.','Se kontraktè a ki pou ranpli l.',5,'{contractor,owner,co_owner,representative}');

with f as (select id, code from public.forms)
insert into public.form_fields (form_id, key, type, label_fr, label_ht, help_fr, help_ht, required, options, validation, position)
select f.id, v.key, v.type, v.label_fr, v.label_ht, v.help_fr, v.help_ht, v.required, v.options::jsonb, v.validation::jsonb, v.position
from f join (values
 ('owner_identification','last_name','text','Nom','Non',null,null,true,null,'{"maxLength":100}',1),
 ('owner_identification','first_name','text','Prénom','Prenon',null,null,true,null,'{"maxLength":100}',2),
 ('owner_identification','birth_date','date','Date de naissance','Dat nesans','Si elle est demandée par la commune.','Si meri a mande l.',false,null,null,3),
 ('owner_identification','address','textarea','Adresse','Adrès',null,null,true,null,null,4),
 ('owner_identification','phone','phone','Téléphone','Telefòn','Exemple : +509 3x xx xx xx','Egzanp : +509 3x xx xx xx',true,null,'{"pattern":"^[+0-9 ()-]{8,20}$"}',5),
 ('owner_identification','email','email','Adresse électronique','Imèl',null,null,false,null,null,6),
 ('owner_identification','id_type','select','Type de pièce d''identité','Ki kalite pyès idantite','Liste modifiable par l''administrateur.','Administratè a ka chanje lis la.',true,
   '[{"value":"cin","label_fr":"Carte d''identification nationale","label_ht":"Kat idantifikasyon nasyonal"},{"value":"nif","label_fr":"NIF","label_ht":"NIF"},{"value":"passport","label_fr":"Passeport","label_ht":"Paspò"},{"value":"other","label_fr":"Autre","label_ht":"Lòt"}]',null,7),
 ('owner_identification','id_number','text','Numéro de la pièce','Nimewo pyès la',null,null,true,null,'{"maxLength":50}',8),
 ('owner_identification','secondary_contact','text','Contact secondaire (nom et téléphone)','Yon lòt moun pou kontakte',null,null,false,null,null,9),
 ('owner_identification','capacity','radio','Vous faites la demande en tant que','W ap fè demann nan kòm',null,null,true,
   '[{"value":"owner","label_fr":"Propriétaire","label_ht":"Pwopriyetè"},{"value":"representative","label_fr":"Mandataire","label_ht":"Mandatè"},{"value":"agent","label_fr":"Représentant","label_ht":"Reprezantan"}]',null,10),
 ('parcel','municipality_id','municipality','Commune','Komin',null,null,true,null,null,1),
 ('parcel','communal_section','text','Section communale','Seksyon kominal','Si applicable.','Si sa aplike.',false,null,null,2),
 ('parcel','locality','text','Quartier ou localité','Katye oswa lokalite',null,null,true,null,null,3),
 ('parcel','address','textarea','Adresse du terrain','Adrès tè a',null,null,true,null,null,4),
 ('parcel','cadastral_ref','text','Référence cadastrale','Referans kadas','Laissez vide si vous ne la connaissez pas.','Kite l vid si w pa konnen l.',false,null,null,5),
 ('parcel','area_m2','number','Superficie (m²)','Sipèfisi (m²)',null,null,true,null,'{"min":1}',6),
 ('parcel','dimensions','text','Dimensions','Dimansyon','Exemple : 20 m × 30 m','Egzanp : 20 m × 30 m',false,null,null,7),
 ('parcel','location','geo_point','Position sur la carte','Pozisyon sou kat la','Touchez la carte pour placer le terrain, ou utilisez votre position GPS.','Touche kat la pou mete tè a, oswa sèvi ak GPS ou.',false,null,null,8),
 ('parcel','land_nature','select','Nature du terrain','Ki kalite tè','Liste modifiable.','Lis la ka chanje.',false,
   '[{"value":"flat","label_fr":"Plat","label_ht":"Plat"},{"value":"slope","label_fr":"En pente","label_ht":"Sou pant"},{"value":"built","label_fr":"Déjà bâti","label_ht":"Gen konstriksyon deja"},{"value":"other","label_fr":"Autre","label_ht":"Lòt"}]',null,9),
 ('project_description','project_name','text','Nom du projet','Non pwojè a',null,null,true,null,null,1),
 ('project_description','project_type','select','Type de construction','Ki kalite konstriksyon',null,null,true,
   '[{"value":"residential","label_fr":"Résidentiel","label_ht":"Rezidansyèl"},{"value":"commercial","label_fr":"Commercial","label_ht":"Komèsyal"},{"value":"industrial","label_fr":"Industriel","label_ht":"Endistriyèl"},{"value":"institutional","label_fr":"Institutionnel","label_ht":"Enstitisyonèl"},{"value":"mixed","label_fr":"Mixte","label_ht":"Melanje"},{"value":"other","label_fr":"Autre","label_ht":"Lòt"}]',null,2),
 ('project_description','works_nature','radio','Nature des travaux','Ki kalite travay',null,null,true,
   '[{"value":"new","label_fr":"Construction neuve","label_ht":"Nouvo konstriksyon"},{"value":"renovation","label_fr":"Rénovation","label_ht":"Renovasyon"},{"value":"extension","label_fr":"Extension","label_ht":"Agrandisman"},{"value":"other","label_fr":"Autre","label_ht":"Lòt"}]',null,3),
 ('project_description','usage','select','Usage','Pou ki sa l ap sèvi',null,null,true,
   '[{"value":"residential","label_fr":"Résidentiel","label_ht":"Rezidansyèl"},{"value":"commercial","label_fr":"Commercial","label_ht":"Komèsyal"},{"value":"industrial","label_fr":"Industriel","label_ht":"Endistriyèl"},{"value":"institutional","label_fr":"Institutionnel","label_ht":"Enstitisyonèl"},{"value":"other","label_fr":"Autre","label_ht":"Lòt"}]',null,4),
 ('project_description','floors','number','Nombre d''étages','Konbyen etaj',null,null,true,null,'{"min":0,"max":200}',5),
 ('project_description','land_area_m2','number','Surface du terrain (m²)','Sifas tè a (m²)',null,null,false,null,'{"min":0}',6),
 ('project_description','built_area_m2','number','Surface construite (m²)','Sifas konstriksyon (m²)',null,null,true,null,'{"min":0}',7),
 ('project_description','height_m','number','Hauteur prévue (m)','Wotè (m)',null,null,false,null,'{"min":0}',8),
 ('project_description','description','textarea','Description des travaux','Deskripsyon travay yo',null,null,true,null,null,9),
 ('project_description','budget_estimate','number','Budget estimatif','Bidjè apeprè',null,null,false,null,'{"min":0}',10),
 ('project_description','budget_currency','select','Devise','Lajan',null,null,false,
   '[{"value":"HTG","label_fr":"Gourde (HTG)","label_ht":"Goud (HTG)"},{"value":"USD","label_fr":"Dollar US (USD)","label_ht":"Dola ameriken (USD)"}]',null,11),
 ('project_description','planned_start','date','Date prévisionnelle de début','Dat pou kòmanse',null,null,false,null,null,12),
 ('project_description','duration_months','number','Durée estimée (mois)','Konbyen mwa',null,null,false,null,'{"min":0,"max":240}',13),
 ('professionals','pro_name','text','Nom du professionnel principal','Non pwofesyonèl prensipal la',null,null,false,null,null,1),
 ('professionals','specialty','text','Spécialité','Espesyalite',null,null,false,null,null,2),
 ('professionals','contact','text','Coordonnées','Kontak',null,null,false,null,null,3),
 ('professionals','registration_no','text','Numéro d''inscription ou d''agrément','Nimewo enskripsyon',  'Si applicable.','Si sa aplike.',false,null,null,4),
 ('professionals','references','textarea','Références professionnelles','Referans pwofesyonèl',null,null,false,null,null,5),
 ('professionals','responsibilities','textarea','Responsabilités dans le projet','Responsablite nan pwojè a',null,null,false,null,null,6),
 ('professionals','other_professionals','textarea','Autres ingénieurs / bureaux d''études','Lòt enjenyè / biwo etid','Nom, spécialité, coordonnées.','Non, espesyalite, kontak.',false,null,null,7),
 ('works_info','company','text','Entreprise','Antrepriz',null,null,false,null,null,1),
 ('works_info','start_date','date','Date de début des travaux','Dat kòmansman travay',null,null,false,null,null,2),
 ('works_info','duration','text','Durée prévue','Konbyen tan',null,null,false,null,null,3),
 ('works_info','means','textarea','Moyens et méthodes prévus','Mwayen ak metòd',null,null,false,null,null,4),
 ('works_info','site_manager','text','Responsable du chantier','Responsab chantye a',null,null,false,null,null,5)
) v(form_code, key, type, label_fr, label_ht, help_fr, help_ht, required, options, validation, position)
on v.form_code = f.code;

-- ---------------------------------------------------------------- modèles de correspondance (gabarits neutres)
insert into public.correspondence_templates (code, kind, lang, title, subject, body, requires_response, default_response_days) values
('permit_request','private','fr','Lettre de demande de permis de construire','Demande de permis de construire — {{reference}}',
 E'Madame, Monsieur,\n\nJe soumets à votre examen la demande de permis de construire pour le projet « {{projet}} », situé dans la commune de {{commune}}.\n\nLe dossier, enregistré sous la référence {{reference}} le {{date}}, comprend les formulaires et pièces déposés sur la plateforme BATI-HAÏTI.\n\nJe reste à votre disposition pour tout complément.\n\n{{demandeur}}',false,null),
('receipt_ack','official','fr','Accusé de réception du dossier','Accusé de réception — {{reference}}',
 E'[Texte à valider par l''institution]\n\nNous accusons réception de votre dossier {{reference}}.',false,null),
('incomplete_notice','official','fr','Avis de dossier incomplet','Dossier incomplet — {{reference}}',
 E'[Texte à valider par l''institution]\n\nVotre dossier {{reference}} est incomplet. Pièces manquantes :\n- ',true,null),
('documents_request','official','fr','Demande de pièces complémentaires','Demande de pièces complémentaires — {{reference}}',
 E'[Texte à valider par l''institution]\n\nMerci de fournir les pièces suivantes :\n- ',true,null),
('plan_correction','official','fr','Notification de correction des plans','Correction des plans — {{reference}}',
 E'[Texte à valider par l''institution]\n\nLes plans doivent être corrigés sur les points suivants :\n- ',true,null),
('technical_opinion_request','official','fr','Demande d''avis technique','Demande d''avis technique — {{reference}}',
 E'[Texte à valider par l''institution]\n\nNous sollicitons votre avis technique sur le dossier {{reference}}.',true,null),
('ministry_forward','official','fr','Transmission de dossier à un ministère','Transmission du dossier {{reference}}',
 E'[Texte à valider par l''institution]\n\nNous vous transmettons le dossier {{reference}} pour examen.',true,null),
('opinion_favorable','official','fr','Avis technique favorable','Avis technique favorable — {{reference}}',
 E'[Texte à valider par l''institution]\n\nAvis favorable.\nConditions éventuelles :\n',false,null),
('opinion_unfavorable','official','fr','Avis technique défavorable','Avis technique défavorable — {{reference}}',
 E'[Texte à valider par l''institution]\n\nAvis défavorable pour les motifs suivants :\n',false,null),
('inspection_invitation','official','fr','Invitation à une inspection','Visite du terrain — {{reference}}',
 E'[Texte à valider par l''institution]\n\nUne visite du terrain est prévue le … à …',true,null),
('visit_report','official','fr','Rapport de visite','Rapport de visite — {{reference}}',
 E'[Texte à valider par l''institution]\n\nConstats :\n',false,null),
('decision_notice','official','fr','Notification de décision','Notification de décision — {{reference}}',
 E'[Texte à valider par l''autorité compétente]\n\nDécision n° {{numero}} du {{date}}.\n\n{{motifs}}',false,null),
('refusal_notice','official','fr','Notification de rejet motivé','Notification de refus — {{reference}}',
 E'[Texte à valider par l''autorité compétente]\n\nPar décision n° {{numero}} du {{date}}, l''autorité compétente a refusé la demande {{reference}} relative au projet « {{projet}} ».\n\nMotifs :\n{{motifs}}\n\nLa décision signée est jointe.',false,null),
('authorization_notice','official','fr','Notification de validation ou d''autorisation','Notification d''autorisation — {{reference}}',
 E'[Texte à valider par l''autorité compétente]\n\nPar décision n° {{numero}} du {{date}}, l''autorité compétente a approuvé la demande {{reference}} relative au projet « {{projet}} ».\n\n{{motifs}}\n\nConditions : {{conditions}}\n\nLa décision signée est jointe et seule fait foi.',false,null),
('free','private','fr','Correspondance libre','','',false,null);

-- >>> supabase/migrations/20261219000005_grants.sql
-- =====================================================================
-- BATI-HAÏTI — Migration 5 : droits d'accès PostgreSQL (GRANT)
-- Les projets Supabase récents n'accordent plus automatiquement l'accès
-- aux tables et fonctions du schéma public. Ces droits ouvrent la porte ;
-- ce sont les règles RLS (migration 2) qui décident ligne par ligne.
-- Toutes les tables ont la RLS activée : sans règle, aucun accès.
-- =====================================================================

grant usage on schema public to anon, authenticated, service_role;

-- Visiteurs non connectés : uniquement les référentiels publics.
grant select on public.departments, public.municipalities, public.project_types to anon;

-- Utilisateurs connectés : accès filtré par la RLS.
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- Rôle serveur (jamais utilisé par l'application web).
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
grant execute on all functions in schema public to service_role;

-- Fonctions : fermées à tous (y compris PUBLIC et visiteurs), puis ouvertes
-- aux seuls utilisateurs connectés (RPC et fonctions des règles RLS).
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;

-- Les fonctions internes (préfixe _) et les déclencheurs restent fermés.
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and (p.proname like '\_%' or p.proname in
             ('handle_new_user','forbid_mutation','protect_professional','protect_profile'))
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
  end loop;
end $$;
