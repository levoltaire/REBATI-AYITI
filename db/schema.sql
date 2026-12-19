-- =====================================================================
-- BATI-HAÏTI — Schéma de référence PostgreSQL 16 + PostGIS 3
-- Étape 3. Ce fichier sert de spécification ; en production le schéma
-- est appliqué par les migrations Alembic qui en sont dérivées.
-- Conventions : clés UUID, horodatages timestamptz (UTC), suppression
-- logique (deleted_at) pour les données métier, jamais de DELETE sur
-- les tables d'historique.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;   -- gen_random_uuid()
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS citext;

-- ---------------------------------------------------------------------
-- Types énumérés
-- ---------------------------------------------------------------------
CREATE TYPE org_type AS ENUM ('municipality', 'ministry', 'public_agency',
  'architecture_firm', 'engineering_firm', 'construction_company', 'platform');

CREATE TYPE application_status AS ENUM (
  'draft', 'submitted', 'received', 'under_verification', 'incomplete',
  'documents_requested', 'waiting_owner', 'waiting_architect',
  'waiting_contractor', 'technical_analysis', 'forwarded_to_ministry',
  'waiting_institutional_opinion', 'inspection_to_schedule',
  'inspection_done', 'waiting_decision', 'approved_by_authority',
  'refused_by_authority', 'archived');

CREATE TYPE member_role AS ENUM ('owner', 'co_owner', 'representative',
  'architect', 'engineer', 'contractor', 'consultant');

CREATE TYPE member_status AS ENUM ('invited', 'active', 'declined', 'removed');

CREATE TYPE doc_scan_status AS ENUM ('pending', 'clean', 'infected', 'error');

CREATE TYPE correspondence_kind AS ENUM ('private', 'official');

CREATE TYPE recipient_type AS ENUM ('to', 'cc');

CREATE TYPE review_opinion AS ENUM ('favorable', 'favorable_with_conditions',
  'unfavorable', 'not_competent');

CREATE TYPE decision_outcome AS ENUM ('approved', 'refused');

CREATE TYPE field_type AS ENUM ('text', 'textarea', 'number', 'date',
  'select', 'multiselect', 'checkbox', 'radio', 'phone', 'email',
  'file', 'signature', 'geo_point', 'geo_polygon', 'section_title');

-- ---------------------------------------------------------------------
-- Territoire et organisations
-- ---------------------------------------------------------------------
CREATE TABLE departments (                       -- 10 départements d'Haïti
  id          smallserial PRIMARY KEY,
  code        text UNIQUE NOT NULL,
  name_fr     text NOT NULL,
  name_ht     text NOT NULL
);

