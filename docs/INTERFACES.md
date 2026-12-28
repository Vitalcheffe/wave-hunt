# WAVE HUNT — Authoritative Interfaces Contract

This document is the binding contract between server and client modules. Any deviation is a bug.
`src/ReplicatedStorage/Shared/Config.lua` is the single source of truth for every number.

## Ground rules (apply to every Luau file)

1. `--!strict` on every file. No `if` expressions (statement only). No `elseif` chains longer than 5.
2. Every Roblox service via `game:GetService(...)` at top of file. Only `task.spawn` / `task.wait` / `task.delay`.
3. Every external call (DataStore, Marketplace, humanoid access on another player) is `pcall`-wrapped.
4. Server is authoritative: the client never computes economy outcomes, only sends intents.
5. 100% procedural: `Instance.new` / `Util.Make` only. No meshes, no ImageIds beyond rbxasset, no free models.
6. All parts `Anchored = true` except parts explicitly marked as physics-driven (carried catch is server-CFrame-animated).
7. No `while true do task.wait()` without a shutdown guard variable where applicable.
8. Tables shared with the client must be JSON-safe: no Instance refs, no functions, no metatables.

## Module map

```text
ServerScriptService/Server/Main.server.lua        bootstrap, ordering
  Modules/SelfTest.lua         boot-time Config invariants (prints, never fatal)
  Modules/RemoteService.lua    remote creation, throttling, handler registry + guard proxy
  Modules/EventHub.lua         stat pub/sub bus ("stat", "ranch")
  Modules/SecurityService.lua  token-bucket per remote, walkspeed + teleport sanity
  Modules/DataManager.lua      leaderstats, DataStore, autosave, BindToClose, AddStat
  Modules/MapService.lua       plaza, 8 ranches, corridor, zones, gates, refuges, props, ambience
  Modules/WaveService.lua      wave scheduler, 4-layer wall, sweep, sounds, foam trail
  Modules/SpeciesService.lua   wild spawning, wandering, CreatureRecipes delegate, ApplyMaterial
  Modules/CreatureRecipes.lua  24 signature creature recipes + archetype builders
  Modules/WeaponService.lua    fire validation (distance/zone/LOS), dice rolls, luck math
  Modules/AlphaService.lua     zone bosses: multi-HP spawns, flee AI, floors, announcements
  Modules/BestiaryService.lua  codex: (species x size x material) discovery + milestones
  Modules/EventService.lua     Golden Hour server-wide surges (luck + income mults)
  Modules/CaptureService.lua   hit -> catch -> carry -> deliver / drop / grab
  Modules/RanchService.lua     slots, income loop, auras, sell, equip best
  Modules/TrainingService.lua  training dummy, range gain, zone gates
  Modules/UpgradeService.lua   weapons/treadmill/fence/base/dummy purchases + tributes
  Modules/RebirthService.lua   rebirth validation, wipes, permanent mults
  Modules/QuestService.lua     daily quests, achievements, streak, tutorial (EventHub consumer)
  Modules/MonetizationService.lua gamepasses + ProcessReceipt + potions + free chest
  Modules/LeaderboardService.lua OrderedDataStore boards
StarterPlayerScripts/Client/Main.client.lua       bootstrap (boot order: Notifications, Sound, Dock, UIController, feel, retention)
  Modules/DesignTokens.lua      SINGLE source of visual truth (colors/type/space/radius/motion/layers/ReducedMotion)
  Modules/Motion.lua            the ONLY TweenService gateway (tagged, interruption-safe) + counters/stagger/press/panels
  Modules/UIComponents.lua      component factory: Panel/Button/Card/ProgressBar/Chip/Badge/TabBar/Scroller/Ticker
  Modules/Responsive.lua        shared viewport-scale manager (one rule, one connection owner, safe release)
  Modules/Dock.lua              top-right nav column (Shop/Ranch/Quests/Codex/Settings + badges + hotkey chips)
  Modules/UIController.lua      HUD cluster, wave stack, vignette, weapon/rebirth bars, boot splash, shop/ranch/settings panels, confirm dialog, capture/alpha alerts
  Modules/QuestUI.lua            quests/achievements/streak/codes hub + dock badge
  Modules/CodexUI.lua            bestiary codex (C key, dock entry, zone filters, detail strip, milestone chips)
  Modules/InputController.lua    center-screen fire pipeline, mobile TIR button, cooldown gate
  Modules/CameraController.lua   ADS zoom (RMB + mobile), sensitivity, recoil kick
  Modules/CrosshairFX.lua        crosshair, target scan, hitmarkers, tracers, alpha HP tag
  Modules/DiceFXController.lua   3D world dice + LUCK billboard + confetti + screen flash
  Modules/TutorialController.lua tutorial step card + dots + chevron
  Modules/Notifications.lua      capped toast stack (kinds, slide in/out, notifications layer)
  Modules/SoundController.lua    pooled cues, wave layers, zone ambience, master volume (+getter)
```

