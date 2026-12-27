# WAVE HUNT — PROGRESS (tracker de session)

But : tout nouveau contexte (nouvelle session) reprend le travail en < 2 minutes.
Dernière mise à jour : 2026-12-27.

## État du repo
- GitHub : `Vitalcheffe/wave-hunt` (public), branche `main`, tous les commits **signés GPG** et Verified.
- Clé de signature : GPG ed25519-slot dans `GNUPGHOME=/home/z/my-project/.gnupg` (PERSISTANT), wrapper `gpg.program=/home/z/my-project/scripts/gpg-wave.sh`, pubkey sauvegardée `scripts/wave-hunt-gpg.pub` (déjà uploadée sur le compte GitHub).
- Si la signature échoue dans une nouvelle session : `git config gpg.program /home/z/my-project/scripts/gpg-wave.sh` (déjà dans .git/config du clone).
- Push : remote `origin` avec PAT dans l'URL (déjà configuré).
- CI : GitHub Actions `ci.yml` → `python3 tools/check_project.py`.

## Validation build (faite cette session)
- `python3 tools/check_project.py` → 31 fichiers clean, 0 warn.
- `luau-compile --binary` (binaires /tmp/luau-bin, téléchargés des releases officielles) → 31/31 fichiers, 0 erreur de syntaxe.
- `rojo build -o dist/wave-hunt.rbxlx` → réussit (rojo 7.4.4, /tmp/rojo-bin/rojo).
- SelfTest boot : 10 invariants Config (appelé par Main.server.lua).

## Systèmes implémentés (serveur)
- Map 6 zones + 8 ranchs + refuges + props storytelling + ambience particules + panneaux plaza.
- Espèces : 24 recettes signatures (CreatureRecipes), anim membres 8 Hz, matériaux Argent/Or/Rubis/Prisme, auras dorées, caisses Mystère.
- Vagues : Idle→Warning(10s, klaxon)→Sweep (mur 4 couches, embruns, débris, roar spatial, nappes de mousse), knockback + lâcher de prise (vol de tag 15 s), refuges sûrs + surf bonus.
- Tir : raycast serveur + distance + zone + LOS, RE_ShotResult (RANGE/ZONE/BEHIND/BLOCKED/GONE), dés ×luck, facteurs taille/matériau, cap luck 100.
- Ranch : slots/fence tributes, income 1 s, auras, sell/equip-best, tapis x10 niveaux (tributes 4/7/10), base levels.
- Rebirth : 1.5M x2.4, wipe cash/animaux/fence/base, garde armes/tapis/entrainement, revenus x2 + gains portee x1.25.
- Quêtes : 3 quotidiennes déterministes (seed jour UTC, mulberry32), 12 succès progressifs, streak quotidien (claim), tutoriel 6 étapes serveur avec fast-forward, récompenses.
- Monétisation : gamepasses (0 = désactivé), ProcessReceipt, potions (ApplyPotion unifié), coffre gratuit, codes hebdo.
- Leaderboards OrderedDataStore (cash + range) + monolithes plaza.
- Sécurité : token-bucket par (joueur, remote) via proxy RemoteService, garde walkspeed, rollback téléport, validation tir serveur complète.

## Systèmes implémentés (client)
- HUD complet + panneau QUÊTES (Q + badge réclamables) + shop/ranch + codes + settings de scale mobile.
- Tir : raycast centre écran, bouton mobile TIR (ContextActionService), cooldown par arme (CurrentWeapon dans RE_StatsUpdated).
- Caméra : ADS RMB/mobile, FOV 70→40, sensibilité, kick de recul.
- CrosshairFX : scan cible 7 Hz, hitmarkers, tags TROP LOIN/ZONE, tracers + puffs.
- DiceFX : dés 3D monde, reveal faces, LUCK x{N} palier couleur, confettis ≥25, flash + shake ≥100.
- Son : pool + drift pitch, couches vagues (klaxon/nappe/ticks), ambience par zone subtile, master volume.
- Tutoriel : carte 6 étapes + dots + chevron, vétéran = rien d'affiché.

## Reste à faire (priorisé)
1. [ ] Playtest Studio complet selon docs/PLAYTEST.md (nécessite Roblox Studio — hors sandbox) ; corriger ce qui en sort.
2. [ ] Remplir les IDs réels (gamepasses `Config.Gamepasses`, dev products `Config.DevProducts`, groupe) quand la place Roblox existe.
3. [ ] Luau type-checking strict avec globalTypes.d.luau (luau-analyze --defs) en CI — optionnel.
4. [ ] Sons additionnels si de nouveaux rbxasset vérifiés identifiés (voir Config.Sounds, uniquement rbxasset://).
5. [ ] Optimisation : pooling des modèles d'animaux si profiling Studio le justifie.
6. [ ] Site web VERCEL : GELÉ par décision produit (la priorité est le jeu).
