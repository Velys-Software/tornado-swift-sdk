# Lire la carte

[CLAUDE.md](CLAUDE.md) donne une ligne par concept. Ce fichier dit quels chemins
sont actifs et quels noms prêtent à confusion. La carte ne décrit ni la production
ni un déploiement.

## Univers

Tout le code de la bibliothèque est actif. Les tests et exemples ne sont pas listés.

## Noms en double

| Nom | Sens 1 | Sens 2 |
|---|---|---|
| Authentification d'un webhook | Clé partagée comparée : `Sources/TornadoAPI/Webhooks/WebhookVerification.swift:43` | Signature HMAC d'un webhook de job, quand la signature est activée pour la clé : `Sources/TornadoAPI/Webhooks/WebhookVerification.swift:105` |
| Événement | Événement de job : `Sources/TornadoAPI/Webhooks/WebhookVerification.swift:131` | Événement d'organisation : `Sources/TornadoAPI/Webhooks/WebhookVerification.swift:136` |

## Frontières

Le SDK suit le contrat public de TornadoAPI (`TornadoAPI/docs/api-reference/`). Un champ ou une route ajoutés au serveur n'existent dans le SDK qu'une fois ajoutés ici et publiés ; comparer avec les huit autres SDK (`tornado-*-sdk`) pour garder la même surface.