Client-side conventions (binding, same weight as the server rules):

1. NO direct `TweenService` calls outside `Motion.lua`; durations/easings come from `DesignTokens.Motion`.
2. NO inline colors/fonts/sizes; everything resolves through `DesignTokens` (legacy `Config.Theme` reads only via the token aliases).
3. ScreenGuis declare `DisplayOrder` from `DesignTokens.Layer` and apply `Responsive.Apply(gui)`; never hand-roll viewport scaling.
4. Panels open through one exclusive manager (UIController panels, QuestUI/CodexUI backdrops) — never two visible at once without a backdrop; ESC always closes.
5. HUD entry points register in `Dock`, never float their own top-right buttons.

## Player data schema (DataManager)

```lua
Profile = {
  Range = number,            -- current shooting range, studs
  Rebirths = number,
  FenceLevel = number,        -- 1..#Config.Enclosure.FenceLevels
  BaseLevel = number,         -- 1..#Config.BaseLevels.Levels
  TrainingLevel = number,     -- 1..#Config.Training
  TreadmillLevel = number,    -- 1..#Config.Treadmill.Levels
  WeaponsOwned = { [weaponId] = true },
  CurrentWeapon = number,
  Animals = {                 -- parked ranch animals (max = fence slots)
    { SpeciesId, SizeIdx, MaterialIdx, Value },
  },
  LuckPotionUntil = number,   -- os.clock() timestamp, 0 = none
  FreeChestAt = number,       -- next free chest availability
  Bestiary = {                 -- codex discoveries (persisted)
    [speciesId] = { Sizes = { [sizeIdx] = true }, Materials = { [materialIdx] = true }, Count = n },
  },
  BestiaryMilestones = { ["s6"|"v25"|...] = true },  -- granted milestone keys
  LastSeenAt = number,        -- os.time() at last save (offline income basis)
}
-- leaderstats: IntValue "Cash" (mirror of DataManager cash), IntValue "Range"
```

DataStore name: `WaveHunt_v1`, key `Player_<UserId>`. Autosave 60s, BindToClose flush.

## Remotes (names in Config.Remotes — all under ReplicatedStorage.Remotes)

