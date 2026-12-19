-- =====================================================================
-- BATI-HAÏTI — Tests de sécurité et de workflow (à exécuter dans le SQL Editor)
--
-- Tout le scénario tourne dans un seul bloc qui se termine VOLONTAIREMENT
-- par une erreur : PostgreSQL annule alors toutes les données de test, et
-- le message d'erreur affiché contient le bilan.
--   « BILAN : 31/31 tests réussis »  → tout va bien
--   « ÉCHEC : … »                     → le test indiqué a échoué
-- =====================================================================
do $test$
declare
  a_owner uuid := gen_random_uuid(); b_owner uuid := gen_random_uuid();
  u_arch uuid := gen_random_uuid(); u_contr uuid := gen_random_uuid();
  u_rec uuid := gen_random_uuid(); u_tech uuid := gen_random_uuid();
  u_auth uuid := gen_random_uuid(); u_pv uuid := gen_random_uuid();
  u_min uuid := gen_random_uuid(); u_minlead uuid := gen_random_uuid();
  u_admin uuid := gen_random_uuid();
  sfx text := substr(md5(random()::text), 1, 6);
  v_delmas uuid; v_mdel uuid; v_mpv uuid; v_platform uuid; v_minorg uuid;
  r jsonb; v_app uuid; v_proj uuid; v_ref text; v_n int; v_txt text; v_review uuid;
  v_doc_dec uuid; v_doc_id uuid; v_member uuid; v_corr uuid;
  ok int := 0;

  -- changement d'identité (simule un utilisateur connecté via Supabase Auth)
  procedure_dummy int;
