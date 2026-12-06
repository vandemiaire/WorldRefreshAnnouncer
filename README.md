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

Le jeu ne publie pas de calendrier pour les world refreshs. L'addon repère donc l'annonce en jeu :
messages système, raid warnings, emotes de boss, messages UI et popups (`StaticPopup`). Il cherche un mot-clé
(`refresh`, `rafraîch`, `actualis`, modifiable), lit la durée (« 10 minutes », « 30 secondes », « 4:59 »),
puis lance un compte à rebours. Les paliers déjà dépassés au moment de la détection ne sont pas joués.

L'addon n'écrit rien dans le chat et n'a aucune commande `/`. Tout se fait depuis le panneau d'options,
y compris les tests (`Tester (2 min)`, `Tester (10 min)`, `Arrêter`).

## Si l'annonce n'est pas détectée

1. Cocher `Mode debug` dans les options.
2. Attendre une annonce de world refresh, puis quitter le jeu (ou `/reload`) pour que les SavedVariables soient écrites.
3. Ouvrir `WTF\Account\<compte>\SavedVariables\WorldRefreshAnnouncer.lua` : le champ `log` contient le texte exact et l'événement utilisé.
4. Si nécessaire, ajouter un mot-clé dans la liste `keywords` du même fichier, **jeu fermé**.