| Remote | Type | Caller -> | Payload |
| --- | --- | --- | --- |
| RF_GetStats | RF | client | `{Cash, Range, Income, Rebirths, NextRebirthCost, AnimalCount, Slots, Carried = bool, CarriedName = string?, Wave = {Phase, Type, Countdown, Front}, LuckMult, Passes = {DoubleCash, LuckyCharm, VIP, SpeedBoost}}` |
| RF_GetRanchState | RF | client | `{Claimed, RanchIndex = number (0 if unclaimed), SavedRanchIndex, FenceLevel, Slots, Animals (JSON-safe list), BaseLevel, TrainingLevel, TreadmillLevel, WeaponsOwned, CurrentWeapon, SellRatio, Rebirths}` |
| RF_BuyUpgrade | RF | client | `kind: "Weapon" \| "Fence" \| "Base" \| "Training" \| "Treadmill" \| "Pass"`, `id: number?` -> `{Ok, Err?}`. Level kinds: `id` is the target level and must be exactly `current + 1` (`nil` = `current + 1`, backward compat; anything else -> `{Ok=false, Err="SKIP"}`) |
| RF_SetWeapon | RF | client | `weaponId` -> `{Ok, Err?}` |
| RF_RanchAction | RF | client | `action: "Sell" \| "SellAll" \| "EquipBest"`, `animalIndex?` -> `{Ok, Err?}`. EquipBest: animals sorted by Value desc so the best fill the slots; surplus beyond slots auto-sold at SellRatio (RE_Notify) |
| RF_Rebirth | RF | client | `nil` -> `{Ok, Err?}` |
| RF_ClaimCode | RF | client | `code: string` -> `{Ok, Kind?}` ; Err `FORMAT`/`UNKNOWN`/`ALREADY` ; one use per code per player (`profile.CodesUsed`, persisted) |
| RF_ClaimReward | RF | client | `kind: "Quest" \| "Achievement" \| "Daily"`, `id: string?` -> `{Ok, Err?, Reward?}`. Quest/Achievement ids must be complete && unclaimed. "Daily" = streak claim, once per UTC day |
| RE_Fire | RE | client -> server | `{TargetKind = "Animal" \| "Dummy" \| "Mystery" \| "Alpha", TargetId, Distance}` (Distance is advisory only — server recomputes; Alpha = chip damage until the boss HP reaches 0) |
| RE_ShotResult | RE | server -> client | `{Ok = boolean, Reason? = "RANGE"\|"ZONE"\|"BEHIND"\|"BLOCKED"\|"GONE", TargetId?, Alpha? = {HP, Max, Species}}` — hitmarkers + deny cues; the Alpha table rides every boss chip (gold hitmarker + HP readout) |
| RE_StatsUpdated | RE | server -> client | same shape as RF_GetStats (throttled 0.25s) — includes `CurrentWeapon` (client cooldown gate) |
| RE_WaveUpdate | RE | server -> client | `{Phase = "Idle" \| "Warning" \| "Sweep", Type, Countdown, MaxZone, Front, Speed}` — numbers/strings only; NO Color (client derives it from `Config.Wave.Types[Type].Color`) |
| RE_CaptureResult | RE | server -> client | `{Luck, Dice = {n,...}, Pos = Vector3, Alpha = boolean?, Species = {Id, Name, Rarity, Zone, Value}, Rarity (top-level), SizeIdx, SizeName, MaterialIdx, MaterialName, Value, OneIn, Weapon}` (dice overlay + capture banner + 3D dice at Pos; Alpha = true on a boss kill) |
| RE_RanchUpdated | RE | server -> client | `{Event = "Claimed" \| "Purchased" \| "AnimalIn" \| "AnimalOut" \| "Rebirth"}` |
| RE_QuestUpdated | RE | server -> client | `{Date, Quests = { {Id, Desc, Goal, Progress, Complete, Claimed, Reward} }, Achievements = { {Id, Name, Goal, Progress, Complete, Claimed, Reward} }, Streak = {Count, ClaimedToday, NextReward}}` |
| RE_TutorialStep | RE | server -> client | `{Index (0..#Steps), StepId, Title, Desc, Done = boolean}` — sent on join (if not Done) and on every advance |
| RE_Notify | RE | server -> client | `{Text, Kind = "info" \| "success" \| "error"}` |
| RF_GetBestiary | RF | client | `nil` -> `{Species = { {Id, Sizes = {n}, Materials = {n}, Count} }, SpeciesCount, VariantCount, Milestones = {key = true}}` (codex panel data; JSON-safe) |
| RE_BestiaryUpdated | RE | server -> client | same shape as RF_GetBestiary, pushed on new discoveries (throttled 1.5s/player) |
| RE_EventBanner | RE | server -> all clients | `{Kind = "GoldenHour", Phase = "Start"\|"End", Duration?, LuckMult?, IncomeMult?}` or `{Kind = "AlphaSpawn", Zone, ZoneName, Species}` or `{Kind = "AlphaDown", By, Species, Zone}` — server-wide event banners/toasts |

