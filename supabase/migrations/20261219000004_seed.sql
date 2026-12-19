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
