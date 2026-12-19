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