Throttling (RemoteService): fire 0.30s/player, stats push 0.25s/player, RF_Rebirth 1s.

## Luck math (WeaponService — THE dopamine engine, must match exactly)

```lua
-- one roll per die:
local die = Config.Dice.Faces[Util.WeightedPick(Config.Dice.Weights)]
local luck = 1
for each die: luck *= die
-- pass + potion + golden hour multipliers:
luck *= (hasLuckyCharm and 1.5 or 1)
luck *= (potion active and 2 or 1)
luck *= EventService.LuckMult()   -- 2 during Golden Hour, 1 otherwise
-- factors, each rolled INDEPENDENTLY with:
chance_i = 1 - (1 - baseChance) ^ luck   -- Util.LuckChance
-- roll order: rarity-tier of the species is FIXED by the target hit;
-- only Size and Material are rolled, then:
caughtValue = species.Value * sizeMult * materialMult
-- alpha floors: sizeIdx = max(sizeIdx, Alphas.SizeFloor),
--                materialIdx = max(materialIdx, Alphas.MaterialFloor),
--                caughtValue *= Alphas.ValueMult
-- RE_CaptureResult carries: dice faces, luck, size idx, material idx, value, "1 in X"
```

## Fire validation (server-authoritative)

```lua
-- RE_Fire payload accepted only if:
-- 1. throttled OK
-- 2. TargetKind = "Animal": distance <= player.Range AND target zone accessible:
--    ZoneRangeRequired(target.Zone) <= player.Range
-- 3. TargetKind = "Dummy": player has a claimed ranch AND
--    (ranch.DummyPad.Position - characterRoot.Position).Magnitude <= player.Range
--    (silent reject otherwise)
-- 4. target is alive, in the same zone claimed by the raycast direction
-- 5. LOS check not required v1 (corridor is flat, gates are visual)
-- On accept: animal dies (server-animated fall + fade), catch spawns at animal position,
--            RE_CaptureResult fires, catch is grabbable by killer for 10s (priority), others for DropGrabWindow
```

## Capture / carry / deliver (CaptureService)

1. Kill -> `Catch` entity (mini version of animal, floating bob) spawns at kill spot.
2. Killer touches catch first 10s = exclusive; after that anyone may grab (the social drama knob).
3. Every un-carried catch despawns at its expiry: spawned catches after 120s, dropped after `DropGrabWindow` seconds (`DroppedAt` is display-only).
4. Carrier: catch floats above head (server CFrame animation), walkspeed *= `CarryWalkMult`.
5. Deliver: touch own ranch's **collection pad** -> animal parked into a free slot (if full: RE_Notify error, catch stays carried).
6. If a wave front passes the carrier: knockback + catch DROPS at that spot, becomes grabbable by anyone for `DropGrabWindow` seconds, then despawns.
7. Wave passing a free catch (not carried) destroys it.

## Ranch income loop (RanchService, every 1s per claimed ranch)

```lua
base = sum(animal.Value / Config.Enclosure.IncomeDivisor)
aura = sum over animals with Aura > 0: aura  -- additive per config, only distinct species aura count once
income = base * (1 + aura) * (1.06 ^ (BaseLevel - 1))
         * 2 ^ Rebirths * (VIP and 1.5 or 1) * (DoubleCash and 2 or 1)
income * (chestActive and 2 or 1)
income * EventService.IncomeMult()   -- Golden Hour x1.5 during the surge, 1 otherwise
-- paid only while player in server; leaderstats Cash updated via DataManager.
```

## WaveService

