# WAVE HUNT

WAVE HUNT est un jeu Roblox de chasse rythmé par une vague. Le monde est un couloir de six biomes que traverse,
toutes les 75 à 125 secondes, un mur d'eau : vous revendiquez un des huit ranchs de la place de départ, vous
entraînez votre portée sur un mannequin, vous chassez 24 espèces originales — du Coq Eclair (60 $) au Kraken
Emeraude (50 000 000 000 $) — pendant que vos dés multiplient votre chance sous vos yeux, puis vous portez vos
prises jusqu'à l'enclos avant que la vague ne les emporte. Chaque chiffre du jeu vit dans un seul fichier,
`src/ReplicatedStorage/Shared/Config.lua` ; tout le projet est 100 % procédural (`Instance.new` uniquement,
aucun mesh importé), versionné avec Rojo et encadré par un contrat d'interfaces strict (`docs/INTERFACES.md`).

## Caractéristiques

- **8 ranchs** à revendiquer sur la place de départ (2 rangées de 4), serveurs de 8 joueurs, clôture personnelle,
  pad LIVRAISON, mannequin, tapis roulant et panneau au nom du propriétaire.
- **6 zones de biomes** en couloir de 200 studs chacune : Prairie (portée 0), Savane (200), Jungle (800),
  Désert (3 000), Toundra (10 000), Marais (30 000). Palette naturelle et lumineuse, jamais de néon-sur-noir.
- **24 espèces originales**, 4 par zone (une par palier de rareté), valeurs de 60 $ à 50 000 000 000 $ :
  les Epiques dégagent une aura de +10 % et les Legendaires de +25 % sur le revenu du ranch.
- **8 armes** de 0 $ (Lance-Pierre Pro) à 5 000 000 $ (Magma Core), qui portent **1 à 4 dés** — le moteur
  de chance du jeu. Faces {1, 2, 5, 10, 25, 50}, pondérées {40, 25, 18, 10, 5, 2}, espérance ≈ 5× par dé.
- **Maths de chance** : `chance_i = 1 - (1 - p_i) ^ luck`. Taille et matériau sont jetés indépendamment à
  chaque capture et le LUCK (produit des dés, ×1,5 avec LuckyCharm, ×2 avec la potion) relève chaque probabilité.
- **5 tailles** : Normale ×1 (38 %) → Colossale ×16 (0,2 %).
- **5 matériaux** : Standard ×1 (84 %) → Prisme ×50 (0,05 %). Le cumul extrême est ×800 sur la valeur d'espèce.
- **6 mannequins d'entraînement** : +1 → +32 portée par tir (0 $ → 300 000 $), gain multiplié par ×1,25 par
  renaissance. Chaque animal touché donne aussi +1 de portée.
- **Tapis roulant à 10 niveaux** (+1,5 vitesse par niveau, 1 000 $ → 1 600 000 000 $) avec **tributs
  d'animaux vivants** aux niveaux 4, 7 et 10.
- **5 niveaux de base** : +6 % de revenu de ranch par niveau, multiplicatif (5 000 $ → 50 000 000 $).
- **Renaissance** : seuil 1 500 000 $ puis ×2,4 par palier ; **×2 revenu** et **×1,25 gain de portée** permanents
  et cumulés ; garde armes, tapis et mannequin ; réinitialise cash, animaux, clôture et base.
- **3 types de vagues** : Prime (55 %, 55 studs/s, zones 1 à 3), Rapide (30 %, 95 studs/s, zones 1 à 4,
  récompense 250 $), Mega (15 %, 75 studs/s, tout le couloir, récompense 1 000 $). Klaxon et bandeau 10 s
  avant l'impact ; un porteur touché laisse tomber sa prise.
- **Caisses mystère** : 5 % des apparitions deviennent une caisse dont la capture tire une espèce d'une
  zone supérieure à la vôtre.
- **24 recettes de créatures signatures** : silhouette par archétype (Quad/Bird/Biped/Serpent/Blob) + une
  signature par espèce (cornes du Taureau, rayures du Zèbre, crinière du Lion, capuchon du Cobra, défenses
  du Mammouth, tentacules du Kraken...), animations membres à 8 Hz (pattes, ailes, ondulation, pulsation),
  aura dorée sur les espèces à bonus.
- **Vagues spectaculaires** : mur d'eau en 4 couches + embruns + débris qui défilent + nappes de mousse,
  klaxon 3 coups à l'alerte, roar spatial pendant le sweep (pitch par type de vague).
- **Feel de tir complet** : raycast au centre écran, visée (RMB / bouton mobile) avec zoom 70→40,
  crosshair dynamique avec scan de cible, hitmarkers, tracers, puffs d'impact, tags TROP LOIN / ZONE.