CREATE TABLE municipalities (                    -- communes
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id smallint NOT NULL REFERENCES departments(id),
  code          text UNIQUE NOT NULL,            -- code officiel IHSI, à confirmer
  name          text NOT NULL,
  is_active     boolean NOT NULL DEFAULT false,  -- ouverte au dépôt sur la plateforme
  boundary      geometry(MultiPolygon, 4326),    -- limite, si source autorisée
  settings      jsonb NOT NULL DEFAULT '{}',     -- délais, options (allow_professional_submission…)
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX municipalities_boundary_gix ON municipalities USING gist (boundary);

CREATE TABLE communal_sections (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  municipality_id uuid NOT NULL REFERENCES municipalities(id),
  name            text NOT NULL,
  boundary        geometry(MultiPolygon, 4326),
  UNIQUE (municipality_id, name)
);

CREATE TABLE organizations (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  type            org_type NOT NULL,
  name            text NOT NULL,
  legal_id        text,                          -- NIF / patente, si applicable
  municipality_id uuid REFERENCES municipalities(id),  -- pour type = municipality
  address         text,
  phone           text,
  email           citext,
  logo_document_id uuid,                         -- FK ajoutée après documents
  is_verified     boolean NOT NULL DEFAULT false,
  created_at      timestamptz NOT NULL DEFAULT now(),
  deleted_at      timestamptz,
  CHECK (type <> 'municipality' OR municipality_id IS NOT NULL)
);
CREATE UNIQUE INDEX organizations_one_mairie_per_commune
  ON organizations (municipality_id) WHERE type = 'municipality' AND deleted_at IS NULL;

-- Ministères / organismes consultables (configurés par l'admin)
CREATE TABLE institutions (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid UNIQUE NOT NULL REFERENCES organizations(id),
  acronym         text,
  competence      text,                          -- description libre du domaine de compétence
  is_active       boolean NOT NULL DEFAULT true
);

CREATE TABLE services (                          -- services internes (urbanisme, génie…)
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations(id),
  name            text NOT NULL,
  UNIQUE (organization_id, name)
);

-- ---------------------------------------------------------------------
-- Utilisateurs, rôles, permissions
-- ---------------------------------------------------------------------
CREATE TABLE users (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email           citext UNIQUE,
  phone           text UNIQUE,
  password_hash   text NOT NULL,                 -- Argon2id
  first_name      text NOT NULL,
  last_name       text NOT NULL,
  birth_date      date,
  address         text,
  secondary_contact text,
  preferred_lang  text NOT NULL DEFAULT 'fr' CHECK (preferred_lang IN ('fr','ht')),
  totp_secret_enc bytea,                         -- chiffré applicativement
  is_active       boolean NOT NULL DEFAULT true,
  email_verified_at timestamptz,
  failed_logins   int NOT NULL DEFAULT 0,
  locked_until    timestamptz,
  last_login_at   timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  deleted_at      timestamptz,
  CHECK (email IS NOT NULL OR phone IS NOT NULL)
);

CREATE TABLE sessions (                          -- jetons de rafraîchissement
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         uuid NOT NULL REFERENCES users(id),
  token_hash      bytea UNIQUE NOT NULL,
  device_label    text,
  ip              inet,
  created_at      timestamptz NOT NULL DEFAULT now(),
  expires_at      timestamptz NOT NULL,
  revoked_at      timestamptz,
  replaced_by     uuid REFERENCES sessions(id)
);
CREATE INDEX sessions_user_idx ON sessions (user_id) WHERE revoked_at IS NULL;

CREATE TABLE roles (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code            text UNIQUE NOT NULL,
  name_fr         text NOT NULL,
  name_ht         text NOT NULL,
  org_type        org_type,                      -- type d'organisation où il s'applique (NULL = personnel)
  is_system       boolean NOT NULL DEFAULT false,
  requires_2fa    boolean NOT NULL DEFAULT false
);

CREATE TABLE permissions (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code            text UNIQUE NOT NULL,          -- ex. 'decision.issue'
  description     text NOT NULL
);

CREATE TABLE role_permissions (
  role_id         uuid NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
  permission_id   uuid NOT NULL REFERENCES permissions(id) ON DELETE CASCADE,
  scope           text NOT NULL DEFAULT 'organization'
                  CHECK (scope IN ('own','assigned','organization','global')),
  PRIMARY KEY (role_id, permission_id)
);

CREATE TABLE user_roles (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         uuid NOT NULL REFERENCES users(id),
  role_id         uuid NOT NULL REFERENCES roles(id),
  organization_id uuid REFERENCES organizations(id),
  service_id      uuid REFERENCES services(id),
  job_title       text,                          -- fonction affichée sur les lettres
  granted_by      uuid REFERENCES users(id),
  granted_at      timestamptz NOT NULL DEFAULT now(),
  revoked_at      timestamptz
);
CREATE UNIQUE INDEX user_roles_active_uq
  ON user_roles (user_id, role_id, COALESCE(organization_id, '00000000-0000-0000-0000-000000000000'))
  WHERE revoked_at IS NULL;
CREATE INDEX user_roles_org_idx ON user_roles (organization_id) WHERE revoked_at IS NULL;

-- Profil professionnel (architecte, ingénieur, constructeur)
CREATE TABLE professionals (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id           uuid UNIQUE NOT NULL REFERENCES users(id),
  organization_id   uuid REFERENCES organizations(id),
  profession        text NOT NULL CHECK (profession IN ('architect','engineer','contractor','technician','design_office')),
  specialty         text,
  registration_body text,                        -- ordre / association : à confirmer
  registration_no   text,
  qualifications    text,
  references_text   text,
  verification_status text NOT NULL DEFAULT 'pending'
                    CHECK (verification_status IN ('pending','verified','rejected','expired')),
  verified_by       uuid REFERENCES users(id),
  verified_at       timestamptz,
  created_at        timestamptz NOT NULL DEFAULT now()
);

-- Signataires habilités à émettre des lettres officielles / décisions
CREATE TABLE signatories (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES organizations(id),
  user_id         uuid NOT NULL REFERENCES users(id),
  title           text NOT NULL,                 -- « Maire principal », « Directeur de l'urbanisme »…
  template_codes  text[] NOT NULL DEFAULT '{}',  -- modèles qu'il peut signer ; {} = aucun
  can_issue_decisions boolean NOT NULL DEFAULT false,
  signature_image_document_id uuid,
  valid_from      date NOT NULL DEFAULT current_date,
  valid_to        date,
  delegated_by    uuid REFERENCES users(id),
  UNIQUE (organization_id, user_id, valid_from)
);

-- ---------------------------------------------------------------------
-- Réglementation et configuration (données, jamais en dur)
-- ---------------------------------------------------------------------
CREATE TABLE regulations (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  municipality_id uuid REFERENCES municipalities(id),  -- NULL = national
  reference       text NOT NULL,                 -- ex. référence du texte officiel
  title           text NOT NULL,
  source_url      text,
  source_document_id uuid,
  verified_by     uuid REFERENCES users(id),     -- personne ayant vérifié la source
  verified_at     timestamptz,
  effective_from  date,
  effective_to    date,
  notes           text
);

CREATE TABLE project_types (
  id        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code      text UNIQUE NOT NULL,                -- residential, commercial, …
  name_fr   text NOT NULL,
  name_ht   text NOT NULL
);

CREATE TABLE document_categories (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code              text UNIQUE NOT NULL,        -- site_plan, mass_plan, structure_plan, id_card…
  name_fr           text NOT NULL,
  name_ht           text NOT NULL,
  confidentiality   text NOT NULL DEFAULT 'project'
                    CHECK (confidentiality IN ('project','confidential_owner','institution_only')),
  allowed_mime      text[] NOT NULL DEFAULT '{application/pdf,image/jpeg,image/png}',
  max_size_mb       int NOT NULL DEFAULT 25
);

-- Pièces requises : par commune × type de projet × règle vérifiée
CREATE TABLE requirements (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  municipality_id   uuid REFERENCES municipalities(id),  -- NULL = toutes
  project_type_id   uuid REFERENCES project_types(id),   -- NULL = tous
  document_category_id uuid NOT NULL REFERENCES document_categories(id),
  regulation_id     uuid REFERENCES regulations(id),     -- fondement ; NULL = « non vérifié »
  is_mandatory      boolean NOT NULL DEFAULT true,
  condition         jsonb,                        -- ex. {"field":"floors","op":">=","value":3}
  responsible_role  member_role,                  -- qui doit la fournir
  status            text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','published','retired')),
  created_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX requirements_lookup_idx ON requirements (municipality_id, project_type_id) WHERE status = 'published';

-- ---------------------------------------------------------------------
-- Formulaires dynamiques
-- ---------------------------------------------------------------------
CREATE TABLE forms (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code            text NOT NULL,                 -- owner_identification, parcel, project_description…
  version         int  NOT NULL DEFAULT 1,
  municipality_id uuid REFERENCES municipalities(id),
  project_type_id uuid REFERENCES project_types(id),
  title_fr        text NOT NULL,
  title_ht        text NOT NULL,
  step_order      int  NOT NULL,
  filled_by       member_role[] NOT NULL,        -- qui peut remplir
  status          text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','published','retired')),
  published_at    timestamptz,
  UNIQUE NULLS NOT DISTINCT (code, version, municipality_id, project_type_id)
);

CREATE TABLE form_fields (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  form_id         uuid NOT NULL REFERENCES forms(id) ON DELETE CASCADE,
  key             text NOT NULL,                 -- clé machine stable
  type            field_type NOT NULL,
  label_fr        text NOT NULL,
  label_ht        text NOT NULL,
  help_fr         text,
  help_ht         text,
  required        boolean NOT NULL DEFAULT false,
  options         jsonb,                         -- [{value, label_fr, label_ht}]
  validation      jsonb,                         -- {min, max, pattern, maxLength}
  visible_if      jsonb,                         -- condition d'affichage
  document_category_id uuid REFERENCES document_categories(id),  -- pour type = file
  position        int NOT NULL,
  UNIQUE (form_id, key)
);

-- ---------------------------------------------------------------------
-- Projets, parcelles, membres
-- ---------------------------------------------------------------------
CREATE TABLE parcels (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  municipality_id uuid NOT NULL REFERENCES municipalities(id),
  communal_section_id uuid REFERENCES communal_sections(id),
  locality        text,
  address         text,
  cadastral_ref   text,                          -- si disponible
  area_m2         numeric(12,2) CHECK (area_m2 > 0),
  dimensions      text,
  land_nature     text,
  location        geometry(Point, 4326),
  boundary        geometry(Polygon, 4326),       -- tracé déclaré par le demandeur
  boundary_source text NOT NULL DEFAULT 'declared'
                  CHECK (boundary_source IN ('declared','surveyor','official_layer')),
  created_by      uuid NOT NULL REFERENCES users(id),
  created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX parcels_location_gix ON parcels USING gist (location);
CREATE INDEX parcels_muni_idx ON parcels (municipality_id);

CREATE TABLE projects (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name            text NOT NULL,
  parcel_id       uuid REFERENCES parcels(id),
  project_type_id uuid REFERENCES project_types(id),
  works_nature    text CHECK (works_nature IN ('new','renovation','extension','demolition','other')),
  usage           text CHECK (usage IN ('residential','commercial','industrial','institutional','mixed','other')),
  floors          int CHECK (floors >= 0),
  built_area_m2   numeric(12,2),
  height_m        numeric(6,2),
  description     text,
  budget_estimate numeric(14,2),
  budget_currency text NOT NULL DEFAULT 'HTG' CHECK (budget_currency IN ('HTG','USD')),
  planned_start   date,
  duration_months int,
  created_by      uuid NOT NULL REFERENCES users(id),
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  deleted_at      timestamptz
);

CREATE TABLE project_members (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id      uuid NOT NULL REFERENCES projects(id),
  user_id         uuid REFERENCES users(id),     -- NULL tant que l'invité n'a pas de compte
  invited_email   citext,
  role            member_role NOT NULL,
  responsibilities text,
  status          member_status NOT NULL DEFAULT 'invited',
  invited_by      uuid REFERENCES users(id),
  invitation_token_hash bytea,
  invited_at      timestamptz NOT NULL DEFAULT now(),
  responded_at    timestamptz,
  CHECK (user_id IS NOT NULL OR invited_email IS NOT NULL)
);
CREATE UNIQUE INDEX project_members_active_uq ON project_members (project_id, user_id, role)
  WHERE status IN ('invited','active');
CREATE INDEX project_members_user_idx ON project_members (user_id) WHERE status = 'active';

-- ---------------------------------------------------------------------
-- Dossiers (demandes de permis)
-- ---------------------------------------------------------------------
CREATE SEQUENCE application_seq;

CREATE TABLE applications (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id      uuid NOT NULL REFERENCES projects(id),
  municipality_id uuid NOT NULL REFERENCES municipalities(id),  -- figé à la soumission
  reference       text UNIQUE,                   -- ex. BH-DEL-2026-000123, attribué à la soumission
  status          application_status NOT NULL DEFAULT 'draft',
  applicant_capacity text CHECK (applicant_capacity IN ('owner','representative','agent')),
  submitted_by    uuid REFERENCES users(id),
  submitted_at    timestamptz,
  response_due_at timestamptz,                   -- délai en cours (pièces, avis…)
  version         int NOT NULL DEFAULT 1,        -- verrou optimiste (hors-ligne)
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (status = 'draft' OR reference IS NOT NULL)
);
CREATE INDEX applications_muni_status_idx ON applications (municipality_id, status);
CREATE INDEX applications_project_idx ON applications (project_id);

-- Affectations : agent de la mairie, ou transmission à une institution
CREATE TABLE application_assignments (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  application_id  uuid NOT NULL REFERENCES applications(id),
  organization_id uuid NOT NULL REFERENCES organizations(id),
  service_id      uuid REFERENCES services(id),
  assignee_id     uuid REFERENCES users(id),     -- NULL = toute l'institution
  purpose         text NOT NULL CHECK (purpose IN ('instruction','technical_review','inspection','decision','information')),
  shared_categories text[],                      -- catégories de pièces visibles (NULL = toutes non confidentielles)
  assigned_by     uuid NOT NULL REFERENCES users(id),
  assigned_at     timestamptz NOT NULL DEFAULT now(),
  due_at          timestamptz,
  closed_at       timestamptz
);
CREATE INDEX assignments_org_open_idx ON application_assignments (organization_id) WHERE closed_at IS NULL;
CREATE INDEX assignments_user_open_idx ON application_assignments (assignee_id) WHERE closed_at IS NULL;

CREATE TABLE form_submissions (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  application_id  uuid NOT NULL REFERENCES applications(id),
  form_id         uuid NOT NULL REFERENCES forms(id),
  data            jsonb NOT NULL DEFAULT '{}',
  is_complete     boolean NOT NULL DEFAULT false,
  version         int NOT NULL DEFAULT 1,
  updated_by      uuid REFERENCES users(id),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (application_id, form_id)
);

-- ---------------------------------------------------------------------
-- Documents
-- ---------------------------------------------------------------------
CREATE TABLE documents (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id      uuid REFERENCES projects(id),
  application_id  uuid REFERENCES applications(id),
  organization_id uuid REFERENCES organizations(id),   -- documents institutionnels (logo, signature)
  category_id     uuid REFERENCES document_categories(id),
  title           text NOT NULL,
  current_version_id uuid,                       -- FK ajoutée plus bas
  uploaded_by     uuid NOT NULL REFERENCES users(id),
  created_at      timestamptz NOT NULL DEFAULT now(),
  deleted_at      timestamptz,
  CHECK (project_id IS NOT NULL OR organization_id IS NOT NULL)
);
CREATE INDEX documents_app_idx ON documents (application_id) WHERE deleted_at IS NULL;

CREATE TABLE document_versions (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id     uuid NOT NULL REFERENCES documents(id),
  version_no      int NOT NULL,
  storage_key     text UNIQUE NOT NULL,          -- clé S3, jamais exposée
  original_name   text NOT NULL,
  mime_type       text NOT NULL,                 -- détecté (magic bytes), pas déclaré
  size_bytes      bigint NOT NULL CHECK (size_bytes > 0),
  sha256          bytea NOT NULL,
  scan_status     doc_scan_status NOT NULL DEFAULT 'pending',
  scanned_at      timestamptz,
  ocr_text        text,
  ocr_suggestions jsonb,                         -- propositions IA, à confirmer par l'utilisateur
  legibility_flag boolean,                       -- signalé illisible par l'analyse
  uploaded_by     uuid NOT NULL REFERENCES users(id),
  uploaded_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (document_id, version_no)
);
ALTER TABLE documents ADD CONSTRAINT documents_current_version_fk
  FOREIGN KEY (current_version_id) REFERENCES document_versions(id);
ALTER TABLE organizations ADD CONSTRAINT organizations_logo_fk
  FOREIGN KEY (logo_document_id) REFERENCES documents(id);
ALTER TABLE signatories ADD CONSTRAINT signatories_image_fk
  FOREIGN KEY (signature_image_document_id) REFERENCES documents(id);
ALTER TABLE regulations ADD CONSTRAINT regulations_source_fk
  FOREIGN KEY (source_document_id) REFERENCES documents(id);

-- ---------------------------------------------------------------------
-- Workflow
-- ---------------------------------------------------------------------
CREATE TABLE workflow_steps (                    -- étapes affichées sur la timeline
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  municipality_id uuid REFERENCES municipalities(id),  -- NULL = circuit par défaut
  status          application_status NOT NULL,
  label_fr        text NOT NULL,
  label_ht        text NOT NULL,
  public_label_fr text NOT NULL,                 -- libellé compréhensible par le propriétaire
  public_label_ht text NOT NULL,
  position        int NOT NULL,
  default_delay_days int,                        -- NULL tant que non confirmé officiellement
  UNIQUE NULLS NOT DISTINCT (municipality_id, status)
);

CREATE TABLE workflow_transitions (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  municipality_id uuid REFERENCES municipalities(id),  -- NULL = par défaut
  from_status     application_status NOT NULL,
  to_status       application_status NOT NULL,
  permission_code text NOT NULL REFERENCES permissions(code),
  comment_required boolean NOT NULL DEFAULT false,
  document_required boolean NOT NULL DEFAULT false,
  auto_template_code text,                       -- lettre générée automatiquement
  UNIQUE NULLS NOT DISTINCT (municipality_id, from_status, to_status)
);

CREATE TABLE status_history (                    -- append-only
  id              bigserial PRIMARY KEY,
  application_id  uuid NOT NULL REFERENCES applications(id),
  from_status     application_status,
  to_status       application_status NOT NULL,
  changed_by      uuid NOT NULL REFERENCES users(id),
  acting_org_id   uuid REFERENCES organizations(id),
  comment         text,
  document_ids    uuid[] NOT NULL DEFAULT '{}',
  correspondence_id uuid,
  changed_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX status_history_app_idx ON status_history (application_id, changed_at);

CREATE TABLE technical_reviews (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  application_id  uuid NOT NULL REFERENCES applications(id),
  organization_id uuid NOT NULL REFERENCES organizations(id),
  assignment_id   uuid REFERENCES application_assignments(id),
  author_id       uuid NOT NULL REFERENCES users(id),
  opinion         review_opinion,
  summary         text,
  conditions      text,
  report_document_id uuid REFERENCES documents(id),
  signed_by       uuid REFERENCES users(id),     -- signataire habilité
  signed_at       timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (signed_at IS NULL OR (opinion IS NOT NULL AND signed_by IS NOT NULL))
);

CREATE TABLE inspections (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  application_id  uuid NOT NULL REFERENCES applications(id),
  organization_id uuid NOT NULL REFERENCES organizations(id),
  inspector_id    uuid REFERENCES users(id),
  scheduled_at    timestamptz,
  done_at         timestamptz,
  location        geometry(Point, 4326),         -- position GPS relevée sur place
  findings        text,
  report_document_id uuid REFERENCES documents(id),
  status          text NOT NULL DEFAULT 'scheduled' CHECK (status IN ('to_schedule','scheduled','done','cancelled'))
);

CREATE TABLE decisions (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  application_id  uuid UNIQUE NOT NULL REFERENCES applications(id),
  organization_id uuid NOT NULL REFERENCES organizations(id),  -- autorité compétente
  outcome         decision_outcome NOT NULL,
  reasons         text NOT NULL,                 -- motivation (obligatoire, surtout si refus)
  conditions      text,
  official_number text,                          -- numéro attribué par l'autorité
  signed_document_id uuid NOT NULL REFERENCES documents(id),
  signatory_id    uuid NOT NULL REFERENCES signatories(id),
  decided_at      timestamptz NOT NULL,
  recorded_by     uuid NOT NULL REFERENCES users(id),
  recorded_at     timestamptz NOT NULL DEFAULT now(),
  valid_until     date                           -- si l'autorité fixe une validité
);

-- ---------------------------------------------------------------------
-- Correspondances
-- ---------------------------------------------------------------------
CREATE TABLE correspondence_templates (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code            text NOT NULL,                 -- permit_request, receipt_ack, incomplete_notice…
  organization_id uuid REFERENCES organizations(id),  -- NULL = modèle de base
  kind            correspondence_kind NOT NULL,
  lang            text NOT NULL CHECK (lang IN ('fr','ht')),
  subject         text NOT NULL,
  body_html       text NOT NULL,                 -- variables {{application.reference}}…
  requires_signatory boolean NOT NULL DEFAULT false,
  requires_response boolean NOT NULL DEFAULT false,
  default_response_days int,
  version         int NOT NULL DEFAULT 1,
  is_active       boolean NOT NULL DEFAULT true,
  UNIQUE NULLS NOT DISTINCT (code, organization_id, lang, version)
);

CREATE TABLE correspondences (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reference       text UNIQUE NOT NULL,          -- ex. MDEL/URB/2026/00042 ou BH-COR-2026-000981
  application_id  uuid REFERENCES applications(id),
  project_id      uuid REFERENCES projects(id),
  thread_id       uuid REFERENCES correspondences(id),     -- premier message du fil
  in_reply_to_id  uuid REFERENCES correspondences(id),
  forwarded_from_id uuid REFERENCES correspondences(id),
  template_id     uuid REFERENCES correspondence_templates(id),
  kind            correspondence_kind NOT NULL,
  sender_id       uuid NOT NULL REFERENCES users(id),
  sender_org_id   uuid REFERENCES organizations(id),       -- obligatoire si officielle
  signatory_id    uuid REFERENCES signatories(id),         -- obligatoire si officielle signée
  subject         text NOT NULL,
  body            text NOT NULL,
  action_required boolean NOT NULL DEFAULT false,
  response_due_at timestamptz,
  pdf_document_id uuid REFERENCES documents(id),
  status          text NOT NULL DEFAULT 'sent' CHECK (status IN ('draft','pending_signature','sent')),
  sent_at         timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (kind = 'private' OR sender_org_id IS NOT NULL),
  CHECK (kind = 'private' OR status <> 'sent' OR signatory_id IS NOT NULL)
);
CREATE INDEX correspondences_app_idx ON correspondences (application_id, sent_at);
CREATE INDEX correspondences_thread_idx ON correspondences (thread_id);
ALTER TABLE status_history ADD CONSTRAINT status_history_corr_fk
  FOREIGN KEY (correspondence_id) REFERENCES correspondences(id);

CREATE TABLE correspondence_recipients (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  correspondence_id uuid NOT NULL REFERENCES correspondences(id),
  recipient_user_id uuid REFERENCES users(id),
  recipient_org_id  uuid REFERENCES organizations(id),   -- envoi à un service / une institution
  type              recipient_type NOT NULL DEFAULT 'to',
  delivered_at      timestamptz,
  first_read_at     timestamptz,                 -- accusé de lecture
  read_by           uuid REFERENCES users(id),   -- qui a lu, si destinataire = organisation
  acknowledged_at   timestamptz,                 -- accusé de réception explicite
  responded_at      timestamptz,
  CHECK (recipient_user_id IS NOT NULL OR recipient_org_id IS NOT NULL)
);
CREATE INDEX corr_recipients_user_idx ON correspondence_recipients (recipient_user_id, first_read_at);
CREATE INDEX corr_recipients_org_idx  ON correspondence_recipients (recipient_org_id, first_read_at);

CREATE TABLE correspondence_attachments (
  correspondence_id uuid NOT NULL REFERENCES correspondences(id),
  document_id       uuid NOT NULL REFERENCES documents(id),
  PRIMARY KEY (correspondence_id, document_id)
);

CREATE TABLE correspondence_reads (            -- historique de consultation (append-only)
  id                bigserial PRIMARY KEY,
  correspondence_id uuid NOT NULL REFERENCES correspondences(id),
  user_id           uuid NOT NULL REFERENCES users(id),
  read_at           timestamptz NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------
-- Signatures, notifications, audit
-- ---------------------------------------------------------------------
CREATE TABLE signatures (                        -- consentements et signatures électroniques
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         uuid NOT NULL REFERENCES users(id),
  signatory_id    uuid REFERENCES signatories(id),      -- si signature institutionnelle
  subject_type    text NOT NULL CHECK (subject_type IN ('application_declaration','correspondence','review','decision','document')),
  subject_id      uuid NOT NULL,
  method          text NOT NULL CHECK (method IN ('consent_checkbox','otp_sms','otp_email','drawn','qualified_certificate')),
  statement       text NOT NULL,                 -- texte exact accepté
  content_sha256  bytea NOT NULL,                -- empreinte du contenu signé
  ip              inet,
  user_agent      text,
  signed_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX signatures_subject_idx ON signatures (subject_type, subject_id);

CREATE TABLE notifications (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         uuid NOT NULL REFERENCES users(id),
  type            text NOT NULL,                 -- status_changed, new_correspondence, documents_requested…
  title           text NOT NULL,
  body            text,
  link            text,                          -- chemin interne de l'app
  application_id  uuid REFERENCES applications(id),
  channels        text[] NOT NULL DEFAULT '{in_app}',
  sent_email_at   timestamptz,
  sent_push_at    timestamptz,
  sent_sms_at     timestamptz,
  read_at         timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX notifications_user_unread_idx ON notifications (user_id, created_at DESC) WHERE read_at IS NULL;

CREATE TABLE push_tokens (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    uuid NOT NULL REFERENCES users(id),
  token      text UNIQUE NOT NULL,
  platform   text NOT NULL CHECK (platform IN ('ios','android','web')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE audit_logs (                        -- append-only, partitionnable par mois
  id              bigserial PRIMARY KEY,
  occurred_at     timestamptz NOT NULL DEFAULT now(),
  actor_id        uuid REFERENCES users(id),
  actor_org_id    uuid REFERENCES organizations(id),
  action          text NOT NULL,                 -- login, document.download, status.change…
  entity_type     text NOT NULL,
  entity_id       text,
  application_id  uuid,
  ip              inet,
  user_agent      text,
  details         jsonb NOT NULL DEFAULT '{}'
);
CREATE INDEX audit_logs_entity_idx ON audit_logs (entity_type, entity_id);
CREATE INDEX audit_logs_actor_idx ON audit_logs (actor_id, occurred_at DESC);
CREATE INDEX audit_logs_app_idx ON audit_logs (application_id, occurred_at DESC);

-- Les tables d'historique refusent UPDATE et DELETE, même pour l'application.
CREATE FUNCTION forbid_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Table % en insertion seule', TG_TABLE_NAME;
END $$;
CREATE TRIGGER audit_logs_immutable BEFORE UPDATE OR DELETE ON audit_logs
  FOR EACH ROW EXECUTE FUNCTION forbid_mutation();
CREATE TRIGGER status_history_immutable BEFORE UPDATE OR DELETE ON status_history
  FOR EACH ROW EXECUTE FUNCTION forbid_mutation();
CREATE TRIGGER signatures_immutable BEFORE UPDATE OR DELETE ON signatures
  FOR EACH ROW EXECUTE FUNCTION forbid_mutation();
CREATE TRIGGER correspondence_reads_immutable BEFORE UPDATE OR DELETE ON correspondence_reads
  FOR EACH ROW EXECUTE FUNCTION forbid_mutation();

-- ---------------------------------------------------------------------
-- Row-Level Security (deuxième barrière derrière les contrôles de l'API)
-- L'API ouvre chaque transaction avec :
--   SET LOCAL app.user_id = '<uuid>';
-- ---------------------------------------------------------------------
CREATE FUNCTION app_user() RETURNS uuid LANGUAGE sql STABLE AS
  $$ SELECT nullif(current_setting('app.user_id', true), '')::uuid $$;

CREATE FUNCTION can_access_application(app_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER AS $$
  SELECT EXISTS (                                  -- membre actif du projet
    SELECT 1 FROM applications a
    JOIN project_members pm ON pm.project_id = a.project_id
    WHERE a.id = app_id AND pm.user_id = app_user() AND pm.status = 'active')
  OR EXISTS (                                      -- agent de la mairie de la commune (dossier soumis)
    SELECT 1 FROM applications a
    JOIN organizations o ON o.type = 'municipality' AND o.municipality_id = a.municipality_id
    JOIN user_roles ur ON ur.organization_id = o.id AND ur.revoked_at IS NULL
    WHERE a.id = app_id AND a.status <> 'draft' AND ur.user_id = app_user())
  OR EXISTS (                                      -- institution destinataire d'une transmission
    SELECT 1 FROM application_assignments aa
    JOIN user_roles ur ON ur.organization_id = aa.organization_id AND ur.revoked_at IS NULL
    WHERE aa.application_id = app_id AND ur.user_id = app_user());
$$;

ALTER TABLE applications ENABLE ROW LEVEL SECURITY;
CREATE POLICY applications_access ON applications
  USING (can_access_application(id));

ALTER TABLE documents ENABLE ROW LEVEL SECURITY;
CREATE POLICY documents_access ON documents USING (
  (application_id IS NOT NULL AND can_access_application(application_id))
  OR (application_id IS NULL AND project_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM project_members pm WHERE pm.project_id = documents.project_id
        AND pm.user_id = app_user() AND pm.status = 'active'))
  OR (organization_id IS NOT NULL));            -- logos, signatures : lecture contrôlée par l'API

ALTER TABLE status_history ENABLE ROW LEVEL SECURITY;
CREATE POLICY status_history_access ON status_history
  USING (can_access_application(application_id));
-- (Politiques équivalentes pour form_submissions, correspondences,
--  technical_reviews, inspections, decisions — générées par la migration.)
