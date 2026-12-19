# BATI-HAÏTI — Points réglementaires et administratifs à confirmer

Aucun de ces points n'est codé en dur. Chacun correspond à un **paramètre configurable**, vide ou désactivé par défaut, à renseigner par l'administrateur **avec la source officielle** (table `regulations`, champ `verified_by`).

| # | Point à confirmer | Interlocuteur probable | Paramètre dans la plateforme |
|---|---|---|---|
| 1 | Liste officielle des pièces exigées pour un permis de construire, par commune et par type/taille de projet | Mairies pilotes ; ministère compétent en urbanisme et travaux publics | `requirements` + `regulations` |
| 2 | Autorité compétente pour délivrer le permis (mairie seule ? visa d'un ministère ? seuils ?) | Mairies, ministères concernés | `workflow_transitions` + `signatories.can_issue_decisions` |
| 3 | Cas où un avis ministériel ou institutionnel est obligatoire (hauteur, usage, zone, environnement…) | Ministères concernés | `municipalities.settings.consultation_rules` |
| 4 | Cas où une inspection préalable est requise | Mairies | `settings.inspection_rules` |
| 5 | Délais légaux ou usuels (accusé de réception, instruction, réponse aux pièces, avis) | Mairies, ministères | `workflow_steps.default_delay_days`, `correspondence_templates.default_response_days` |
| 6 | Valeur juridique de la signature électronique et du consentement en ligne ; méthode acceptable (case à cocher, OTP, certificat) | Juriste, autorités | `signatures.method` autorisée par commune |
| 7 | Qui peut déposer : propriétaire seulement, mandataire avec procuration, architecte au nom du propriétaire ? | Mairies | `settings.allow_professional_submission`, pièce « procuration » |
| 8 | Ordre / registre professionnel des architectes et ingénieurs et format du numéro d'inscription | Ordres professionnels | `professionals.registration_body`, validation configurable |
| 9 | Identifiants légaux des entreprises (NIF, patente, autres) | Administration fiscale / commerce | champs du formulaire constructeur |
| 10 | Pièces d'identité acceptées (CIN, NIF, passeport…) | Mairies | options du Formulaire 1 |
| 11 | Justificatifs de droit sur le terrain acceptés (titre, acte notarié, bail, autre) | Mairies, notaires | catégories de documents + options du Formulaire 2 |
| 12 | Existence et format d'une référence cadastrale exploitable | Organisme cadastral, CNIGS | Formulaire 2 (champ optionnel) |
| 13 | Codes officiels des communes et sections communales | IHSI | `municipalities.code`, `communal_sections` |
| 14 | Couches cartographiques utilisables, licences et conditions (CNIGS, HaitiData, autres) | CNIGS, détenteurs des données | couches activées une à une par l'admin |
| 15 | Normes techniques applicables (parasismique, paracyclonique…) et pièces associées (notes de calcul, études de sol) | Ministère compétent, ordres professionnels | `requirements` avec conditions |
| 16 | Frais de dossier / taxes et modalités de paiement | Mairies | **non implémenté** : module de paiement volontairement absent tant que non confirmé |
| 17 | Durée de conservation des dossiers et archives publiques | Mairies, archives nationales | politique de conservation configurable |
| 18 | Protection des données personnelles : cadre légal applicable, hébergement (en Haïti ou à l'étranger) | Juriste, autorités | choix d'hébergement au déploiement |
| 19 | Format de numérotation des dossiers et des correspondances souhaité par chaque mairie | Mairies | `settings.reference_format`, `settings.correspondence_prefix` |
| 20 | Textes des modèles de lettres officielles | Chaque institution | `correspondence_templates` |
| 21 | Traductions créoles des libellés officiels | Locuteurs + mairies | `packages/i18n/ht.json` |
