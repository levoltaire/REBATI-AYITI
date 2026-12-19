# BATI-HAÏTI — Étape 2 : Profils, rôles et permissions

## 1. Modèle d'autorisation : RBAC + périmètre

Un accès est accordé seulement si **les trois conditions** sont réunies :

1. **Permission** : l'un des rôles de l'utilisateur contient la permission demandée (ex. `application.request_documents`).
2. **Périmètre** : le rôle est attribué *dans une organisation* (`user_roles.organization_id`). Un agent de la mairie de Delmas n'a ses droits que pour Delmas.
3. **Lien avec le dossier** :
   - acteurs privés : être **membre actif du projet** (`project_members`) ;
   - agents publics : le dossier est **déposé dans leur commune** (mairie) ou **transmis à leur institution** (`application_assignments`), et pour certaines actions, **affecté à eux personnellement**.

```mermaid
flowchart LR
  R[Requête] --> A{Authentifié ?<br/>session valide}
  A -- non --> X1[401]
  A -- oui --> P{Permission dans<br/>un rôle actif ?}
  P -- non --> X2[403]
  P -- oui --> S{Périmètre :<br/>organisation du rôle<br/>= organisation concernée ?}
  S -- non --> X2
  S -- oui --> L{Lien au dossier :<br/>membre du projet OU<br/>dossier affecté à l'institution}
  L -- non --> X3[404 — on ne révèle pas l'existence]
  L -- oui --> OK[Autorisé + entrée d'audit]
```

Les permissions sont des **données** (tables `roles`, `permissions`, `role_permissions`) : l'administrateur peut créer des rôles locaux (ex. « Agent instructeur — urbanisme Pétion-Ville ») sans modifier le code. Les rôles ci-dessous sont les **rôles système** livrés par défaut.

## 2. Rôles système

| Code | Profil | Type d'organisation | 2FA |
|---|---|---|---|
| `owner` | Propriétaire / demandeur (propriétaire, mandataire ou représentant) | aucune (personne) | conseillé |
| `architect` | Architecte | cabinet ou indépendant | conseillé |
| `engineer` | Ingénieur / bureau d'études / technicien agréé | bureau ou indépendant | conseillé |
| `contractor` | Constructeur / entrepreneur | entreprise ou indépendant | conseillé |
| `muni_reception` | Agent de réception | mairie | **obligatoire** |
| `muni_instructor` | Agent instructeur | mairie | **obligatoire** |
| `muni_tech_lead` | Responsable technique | mairie | **obligatoire** |
| `muni_admin_lead` | Responsable administratif | mairie | **obligatoire** |
| `muni_director` | Directeur / responsable municipal | mairie | **obligatoire** |
| `muni_authority` | Autorité habilitée à prendre / notifier une décision | mairie (ou institution désignée par la configuration) | **obligatoire** |
| `ministry_agent` | Agent ministériel / institutionnel | ministère ou organisme | **obligatoire** |
| `ministry_lead` | Responsable ministériel (valide et signe les avis) | ministère ou organisme | **obligatoire** |
| `platform_admin` | Administrateur BATI-HAÏTI | BATI-HAÏTI | **obligatoire** |
| `platform_support` | Support (lecture des comptes, pas des pièces) | BATI-HAÏTI | **obligatoire** |

> Un même utilisateur peut cumuler des rôles (ex. un architecte qui est aussi propriétaire de son propre projet). La qualité d'un professionnel (« architecte vérifié ») dépend de la **validation de ses justificatifs** par l'administrateur, pas de la simple déclaration.

## 3. Catalogue des permissions

### Projets et dossiers (acteurs privés)
| Permission | Description |
|---|---|
| `project.create` | Créer un projet et déclarer une parcelle |
| `project.read` | Lire un projet dont on est membre |
| `project.update` | Modifier un projet en brouillon |
| `project.invite` | Inviter un architecte / ingénieur / constructeur |
| `application.create` | Créer une demande (dossier) |
| `application.edit_draft` | Remplir les formulaires d'un dossier en brouillon ou en attente de pièces |
| `application.submit` | Signer la déclaration et soumettre |
| `application.respond` | Répondre à une demande de pièces / correction |
| `document.upload` | Téléverser une pièce |
| `document.read` | Consulter / télécharger une pièce autorisée |
| `correspondence.send_private` | Envoyer une correspondance **en son nom propre** |

