# WAVE HUNT — PROGRESS (tracker de session)

But : tout nouveau contexte (nouvelle session) reprend le travail en < 2 minutes.
Dernière mise à jour : 2026-12-28.

## État du repo
- GitHub : `Vitalcheffe/wave-hunt` (public), branche `main`, tous les commits **signés GPG** et Verified.
- Clé de signature : GPG ed25519-slot dans `GNUPGHOME=/home/z/my-project/.gnupg` (PERSISTANT), wrapper `gpg.program=/home/z/my-project/scripts/gpg-wave.sh`, pubkey sauvegardée `scripts/wave-hunt-gpg.pub` (déjà uploadée sur le compte GitHub).
- Si la signature échoue dans une nouvelle session : `git config gpg.program /home/z/my-project/scripts/gpg-wave.sh` (déjà dans .git/config du clone).
- Push : remote `origin` avec PAT dans l'URL (déjà configuré).
- CI : GitHub Actions `ci.yml` → `python3 tools/check_project.py` + `luau-compile` sur tous les fichiers + `rojo build` + **type gate luau-lsp** + **harness headless**.

## Validation build (refaite 2026-12-28)
- `python3 tools/check_project.py` → 31 fichiers clean, 0 warn.
- `luau-compile --binary` → 31/31 fichiers, 0 erreur de syntaxe.
- `rojo build -o dist/wave-hunt.rbxlx` → réussit (rojo 7.4.4).
- `luau-lsp analyze` (defs Roblox officielles + sourcemap Rojo) → **api-critical = 0** (gate `tools/typecheck_gate.py`).
- **Harness headless** (`tools/harness/scenario.luau`, 39 assertions) → **39/39 PASS** : le VRAI Main.server.lua tourne dans un Roblox simulé (scheduler task.*, Heartbeat, DataStores mémoire) avec 2 joueurs simulés : spawn, tir, dés, catch, vol, livraison, revenus, upgrades, vague complète, quêtes, tutoriel, rebirth, sauvegarde, reçus.
- SelfTest boot : 10 invariants Config (appelé par Main.server.lua).

## Session 2026-12-28 — QA profonde (bugs trouvés et corrigés)
- **4 bugs critiques d'API Roblox** (auraient cassé le jeu en Studio, détectés par le type gate) :
  1. `RaycastParams.Exclude` est READ-ONLY (UIController, InputController, CrosshairFX) → tout raycast client plantait → remplacé par `FilterDescendantsInstances`.
  2. `ContextActionService:SetPriority` n'existe pas (InputController mobile, CameraController mobile) → `BindActionAtPriority`.
  3. `Enum.HighlightDepthMode.OccludedOnly` → le vrai membre est `Occluded` (CreatureRecipes).
  4. `Enum.ProductPurchaseDecision.NotProcessed` → le vrai membre est `NotProcessedYet` (MonetizationService).
- **2 bugs critiques de logique** (détectés par le harness headless) :
  5. `buildMysteryCrate` : `local function` sur la ligne 135 SHADOWAIT la forward-declaration (ligne 81) → nil au premier roll Mystère (5%) → **la boucle de spawn mourait** → plus aucun animal. Fix : `function buildMysteryCrate(...)` (assigne la locale forward-déclarée).
  6. `DataManager.AddStat` : `RangeReached` (clé MAX) absente de newProfile.Stats → comparaison `> nil` → **chaque tir plantait avant despawn/catch/capture**. Fix : garde `stats[key] or 0` + `RangeReached = 0` dans le profil par défaut (round-trip persistance).
- Bugs UX/robustesse : spam de notifications du coffre gratuit (throttle 2 s par joueur), `SellAll` sur enclos vide ("vendu 0 $"), lecture du pivot du modèle après despawn (targetPos mis en cache), fuite mémoire des tables par-joueur de MonetizationService (purge au PlayerRemoving).
- Nouveau outillage qualité : `tools/typecheck_gate.py` (gate API Roblox en CI), `tools/build_harness.py` + `tools/harness/roblox_mock.luau` + `tools/harness/scenario.luau` (playtest headless exécutable, ajouté en CI).

