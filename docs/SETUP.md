# WAVE HUNT — Guide d'installation

## Prérequis

| Outil | Où le prendre | Rôle |
| --- | --- | --- |
| Aftman | binaire de la page Releases du dépôt GitHub d'Aftman, à placer sur le `PATH` | installe et épingle les outils du projet |
| Rojo 7.4.4 | installé par Aftman ; plugin Studio (fichier `.rbxm` de la page Releases du dépôt GitHub de Rojo) | synchronisation du dépôt vers Studio |
| Roblox Studio | roblox.com/create | cible de build et tests |
| Python 3 | système (facultatif) | lancer le vérificateur `tools/check_project.py` |

## Installer les outils

```bash
cd wave-hunt
aftman install      # lit aftman.toml et installe rojo 7.4.4 (version épinglée)
rojo --version      # doit afficher 7.4.4
```

`aftman.toml` épingle `rojo-rbx/rojo = "7.4.4"` : c'est cette version, et aucune autre, qui doit servir
au build.

## Connecter Studio (synchronisation en direct)

1. Lancez le serveur de synchronisation depuis la racine du dépôt :

   ```bash
   rojo serve
   ```

2. Ouvrez Roblox Studio, affichez le panneau Rojo, puis **Connect** : le `DataModel` décrit par
   `default.project.json` (Scripts serveur, `ReplicatedStorage/Shared`, scripts client) est monté dans
   Studio et toute modification d'un fichier sous `src/` se synchronise en direct.

## Voie alternative : build en un coup

Sans serveur de synchronisation :

```bash
rojo build -o WaveHunt.rbxlx
```

Ouvrez `WaveHunt.rbxlx` dans Studio (File → Open from File). Le fichier est un instantané : relancez la
commande pour rafraîchir le contenu après des modifications.

## Checklist Studio (obligatoire avant la première partie)

1. **Activer l'accès aux API services** : Game Settings → Security → cocher
   `Enable Studio Access to API Services`. Sans cela, DataStore (`WaveHunt_v1`) et OrderedDataStores
   (classements) échouent silencieusement ou renvoient une erreur.
2. **Publier le jeu une fois** : File → Publish to Roblox As... — créez l'expérience sur Roblox. Les
   DataStores, classements et appels Marketplace ne fonctionnent pleinement que sur une expérience
   publiée ; republier ensuite conserve le même identifiant.
3. Vérifiez le panneau Rojo : statut connecté, aucun fichier en erreur.

## Première partie (parcours guidé)

1. **Spawn** : le joueur apparaît sur la place de départ ; le HUD affiche 30 $ de cash et la barre de
   portée à 80.
2. **Revendiquer** : marchez sur le pad lumineux d'un ranch libre — il passe à l'or, le panneau prend
   votre nom.
3. **S'entraîner** : tirez sur le mannequin de votre ranch : la portée grimpe de +1 par tir (palier 1).
4. **Chasser** : abattez un Coq Eclair (60 $) dans la Prairie — les dés tournent, la bannière de capture
   annonce taille, matériau et valeur.
5. **La vague** : le klaxon retentit et le bandeau HUD vire à l'ambre 10 s avant l'impact — plongez dans
   un refuge creusé (tous les 100 studs) pour rester au sec.
6. **Livrer** : portez la prise sur le pad **LIVRAISON** de votre ranch — l'animal se pare dans un
   emplacement et son revenu (Valeur/60 par seconde) démarre.

## Checklist de test (12 vérifications)

1. Spawn : le joueur apparaît sur la place ; HUD complet — Cash 30 $, barre de portée (80), barre d'armes
   avec le Lance-Pierre Pro allumé, pastille de compte à rebours de vague.
2. Claim : le pad d'un ranch libre est revendicable ; le pad d'un ranch déjà pris ne répond plus.
3. Tir : chaque tir sur le mannequin ajoute +1 de portée au palier 1, avec un throttle de 0,25 s entre
   gains.
4. Dés : à chaque capture, l'overlay fait tourner les dés (~1,2 s), éclate en `LUCK ×N`, puis la bannière
   affiche l'espèce, la taille, le matériau, la valeur et « 1 chance sur X ».
5. Portage : la prise flotte au-dessus du porteur, la vitesse de marche est réduite (×0,65) et le bandeau
   de portage s'affiche.
6. Livraison : le pad LIVRAISON parque l'animal dans un emplacement libre ; à l'enclos plein, une erreur
   s'affiche et la prise reste portée.
7. Revenu : chaque seconde, le cash croît de la somme `Valeur/60` des animaux parqués (1 $/s avec un
   Coq Eclair seul).
8. Tapis : l'achat d'un niveau de tapis rend le personnage visiblement plus rapide (+1,5 de vitesse par
   niveau).
9. Clôture : l'achat d'un palier de clôture augmente les emplacements (5 → 7 → 9 → 12) et consomme le
   tribut là où il est exigé.
10. Renaissance : à 500 000 $, la renaissance réinitialise cash, animaux, clôture et base ; armes, tapis
    et mannequin sont conservés ; le revenu double (×2) et le gain de portée passe à ×1,25.
11. Classements (après publication) : les monolithes TOP CASH et TOP RANGE affichent 10 lignes, actualisés
    toutes les 60 s et au départ du joueur.
12. Sauvegarde : quitter puis revenir restaure portée, cash, armes, niveaux et animaux parqués (DataStore
    `WaveHunt_v1`, autosave 60 s, vidage `BindToClose`).

## Dépannage

| Problème | Cause probable | Solution |
| --- | --- | --- |
| Le plugin Rojo ne se connecte pas | `rojo serve` n'est pas lancé, ou lancé hors de la racine du dépôt | relancer `rojo serve` depuis la racine, vérifier que `rojo --version` répond, puis **Connect** à nouveau dans le panneau Rojo |
| Erreur DataStores dans la sortie (Output) | API services non activées, ou expérience non publiée | cocher `Enable Studio Access to API Services` dans Game Settings → Security, puis publier une fois (File → Publish to Roblox As...) |
| Aucun animal n'apparaît | une tentative d'apparition par zone toutes les 3 s, plafond de 10 vivants par zone | attendre 10-15 s ; si rien ne vient, relancer le test avec Play (F5) ou Run (F8) — les variantes « Here » ne lancent pas les scripts serveur |
| La vague ne vient jamais | l'intervalle réel est de 75 à 125 s (100 s de base, aléa ×0,8-1,2) | attendre jusqu'à ~2 min en observant le compte à rebours du HUD ; le klaxon précède l'impact de 10 s |
| Achat à tribut refusé (erreur TRIBUTE) | aucun animal vivant de la rareté demandée n'est parqué dans l'enclos | livrer d'abord un animal de la rareté exigée (le plus faible en valeur est consommé en premier), puis racheter |

## Vérifier le projet

```bash
python3 tools/check_project.py
```

La commande doit se terminer par « N files clean » (code de sortie 0). C'est la même porte qualité que la
CI ; en cas d'échec, la sortie liste le fichier et la ligne en cause.