- **Dés de chance en 3D** : 1 à 4 dés qui tombent au-dessus de la prise, faces révélées une à une,
  panneau LUCK ×N coloré par palier, confettis ≥ 25, flash écran + secousse caméra ≥ 100.
- **Rétention complète** : 3 quêtes quotidiennes déterministes (mêmes pour tous le jour donné), 12 succès
  progressifs, série quotidienne (streak ×2 par jour jusqu'au jour 7), tutoriel serveur en 6 étapes avec
  récompense finale, codes hebdo, coffre gratuit.
- **Sécurité serveur** : token-bucket par remote, garde walkspeed + rollback téléport, validation tir
  (distance + zone + ligne de vue) 100 % serveur, auto-corrections sans kick.
- **Mobile natif** : bouton TIR et VISEE (ContextActionService), UIScale adaptatif des panneaux.
- **Refuges** creusés tous les 100 studs (largeur 26, profondeur 18) : sûrs quand le front passe, avec
  récompense pour le porteur réfugié.
- **Classements TOP CASH + TOP RANGE** sur monolithes de pierre à trame dorée : OrderedDataStores
  `WaveHuntCash_v1` et `WaveHuntRange_v1`, 10 lignes, mise à jour toutes les 60 s et au départ.
- **Sauvegarde** : DataStore `WaveHunt_v1`, clé `Player_<UserId>`, autosave 60 s, 3 tentatives, vidage
  `BindToClose` à l'arrêt du serveur.
- **Monétisation prête à brancher** : 4 gamepasses et 3 produits développeur, identifiants à coller dans
  `Config.lua` (0 = désactivé) — voir `docs/MONETIZATION.md`.

## Économie — les chiffres réels

| Poste | Chiffre (source : `Config.lua`) |
| --- | --- |
| Cash de départ | 30 $ (`Config.Economy.StartingCash`) |
| Arme de départ | Lance-Pierre Pro — 0 $, 1 dé |
| Armes — total des 7 achats | 6 249 750 $ (250 $ → 5 000 000 $) |
| Mannequins — total des 5 achats | 375 000 $ (+1 → +32 portée par tir) |
| Clôture — total des 3 achats | 222 000 $ (5 → 12 emplacements, tributs aux 2 derniers) |
| Tapis roulant — total des 10 niveaux | 2 043 751 000 $ (+1,5 vitesse par niveau) |
| Niveaux de base — total des 5 niveaux | 55 555 000 $ (+6 % de revenu par niveau) |
| Première renaissance | 1 500 000 $, puis ×2,4 par palier (3 600 000 $, 8 640 000 $, ...) |
| Effets de renaissance | ×2 revenu et ×1,25 gain de portée, permanents et cumulés |
| Revenu d'un animal parqué | `Valeur / 60` par seconde (Coq Eclair 60 $ → 1 $/s ; Kraken Emeraude 50 000 000 000 $ → 833 333 333 $/s) |
| Vente d'un animal | 60 % de sa valeur (`SellRatio`) |
| Vagues | toutes les 75–125 s ; klaxon 10 s avant l'impact ; récompenses 250 $ (Rapide) et 1 000 $ (Mega) |
| Coffre gratuit | toutes les 600 s ; 300 s de ×2 argent et ×2 gain de portée |

## Structure du dépôt

```text
wave-hunt/
├── aftman.toml                       # épingle rojo 7.4.4
├── default.project.json              # arborescence Rojo -> DataModel
├── tools/
│   └── check_project.py              # vérificateur statique (porte qualité)
├── docs/
│   ├── INTERFACES.md                 # contrat serveur/client (normatif)
│   ├── DA.md                          # direction artistique et moodboard
│   ├── GDD.md                         # document de game design
│   ├── SETUP.md                       # guide d'installation et de test
│   ├── MONETIZATION.md                # guide de monétisation
│   ├── PLAYTEST.md                    # plan de test manuel Studio (15 min)
│   ├── PROGRESS.md                    # tracker de session (reprise < 2 min)
│   └── BALANCE.md                     # audit d'équilibrage généré
└── src/
    ├── ReplicatedStorage/Shared/
    │   ├── Config.lua                 # source unique de vérité
    │   └── Util.lua                   # aides (Make, WeightedPick, LuckChance...)
    ├── ServerScriptService/Server/
    │   ├── Main.server.lua            # amorçage et ordre des services
    │   └── Modules/                   # 19 modules serveur (SelfTest, EventHub, Security,
    │                                  #   Quest, CreatureRecipes, Species, Weapon, Capture,
    │                                  #   Ranch, Wave, Map, Training, Upgrade, Rebirth,
    │                                  #   Monetization, Leaderboard, DataManager, Remote)
    └── StarterPlayer/StarterPlayerScripts/Client/
        ├── Main.client.lua            # amorçage client (10 contrôleurs)
        └── Modules/                   # UIController, QuestUI, InputController, CameraController,
                                       #   CrosshairFX, DiceFXController, TutorialController,
                                       #   Notifications, SoundController
```

## Démarrage rapide

```bash
# depuis la racine du dépôt
aftman install        # installe rojo 7.4.4 (pin aftman.toml)
rojo serve            # synchronisation en direct avec Studio
# ou, en un coup :
rojo build -o WaveHunt.rbxlx
```

1. Installez le plugin Rojo dans Roblox Studio, puis **Connect** depuis son panneau pendant que
   `rojo serve` tourne (ou ouvrez le `WaveHunt.rbxlx` produit par `rojo build`).
2. Dans Studio : **Game Settings → Security → Enable Studio Access to API Services** — indispensable
   pour les DataStores et les classements.
3. **Publiez le jeu une fois** (File → Publish to Roblox As...) : l'expérience doit exister sur Roblox
   pour que DataStores, classements et monétisation fonctionnent, même en test Studio.
4. Démarrez une partie : **revendiquez un pad de ranch** (il passe à l'or une fois pris), puis **faites
   votre premier tir** sur le mannequin d'entraînement — la portée grimpe de +1 par tir au palier 1.

Le guide détaillé (dépannage inclus) est dans `docs/SETUP.md`.

## À vous de le faire vôtre

Le jeu se règle entièrement depuis `src/ReplicatedStorage/Shared/Config.lua`. Changez les valeurs dans ce
fichier, jamais dans les modules — les modules ne font que lire la configuration.

| Section | Contenu |
| --- | --- |
| `Config.Game` | dimensions du monde, cap de 10 animaux vivants par zone, apparition toutes les 3 s, autosave 60 s, coffre gratuit 600 s / 300 s |
| `Config.Zones` | 6 biomes : noms, portées requises, palettes de sol, brouillard, ciel |
| `Config.Refuges` | espacement (100 studs), largeur, profondeur |
| `Config.Wave` | intervalle (75–125 s), avertissement 10 s, types Prime / Rapide / Mega (poids, vitesse, portée, récompense) |
| `Config.Range`, `Config.Training` | portée de départ (80), gain par tir, 6 mannequins (coût, gain) |
| `Config.Weapons`, `Config.Dice` | 8 armes (coût, dés) et faces de dés avec pondérations |
| `Config.RarityWeights`, `Config.Sizes`, `Config.Materials` | probabilités et multiplicateurs des facteurs de capture |
| `Config.Species` | 24 espèces : valeur, rareté, zone, silhouette, échelle, aura |
| `Config.Enclosure`, `Config.Treadmill`, `Config.BaseLevels` | coûts, emplacements, tributs, bonus |
| `Config.Rebirth` | seuil, croissance ×2,4, multiplicateurs, ce qui est gardé / réinitialisé |
| `Config.Gamepasses`, `Config.DevProducts` | identifiants à coller (0 = désactivé) |
| `Config.Theme`, `Config.UI`, `Config.Sounds` | palette, polices, sons (rbxasset uniquement) |
| `Config.Remotes` | noms des remotes, fixés par le contrat d'interfaces |

## Remotes

Noms fixés par `Config.Remotes`, créés par le serveur sous `ReplicatedStorage.Remotes`.

| Remote | Type | Sens | Rôle |
| --- | --- | --- | --- |
| `RF_GetStats` | RemoteFunction | client → serveur | stats HUD : cash, portée, revenu, vague, LUCK, coût de renaissance, passes |
| `RF_GetRanchState` | RemoteFunction | client → serveur | état du ranch : claim, clôture, animaux parqués, armes |
| `RF_BuyUpgrade` | RemoteFunction | client → serveur | achat arme / clôture / base / mannequin / tapis (tributs inclus) |
| `RF_SetWeapon` | RemoteFunction | client → serveur | équipe une arme possédée |
| `RF_RanchAction` | RemoteFunction | client → serveur | vendre, tout vendre, équiper le meilleur |
| `RF_Rebirth` | RemoteFunction | client → serveur | renaissance (throttle 1 s) |
| `RF_ClaimCode` | RemoteFunction | client → serveur | code hebdo (une fois par joueur, persisté) |
| `RF_ClaimReward` | RemoteFunction | client → serveur | réclamation quête / succès / bonus quotidien (streak) |
| `RE_Fire` | RemoteEvent | client → serveur | intention de tir `{TargetKind, TargetId, Distance}`, validée par le serveur (distance + zone + LOS re-calculées) |
| `RE_ShotResult` | RemoteEvent | serveur → client | résultat de tir : hitmarker, tags TROP LOIN / ZONE / BLOQUÉ |
| `RE_StatsUpdated` | RemoteEvent | serveur → client | push de stats (throttle 0,25 s), inclut `CurrentWeapon` |
| `RE_WaveUpdate` | RemoteEvent | serveur → client | phase, type, compte à rebours et position du front de vague |
| `RE_CaptureResult` | RemoteEvent | serveur → client | dés, LUCK, taille, matériau, valeur, « 1 chance sur X », position 3D pour les dés |
| `RE_QuestUpdated` | RemoteEvent | serveur → client | quêtes du jour, succès, série, badges de réclamation |
| `RE_TutorialStep` | RemoteEvent | serveur → client | étape de tutoriel courante (titre, description, progression) |
| `RE_RanchUpdated` | RemoteEvent | serveur → client | événements de ranch (claim, achat, entrée/sortie d'animal, renaissance) |
| `RE_Notify` | RemoteEvent | serveur → client | toasts info / succès / erreur |

## Documentation

| Document | Contenu |
| --- | --- |
| `docs/INTERFACES.md` | contrat serveur/client normatif : schéma de données, remotes, formules |
| `docs/GDD.md` | document de game design : boucle, différenciateurs, zones, rythme, roadmap |
| `docs/SETUP.md` | guide d'installation, première partie, liste de test, dépannage |
| `docs/MONETIZATION.md` | création des gamepasses et produits, ProcessReceipt, coffre gratuit, prix |
| `docs/DA.md` | direction artistique, palette et moodboard |
| `docs/BALANCE.md` | audit d'équilibrage chiffré, généré par `scripts/balance_sim.py` (dés, luck, revenus par zone, jalons 60 min, constats et recommandations) |
| `docs/PLAYTEST.md` | plan de test manuel Studio : 8 sections, 15 minutes, boucles cœur à cœur |
| `docs/PROGRESS.md` | tracker de session : état du repo, signature des commits, reste à faire |

## Site vitrine (Vercel) — GELÉ

`site/` contient une landing page statique déjà prête (HTML/CSS/JS pur, zéro dépendance). **GELÉE par
décision produit** : la priorité est 100 % le jeu Roblox. Déploiement possible plus tard via Vercel,
**Root Directory = `site`**, aucune commande de build, sortie = `.` (détails dans `site/README-DEPLOY.md`).

```bash
python3 scripts/balance_sim.py   # régénère docs/BALANCE.md après tout réglage de Config
```

## CI et qualité

La porte qualité du dépôt est le vérificateur statique `tools/check_project.py`, conçu pour tourner en CI
(emplacement prévu : `.github/workflows/`) et exécutable localement :

```bash
python3 tools/check_project.py
```

Il doit toujours se terminer par « N files clean » (code de sortie 0). Il contrôle, sur chaque fichier
`.lua` de `src/` : l'équilibre lexical des blocs (fonctions, conditions, boucles, parenthèses), les motifs
interdits (`getgenv`, `_G`, `loadstring`, `HttpService`, `wait` / `spawn` / `delay` historiques), la présence
du pragma `--!strict`, puis la cohérence de `Config.lua` (24 espèces aux identifiants uniques, 8 armes),
le pin `rojo 7.4.4` dans `aftman.toml` et la validité de `default.project.json`. Toute défaillance sort
avec le code 1 et casse la build.

La chaîne CI complète (`.github/workflows/ci.yml`) enchaîne ensuite : compilation Luau de chaque fichier,
`rojo build` de la place, **type gate Roblox** (`luau-lsp analyze` + defs officielles — attrape les APIs
inexistantes), **harnais serveur headless** (68 assertions — le vrai serveur tourne dans un Roblox simulé)
et **harnais client UI headless** (`tools/harness/client_scenario.luau`, 82 assertions — les vrais
contrôleurs UI bootent contre le vrai serveur, chaque remote UI et chaque touche F/R/O/Q/C/Escape sont
exercés, splash de boot maintenu puis détruit, séquence 3D de dés spawnée dans le monde, HUD masqué
pendant les modales puis restauré, toasts en file derrière un panneau puis vidangés, zéro erreur
d'exécution). Une **chaîne de preuve visuelle** (`tools/harness/ui_dump.luau` +
`tools/render/ui_render.py`) rastre aussi l'arbre UI réel en 21 scènes PNG de contrôle (voir
`docs/VISUAL_QA.md` — approximations honnêtement étiquetées, jamais un rendu engine). Le rendu pixel
final se vérifie dans Roblox Studio (`dist/wave-hunt.rbxlx`).
