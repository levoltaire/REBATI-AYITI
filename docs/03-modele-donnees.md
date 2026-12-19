# BATI-HAÏTI — Étape 3 : Modèle de données

Le schéma complet (types, clés, index, déclencheurs, Row-Level Security) est dans [`db/schema.sql`](../db/schema.sql). Ce document en donne la lecture.

## 1. Diagramme entité-relation (tables principales)

```mermaid
erDiagram
  departments ||--o{ municipalities : contient
  municipalities ||--o{ communal_sections : contient
  municipalities ||--o| organizations : "mairie de"
  organizations ||--o| institutions : "est (ministère)"
  organizations ||--o{ services : comprend
  users ||--o{ user_roles : possède
  roles ||--o{ user_roles : attribué
  organizations ||--o{ user_roles : "périmètre"
  roles ||--o{ role_permissions : ""
  permissions ||--o{ role_permissions : ""
  users ||--o| professionals : "profil pro"
  organizations ||--o{ signatories : désigne
  users ||--o{ signatories : "est"

  municipalities ||--o{ parcels : situe
  parcels ||--o{ projects : "terrain de"
  projects ||--o{ project_members : réunit
  users ||--o{ project_members : participe
  projects ||--o{ applications : "fait l'objet de"
  municipalities ||--o{ applications : "déposé à"
  applications ||--o{ application_assignments : "affecté / transmis"
  organizations ||--o{ application_assignments : reçoit

  forms ||--o{ form_fields : définit
  applications ||--o{ form_submissions : remplit
  forms ||--o{ form_submissions : ""
  requirements }o--|| document_categories : exige
  requirements }o--o| regulations : "fondée sur"

  applications ||--o{ documents : contient
  documents ||--o{ document_versions : versions
  document_categories ||--o{ documents : classe

  applications ||--o{ status_history : trace
  applications ||--o{ technical_reviews : avis
  applications ||--o{ inspections : visites
  applications ||--o| decisions : "décision"
  signatories ||--o{ decisions : signe

  applications ||--o{ correspondences : "échanges"
  correspondences ||--o{ correspondence_recipients : destinataires
  correspondences ||--o{ correspondence_attachments : "pièces jointes"
  correspondence_templates ||--o{ correspondences : modèle
  users ||--o{ notifications : reçoit
  users ||--o{ audit_logs : "auteur"
```

## 2. Tables demandées et tables complémentaires

| Table demandée | Rôle |
|---|---|
| users, roles, permissions | Comptes, rôles, catalogue des permissions |
| organizations, municipalities, institutions | Mairies, ministères, cabinets, entreprises ; communes ; organismes consultables |
| professionals | Profil professionnel vérifiable (n° d'inscription, références, statut de vérification) |
| projects, parcels, project_members | Projet, terrain (PostGIS), intervenants invités |
| applications | Dossier de demande ; numéro unique attribué **à la soumission** |
| forms, form_fields, form_submissions | Formulaires versionnés, configurables par commune et type de projet ; réponses en JSONB |
| requirements, regulations | Pièces exigées **liées à leur texte de référence vérifié** |
| documents, document_versions | Pièce logique + versions physiques (S3, empreinte SHA-256, antivirus, OCR) |
| correspondences, correspondence_recipients, correspondence_attachments | Messagerie administrative, accusés de lecture et de réception |
| workflow_steps, status_history | Étapes de la timeline, historique immuable des statuts |
| technical_reviews, inspections, decisions | Avis, visites, décision de l'autorité |
| notifications, signatures, audit_logs | Alertes, consentements/signatures, journal |

Tables ajoutées pour répondre au cahier des charges :

| Table ajoutée | Pourquoi |
|---|---|
| `departments`, `communal_sections` | Formulaire terrain : commune et section communale |
| `services` | Transmission « à un autre service » de la même institution |
| `user_roles`, `role_permissions` | Rôle **dans une organisation** (périmètre) |
| `sessions` | Jetons de rafraîchissement révocables (gestion des sessions) |
| `signatories` | Seuls les signataires désignés émettent au nom d'une mairie ou d'un ministère |
| `project_types`, `document_categories` | Listes configurables plutôt que valeurs en dur |
| `application_assignments` | Affectation à un agent et transmission à une institution, avec catégories de pièces partagées |
| `workflow_transitions` | Circuit de traitement configurable par commune |
| `correspondence_templates` | Bibliothèque des 15 modèles, personnalisable par institution et par langue |
| `correspondence_reads` | Historique de consultation (pas seulement la première lecture) |
| `push_tokens` | Notifications mobiles |

## 3. Règles de sécurité portées par le schéma

1. **Contraintes métier en base**, pas seulement dans l'API :
   - un dossier non brouillon a forcément une référence ;
   - une correspondance officielle envoyée a forcément une organisation émettrice **et** un signataire ;
   - une décision a forcément un document signé, un signataire et une motivation ;
   - un avis signé a forcément une conclusion et un signataire.
2. **Tables en insertion seule** (`audit_logs`, `status_history`, `signatures`, `correspondence_reads`) : un déclencheur refuse UPDATE/DELETE.
3. **Row-Level Security** : la fonction `can_access_application()` reproduit la règle d'accès (membre du projet, mairie de la commune après dépôt, institution destinataire). Même en cas de faille dans l'API, une requête ne renvoie pas les dossiers d'autrui.
4. **Fichiers** : la clé S3 n'est jamais exposée ; le type MIME stocké est celui **détecté** ; une version `scan_status <> 'clean'` n'est jamais téléchargeable.
5. **Verrou optimiste** (`version`) sur `applications` et `form_submissions` pour la synchronisation hors-ligne.

## 4. Index principaux

- Boîtes de réception : `applications (municipality_id, status)`, `application_assignments (organization_id) WHERE closed_at IS NULL`, `(assignee_id) WHERE closed_at IS NULL`.
- Tableau de bord privé : `project_members (user_id) WHERE status='active'`.
- Messagerie : `correspondence_recipients (recipient_user_id, first_read_at)` pour le compteur « non lus ».
- Carte : index GiST sur `parcels.location` et les limites communales.
- Audit : par entité, par acteur, par dossier.

## 5. Numérotation

- Dossier : `BH-<code commune>-<année>-<séquence 6 chiffres>`, ex. `BH-DEL-2026-000123`. **Format à faire valider par les mairies** ; si une mairie a sa propre numérotation, son numéro officiel est enregistré en plus (`decisions.official_number`, champ libre sur l'accusé de réception).
- Correspondance : préfixe configurable par institution (`settings.correspondence_prefix`), sinon `BH-COR-<année>-<séquence>`.