### Mairie
| Permission | Description |
|---|---|
| `muni.inbox.read` | Voir les dossiers déposés dans sa commune |
| `application.acknowledge` | Accuser réception |
| `application.check_completeness` | Contrôler la complétude, déclarer incomplet |
| `application.request_documents` | Demander des pièces complémentaires (avec délai) |
| `application.assign` | Affecter un dossier à un agent |
| `application.observe` | Émettre des observations |
| `application.forward` | Transmettre à un autre service ou à une institution |
| `inspection.schedule` / `inspection.report` | Programmer / rédiger un rapport de visite |
| `review.record` | Enregistrer le résultat d'une vérification |
| `decision.prepare` | Préparer un projet de décision |
| `decision.issue` | **Enregistrer et notifier la décision** (approuvé / refusé) |
| `correspondence.send_official` | Envoyer une lettre au nom de l'institution (**signataire désigné uniquement**) |
| `stats.institution` | Statistiques de son institution |
| `workload.read` | Charge de travail des agents |

### Ministère / institution
| Permission | Description |
|---|---|
| `ministry.inbox.read` | Voir les dossiers transmis à son institution |
| `review.write` | Rédiger un avis technique |
| `review.sign` | Valider et émettre l'avis au nom de l'institution |
| `application.request_documents` | Demander des pièces (via la mairie ou directement selon configuration) |
| `correspondence.send_official` | (signataire désigné uniquement) |

### Administration de la plateforme
| Permission | Description |
|---|---|
| `admin.users` | Gérer comptes, organisations, validation des professionnels |
| `admin.roles` | Gérer rôles et permissions |
| `admin.territory` | Gérer communes, sections communales, institutions |
| `admin.forms` | Configurer formulaires et champs |
| `admin.requirements` | Configurer pièces obligatoires et références réglementaires |
| `admin.workflows` | Configurer circuits et transitions par commune |
| `admin.templates` | Gérer les modèles de correspondances |
| `admin.audit` | Consulter les journaux d'activité |
| `admin.settings` | Paramètres généraux |
| `stats.global` | Statistiques globales |

> **Limite volontaire** : `platform_admin` ne possède **ni** `decision.issue` **ni** `correspondence.send_official` **ni** l'accès au contenu des pièces des dossiers. Il configure la plateforme, il n'instruit pas.

## 4. Matrice rôles × permissions (rôles système)

Légende : ● accordé · ◐ accordé seulement si affecté au dossier · — refusé

| Permission | owner | architect / engineer | contractor | reception | instructor | tech_lead | admin_lead | director | authority | ministry_agent | ministry_lead | platform_admin |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| project.create | ● | ● | — | — | — | — | — | — | — | — | — | — |
| project.read (membre) | ● | ● | ● | — | — | — | — | — | — | — | — | — |
| project.invite | ● | ● | — | — | — | — | — | — | — | — | — | — |
| application.edit_draft | ● | ● | ● ¹ | — | — | — | — | — | — | — | — | — |
| application.submit | ● | — ² | — | — | — | — | — | — | — | — | — | — |
| application.respond | ● | ● | ● | — | — | — | — | — | — | — | — | — |
| document.upload | ● | ● | ● | ● | ◐ | ◐ | ● | — | — | ◐ | ◐ | — |
| document.read | ● | ● | ● ³ | ● | ◐ | ● | ● | ● | ● | ◐ | ● | — |
| muni.inbox.read | — | — | — | ● | ● | ● | ● | ● | ● | — | — | — |
| application.acknowledge | — | — | — | ● | — | — | ● | — | — | — | — | — |
| application.check_completeness | — | — | — | ● | ◐ | ● | ● | — | — | — | — | — |
| application.request_documents | — | — | — | ● | ◐ | ● | ● | — | — | ◐ | ● | — |
| application.assign | — | — | — | — | — | ● | ● | ● | — | — | ● | — |
| application.observe | — | — | — | — | ◐ | ● | ● | ● | — | ◐ | ● | — |
| application.forward | — | — | — | — | ◐ | ● | ● | ● | — | — | ● | — |
| inspection.schedule / report | — | — | — | — | ◐ | ● | — | — | — | — | — | — |
| review.record / write | — | — | — | — | ◐ | ● | — | — | — | ◐ | ● | — |
| review.sign | — | — | — | — | — | ● | — | — | — | — | ● | — |
| decision.prepare | — | — | — | — | — | ● | ● | ● | ● | — | — | — |
| decision.issue | — | — | — | — | — | — | — | — | ● | — | — | — |
| correspondence.send_private | ● | ● | ● | — | — | — | — | — | — | — | — | — |
| correspondence.send_official ⁴ | — | — | — | ● | ● | ● | ● | ● | ● | ● | ● | — |
| stats.institution | — | — | — | — | — | ● | ● | ● | ● | — | ● | — |
| admin.* , stats.global | — | — | — | — | — | — | — | — | — | — | — | ● |

