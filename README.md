# World Refresh Announcer (WoW Forever)

Addon **réservé à WoW Forever** (interface 16001). Joue un son quand il reste **10, 5, 2 et 1 minute(s)** avant un world refresh, puis un dernier son **quand le refresh a eu lieu**.

## Installation

Copier le sous-dossier `WorldRefreshAnnouncer/` dans `World of Warcraft\_forever_\Interface\AddOns\`.
Pour distribuer l'addon, zipper ce sous-dossier : il contient uniquement les fichiers de l'addon.

Par défaut, chaque palier joue la voix correspondante du dossier `WorldRefreshAnnouncer/sounds/` (`world_refresh_<min>_<fr|en>.mp3`).
La langue se règle dans les options (`Langue des voix` : Auto, FR ou EN).
En `Auto`, elle suit celle du client : FR pour un client `frFR`, EN sinon.

Dans les options, chaque palier peut aussi utiliser un son intégré au jeu (`[WoW] ...`) ou aucun son.

Le jeu ne voit les nouveaux fichiers son qu'après un redémarrage complet du client (un `/reload` ne suffit pas).

## Configuration

Échap → Options → AddOns → **World Refresh Announcer**. Chaque réglage est enregistré dès qu'il est modifié.

## Fonctionnement

L'addon s'appuie uniquement sur l'API du jeu, sans lire aucun texte :

| API | Rôle |
|---|---|
| `SHARD_TRANSFER_IMMINENT` (événement) | Le jeu propose un world refresh : début du compte à rebours |
| `GetEvictionTimeRemaining()` | Secondes restantes avant le refresh automatique, relues 5 fois par seconde |
| `SHARD_TRANSFER` (événement) | Le refresh a eu lieu : son « Refresh effectué » |
| `SHARD_TRANSFER_CANCELLED` (événement) | Proposition annulée : arrêt silencieux |

- Les paliers déjà dépassés quand le refresh est proposé ne sont pas joués.
- Si le jeu repousse le refresh, les paliers redeviennent jouables.
- Le son « Refresh effectué » est joué au moment réel du refresh, même si tu cliques sur « Refresh now » avant la fin.
- Après la fin du compte à rebours, le jeu peut encore effectuer le refresh à tout moment. L'addon attend jusqu'à 2 minutes avant d'abandonner.
- Si un refresh est déjà proposé lors d'un `/reload`, le compte à rebours reprend.

L'addon n'écrit rien dans le chat et n'a aucune commande `/`. Tout se fait depuis le panneau d'options,
y compris les tests (`Tester (2 min)`, `Tester (10 min)`, `Arrêter le test`).

## Mode debug

Cocher `Mode debug` dans les options pour journaliser les propositions, refreshs et annulations, avec le temps restant.
Le journal est écrit dans le champ `log` de `WTF\Account\<compte>\SavedVariables\WorldRefreshAnnouncer.lua`
quand on quitte le jeu ou fait un `/reload`.

Merci à l'addon [WorldSync](https://github.com/reflectedreverb/WorldSync) (ReflectedReverb, GPL-3.0), dont le code a permis d'identifier ces API.