begin
  -- ---------------------------------------------------------- préparation (superutilisateur)
  insert into auth.users (id, email, aud, role, raw_user_meta_data) values
   (a_owner, 'a-'||sfx||'@test.ht','authenticated','authenticated','{"account_type":"owner","first_name":"Anne","last_name":"Proprio"}'),
   (b_owner, 'b-'||sfx||'@test.ht','authenticated','authenticated','{"account_type":"owner","first_name":"Bruno","last_name":"Autre"}'),
   (u_arch,  'r-'||sfx||'@test.ht','authenticated','authenticated','{"account_type":"architect","first_name":"Rose","last_name":"Archi"}'),
   (u_contr, 'c-'||sfx||'@test.ht','authenticated','authenticated','{"account_type":"contractor","first_name":"Carl","last_name":"Btp"}'),
   (u_rec,   'rec-'||sfx||'@test.ht','authenticated','authenticated','{"account_type":"public_agent","first_name":"Réa","last_name":"Reception"}'),
   (u_tech,  'tech-'||sfx||'@test.ht','authenticated','authenticated','{"account_type":"public_agent","first_name":"Tom","last_name":"Tech"}'),
   (u_auth,  'auth-'||sfx||'@test.ht','authenticated','authenticated','{"account_type":"public_agent","first_name":"Max","last_name":"Maire"}'),
   (u_pv,    'pv-'||sfx||'@test.ht','authenticated','authenticated','{"account_type":"public_agent","first_name":"Paul","last_name":"Petionville"}'),
   (u_min,   'min-'||sfx||'@test.ht','authenticated','authenticated','{"account_type":"public_agent","first_name":"Mia","last_name":"Ministere"}'),
   (u_minlead,'ml-'||sfx||'@test.ht','authenticated','authenticated','{"account_type":"public_agent","first_name":"Léo","last_name":"Lead"}'),
   (u_admin, 'adm-'||sfx||'@test.ht','authenticated','authenticated','{"account_type":"owner","first_name":"Ada","last_name":"Admin"}');

  select id into v_delmas from municipalities where code = 'DEL';
  v_mdel := mairie_of(v_delmas);
  v_mpv := mairie_of((select id from municipalities where code = 'PV'));
  select id into v_platform from organizations where type = 'platform' limit 1;
  if v_platform is null then
    insert into organizations (type, name) values ('platform', 'BATI-HAÏTI') returning id into v_platform;
  end if;
  insert into user_roles (user_id, role_code, organization_id) values (u_admin, 'platform_admin', v_platform);
  insert into organizations (type, name, ref_prefix) values ('ministry', 'Ministère TEST '||sfx, 'MTEST') returning id into v_minorg;
  insert into institutions (organization_id, acronym) values (v_minorg, 'MT');

  -- ---------------------------------------------------------- T1 inscription → profil + rôle
  if (select count(*) from profiles where id in (a_owner, u_arch, u_contr)) <> 3 then raise exception 'ÉCHEC T1 profils'; end if;
  if not exists (select 1 from user_roles where user_id = u_arch and role_code = 'architect') then raise exception 'ÉCHEC T1 rôle architecte'; end if;
  if exists (select 1 from user_roles where user_id = u_rec) then raise exception 'ÉCHEC T1 un agent public ne doit avoir aucun rôle avant habilitation'; end if;
  ok := ok + 1;

  -- ---------------------------------------------------------- T2 l'admin habilite les agents
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', u_admin, 'role', 'authenticated')::text, true);
  perform admin_grant_role('rec-'||sfx||'@test.ht', 'muni_reception', v_mdel, 'Agent de réception');
  perform admin_grant_role('tech-'||sfx||'@test.ht', 'muni_tech_lead', v_mdel, 'Responsable technique');
  perform admin_grant_role('auth-'||sfx||'@test.ht', 'muni_authority', v_mdel, 'Maire');
  perform admin_grant_role('pv-'||sfx||'@test.ht', 'muni_reception', v_mpv, 'Agent');
  perform admin_grant_role('min-'||sfx||'@test.ht', 'ministry_agent', v_minorg, 'Ingénieur');
  perform admin_grant_role('ml-'||sfx||'@test.ht', 'ministry_lead', v_minorg, 'Directeur');
  perform admin_set_signatory('ml-'||sfx||'@test.ht', v_minorg, 'Directeur technique', false, 'Arrêté TEST');
  ok := ok + 1;

  -- T3 un rôle municipal ne peut pas être donné dans un ministère
  begin
    perform admin_grant_role('rec-'||sfx||'@test.ht', 'muni_authority', v_minorg);
    raise exception 'ÉCHEC T3 rôle attribué dans la mauvaise organisation';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- ---------------------------------------------------------- T4 le propriétaire crée son projet
  perform set_config('request.jwt.claims', json_build_object('sub', a_owner, 'role', 'authenticated')::text, true);
  r := create_project(jsonb_build_object('name', 'Maison Test', 'municipality_id', v_delmas, 'project_type_code', 'residential'));
  v_app := (r->>'application_id')::uuid; v_proj := (r->>'project_id')::uuid;
  if (select status from applications where id = v_app) <> 'draft' then raise exception 'ÉCHEC T4'; end if;
  ok := ok + 1;

  -- T5 soumission refusée tant que les formulaires sont incomplets
  begin
    perform submit_application(v_app, 'owner', 'Je certifie.', true);
    raise exception 'ÉCHEC T5 soumission d''un dossier incomplet';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- T6 formulaires (sauvegarde + complétude + verrou de version)
  r := save_form(v_app, 'owner_identification', jsonb_build_object('last_name','Proprio','first_name','Anne',
        'address','Delmas 33','phone','+509 3700 0000','id_type','cin','id_number','X1','capacity','owner'), null);
  if not (r->>'is_complete')::boolean then raise exception 'ÉCHEC T6 complétude identification : %', r; end if;
  begin
    perform save_form(v_app, 'owner_identification', '{}'::jsonb, 99);
    raise exception 'ÉCHEC T6 conflit de version non détecté';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  perform save_form(v_app, 'parcel', jsonb_build_object('municipality_id', v_delmas, 'locality','Delmas 33',
        'address','Rue Test','area_m2','300','location', jsonb_build_object('lat',18.55,'lng',-72.30)), null);
  perform save_form(v_app, 'project_description', jsonb_build_object('project_name','Maison Test','project_type','residential',
        'works_nature','new','usage','residential','floors','2','built_area_m2','180','description','Maison familiale'), null);
  if (select lat from parcels where id = (select parcel_id from projects where id = v_proj)) <> 18.55 then raise exception 'ÉCHEC T6 synchronisation parcelle'; end if;
  ok := ok + 1;

  -- T7 invitations
  perform invite_member(v_proj, 'r-'||sfx||'@test.ht', 'architect', 'Plans');
  perform invite_member(v_proj, 'c-'||sfx||'@test.ht', 'contractor', 'Travaux');
  perform set_config('request.jwt.claims', json_build_object('sub', u_arch, 'role', 'authenticated')::text, true);
  select id into v_member from project_members where project_id = v_proj and user_id = u_arch;
  perform respond_invitation(v_member, true);
  perform save_form(v_app, 'professionals', jsonb_build_object('pro_name','Rose Archi'), null);
  perform set_config('request.jwt.claims', json_build_object('sub', u_contr, 'role', 'authenticated')::text, true);
  select id into v_member from project_members where project_id = v_proj and user_id = u_contr;
  perform respond_invitation(v_member, true);
  ok := ok + 1;

  -- T8 le constructeur ne peut pas remplir l'identification du propriétaire
  begin
    perform save_form(v_app, 'owner_identification', '{"last_name":"Pirate"}'::jsonb, null);
    raise exception 'ÉCHEC T8 constructeur a modifié l''identification';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- T9 pièce confidentielle : le constructeur ne la voit pas
  perform set_config('role', 'none', true);
  insert into storage.objects (bucket_id, name, owner) values ('documents', v_proj||'/id-'||sfx||'.pdf', a_owner);
  insert into storage.objects (bucket_id, name, owner) values ('documents', v_proj||'/dec-'||sfx||'.pdf', u_auth);
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', a_owner, 'role', 'authenticated')::text, true);
  v_doc_id := register_document(jsonb_build_object('project_id', v_proj, 'application_id', v_app, 'category_code', 'identity',
              'storage_path', v_proj||'/id-'||sfx||'.pdf', 'original_name', 'cin.pdf', 'mime_type', 'application/pdf', 'size_bytes', 1000));
  perform set_config('request.jwt.claims', json_build_object('sub', u_contr, 'role', 'authenticated')::text, true);
  if exists (select 1 from documents where id = v_doc_id) then raise exception 'ÉCHEC T9 constructeur voit la pièce d''identité'; end if;
  ok := ok + 1;

  -- T10 format refusé
  perform set_config('request.jwt.claims', json_build_object('sub', a_owner, 'role', 'authenticated')::text, true);
  begin
    perform register_document(jsonb_build_object('project_id', v_proj, 'application_id', v_app, 'category_code', 'calculation_notes',
              'storage_path', v_proj||'/id-'||sfx||'.pdf', 'original_name', 'x.png', 'mime_type', 'image/png', 'size_bytes', 10));
    raise exception 'ÉCHEC T10 format non autorisé accepté';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- T11 un autre propriétaire ne voit rien et ne peut rien modifier
  perform set_config('request.jwt.claims', json_build_object('sub', b_owner, 'role', 'authenticated')::text, true);
  if exists (select 1 from applications where id = v_app) or exists (select 1 from projects where id = v_proj)
     or exists (select 1 from form_submissions where application_id = v_app) then
    raise exception 'ÉCHEC T11 cloisonnement entre propriétaires';
  end if;
  begin
    perform save_form(v_app, 'parcel', '{}'::jsonb, null);
    raise exception 'ÉCHEC T11 modification par un tiers';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- T12 la mairie ne voit pas un brouillon
  perform set_config('request.jwt.claims', json_build_object('sub', u_rec, 'role', 'authenticated')::text, true);
  if exists (select 1 from applications where id = v_app) then raise exception 'ÉCHEC T12 mairie voit un brouillon'; end if;
  ok := ok + 1;

  -- T13 l'architecte ne peut pas soumettre à la place du propriétaire (paramètre désactivé)
  perform set_config('request.jwt.claims', json_build_object('sub', u_arch, 'role', 'authenticated')::text, true);
  begin
    perform submit_application(v_app, 'agent', 'Je certifie.', true);
    raise exception 'ÉCHEC T13 soumission par l''architecte';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- T14 soumission par le propriétaire → numéro unique
  perform set_config('request.jwt.claims', json_build_object('sub', a_owner, 'role', 'authenticated')::text, true);
  v_ref := submit_application(v_app, 'owner', 'Je certifie l''exactitude des informations.', true);
  if v_ref !~ '^BH-DEL-\d{4}-\d{6}$' then raise exception 'ÉCHEC T14 référence %', v_ref; end if;
  if not exists (select 1 from signatures where subject_id = v_app) then raise exception 'ÉCHEC T14 signature absente'; end if;
  ok := ok + 1;

  -- T15 dossier soumis non modifiable
  begin
    perform save_form(v_app, 'parcel', '{}'::jsonb, null);
    raise exception 'ÉCHEC T15 modification après soumission';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- T16 mise à jour directe interdite
  update applications set status = 'approved_by_authority' where id = v_app;
  if (select status from applications where id = v_app) <> 'submitted' then raise exception 'ÉCHEC T16 mise à jour directe du statut'; end if;
  ok := ok + 1;

  -- T17 la mairie de Delmas voit le dossier, celle de Pétion-Ville non
  perform set_config('request.jwt.claims', json_build_object('sub', u_pv, 'role', 'authenticated')::text, true);
  if exists (select 1 from applications where id = v_app) then raise exception 'ÉCHEC T17 autre commune voit le dossier'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u_rec, 'role', 'authenticated')::text, true);
  if not exists (select 1 from applications where id = v_app) then raise exception 'ÉCHEC T17 mairie ne voit pas le dossier'; end if;
  if not exists (select 1 from correspondences where application_id = v_app and template_code = 'permit_request') then
    raise exception 'ÉCHEC T17 lettre de demande non reçue';
  end if;
  ok := ok + 1;

  -- T18 circuit de réception
  perform change_status(v_app, 'received', null, '{}');
  perform change_status(v_app, 'under_verification', null, '{}');
  begin
    perform change_status(v_app, 'documents_requested', '', '{}');
    raise exception 'ÉCHEC T18 commentaire obligatoire non exigé';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  perform change_status(v_app, 'documents_requested', 'Merci de fournir le plan de masse.', '{}');
  perform change_status(v_app, 'waiting_owner', null, '{}');
  ok := ok + 1;

  -- T19 l'agent de réception ne peut pas décider
  begin
    perform change_status(v_app, 'approved_by_authority', 'ok', '{}');
    raise exception 'ÉCHEC T19 approbation par un agent de réception';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- T20 le propriétaire répond
  perform set_config('request.jwt.claims', json_build_object('sub', a_owner, 'role', 'authenticated')::text, true);
  perform change_status(v_app, 'under_verification', 'Pièce déposée', '{}');
  ok := ok + 1;

  -- T21 un propriétaire ne peut pas écrire directement à un ministère non saisi
  begin
    perform send_correspondence(jsonb_build_object('application_id', v_app, 'subject', 'x', 'body', 'y', 'to_orgs', jsonb_build_array(v_minorg)));
    raise exception 'ÉCHEC T21 écriture à un ministère non saisi';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- T22 transmission au ministère
  perform set_config('request.jwt.claims', json_build_object('sub', u_rec, 'role', 'authenticated')::text, true);
  perform change_status(v_app, 'technical_analysis', null, '{}');
  perform set_config('request.jwt.claims', json_build_object('sub', u_tech, 'role', 'authenticated')::text, true);
  perform forward_to_institution(v_app, v_minorg, 'Avis demandé sur la structure', null, 15);
  if (select status from applications where id = v_app) <> 'forwarded_to_ministry' then raise exception 'ÉCHEC T22'; end if;
  ok := ok + 1;

  -- T23 le ministère voit le dossier mais pas la pièce confidentielle
  perform set_config('request.jwt.claims', json_build_object('sub', u_min, 'role', 'authenticated')::text, true);
  if not exists (select 1 from applications where id = v_app) then raise exception 'ÉCHEC T23 ministère ne voit pas le dossier'; end if;
  if exists (select 1 from documents where id = v_doc_id) then raise exception 'ÉCHEC T23 ministère voit la pièce d''identité'; end if;
  ok := ok + 1;

  -- T24 l'agent rédige, seul le signataire émet l'avis
  perform change_status(v_app, 'waiting_institutional_opinion', null, '{}');
  v_review := save_review(v_app, 'favorable', 'Structure conforme aux plans fournis.', null, null);
  begin
    perform sign_review(v_review);
    raise exception 'ÉCHEC T24 avis signé par un agent non habilité';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u_minlead, 'role', 'authenticated')::text, true);
  perform sign_review(v_review);
  if (select status from applications where id = v_app) <> 'technical_analysis' then raise exception 'ÉCHEC T24 retour en analyse'; end if;
  ok := ok + 1;

  -- T25 passage en attente de décision
  perform set_config('request.jwt.claims', json_build_object('sub', u_tech, 'role', 'authenticated')::text, true);
  perform change_status(v_app, 'waiting_decision', 'Instruction terminée, avis favorable reçu.', '{}');
  ok := ok + 1;

  -- T26 document de décision déposé par l'autorité
  perform set_config('request.jwt.claims', json_build_object('sub', u_auth, 'role', 'authenticated')::text, true);
  v_doc_dec := register_document(jsonb_build_object('project_id', v_proj, 'application_id', v_app, 'category_code', 'decision',
               'storage_path', v_proj||'/dec-'||sfx||'.pdf', 'original_name', 'decision.pdf', 'mime_type', 'application/pdf', 'size_bytes', 2000));
  ok := ok + 1;

  -- T27 l'autorité sans délégation de signature ne peut pas décider
  begin
    perform record_decision(v_app, 'approved', 'Conforme', null, 'D-1', current_date, v_doc_dec);
    raise exception 'ÉCHEC T27 décision sans signataire désigné';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- T28 ni l'administrateur ni le responsable technique ne peuvent décider
  perform set_config('request.jwt.claims', json_build_object('sub', u_admin, 'role', 'authenticated')::text, true);
  perform admin_set_signatory('auth-'||sfx||'@test.ht', v_mdel, 'Maire principal', true, 'Délégation TEST');
  begin
    perform record_decision(v_app, 'approved', 'Conforme', null, 'D-1', current_date, v_doc_dec);
    raise exception 'ÉCHEC T28 décision par l''administrateur';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u_tech, 'role', 'authenticated')::text, true);
  begin
    perform record_decision(v_app, 'approved', 'Conforme', null, 'D-1', current_date, v_doc_dec);
    raise exception 'ÉCHEC T28 décision par le responsable technique';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- T29 décision par l'autorité habilitée + notification officielle
  perform set_config('request.jwt.claims', json_build_object('sub', u_auth, 'role', 'authenticated')::text, true);
  perform record_decision(v_app, 'approved', 'Projet conforme aux règles applicables.', 'Respecter les plans déposés.', 'D-2026-001', current_date, v_doc_dec);
  if (select status from applications where id = v_app) <> 'approved_by_authority' then raise exception 'ÉCHEC T29 statut'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a_owner, 'role', 'authenticated')::text, true);
  select id into v_corr from correspondences where application_id = v_app and kind = 'official' and template_code = 'authorization_notice';
  if v_corr is null then raise exception 'ÉCHEC T29 notification officielle non reçue'; end if;
  perform mark_correspondence_read(v_corr, true);
  ok := ok + 1;

  -- T30 historique complet et immuable
  perform set_config('role', 'none', true);
  select count(*) into v_n from status_history where application_id = v_app;
  if v_n < 12 then raise exception 'ÉCHEC T30 historique incomplet (% lignes)', v_n; end if;
  begin
    update status_history set comment = 'falsifié' where application_id = v_app;
    raise exception 'ÉCHEC T30 historique modifiable';
  exception when others then if sqlerrm like 'ÉCHEC%' then raise; end if; end;
  ok := ok + 1;

  -- T31 journal d'audit réservé à l'administrateur
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', a_owner, 'role', 'authenticated')::text, true);
  if exists (select 1 from audit_logs) then raise exception 'ÉCHEC T31 un propriétaire lit le journal d''audit'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u_admin, 'role', 'authenticated')::text, true);
  if not exists (select 1 from audit_logs where application_id = v_app) then raise exception 'ÉCHEC T31 audit vide'; end if;
  ok := ok + 1;

  perform set_config('role', 'none', true);
  raise exception 'BILAN : %/31 tests réussis (données de test annulées)', ok;
end
$test$;
