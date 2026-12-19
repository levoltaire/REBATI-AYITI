# BATI-HAÏTI

> « Construire en règle, simplement. »

Plateforme Web (installable sur Android et iPhone) de **préparation, dépôt et suivi** des dossiers de permis de construire en Haïti.
BATI-HAÏTI ne délivre aucun permis : la décision appartient à l'autorité compétente, qui l'enregistre elle-même dans la plateforme.

## Architecture retenue

| Couche | Technologie |
|---|---|
| Base de données, authentification, stockage des fichiers, temps réel | **Supabase** (PostgreSQL + PostGIS, Auth, Storage, Realtime) |
| Règles métier et sécurité | Fonctions PostgreSQL (`supabase/migrations/…_functions.sql`) + Row-Level Security |
| Application Web | React 18 + htm, **sans étape de compilation** (modules ES chargés depuis esm.sh) |
| Mobile | Application Web progressive (PWA) installable sur Android et iOS ; mode hors ligne partiel |
| Hébergement | **Cloudflare Pages**, déployé automatiquement à chaque modification du dépôt **GitHub** |

Toutes les écritures sensibles (soumission, changement de statut, transmission, avis, décision, correspondance officielle) passent par des fonctions de la base qui vérifient l'identité, la permission, l'organisation et l'étape du dossier. Le navigateur ne peut pas contourner ces règles.

```
├── supabase/
│   ├── migrations/            # schéma, sécurité, fonctions métier, données de départ
│   ├── setup_complet.sql      # les 4 migrations en un seul fichier (installation rapide)
│   └── tests/tests_securite_workflow.sql   # 31 tests de sécurité et de workflow
├── web/                       # site publié par Cloudflare Pages
│   ├── index.html, styles.css, config.js, sw.js, manifest.webmanifest, _headers, icon.svg
│   └── js/                    # app, lib, ui, pages-*
├── docs/                      # cahier des charges technique (étapes 1 à 4) et points à confirmer
└── db/schema.sql              # schéma de conception initial (référence ; la source de vérité est supabase/migrations)
```

## Installation

### 1. Supabase
1. Créez un projet sur supabase.com (région la plus proche : `us-east-1`).
2. **SQL Editor → New query** : collez tout le contenu de `supabase/setup_complet.sql`, puis **Run**.
3. **SQL Editor → New query** : collez `supabase/tests/tests_securite_workflow.sql`, puis **Run**.
   Le résultat attendu est un message d'erreur volontaire : `BILAN : 31/31 tests réussis (données de test annulées)`.
4. **Authentication → URL Configuration** : *Site URL* = l'adresse Cloudflare Pages (ex. `https://bati-haiti.pages.dev`), et ajoutez-la dans *Redirect URLs*.
5. **Project Settings → API** : copiez l'**URL du projet** et la clé **anon / publishable** dans `web/config.js`. Ne copiez jamais la clé `service_role`.

### 2. GitHub
Créez un dépôt (privé recommandé) et envoyez-y le contenu de ce dossier.

### 3. Cloudflare Pages
**Workers & Pages → Create → Pages → Connect to Git** → choisissez le dépôt, puis :
- *Framework preset* : **None**
- *Build command* : *(vide)*
- *Build output directory* : **`web`**

Chaque modification poussée sur la branche principale est publiée automatiquement.

### 4. Premier administrateur
Créez un compte sur le site, allez dans **Mon profil → Devenir administrateur** (bouton visible tant qu'aucun administrateur n'existe).
Puis, dans **Administration** : habilitez les agents des mairies, désignez les signataires (avec la référence de l'acte de délégation), ajoutez les ministères consultables, saisissez les références réglementaires vérifiées et les pièces requises.

## Variables de configuration

| Où | Nom | Rôle |
|---|---|---|
| `web/config.js` | `SUPABASE_URL` | URL du projet Supabase (publique) |
| `web/config.js` | `SUPABASE_ANON_KEY` | Clé publique ; la sécurité repose sur la RLS |
| `municipalities.settings` (JSON, par commune) | `documents_response_days` | Délai de réponse aux demandes de pièces (vide = aucun délai imposé) |
| | `allow_professional_submission` | `true` si l'architecte peut soumettre au nom du propriétaire (désactivé par défaut) |
| | `decision_org_id` | Organisation compétente pour décider si ce n'est pas la mairie |

## Ce qui fonctionne

- Comptes et connexion (Supabase Auth, confirmation par courriel), 15 rôles, permissions par organisation.
- Projets, parcelle géolocalisée (carte OpenStreetMap + GPS), invitations d'architectes, ingénieurs et constructeurs.
- Formulaires dynamiques configurables (formulaires 1 à 4 + travaux), sauvegarde automatique, reprise, verrou de version, brouillon hors ligne.
- Documents : téléversement privé, catégories, contrôle format/taille, versions, pièces confidentielles cachées au constructeur et aux ministères, journalisation des consultations.
- Soumission (formulaire 6) : contrôle de complétude, consentement horodaté avec empreinte SHA-256, numéro unique `BH-<commune>-<année>-<n°>`, lettre de demande envoyée à la mairie.
- Workflow des 18 statuts, transitions configurables par commune, commentaire et pièces obligatoires, historique immuable, timeline.
- Mairie : boîte de réception par statut, délais dépassés, affectation, transmission à un ministère avec choix des pièces partagées, inspection, statistiques, charge des agents.
- Ministère : dossiers transmis, avis technique rédigé par l'agent puis signé par un signataire désigné.
- Décision : uniquement par l'autorité habilitée **et** signataire désigné, document signé obligatoire, notification officielle automatique.
- Correspondances : messages, messages de service et lettres officielles (mise en attente de signature si l'auteur n'est pas signataire), copie, pièces jointes, demande de réponse avec date limite, références automatiques, fils, réponse, transfert, accusés de lecture et de réception, impression / PDF.
- Notifications internes en temps réel ; interface en français et en créole (libellés principaux).
- Administration : comptes et rôles, vérification des professionnels, communes, institutions, signataires, pièces requises liées à leur texte, modèles de lettres par institution, journal d'activité, statistiques globales.

## Pas encore fait (prévu)

- **Antivirus et OCR** : les fichiers restent « analyse en attente » ; à brancher via une Supabase Edge Function (ClamAV) et un service OCR (PaddleOCR).
- **Notifications par courriel / SMS / push** des événements du dossier (seuls les courriels d'authentification partent aujourd'hui).
- **2FA** obligatoire des agents : à activer dans Supabase Auth (MFA TOTP) puis à exiger dans l'interface.
- **Applications natives** Android / iOS (Expo) : la PWA couvre l'usage mobile en attendant ; la base et les fonctions sont déjà prêtes pour elles.
- Traduction créole complète et relue ; textes officiels des modèles de lettres à fournir par chaque institution.
- Couches cartographiques officielles (CNIGS, HaitiData) après accord sur les licences.
- Voir `docs/00-points-a-confirmer.md` pour les 21 points réglementaires à confirmer.