1. Le constructeur ne remplit que la section « informations sur les travaux » et ses propres pièces (contrôle au niveau de la section du formulaire).
2. Le propriétaire (ou son mandataire avec procuration jointe) est le seul à signer la déclaration de soumission. **À confirmer** : un architecte peut-il déposer au nom du propriétaire ? → paramètre `allow_professional_submission` par commune, désactivé par défaut.
3. Le constructeur ne voit pas les pièces d'identité ni les titres de propriété du propriétaire (catégorie de document `confidential_owner`).
4. Uniquement si l'utilisateur figure dans `signatories` pour ce type de modèle dans son institution ; sinon il peut **rédiger** une lettre officielle mais elle part en validation vers un signataire.

## 5. Permissions sur les transitions de statut

Chaque transition est une ligne configurable de `workflow_transitions` (commune, statut source, statut cible, permission requise, commentaire obligatoire, document obligatoire). Configuration par défaut proposée :

| De → Vers | Permission | Commentaire | Pièce jointe |
|---|---|---|---|
| Brouillon → Dossier soumis | `application.submit` | — | déclaration signée (générée) |
| Dossier soumis → Dossier reçu | `application.acknowledge` | — | accusé de réception (généré) |
| Dossier reçu → En cours de vérification | `application.check_completeness` | — | — |
| En cours de vérification → Dossier incomplet | `application.check_completeness` | **oui** | avis de dossier incomplet |
| En cours de vérification / analyse → Pièces complémentaires demandées | `application.request_documents` | **oui** | demande de pièces |
| Pièces demandées → En attente du propriétaire / architecte / constructeur | automatique (selon destinataire) | — | — |
| En attente de … → En cours de vérification | `application.respond` (dépôt des pièces) | — | pièces déposées |
| En cours de vérification → En cours d'analyse technique | `application.check_completeness` | — | — |
| Analyse technique → Transmis à un ministère | `application.forward` | **oui** | lettre de transmission |
| Transmis → En attente d'avis institutionnel | automatique (accusé ministère) | — | — |
| En attente d'avis → En cours d'analyse technique | `review.sign` (avis émis) | — | avis technique signé |
| Analyse technique → Inspection à programmer | `inspection.schedule` | — | — |
| Inspection à programmer → Inspection effectuée | `inspection.report` | — | rapport de visite |
| Analyse / Inspection effectuée → En attente de décision | `decision.prepare` | **oui** | projet de décision |
| En attente de décision → Approuvé par l'autorité compétente | `decision.issue` | **oui** | **décision signée obligatoire** |
| En attente de décision → Refusé par l'autorité compétente | `decision.issue` | **motif obligatoire** | **décision motivée signée** |
| Approuvé / Refusé → Archivé | `muni_admin_lead` (`application.archive`) | — | — |

Les délais (ex. nombre de jours pour fournir des pièces) et la nécessité d'une inspection ou d'un avis ministériel sont des **paramètres par commune et type de projet**, vides par défaut (voir `00-points-a-confirmer.md`).

## 6. Règles d'or vérifiées par des tests automatisés (étape 12)

1. Un propriétaire A reçoit **404** sur tout dossier, document ou correspondance du propriétaire B.
2. Un agent de Delmas reçoit **404** sur un dossier déposé à Pétion-Ville.
3. Un agent ministériel ne voit un dossier qu'**après** transmission à son institution, et seulement les catégories de pièces autorisées pour cette transmission.
4. Personne, administrateur compris, ne peut poser « Approuvé » / « Refusé » sans `decision.issue` dans l'institution compétente **et** une pièce de décision.
5. Un utilisateur privé ne peut jamais utiliser un modèle officiel ni un en-tête d'institution.
6. Toute consultation de pièce crée une entrée `audit_logs`.
