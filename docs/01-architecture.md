# BATI-HAÏTI — Étape 1 : Architecture technique

> « Construire en règle, simplement. »
>
> BATI-HAÏTI est une plateforme de **préparation et de gestion administrative** des dossiers de permis de construire. Elle **ne délivre aucun permis** : seule l'autorité compétente (mairie, ou institution habilitée) prend et signe la décision. La plateforme ne fait qu'enregistrer et notifier cette décision.

## 1. Choix techniques retenus

| Couche | Choix | Justification |
|---|---|---|
| Backend / API | **Python 3.12 + FastAPI** | Typage fort (Pydantic), OpenAPI auto-générée (API REST documentée), même langage que l'OCR (PaddleOCR) et la génération PDF. |
| Base de données | **PostgreSQL 16 + PostGIS 3** | Relationnel strict, contraintes, Row-Level Security, géométrie des parcelles. |
| Migrations | Alembic | Versionnement du schéma. |
| Tâches asynchrones | Redis + **arq** (ou Celery) | OCR, antivirus, génération PDF, e-mails, push : hors du cycle requête/réponse. |
| Stockage documentaire | **S3 compatible** (MinIO en local / pilote, S3 ou équivalent en production) | Fichiers jamais servis directement : URL pré-signées à durée courte, après contrôle des droits. |
| Antivirus | ClamAV (clamd) | Chaque fichier est en « quarantaine » tant qu'il n'est pas déclaré sain. |
| OCR | PaddleOCR (français) | Extraction de texte pour l'aide au remplissage, jamais pour authentifier. |
| PDF | WeasyPrint (HTML → PDF) | Correspondances officielles et dossiers compilés à partir de modèles HTML par institution. |
| Web | **Next.js 15 (React, TypeScript)** | Rendu serveur rapide sur connexions lentes, PWA possible. |
| Mobile | **React Native + Expo** (Android + iOS) | Un seul code mobile ; Expo Notifications pour le push ; SQLite local pour le hors-ligne. |
| Code partagé | Monorepo **pnpm + Turborepo** : `packages/api-client` (généré depuis l'OpenAPI), `packages/i18n` (fr / ht), `packages/validation` (schémas Zod) | Web et mobile utilisent exactement les mêmes types, traductions et règles de validation côté client. **Les règles métier font foi côté serveur uniquement.** |
| Cartographie | MapLibre GL (web) / react-native-maps ou MapLibre RN (mobile), fonds OpenStreetMap | Pas de licence propriétaire ; couches institutionnelles (CNIGS, HaitiData) branchées **seulement** après accord et vérification de licence. |
| Auth | JWT d'accès court (15 min) + jeton de rafraîchissement rotatif stocké en base, mot de passe Argon2id, 2FA TOTP obligatoire pour les agents publics et administrateurs | Sessions révocables, adaptées au mobile. |
| Notifications | Interne (table `notifications` + WebSocket/SSE), e-mail (SMTP), push (Expo), SMS optionnel (fournisseur local à choisir) | Le SMS est souvent le canal le plus fiable en Haïti : prévu comme connecteur configurable. |
| Observabilité | Logs JSON, Sentry, Prometheus/Grafana | |
| Déploiement | Docker Compose (pilote) → Kubernetes ou PaaS (montée en charge), sauvegardes PostgreSQL quotidiennes (pgBackRest) + réplication du stockage objet | |

## 2. Vue d'ensemble

```mermaid
flowchart LR
  subgraph Clients
    W[Application Web<br/>Next.js]
    A[Android<br/>Expo]
    I[iOS / iPadOS<br/>Expo]
  end
  subgraph Plateforme
    GW[Reverse proxy<br/>Nginx / TLS]
    API[API FastAPI<br/>REST + OpenAPI]
    WK[Workers asynchrones<br/>OCR · antivirus · PDF · e-mails · push]
    RD[(Redis<br/>file de tâches)]
    PG[(PostgreSQL + PostGIS)]
    S3[(Stockage objet S3)]
    AV[ClamAV]
  end
  subgraph Externes
    SMTP[Serveur e-mail]
    PUSH[Expo Push / FCM / APNs]
    SIG[Couches SIG autorisées<br/>CNIGS, HaitiData…]
  end
  W & A & I -->|HTTPS| GW --> API
  API --> PG
  API -->|URL pré-signées| S3
  API --> RD --> WK
  WK --> PG & S3 & AV & SMTP & PUSH
  W & A & I -.tuiles cartographiques.-> SIG
```

## 3. Organisation du code (monorepo)

```
bati-haiti/
├── apps/
│   ├── api/                 # FastAPI
│   │   ├── app/
│   │   │   ├── core/        # config, sécurité, permissions, audit
│   │   │   ├── models/      # SQLAlchemy (un fichier par domaine)
│   │   │   ├── schemas/     # Pydantic
│   │   │   ├── services/    # règles métier : workflow, correspondances, documents
│   │   │   ├── routers/     # auth, users, projects, applications, forms, documents,
│   │   │   │                # correspondences, reviews, inspections, decisions, admin
│   │   │   └── workers/     # ocr, antivirus, pdf, notifications
│   │   ├── migrations/      # Alembic
│   │   └── tests/
│   ├── web/                 # Next.js
│   └── mobile/              # Expo (Android + iOS)
├── packages/
│   ├── api-client/          # client TypeScript généré depuis /openapi.json
│   ├── i18n/                # fr.json, ht.json
│   ├── validation/          # schémas Zod partagés
│   └── ui-tokens/           # couleurs, typographies, espacements
├── db/schema.sql            # schéma de référence (étape 3)
├── infra/                   # docker-compose, nginx, sauvegardes
└── docs/
```

## 4. Découpage en modules du backend

```mermaid
flowchart TB
  AUTH[Identité & sessions] --> RBAC[Rôles, permissions,<br/>périmètre organisation]
  RBAC --> PROJ[Projets & parcelles]
  PROJ --> APP[Dossiers de demande]
  CFG[Configuration par commune<br/>formulaires · pièces requises · circuits] --> APP
  APP --> FORM[Formulaires dynamiques]
  APP --> DOC[Documents & versions]
  APP --> WF[Moteur de workflow<br/>statuts + historique]
  WF --> REV[Avis techniques]
  WF --> INSP[Inspections]
  WF --> DEC[Décisions<br/>autorité habilitée seulement]
  APP --> COR[Correspondances]
  WF & COR & DOC --> NOTIF[Notifications]
  AUTH & WF & COR & DOC & DEC --> AUDIT[Journal d'audit<br/>append-only]
```

## 5. Principes structurants

1. **Une seule source de vérité.** Web, Android et iOS appellent la même API. Aucune règle d'accès n'est décidée côté client.
2. **Tout est configurable, rien n'est inventé.** Les pièces obligatoires, les formulaires, les circuits de traitement, les délais, les institutions consultées et les modèles de lettres sont des **données** saisies par l'administrateur pour chaque commune, à partir de textes officiellement vérifiés. Le code ne contient aucune règle réglementaire haïtienne en dur (voir `00-points-a-confirmer.md`).
3. **Machine à états explicite.** Un statut ne change que par une transition autorisée (table `workflow_transitions`), exécutée par un rôle autorisé, avec commentaire, et tracée dans `status_history`.
4. **Décision ≠ plateforme.** Les statuts « Approuvé » / « Refusé » ne peuvent être posés que par un utilisateur détenant la permission `decision.issue` **dans l'institution compétente pour ce dossier**, avec le document de décision signé joint.
5. **Signature institutionnelle protégée.** Un modèle de lettre officielle ne peut être émis au nom d'une mairie ou d'un ministère que par un signataire désigné (`signatories`) de cette institution. Un propriétaire, architecte ou constructeur ne peut envoyer que des correspondances en son propre nom.
6. **Cloisonnement.** Accès à un dossier = membre du projet **ou** agent d'une institution à laquelle le dossier est affecté/transmis, avec une permission compatible avec sa fonction. Renforcé en base par Row-Level Security PostgreSQL.
7. **Audit immuable.** Toute action sensible (connexion, consultation de document, changement de statut, envoi, décision) écrit dans `audit_logs`, table en insertion seule.
8. **L'IA assiste, ne décide pas.** OCR et suggestions sont présentés comme « proposition à vérifier ». Un document analysé n'est jamais marqué « authentique ».
9. **Pensé pour des connexions lentes.** Pagination, réponses compressées, images redimensionnées côté client avant envoi, téléversement reprenable (multipart S3), brouillons enregistrés localement puis synchronisés.

## 6. Hors-ligne partiel (mobile)

```mermaid
sequenceDiagram
  participant U as Utilisateur
  participant M as App mobile (SQLite local)
  participant API as API
  U->>M: Remplit un formulaire sans réseau
  M->>M: Sauvegarde auto (brouillon local + version)
  Note over M: Les pièces jointes sont mises en file d'envoi
  M-->>API: Réseau revenu : PATCH brouillon (If-Match: version)
  alt version identique
    API-->>M: 200 + nouvelle version
  else modifié ailleurs
    API-->>M: 409 conflit
    M->>U: Propose de choisir / fusionner
  end
  Note over M,API: Soumission, signature et actions des agents<br/>exigent toujours une connexion.
```

Seuls les **brouillons** et la **consultation en cache** (dossiers, correspondances déjà reçues) sont disponibles hors ligne. Les données locales sont chiffrées (SQLCipher / Expo SecureStore pour les clés) et effacées à la déconnexion.

## 7. Séquence type : de la soumission à la décision

```mermaid
sequenceDiagram
  actor P as Propriétaire
  actor AR as Architecte
  participant B as BATI-HAÏTI
  actor RC as Agent de réception (mairie)
  actor IN as Agent instructeur
  actor MI as Ministère (si configuré)
  actor AH as Autorité habilitée
  P->>B: Crée le projet, invite l'architecte
  AR->>B: Téléverse les plans, remplit le volet technique
  P->>B: Déclaration + consentement → Soumission
  B-->>P: N° de dossier unique + récépissé de dépôt
  RC->>B: Accuse réception (statut « Reçu »)
  RC->>B: Contrôle de complétude
  alt incomplet
    B-->>P: Demande de pièces (délai configurable)
    P->>B: Dépose les pièces
  end
  IN->>B: Analyse technique
  opt consultation requise par la configuration
    IN->>B: Transmet au ministère
    MI->>B: Avis technique (favorable / défavorable)
  end
  IN->>B: Inspection programmée puis rapport
  AH->>B: Enregistre la décision signée
  B-->>P: Notification de décision (lettre officielle PDF)
```

## 8. Sécurité (résumé, détaillé à l'étape 12)

- TLS partout ; HSTS ; chiffrement au repos (disque PostgreSQL et stockage objet).
- Argon2id, verrouillage progressif après échecs, 2FA obligatoire pour les comptes institutionnels.
- RBAC + périmètre (organisation, commune, dossier) + RLS en base.
- Fichiers : liste blanche d'extensions **et** vérification du type réel (magic bytes), taille maximale configurable, ClamAV, téléchargement par URL pré-signée de 5 minutes, journalisé.
- Limitation de débit sur l'authentification et les envois.
- Politique de conservation configurable (durées à confirmer auprès des autorités) ; suppression logique uniquement pour les pièces d'un dossier soumis.
- Sauvegardes chiffrées quotidiennes, test de restauration mensuel.
