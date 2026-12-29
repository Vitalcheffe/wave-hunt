# WAVE HUNT — PROGRESS (tracker de session)

But : tout nouveau contexte (nouvelle session) reprend le travail en < 2 minutes.
Dernière mise à jour : 2026-12-30 (session 4 — VAGUE EXCELLENCE VISUELLE v2).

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

## Session 2026-12-30 (4) — VAGUE EXCELLENCE VISUELLE v2 : audit + pipeline de rendu + refonte ciblée

Objectif du « task book » : passer d'une UI fonctionnelle à une expérience visuelle excellente, avec
preuves visuelles honnêtes (jamais un mock présenté comme rendu engine).

1. **Pipeline de preuve visuelle** (nouveau) : `tools/harness/ui_dump.luau` démarre le VRAI serveur +
   les VRAIS contrôleurs client (ordre de boot exact), pilote 21 scènes via les vrais contrats remote,
   sérialise l'arbre PlayerGui en JSON ; `tools/render/ui_render.py` rastre l'arbre réel (géométrie
   UDim2, ancres, rotations, ZIndex/DisplayOrder, couleurs, transparence, coins, traits, gradients,
   list layouts, troncature) en PNG par scène, **avec clipping ScrollingFrame réel comme l'engine**.
   Chaque planche est étiquetée APPROXIMATION. Audit programmatique (clipping texte / hors-viewport) →
   0 défaut sur 21 scènes. Rapport : `docs/VISUAL_QA.md` (vérifié vs non-vérifié, split honnête).
2. **Suppression HUD modale** : le cluster HUD (ledger, stack vagues, barre armes, rebirth, vignette)
   s'efface pendant qu'un panneau est ouvert — les bannières d'événement ne se battent plus avec les
   en-têtes de panneau pour les mêmes pixels (bug prouvé par les rendus ranch/settings/shop).
3. **Système de voies de notification câblé pour de vrai** : la carte tutoriel réserve la bande basse
   (SetReservedBottom), un panneau ouvert met la pile en pause (SetPanelBottom) et la file se vide à la
   fermeture — plus aucune collision toast/tutoriel/capture.
4. **Vague pilule hiérarchisée** : compte à rebours en span mono héros propre (pop-tick à 3/2/1).
5. **Créneaux d'armes** : clé en haut-gauche, marque haut-droite, dés alignés à gauche (fini la
   frappe double clé/multiplicateur).
