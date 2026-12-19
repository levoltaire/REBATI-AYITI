# BATI-HAÏTI — Étape 4 : Parcours utilisateurs et workflow administratif

## 1. Machine à états du dossier

```mermaid
stateDiagram-v2
  [*] --> Brouillon
  Brouillon --> Soumis : propriétaire signe la déclaration
  Soumis --> Recu : agent de réception
  Recu --> Verification
  Verification --> Incomplet : pièces manquantes
  Verification --> PiecesDemandees
  Incomplet --> PiecesDemandees
  PiecesDemandees --> AttenteProprietaire
  PiecesDemandees --> AttenteArchitecte
  PiecesDemandees --> AttenteConstructeur
  AttenteProprietaire --> Verification : pièces déposées
  AttenteArchitecte --> Verification : plans corrigés
  AttenteConstructeur --> Verification
  Verification --> AnalyseTechnique : dossier complet
  AnalyseTechnique --> PiecesDemandees
  AnalyseTechnique --> TransmisMinistere : si consultation configurée
  TransmisMinistere --> AttenteAvis
  AttenteAvis --> AnalyseTechnique : avis signé reçu
  AnalyseTechnique --> InspectionAProgrammer : si inspection configurée
  InspectionAProgrammer --> InspectionEffectuee : rapport de visite
  InspectionEffectuee --> AttenteDecision
  AnalyseTechnique --> AttenteDecision
  AttenteDecision --> Approuve : autorité habilitée + décision signée
  AttenteDecision --> Refuse : autorité habilitée + motivation
  Approuve --> Archive
  Refuse --> Archive
  Archive --> [*]
```

Chaque flèche = une ligne de `workflow_transitions` (permission, commentaire obligatoire, pièce obligatoire, lettre générée). Chaque passage écrit une ligne immuable dans `status_history` : **auteur, date/heure, ancien statut, nouveau statut, commentaire, documents associés**, et déclenche les notifications des membres du projet.

### Libellés publics (timeline du propriétaire)

Le propriétaire voit des libellés simples, en français ou en créole. Proposition à faire relire par des locuteurs et par les mairies :

| Statut interne | Français (public) | Kreyòl (public — **à faire valider**) |
|---|---|---|
| draft | Brouillon — pas encore envoyé | Bouyon — poko voye |
| submitted | Envoyé à la mairie | Voye bay meri a |
| received | Reçu par la mairie | Meri a resevwa l |
| under_verification | La mairie vérifie votre dossier | Meri a ap verifye dosye w |
| incomplete / documents_requested | Des pièces manquent | Gen dokiman ki manke |
| waiting_owner | Action attendue de votre part | Y ap tann ou aji |
| waiting_architect | En attente de votre architecte | Y ap tann achitèk ou |
| waiting_contractor | En attente de votre constructeur | Y ap tann kontraktè w |
| technical_analysis | Étude technique en cours | Etid teknik ap fèt |
| forwarded_to_ministry / waiting_institutional_opinion | Avis demandé à une institution | Yo mande yon lòt enstitisyon bay avi |
| inspection_to_schedule | Une visite du terrain va être fixée | Y ap fikse yon vizit sou tè a |
| inspection_done | Visite effectuée | Vizit la fèt |
| waiting_decision | En attente de la décision de l'autorité | Y ap tann desizyon otorite a |
| approved_by_authority | Approuvé par l'autorité compétente | Otorite a apwouve l |
| refused_by_authority | Refusé par l'autorité compétente | Otorite a refize l |
| archived | Archivé | Achive |

## 2. Parcours par profil

### A. Propriétaire

```mermaid
journey
  title Propriétaire — du compte à la décision
  section Démarrer
    Créer un compte (e-mail ou téléphone): 4
    Choisir la langue fr / ht: 5
    Remplir son identification (Form. 1): 3
  section Préparer
    Déclarer le terrain + point sur la carte (Form. 2): 3
    Décrire le projet (Form. 3): 4
    Inviter l'architecte et le constructeur: 4
    Suivre la liste des pièces manquantes: 4
  section Déposer
    Relire le récapitulatif (Form. 6): 4
    Déclarer l'exactitude + consentement: 4
    Recevoir n° de dossier + récépissé PDF: 5
  section Suivre
    Notification « pièces demandées »: 2
    Déposer la pièce, répondre dans le fil: 3
    Consulter la timeline: 5
    Recevoir la notification de décision: 5
```

Écrans : Accueil → Inscription → Tableau de bord (Mes projets · Actions à faire · Pièces manquantes · Messages) → Assistant « Nouveau projet » (6 étapes avec barre de progression et sauvegarde automatique) → Fiche dossier (onglets Timeline · Formulaires · Documents · Correspondances · Intervenants).

Points d'attention UX :
- **Une seule question à la fois sur mobile** pour les champs difficiles (référence cadastrale, coordonnées) avec aide contextuelle « Je ne sais pas » → le champ devient optionnel si la configuration le permet.
- Bouton « Reprendre où je me suis arrêté » en tête du tableau de bord.
- Chaque pièce manquante indique **qui** doit la fournir (vous / votre architecte / votre constructeur).

### B. Architecte / ingénieur

1. Inscription → profil professionnel → dépôt des justificatifs → **statut « en attente de vérification »** visible.
2. Reçoit une invitation (e-mail/SMS + notification) → accepte → le projet apparaît dans « Projets en cours ».
3. Remplit le Formulaire 4 (son intervention) et le Formulaire 5 (plans), téléverse les plans dans les bonnes catégories ; l'outil signale formats invalides, pages illisibles, pièces manquantes.
4. Signale au propriétaire que le dossier est prêt (le propriétaire soumet).
5. Reçoit les observations de la mairie → dépose une **nouvelle version** du plan (l'ancienne reste dans l'historique) → répond dans le fil.
6. Tableau de bord multi-projets : filtres par commune, statut, échéance.

