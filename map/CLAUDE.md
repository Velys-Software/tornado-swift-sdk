# Carte des concepts — tornado-swift-sdk

Une ligne par concept du SDK Swift de l'API publique TornadoAPI. Tous les SDK partagent ces concepts ; seuls les fichiers changent. Petit dépôt : la carte tient en deux fichiers, sans dossier de
fiches. Le code reste la référence ; chaque ligne cite `chemin:ligne`. L'entrée du
dépôt reste [README.md](../README.md).

## Selon la question

| Question | Aller à |
|---|---|
| Qu'est-ce que X ? | la ligne ci-dessous, puis la source citée |
| Ce nom désigne deux choses ? Quel chemin est encore actif ? | [CONTEXT.md](CONTEXT.md) |
| Que touche un changement de X ? | la source citée et ses appelants ; si la question revient, écrire une fiche (voir Règles) |

## Concepts

Relevés sur `main` le 2026-12-05. Univers : `live` actif, `leftover` résiduel, `ghost` non branché.

| Concept | Ce que c'est | Univers | Source |
|---|---|---|---|
| client | Point d'entrée : clé API, URL de base, délais | live | `Sources/TornadoAPI/TornadoClient.swift:16` |
| client-options | Options de construction (URL, délai, nouvelles tentatives) | live | `Sources/TornadoAPI/Configuration.swift:4` |
| create-job | Création d'un job et ses options (format, résolution, découpe, live, destination) | live | `Sources/TornadoAPI/TornadoClient.swift:72`, `Sources/TornadoAPI/Models/CreateJob.swift:9`, `:416` |
| job | Job renvoyé par l'API, avec son statut et ses fichiers | live | `Sources/TornadoAPI/Models/Job.swift:334`, `Sources/TornadoAPI/TornadoClient.swift:91` |
| job-status | Statuts d'un job et statuts terminaux | live | `Sources/TornadoAPI/Models/Job.swift:7` |
| wait | Attente d'un job ou d'un lot jusqu'à un statut terminal | live | `Sources/TornadoAPI/TornadoClient.swift:160`, `:210` |
| bulk | Création de plusieurs jobs en une requête | live | `Sources/TornadoAPI/TornadoClient.swift:174`, `Sources/TornadoAPI/Models/Bulk.swift:23` |
| batch | Lot : lecture, renommage, démarrage | live | `Sources/TornadoAPI/TornadoClient.swift:183`, `:189`, `:197`, `Sources/TornadoAPI/Models/Batch.swift:4` |
| metadata | Métadonnées d'une URL, Short YouTube, vidéo d'émission Spotify | live | `Sources/TornadoAPI/TornadoClient.swift:221`, `:226`, `:233`, `Sources/TornadoAPI/Models/Metadata.swift:4` |
| usage | Consommation du compte | live | `Sources/TornadoAPI/TornadoClient.swift:241`, `Sources/TornadoAPI/Models/Usage.swift:8` |
| storage | Destination de stockage portée par le job ou par le compte | live | `Sources/TornadoAPI/Models/CreateJob.swift:210` |
| errors | Hiérarchie des erreurs par statut HTTP | live | `Sources/TornadoAPI/Errors.swift:9`, `:56` |
| retry | Nouvelles tentatives sur 429 et 5xx | live | `Sources/TornadoAPI/Configuration.swift:41` |
| webhook | Vérification et lecture des webhooks | live | `Sources/TornadoAPI/Webhooks/WebhookVerification.swift:43`, `:51`, `:105`, `:131`, `:136` |

## Règles

- Quand un concept demande plus qu'une ligne, créer `objects/<slug>.md` à partir du
  modèle de TornadoAPI (`internal-docs/map/_templates/object.md`) et lier la ligne.
- Ce fichier est la source ; `AGENTS.md` en est la copie générée par
  `python3 ../TornadoAPI/scripts/sync_map_entry.py --map-dir map`
  (depuis la racine du dépôt). Ne jamais éditer `AGENTS.md` à la main.