6. **Codex refondu** : cartes collection verticales 4-up, rail de rareté + méta RARETÉ·ZONE par carte
   (les verrouillées montrent la rareté — vraie donnée qui tire la collection), dot rows centrés, UNE
   source de compteurs (l'ancienne puce VARIANTES flottante dupliquait et dérivait), stats ancrées dans
   la bande d'en-tête, tri déconnecté visuellement des filtres de zone, la grille s'adapte à la bande
   détail. ViewportFrame : la prévisualization crée un vrai WorldModel (procédural, archétype + couleurs
   réels) — rastérisée par l'engine dans Roblox, non-rastérisable en approximation.
7. **Ranch vide** : visualisation d'enclos (grille de slots réels en stylo + poteaux de clôture) au lieu
   d'un placeholder générique — verdict SHIP-OK à la ré-inspection.
8. **Boot** : lockup de marque empilé (chevron de vague au-dessus du wordmark), bande motif vagues,
   tag version, réticule supprimé derrière le voile.
9. **Icônes** : glyphe vague = chevron + houle (fini le « hamburger »), glyphe clôture = rails arrêtés
   avant les bords (fini le « # »), glyphes dock 16px, fermeture de panneau 16px plein contraste.
10. **Réglages** : lecture pourcentage en direct sur le slider volume. **Shop** : sous-ligne armes avec
    cadence réelle. Contact sheets + scènes re-rasterisées après chaque fix.

## Validation (session 4)
- `python3 tools/check_project.py` → 41 fichiers clean.
- `luau-compile --binary` → 41/41.
- Type gate → **api-critical = 0**.
- Harness serveur → **68/68**. Harness client → **82/82** (v2 pass 2 : wrapper mounts) (+3 assertions : HUD s'efface/revient,
  toast en file puis vidange).
- `rojo build` → OK.
- 21 scènes re-rasterisées, audit 0 défaut.
- Commits `18b5762` (+ suivant) signés GPG, verified GitHub (PAT nouveau, validé).

## Session 2026-12-28 (3) — VAGUE FRONTEND : refonte UI/UX complète

Refonte intégrale de la couche joueur (zéro gameplay serveur modifié — contrats remote inchangés) :

1. **Système de design** (`DesignTokens.lua`) : source unique pour couleurs (surfaces verre-charbon
   5 niveaux, accents laiton, raretés, identités Vague/Alpha/Heure d'Or), typo Gotham 6 rôles avec
   caps UITextSizeConstraint, échelle d'espacement/rayons/traits, durées+motions tokenisées
   (Instant→Hero), métriques de composants, états d'interaction, **couches DisplayOrder 0-5**
   (world-FX < HUD < panneaux < notifications < alertes < boot), switch `ReducedMotion`.
2. **Moteur d'animation** (`Motion.lua`) : SEULE porte vers TweenService — preset nommés, annulation
   par tag (interruption-safe, registre weak), compteur animé, fills, stagger de listes,
   press-feedback universel, pulse, shake, cycles, EnterPanel/ExitPanel canoniques.
3. **Fabrique de composants** (`UIComponents.lua`) : Panel (shell + header + rule + close), Button
   5 variantes avec états (idle/disabled + press veil), Card avec rail d'accent, ProgressBar,
   Badge, Chip, EmptyState, TabBar à indicateur glissant, Scroller + FitCanvas (via
   UIListLayout.AbsoluteContentSize), Ticker, ApplyFont.
4. **Responsive unifié** (`Responsive.lua`) : règle viewport unique (clamp 1280px, garde hauteur
   paysage-phone 0.72), appliquée par TOUTES les ScreenGui via le même gestionnaire — corrige les
   3 fuites de connexions ViewportSize par changement de caméra.
5. **Dock** (`Dock.lua`) : colonne de navigation unique en haut à droite (BOUTIQUE/RANCH/QUETES/
   CODEX/OPTIONS), hints clavier, badges animés (réclamables), tint ouvert/fermé — remplace les
   boutons flottants par module et **corrige le chevauchement 6px quêtes/codex**.
6. **HUD reconstruit** (`UIController.lua`, 3 ScreenGui HUD/Panels/Alerts) : cluster statut
   (cash Ticker animé, revenus, barre portée, zone suivante), pile vague (pill idle/warning/sweep
   avec escalation 3-2-1 + shake + tick sonore, pill Heure d'Or avec compte à rebours, barre de vie
   ALPHA avec fill animé), vignette de danger 4 bords (engagée pendant le sweep), barre d'armes
   3 états (verrouillé/acheté/en main), barre rebirth, bannière TRANSPORTE avec pulse,
   **splash de boot** (wordmark + points, dismiss au premier stats avec **maintien minimum 1,2 s**
   — un profil en cache s'affiche comme une entrée délibérée, pas un flash d'une frame —, failsafe 15 s).
7. **Panneaux** : BOUTIQUE (6 onglets, cartes avec états achetables/non, stagger UIScale-pop,
   erreurs d'achat traduites par code serveur, barre codes hebdo), MON RANCH (cartes rarity-rail,
   EQUIP BEST, TOUT VENDRE **avec dialogue de confirmation**), OPTIONS (slider volume →
   SoundGroup, toggle ambiance, toggle animations réduites) — backdrop + open/close exclusifs
   par Motion, ESC ferme.
8. **Alertes** : carte de capture (rail + chip rareté colorés, compteur de valeur animé, shake
   Legendaire), carte héro ALPHA (spawn + victoire + couleur d'identité), dialogue confirmation.
9. **Codex** (`CodexUI.lua`) : barre de progression espèces animée + chip variantes, jalons en
   chips verrouillé/déverrouillé, **filtres par zone**, cartes rarity-color + silhouettes ???,
   points tailles/matières, bandeau de détail (rareté/zone/valeur de base/variantes), stagger
   d'entrée, backdrop + dock.
10. **Quêtes** (`QuestUI.lua`) : restylées sur le système (Cards + ProgressBar + claimButton
    3 états), badge dock = réclamables, backdrop + Motion open/close + ESC.
11. **Notifications** (`Notifications.lua`) : file plafonnée (4 visibles, recycle la plus vieille),
    6 types (icône + couleur), slide in/out, DisplayOrder notifications, IgnoreGuiInset.
12. **Son** : `SoundController.GetMasterVolume` ajouté (lecture du slider) ; pitch/volume
    distincts par interaction (ouvre/achète/deny/récompense/big luck).
13. **Correctifs de bugs trouvés pendant la refonte** : `SelectionLeave` → `SelectionLost` (API
    inexistante — attrapé par le type gate), `ScrollingFrame.AbsoluteContentSize` supprimé de
    l'API → `UIListLayout.AbsoluteContentSize` (FitCanvas), CameraController **clobber** de la
    sensibilité souris/offset caméra du joueur au relâchement de la visée (sauvegarde/restaure
    désormais), InputController cooldown consommé sur caméra nil (ordre inversé), fuite des
    listeners viewport (3 modules → Responsive), notifications sans cap.
14. **Nouveau harnais client headless** (`tools/harness/client_scenario.luau` + mock étendu :
    UserInputService/SoundService/ContextActionService/caméra/signes GUI/InvokeServer
    client-style qui injecte le LocalPlayer) : **72 assertions** — boot serveur réel + boot
    des VRAIS contrôleurs client, chaque remote UI (stats, vague, capture, Heure d'Or, Alpha,
    quêtes, bestiaire), touches F/R/O/Q/C/Escape à travers le pipeline InputBegan, 9 ScreenGui,
    structure HUD complète, cartes/badges/panneaux, zéro erreur d'exécution, splash de boot
    observé PUIS détruit, séquence 3D de dés réellement spawnée dans le monde,
    dés/éclats de chance via `typeof` mocké fidèle.

## Validation (session 3 — refonte frontend)
- check_project → 40 fichiers clean. luau-compile → 40/40, 0 échec. rojo build OK. Type gate **api-critical = 0**.
- Harness serveur : **68/68 PASS** (inchangé — zéro régression gameplay).
- Harness client : **72/72 PASS** — zéro erreur d'exécution.
- CI : étape « Headless client UI harness » ajoutée.
- **Fidélité du mock renforcée** pour le harnais client : `Mock.typeof` injecté dans tous les
  modules wrappés (répond "Vector3"/"Instance"/"Tween"/"Color3"/"CFrame" pour les types
  mockés, comme le Roblox réel — la validation `typeof(pos) ~= "Vector3"` de
  DiceFXController et le bookkeeping Tween de Motion se comportent à l'identique),
  `CFrame.fromAxisAngle` ajouté au mock, tweens mockés marqués `_mockTween`.
- **Splash de boot à maintien minimum** (1,2 s) : un profil en cache s'affiche comme une
  entrée délibérée, pas un flash d'une frame ; les points de chargement pulsent jusqu'à la
  destruction réelle du voile.
- **Couches DisplayOrder tokenisées de bout en bout** : `D.Layer.DiceFlash = 10` et
  `D.Layer.Crosshair = 20` ajoutées — plus aucune valeur DisplayOrder littérale hors
  DesignTokens (DiceFXController et CrosshairFX migrent dessus).

### Limites explicites de vérification (honnêteté QA)
- **Vérifié** : syntaxe (compilateur Luau), API Roblox réelle (defs officielles + sourcemap),
  construction UI complète + gestion des événements + transitions d'état (harnais headless,
  serveur réel en réponse), place Rojo compilable.
- **NON vérifié** : rendu pixel, positions finales à l'écran, aspects esthétiques, performance GPU
  réelle, interactions tactiles physiques — nécessitent **Roblox Studio** (ouvrir
  `dist/wave-hunt.rbxlx`, F9). Le harnais simule la logique, pas le raster.

## Session 2026-12-28 (2) — LES QUATRE COUCHES DE PROFONDEUR v1.1

Quatre nouveaux SYSTÈMES de gameplay fonctionnels (pas décoratifs), tous vérifiés bout en bout :

1. **AlphaService — boss de zone.** Spawn 0,8 %/tentative (max 1/zone, vie 90 s), espèce pondérée vers le
   Legendaire, ×1,35 d'échelle, rim cramoisi (Highlight), barre de vie billboard AlwaysOnTop. **8 tirs** pour
   l'abattre ; chaque tir le fait fuir 90 studs plus profond. Planchers garantis : taille ≥ Grande, matériau
   ≥ Or, valeur ×3 (multiple garanti ×48 de la base). Annonces serveur (spawn + mise à mort avec le nom du
   tireur). Stat `AlphaKills` + quête quotidienne + 2 succès. Intégré au registre animals (une seule boucle
   de mouvement, sweep de vague partagé) via `SpeciesService.Register/NextId` + override `animal.WalkSpeed`.
2. **BestiaryService — le Codex.** Chaque tir marque (espèce × taille × matériau) ; variantes = marques
   au-delà de la première par espèce. Jalons 6/12/18/24 espèces et 25/60/120 variantes auto-accordés via
   `QuestService.GrantReward`. RF_GetBestiary + RE_BestiaryUpdated (throttle 1,5 s). Persistance compacte
   `{ sid, {tailles}, {materiaux}, count }`. Client : `CodexUI.lua` (touche C, bouton HUD, 24 cartes, points
   de taille/matière, "???" non découverts, UIScale mobile).
3. **EventService — Heure d'Or.** Toutes les 15–25 min (première à 4 min), 90 s : luck ×2 (avant cap, dans
   ComputeLuck) + revenus ×1,5 (ComputeIncome). Ne démarre JAMAIS pendant une vague (re-check 4 s). Lumière
   ambiante dorée serveur. RE_EventBanner → bannière dorée client avec compte à rebours.
4. **Production hors-ligne.** `LastSeenAt` persisté à chaque save ; au rejoin (avant l'attribution du
   ranch) : `income × 0,5 × min(absence, 2h + 0,5h/rebirth, max 8h)` via `RanchService.GrantOfflineIncome`.

Aussi : 3 remotes nouveaux, 5 invariants SelfTest (15 total), DataManager (Bestiary/Milestones/LastSeenAt/
AlphaKills/VariantsSeen), docs INTERFACES/GDD/BALANCE à jour.

**Bug d'environnement trouvé et corrigé pendant le développement** : le harnais mock n'exposait pas
`UDim` aux modules (jamais utilisé côté serveur avant l'AlphaService) → wrapper `build_harness.py` +
appel `scenario.luau` étendus (paramètre `UDim` ajouté avant `UDim2`).

## Validation (refaite pour la v1.1)
- check_project → 35 fichiers, 0 warn. luau-compile → 0 échec. rojo build OK. Type gate api-critical = 0.
- **Harness : 68/68 PASS** (39 avant) — scenarios 12-15 ajoutés : combat Alpha complet (spawn → 7 chips →
  kill → planchers → annonces → codex), Heure d'Or (inactif → actif → multiplicateurs → fin), revenu
  hors-ligne (save falsifié 2 h + rejoin → montant exact), snapshot RF_GetBestiary. Zéro erreur d'exécution.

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
- **Alphas** : boss de zone 8 tirs, fuite, planchers, annonces serveur (v1.1).
- **Codex** : marquage (espèce × taille × matériau) + jalons + RF_GetBestiary (v1.1).
- **Heure d'Or** : surge serveur luck ×2 / revenus ×1,5 toutes les 15-25 min (v1.1).
- **Hors-ligne** : revenu de ranch à mi-taux plafonné au rejoin (v1.1).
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
- **Codex (C)** : panneau collection 24 cartes + points taille/matière + jalons (CodexUI, v1.1).
- **Heure d'Or** : bannière dorée avec compte à rebours + toasts Alpha spawn/down (v1.1).
- **Combat Alpha** : hitmarker or + lecture "ALPHA x/8" sous le réticule (CrosshairFX, v1.1).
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

## Session 2026-12-30 (2) — VISUAL EXCELLENCE v2 pass 2 : Responsive v2 (le bug de dérive UIScale racine)

**Découverte majeure (par l'instrumentation, pas par devinette)** : la pass 1 avait posé un
`UIScale` racine sur chaque ScreenGui. Dans le moteur, un UIScale sous un ScreenGui met à
l'échelle TOUT le sous-arbre résolu **vers l'origine de l'écran** : sur téléphone (scale 0,62),
les clusters ancrés aux bords (barre d'armes, plaque de zone, rail du dock) et les panneaux
centrés **dérivent vers le haut-gauche**. Pire : le rasteriseur d'approximation n'appliquait
PAS l'UIScale du tout — les rendus téléphone de la pass 1 peignaient du desktop non-échelle et
cachaient totalement la casse.

**Fix — Responsive v2 (montages wrapper ancre-vrai)** :
- Chaque cluster top-level reçoit un **wrapper transparent ancré juste** : Position/Size
  calculés en code (composantes scale LITTÉRALES → ancres bords/centre restent VRAIES à
  chaque viewport ; offsets × scale responsive) ; le cluster s'épingle dedans à son ancrage
  design, garde sa taille desktop littérale + un **UIScale interne** → remplit exactement le
  wrapper ; les tweens de Size gardent leurs littéraux (croissance symétrique dans la
  direction design à chaque viewport).
- Un Heartbeat partagé re-monte tout au changement de viewport ; registre à clés faibles.
- Plus AUCUN UIScale sur les ScreenGuis — la source de dérive est supprimée.
- Montés : StatusCluster, WavePill, GoldenPill, AlphaBar, 4 bandes vignette, WeaponBar,
  RebirthBar, ZonePlate, CarriedBanner, CaptureCard, HeroCard, ConfirmDialog, TOUS les
  panneaux (via la factory `UIComponents.Panel` — shop/ranch/settings/quests/codex en un
  seul point), bannière jalons codex, rail dock, couloir toasts, carte tutoriel.
- Motion.EnterPanel/ExitPanel + pop de la carte tutoriel relatifs à `Responsive.Scale()`
  (multiplicatif) — les entrées se lisent identiquement à chaque viewport.

**Vérité du rasteriseur (fidélité moteur)** :
- UIScale appliqué (hoisté sur le nœud parent) avec pivot moteur : échelle ancestrale =
  transform uniforme du sous-arbre ; l'UIScale PROPRE d'un nœud pivote autour de SON
  AnchorPoint.
- TextScaled ajuste la largeur ET la hauteur (comme le moteur, borné par le cap
  UITextSizeConstraint) → plus de faux clips de texte.
- **Nouvel audit de chevauchement** : les clusters top-level d'un même ScreenGui ne doivent
  pas s'intersecter.
- Le dump résout les clusters à travers les frames `<Nom>_Mount`.

**Vérification (instruments objectifs, 21 scènes × 3 viewports)** :
- Audit chevauchement : **0 collision inattendue** (restants = superpositions voulues :
  bandes vignette derrière le HUD, internes du réticule, ConfirmDialog au-dessus du shop).
- Audit texte : **0 texte coupé, 0 débordement vertical, 0 hors-viewport**.
- Géométrie numérique (téléphone 844×390, scale 0,62) : WavePill centré x=422 ✓, WeaponBar
  bas-centre ✓, RebirthBar bas-gauche ✓, ZonePlate bas-droite au bord ✓, TOUS les panneaux
  à (0.5, 0.5) exactement centrés — desktop, tablette, téléphone.
- Scan pixel des PNG (détection de lignes par couleur de surface) : barre d'armes lignes
  339–381/390 ✓, plaque de zone 353–381 ✓, or rebirth 350–382 ✓. (Le groupe VLM a mal lu
  la bande sombre centrale comme une « barre d'armes dérivante » : c'est la carte TUTORIEL,
  volontairement visible dans les scènes téléphone.)
- Pile complète : check 41 fichiers propres · luau-compile · type gate api-critical=0 ·
  serveur **68/68** · client **78/78** (état au commit responsive-v2), puis **82/82** après le fix Card · rojo build OK.
- Les 5 commits v2 pass 1 + pass 2 poussés et vérifiés (GPG, GitHub `verified: true`).

**Candidats prochaine passe** : remplissage du hub quêtes (3 quotidiennes + succès ou
empty-state), paddings ranch/settings, marge detail-codex vs grille, rim de contraste du
réticule sur terrains clairs.

## Session 2026-12-30 (2) suite — fix Card factory + rim réticule

- **Bug réel de jeu corrigé** : la factory `UIComponents.Card` ignorait silencieusement les
  `Position`/`AnchorPoint`/`Size` fournis par l'appelant — les 3 cartes quotidiennes du hub
  QUETES s'empilaient à (0,0) dans le jeu réel (une seule carte lisible, les autres
  z-fighting). Trouvé depuis le rendu (les 3 QuestCards partageaient le même rect), confirmé
  dans la source, corrigé dans la factory, et verrouillé par 4 nouvelles assertions du harnais
  client (3 cartes, lignes distinctes, taille 112 px de l'appelant, espacement 120 px).
- **Rim de contraste du réticule** : doubles sombres (point + 4 traits + anneau, token
  `D.FX.CrosshairShadow`) derrière le réticule blanc chaud ; les ombres suivent les tweens
  spread/aim. Vérifié au rendu : bande réticule porte maintenant marques sombres ET claires
  sur le monde clair.
- Pile re-validée : check 41 · type gate api-critical=0 · serveur 68/68 · **client 82/82**
  · rojo OK · audit rendus : 0 chevauchement réel, 0 texte coupé, 0 hors-viewport.