## Systèmes implémentés (serveur)
- Map 6 zones + 8 ranchs + refuges + props storytelling + ambience particules + panneaux plaza.
- Espèces : 24 recettes signatures (CreatureRecipes), anim membres 8 Hz, matériaux Argent/Or/Rubis/Prisme, auras dorées, caisses Mystère.
- Vagues : Idle→Warning(10s, klaxon)→Sweep (mur 4 couches, embruns, débris, roar spatial, nappes de mousse), knockback + lâcher de prise (vol de tag 15 s), refuges sûrs + surf bonus.
- Tir : raycast serveur + distance + zone + LOS, RE_ShotResult (RANGE/ZONE/BEHIND/BLOCKED/GONE), dés ×luck, facteurs taille/matériau, cap luck 100.
- Ranch : slots/fence tributes, income 1 s, auras, sell/equip-best, tapis x10 niveaux (tributes 4/7/10), base levels.
- Rebirth : 1.5M x2.4, wipe cash/animaux/fence/base, garde armes/tapis/entrainement, revenus x2 + gains portee x1.25.
- Quêtes : 3 quotidiennes déterministes (seed jour UTC, mulberry32), 12 succès progressifs, streak quotidien (claim), tutoriel 6 étapes serveur avec fast-forward, récompenses.
- Monétisation : gamepasses (0 = désactivé), ProcessReceipt (NotProcessedYet si absent), potions (ApplyPotion unifié), coffre gratuit, codes hebdo.
- Leaderboards OrderedDataStore (cash + range) + monolithes plaza.
- Sécurité : token-bucket par (joueur, remote) via proxy RemoteService, garde walkspeed, rollback téléport, validation tir serveur complète.

## Systèmes implémentés (client)
- HUD complet + panneau QUÊTES (Q + badge réclamables) + shop/ranch + codes + settings de scale mobile.
- Tir : raycast centre écran, bouton mobile TIR (ContextActionService BindActionAtPriority), cooldown par arme (CurrentWeapon dans RE_StatsUpdated).
- Caméra : ADS RMB/mobile, FOV 70→40, sensibilité, kick de recul.
- CrosshairFX : scan cible 7 Hz, hitmarkers, tags TROP LOIN/ZONE, tracers + puffs.
- DiceFX : dés 3D monde, reveal faces, LUCK x{N} palier couleur, confettis ≥25, flash + shake ≥100.
- Son : pool + drift pitch, couches vagues (klaxon/nappe/ticks), ambience par zone subtile, master volume.
- Tutoriel : carte 6 étapes + dots + chevron, vétéran = rien d'affiché.

## Reste à faire (priorisé)
1. [ ] Playtest Studio complet selon docs/PLAYTEST.md (nécessite Roblox Studio — hors sandbox) ; corriger ce qui en sort. Le harness headless (39/39) couvre déjà la logique serveur en simulation.
2. [ ] Remplir les IDs réels (gamepasses `Config.Gamepasses`, dev products `Config.DevProducts`, groupe) quand la place Roblox existe.
3. [x] ~~Luau type-checking strict en CI~~ → FAIT 2026-12-28 : type gate `tools/typecheck_gate.py` (api-critical=0) dans la CI.
4. [x] ~~Playtest automatisé~~ → FAIT 2026-12-28 : harness headless 39/39 en CI (logic serveur). Playtest Studio réel reste à faire.
5. [ ] Sons additionnels si de nouveaux rbxasset vérifiés identifiés (voir Config.Sounds, uniquement rbxasset://).
6. [ ] Optimisation : pooling des modèles d'animaux si profiling Studio le justifie.
7. [ ] Site web VERCEL : GELÉ par décision produit (la priorité est le jeu).
