# Guild Bank Watch

Un addon pour WoW Forever, et le lanceur qui l'installe et le met à jour.

Ce dépôt montre tout le code, pour que chacun puisse vérifier ce que l'addon et le lanceur font sur son PC.

Versions en ligne : addon 2.16.0, lanceur 1.1.1.

## L'addon

Il archive le journal de la banque de guilde : qui dépose, qui retire, quoi, combien et quand. Ce que ton addon lit quand tu ouvres la banque est envoyé aux rangs de la guilde qui ont accès à l'addon (par défaut le chef et les officiers), par les messages d'addon du jeu.

C'est du Lua, lisible dans `addon/GuildBankWatch`. Il n'utilise que ce que Blizzard permet aux addons. Ce dossier est exactement celui que le lanceur pose dans `Interface\AddOns`.

Il est aussi sur CurseForge : chaque version y est envoyée depuis ce dépôt (`.github/workflows/curseforge.yml`), avec ce même dossier, rien d'autre.

## Ce que le lanceur fait sur ton PC, et rien d'autre

- **Il lit** le registre de Blizzard et parcourt tes disques pour trouver `World of Warcraft\_forever_`. Il n'écrit jamais dans le registre. Il lit aussi la sauvegarde de l'addon (`WTF\Account\*\SavedVariables\GuildBankWatch.lua`), sans rien exécuter, pour savoir si l'onglet Thème te concerne.
- **Il écrit** seulement à trois endroits :
  - `Interface\AddOns\GuildBankWatch` : l'addon ;
  - `%LOCALAPPDATA%\GuildBankWatch` : ses réglages (`launcher.json`) et son journal (`launcher.log`) ;
  - ton bureau, quand tu cliques Logs : `GuildBankWatch-logs.zip`.
- **Il se met à jour** en remplaçant son propre exe quand une nouvelle version sort.
- **Désinstaller** envoie `Interface\AddOns\GuildBankWatch` à la corbeille, et seulement s'il contient `GuildBankWatch.toc`. Jamais un autre addon, jamais le dossier `WTF`.
- Pas de droits administrateur, rien au démarrage de Windows, pas d'icône près de l'horloge. Il ne lance aucun programme, à part l'explorateur pour te montrer le zip des logs, et lui-même après sa mise à jour.
- Il ne parle qu'à un seul serveur, `guildbankwatch.ariis.workers.dev`, en HTTPS, pour lire la liste des fichiers et les télécharger. Il n'envoie rien de ton PC.

## L'avertissement de Windows

Au premier lancement, Windows affiche « Windows a protégé votre ordinateur ». C'est le cas de tout programme dont l'auteur n'a pas acheté de certificat. Clique « Informations complémentaires », puis « Exécuter quand même ».

## Vérifier que ton exe est le bon

Empreinte SHA-256 du lanceur 1.1.1 :

```
28c3adcbb6eb66705932152f48d4fbe0d00ee496681c7895eb8b2e649a008fec
```

Pour lire celle de ton fichier, dans PowerShell :

```powershell
Get-FileHash .\GuildBankWatchLauncher.exe -Algorithm SHA256
```

Tu peux aussi déposer l'exe sur virustotal.com pour le faire analyser.

## Les mises à jour

- La liste des fichiers en ligne est signée (ECDSA P-256). Le lanceur refuse une liste qui n'est pas signée par la clé de l'auteur, une version plus ancienne qu'une déjà vue, un chemin qui sortirait du dossier de l'addon, et tout fichier dont l'empreinte ne correspond pas.
- La clé qui signe n'est ni dans ce dépôt ni sur le serveur. Le code et le serveur n'ont que sa moitié publique, qui sert seulement à vérifier.
- La nouvelle version est vérifiée dans un dossier à part, puis mise en place d'un coup : l'addon n'est jamais à moitié écrit.

## Le contenu du dépôt

| Chemin | Rôle |
|---|---|
| `addon/GuildBankWatch` | L'addon, tel que le lanceur l'installe |
| `addon/INSTALLATION.txt` | Comment l'installer, avec ou sans le lanceur |
| `launcher/src/Launcher.Core` | Signature, téléchargement vérifié, installation et désinstallation, recherche du jeu, logs, mise à jour du lanceur |
| `launcher/src/Launcher.App` | La fenêtre du lanceur (WPF) |
| `launcher/src/Publisher` | L'outil de l'auteur pour publier une version |
| `launcher/worker` | Le serveur des mises à jour (Cloudflare Worker) |
| `launcher/tests` | Les tests : un faux serveur et un faux dossier de jeu |
| `.github/workflows/curseforge.yml`, `.github/curseforge` | L'envoi de l'addon sur CurseForge à chaque nouvelle version, et ses notes |

## Compiler soi-même

Avec le SDK .NET 10, sous Windows :

```powershell
dotnet publish launcher/src/Launcher.App -c Release -o out/launcher
```

Les tests :

```powershell
dotnet run --project launcher/tests/Launcher.Tests -c Release
```

Un exe compilé chez toi fait la même chose, mais son empreinte peut différer de celle d'en haut selon la version des outils.

## Droits

Le code est publié pour être lu et vérifié. Tous droits réservés.