- State machine: `Idle -> Warning (10s, klaxon, RE_WaveUpdate) -> Sweep (front travels from far end of its MaxZone toward the plaza at Speed) -> Idle`.
- Interval: `clamp(BaseInterval * rand(0.8, 1.2), IntervalMin, IntervalMax)`.
- Wave type picked by weights (Prime/Rapide/Mega). Mega sweeps all zones.
- Effects as the front passes a character:
  - in a refuge (position check vs refuge volumes) -> safe, +Wave.Types[t].Reward if carrying;
  - carrying -> drop (see contract above) + knockback + 1.5s stun;
  - not carrying -> knockback + stun only;
  - wild animals in swept path -> despawn; catches on ground -> destroyed.
- Client renders the wall from `RE_WaveUpdate` (position shared each 0.5s via the same event's `Front` field when Sweeping; wall color derived from `Config.Wave.Types[Type].Color`).

## Zone gates (TrainingService)

Gate pads at each zone entrance: locked while `Range < Zones[z].RangeRequired`; unlock animates on threshold. Range sources: dummy shots (`DummyBaseGain * Training[t].Gain * 1.25^Rebirths` per hit) and animal hits (+1 flat); both are doubled while the free chest is active. `RE_StatsUpdated` carries Range.

## Stat events (DataManager.AddStat + EventHub) — the gameplay bus

```lua
Services.DataManager.AddStat(player, key, delta)
-- additive keys : Shots, Kills, Grabs, Steals, Delivers, DummyHits, WaveSurvived, Rebirths, AlphaKills
-- max-type keys : BestLuck (delta = the luck), RangeReached (delta = current range),
--                  SpeciesSeen (delta = distinct species delivered, via MarkSpeciesSeen),
--                  VariantsSeen (delta = codex variant count, via BestiaryService)
-- every accepted mutation fires EventHub "stat" {Key, Value, Delta}
-- ranch claims fire EventHub "ranch" {Event = "Claimed"} (manual claim AND auto-reclaim)
```

Producers: WeaponService (Shots/Kills/BestLuck), CaptureService (Grabs/Steals/Delivers/MarkSpeciesSeen),
TrainingService (DummyHits), WaveService (WaveSurvived on refuge pass), RebirthService (Rebirths),
AlphaService (AlphaKills), BestiaryService (VariantsSeen).
Consumers: QuestService (daily quests, achievements, streak, tutorial). Nothing else may mutate `profile.Stats` directly.

## QuestService — quests, achievements, streak, tutorial

- Daily quests: `Config.Quests.DailyCount` picked deterministically from the pool by date seed (same for every player). Progress = per-day counters (profile.Quests, persisted; reset when `profile.Quests.Date ~= today`).
- Achievements: lifetime progress derived from `profile.Stats` (+Rebirths from profile). Claim flags persisted (`profile.Achievements[Id].Claimed`).
- Streak: computed on join from `os.time() // 86400` (UTC day index): consecutive day -> `Count+1`, gap -> reset to 1. `RF_ClaimReward("Daily")` grants `StreakBase * StreakGrowth^(min(Count,StreakCap)-1)` cash, + LuckPotion if `Count >= StreakPotionAt`; once per day (`ClaimedToday`).
- Tutorial: 6 steps driven by real events (first Kills -> Grabs -> ranch claim -> Delivers -> WaveSurvived -> final step auto-advances after `FinalStepSeconds`). Grants `Config.Tutorial.Reward` on completion, sets `profile.Tutorial.Done`.
- Push: `RE_QuestUpdated` on every change + on join (throttled 0.5s).

## SecurityService — server-authoritative hardening

- RemoteService wraps every RF/RE handler with a token-bucket rate limiter: `Config.Security.RemoteRates[name]` or `MaxRemoteRate` per second, per player per remote. Exceeding = silent drop (RF: no response).
- Walkspeed sanity: if `humanoid.WalkSpeed` exceeds the expected profile speed (UpgradeService.GetWalkSpeed, carry-adjusted) by more than `SpeedTolerance` for more than `SpeedGraceSeconds`, it is reset to expected.
- Teleport sanity: horizontal root movement over `TeleportStudsPerStep` in a single Heartbeat (same character instance) is rolled back to the previous position. Wave knockback, respawns and legitimate physics stay far below the threshold.
- Fire validation is fully server-side: distance, zone gate, direction and line-of-sight raycast (RE_ShotResult carries the reason). Client-supplied Distance is ignored.

## Tributes (UpgradeService)

`RF_BuyUpgrade` with Tribute requirements: cost cash **+ consumes N parked animals of Rarity >= required** (lowest-value first). If not affordable -> `{Ok=false, Err="TRIBUTE"}`.

## Rebirth (RebirthService)

- Threshold: `BaseCost * 1.9 ^ Rebirths`.
- Wipes: Cash, Animals, FenceLevel (back to 1), BaseLevel (back to 1). Keeps: Weapons, Treadmill, Training.
- Grants: `IncomeMult=2` stacking, `RangeGainMult=1.25` stacking. Range itself is NOT wiped.
- `RE_RanchUpdated("Rebirth")` + victory sound + full stat rebuild.

## MonetizationService

- Gamepasses bought in-menu (Prompts), effects applied on join via `UserOwnsGamePass` (pcall, cached).
- ProcessReceipt: CashPack1/2 grant `Amount * 2 ^ Rebirths`; LuckyPotion sets `LuckPotionUntil = os.clock() + 10*60`.
- Free chest (acquisition hook, like the reference): claimable every `FreeChestInterval`, grants `FreeChestBoostTime` of 2x Money + 2x Range-gain. No like-gate (Roblox ToS-safe version).

## LeaderboardService

OrderedDataStores `WaveHuntCash_v1`, `WaveHuntRange_v1`. Update every 60s + on leave. Boards rendered at plaza: TOP CASH / TOP RANGE, 10 rows, gold-trim stone monoliths.

## AlphaService — zone bosses (the multiplayer chase)

- Spawn: the SpeciesService spawn loop tries `AlphaService.MaybeSpawn(zone)` first (before a normal spawn): rolls `Alphas.SpawnChance` per attempt per zone with a free boss slot (`MaxAlivePerZone`). Boss = a zone species weighted by rarity (Legendaire 6 > Epique 3 > Rare 2 > Commun 1), built at `1.35x` scale with a crimson rim Highlight + a live HP billboard (AlwaysOnTop).
- Bosses live in the SAME animals registry (one motion loop, one wave sweep): `SpeciesService.Register(animal)` + `NextId()`, walk speed `WildWalkSpeed * HitSpeedMult` via the `animal.WalkSpeed` override.
- Combat: `WeaponService.onFire` -> `AlphaService.OnShot(player, animal)` returns "hit" (HP -= 1, HP bar update, flee target `FleeDepth` deeper into the zone, RE_ShotResult carries `{Alpha = {HP, Max, Species}}`) / "down" (capture pipeline resolves with floors: SizeIdx >= `SizeFloor`, MaterialIdx >= `MaterialFloor`, Value *= `ValueMult`; AlphaKills +1; RE_EventBanner AlphaDown with the shooter name) / nil (expired: shot rejected GONE).
- Lifetime: an un-downed boss despawns after `Alphas.Lifetime` (it escaped). Wave sweeps despawn bosses like any animal (the wave eats the boss).
- Announcements: RE_EventBanner `AlphaSpawn` (zone + species) broadcast to all.

## BestiaryService — the codex

- Every kill (normal, mystery, alpha) marks `(species, sizeIdx, materialIdx)` via `BestiaryService.OnCapture` — called from WeaponService right after SpawnCatch. New marks push RE_BestiaryUpdated (throttled 1.5s) and update the max-type stat `VariantsSeen`.
- "Variants" = size marks beyond the first + material marks beyond the first, per species (base combo does not count; the collection is the exotic extras).
- Milestones (`Config.Bestiary.Milestones`, keyed `s<Species>` / `v<Variants>`) auto-grant via `QuestService.GrantReward` + RE_Notify when crossed; granted keys persist in `profile.BestiaryMilestones`.
- Persistence: serialized as `{ speciesId, {sizeIdxs}, {materialIdxs}, count }` rows in the DataStore save.

## EventService — Golden Hour surges

- Loop: `FirstDelay` after boot, then every random `[MinInterval, MaxInterval]`: surge for `Duration`. Never starts while a wave is Warning/Sweep (re-checks every 4s, max 60s defer).
- During the surge: `EventService.LuckMult()` (= `GoldenHour.LuckMult`, applied pre-cap in ComputeLuck) and `EventService.IncomeMult()` (= `GoldenHour.IncomeMult`, applied in RanchService.ComputeIncome). Server-side `Lighting.Ambient` lerps warm-gold for the duration.
- Broadcasts RE_EventBanner `{Kind = "GoldenHour", Phase}` to all clients (golden banner + countdown client-side).

## Offline income (RanchService.GrantOfflineIncome)

- On rejoin (Main's auto-reclaim task, before the ranch is re-attributed): `away = os.time() - profile.LastSeenAt` (saved on every save). Grants `ComputeIncome() * OfflineIncome.Rate * min(away, capSeconds)` when `away >= MinAway`.
- `capSeconds = 3600 * min(BaseCapHours + Rebirths * CapPerRebirthHours, MaxCapHours)` — long-term players bank more.
- RE_Notify success + cash via DataManager. First-time players (LastSeenAt = 0) get nothing.

## Client contract

- HUD: Cash (top-right, big), Income/s, Range bar with next-zone marker, Wave countdown pill (turns amber during Warning, shakes during Sweep), weapon bar 1-8 (owned = lit, locked = dark + price), carried banner when carrying.
- Golden Hour banner: gold pill below the wave pill on RE_EventBanner (GoldenHour/Start) with a 1 Hz countdown, hidden on End. Alpha spawn/kill toasts ride the normal toast stack.
- Alpha combat feedback: gold hitmarker + `ALPHA x/8` HP readout under the crosshair on every boss chip (RE_ShotResult .Alpha).
- Codex panel (toggle key `C`, HUD button "CODEX" under the quests button): 24 species cards (name in rarity color, zone chip, 5 size dots + 5 material dots = caught combos, catch count), "???" silhouettes for undiscovered, header completion counts + milestone chips. Data from RF_GetBestiary / RE_BestiaryUpdated.
- Dice overlay: on RE_CaptureResult, 3D-feel dice spin above center for ~1.2s, then `LUCK x{N}` bursts; then capture banner: species name, size, material, value, "1 in X".
- Shop panel (toggle key `F`): Weapons / Enclos / Tapis / Base / Entrainement tabs, all prices from Config, tributes shown with their animal cost.
- Ranch panel: animal list with value + income + sell buttons, EQUIP BEST.
- Toasts: bottom-center stacked, kinds info/success/error, 3s.
- Sounds per Config.Sounds: fire, hit, dice, cash, wave horn (Warning), alarm, rebirth, catch.
- No neon-on-dark: charcoal panels with warm gold accents on a bright, natural world (see docs/DA.md).

## Zone/map construction contract (MapService)

- Plaza at Z = [-120, 0]; corridor zones at Z = [zoneStart, zoneStart+200] for zone 1..6, X = [-70, 70].
- 8 ranches: rows at X=-45/+45, cols along plaza Z. Each ranch: floor, fence, owner sign, claim pad (unclaimed), collection pad, training dummy pad, treadmill strip, sell pad shared in plaza.
- Zone grounds distinct Config.Zones colors; low walls along corridor sides; gates between zones (arch + pad).
- Refuges: `Spacing=100` -> at each zone border and mid-zone, width 26, depth 18, sunk 8, with lip walls; a standing pad + glow-free marker (lantern part).
- Lighting: Brightness 2.2, ClockTime 14, outdoor amplitude; per-zone fog handled client-side from player Z (fog color lerp, density 0.0012).