### C. Constructeur / entrepreneur

1. Profil entreprise (patente/NIF si applicable — **à confirmer**) → invitation → acceptation.
2. Complète la section « Travaux » (dates, durée, moyens) et ses pièces techniques.
3. Accès limité : ne voit pas les pièces confidentielles du propriétaire.
4. Messagerie avec propriétaire, architecte, mairie ; tâches assignées.

### D. Mairie

```mermaid
flowchart LR
  subgraph Réception
    R1[Nouveaux dossiers] --> R2[Accuser réception<br/>lettre auto]
    R2 --> R3[Contrôle de complétude<br/>check-list générée depuis requirements]
  end
  subgraph Instruction
    I1[Affectation à un agent instructeur] --> I2[Analyse technique<br/>observations, demandes de correction]
    I2 --> I3{Consultation<br/>requise ?}
    I3 -- oui --> I4[Transmission ministère<br/>choix des pièces partagées]
    I3 -- non --> I5
    I4 --> I5{Inspection<br/>requise ?}
    I5 -- oui --> I6[Programmer, visiter, rapport]
    I5 -- non --> I7
    I6 --> I7[Projet de décision]
  end
  subgraph Décision
    D1[Autorité habilitée<br/>signe la décision] --> D2[Notification officielle PDF]
  end
  R3 -- complet --> I1
  R3 -- incomplet --> X[Avis de dossier incomplet / demande de pièces<br/>délai configurable]
  I7 --> D1
```

Tableau de bord mairie : compteurs par statut, dossiers en retard (délai dépassé en rouge), charge par agent, statistiques par commune et période, file « À signer » pour les signataires.

### E. Ministère / institution

1. Boîte « Dossiers transmis » (seuls les dossiers transmis à son institution).
2. Consulte les pièces **partagées par la mairie** lors de la transmission.
3. Agent : rédige l'avis (favorable / favorable avec conditions / défavorable / hors compétence) + rapport → responsable : **signe** l'avis → retour automatique à la mairie, dossier repasse en « analyse technique ».
4. Peut demander des pièces (selon configuration : directement au demandeur ou via la mairie).
5. Suivi des délais de réponse, statistiques.

### F. Administrateur BATI-HAÏTI

1. Ouvre une commune (`is_active`), crée l'organisation « Mairie de … », ses services et ses premiers comptes (avec 2FA).
2. Désigne les **signataires** sur la base d'un acte de délégation fourni par la mairie (document conservé).
3. Saisit les **références réglementaires vérifiées**, puis les pièces requises et formulaires liés ; publie une version.
4. Configure les institutions consultables et les circuits (transitions, délais).
5. Personnalise les modèles de lettres (logo, en-tête, texte) avec la mairie.
6. Valide les professionnels, consulte l'audit, supervise.

## 3. Modèles de correspondance et transitions associées

| # | Modèle | Émetteur | Officiel (signataire) | Transition liée |
|---|---|---|---|---|
| 1 | Lettre de demande de permis de construire | Propriétaire | non (consentement du demandeur) | Brouillon → Soumis |
| 2 | Accusé de réception du dossier | Mairie | oui | Soumis → Reçu |
| 3 | Avis de dossier incomplet | Mairie | oui | → Incomplet |
| 4 | Demande de pièces complémentaires | Mairie / ministère | oui | → Pièces demandées |
| 5 | Notification de correction des plans | Mairie / ministère | oui | → En attente de l'architecte |
| 6 | Demande d'avis technique | Mairie | oui | (interne) |
| 7 | Transmission de dossier à un ministère | Mairie | oui | → Transmis à un ministère |
| 8 | Avis technique favorable | Ministère / service technique | oui | Avis signé |
| 9 | Avis technique défavorable | Ministère / service technique | oui | Avis signé |
| 10 | Invitation à une inspection | Mairie | oui | → Inspection à programmer |
| 11 | Rapport de visite | Mairie | oui | → Inspection effectuée |
| 12 | Notification de décision | Autorité habilitée | oui (`can_issue_decisions`) | → Approuvé / Refusé |
| 13 | Notification de rejet motivé | Autorité habilitée | oui | → Refusé |
| 14 | Notification de validation ou d'autorisation | Autorité habilitée **uniquement** | oui | → Approuvé |
| 15 | Correspondance libre | Tout acteur autorisé | selon émetteur | — |

**Le contenu juridique de ces lettres n'est pas rédigé par la plateforme** : les modèles livrés sont des gabarits neutres avec variables (`{{dossier.reference}}`, `{{projet.nom}}`, `{{destinataire.nom}}`…) que chaque institution remplace par son propre texte validé.

## 4. Qui peut écrire à qui

| De ↓ / À → | Propriétaire | Architecte / Ingénieur | Constructeur | Mairie | Ministère |
|---|---|---|---|---|---|
| Propriétaire | — | ● (même projet) | ● (même projet) | ● (dossier soumis) | ◐ si le ministère a ouvert l'échange |
| Architecte / Ingénieur | ● | ● | ● | ● | ◐ idem |
| Constructeur | ● | ● | — | ● | — |
| Mairie | ● | ● | ● | ● (services internes) | ● |
| Ministère | ◐ si autorisé par la configuration | ● (dossier transmis) | — | ● | ● |

● autorisé · ◐ conditionnel · — non prévu. Destinataires proposés = intervenants du dossier uniquement : impossible d'écrire à un utilisateur sans lien avec le dossier.
