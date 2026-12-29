# WAVE HUNT — Visual QA report (VISUAL EXCELLENCE WAVE v2, pass 2)

## PASS 2 — Responsive v2: the root-UIScale drift bug, found and fixed

### The bug (found by instrumenting the pipeline, verified numerically)

Pass 1 shipped a root `UIScale` on every ScreenGui (`Responsive.Apply` v1).
In the engine, a UIScale under a ScreenGui scales the WHOLE resolved subtree
toward the screen origin — edge- and center-anchored clusters (weapon bar,
zone plate, nav rail, centered panels) **drift toward the top-left on phones**.
Pass 1's rasterizer never applied the UIScale at all, so the phone renders
hid the breakage (they painted desktop-size, unscaled). Pass 2's first act
was to make the rasterizer honest (hoist child UIScale onto the parent node,
paint the subtree scaled): the re-rendered phone scenes then showed the real
damage — weapon bar floating mid-screen at 0.62 scale, zone plate 220px in
from the right edge, panels left-drifted — and a new **overlap audit**
(top-level clusters of one ScreenGui must not intersect) counted real
collisions (phone: StatusCluster×WavePill, StatusCluster×AlphaBar,
WeaponBar×RebirthBar, WeaponBar×ZonePlate; tablet: WeaponBar×RebirthBar).

### The fix — Responsive v2 (anchor-true wrapper mounts)

Every top-level cluster now gets a transparent **anchor-true wrapper**:

* wrapper `Position`/`Size` computed in CODE — UDim2 **scale components stay
  literal** (edge/center anchors stay TRUE at every viewport), offsets × the
  responsive scale;
* the cluster pins inside at its design anchor with its desktop-literal size
  and an **inner UIScale** so the whole subtree scales uniformly — exactly
  filling the wrapper; Size tweens keep their unscaled literals (they grow
  symmetrically in the design direction at every viewport);
* a single shared Heartbeat relayout re-applies every mount on viewport
  change (resize/rotation); the registry is weak-keyed (no leaks);
* NO UIScale remains on any ScreenGui — the drift source is gone.

Mounted: StatusCluster, WavePill, GoldenPill, AlphaBar, all 4 vignette bands,
WeaponBar, RebirthBar, ZonePlate, CarriedBanner, CaptureCard, HeroCard,
ConfirmDialog, every panel (via the `UIComponents.Panel` factory — shop/ranch/
settings/quests/codex in one place), the codex milestone banner, the dock
nav rail, the toast lane, the tutorial card. Motion's panel pops and the
tutorial card pop are now RELATIVE to `Responsive.Scale()` (multiplicative)
so entrances read identically at every viewport.

### Verification (all objective instruments)

* Overlap audit on all 21 scenes × 3 viewports: **0 unexpected cluster
  collisions** (remaining flagged pairs are by-design layering: vignette edge
  bands behind HUD, crosshair internals, ConfirmDialog over the shop panel).
* Text audit: **0 clipped text, 0 vertical overflow, 0 out-of-viewport** after
  teaching the rasterizer engine-true TextScaled (fits BOTH axes, bounded by
  the UITextSizeConstraint cap).
* Numeric geometry straight from the dump (844×390 phone, scale 0.62):
  WavePill centered at x=422±112 ✓, WeaponBar bottom-center 379×45 ✓,
  RebirthBar bottom-left ✓, ZonePlate bottom-right at the screen margin ✓,
  ALL panels at (0.5, 0.5) exactly centered — desktop, tablet and phone.
* Pixel-truth scan of the rendered PNGs (surface-color row detection):
  weapon bar occupies rows 339–381 of 390 ✓, zone plate 353–381 ✓, rebirth
  gold accents 350–382 ✓. The mid-screen dark band the VLM art reviews
  misread as a "drifted weapon row" is the TUTORIAL CARD (intentionally
  visible in the phone scene states).
* Validation stack: check 41 files clean · luau-compile · type gate
  api-critical=0 · server harness 68/68 · **client harness 78/78 (0 runtime
  errors)** · rojo build OK. The client harness was taught the wrapper DOM
  (clusters resolve through `<Name>_Mount` frames).

### Rasterizer fidelity upgrades this pass

* UIScale applied (hoisted onto the parent node) with engine-true pivoting:
  ancestral scale transforms the subtree uniformly; a node's OWN UIScale
  pivots around the node's AnchorPoint.
* TextScaled fits width as well as height (2 passes + safety margin), so
  approximation text no longer false-clips on small viewports.
* New overlap audit between top-level clusters of one ScreenGui.
* The dump harness resolves clusters through mount wrappers.

### Honest limits (unchanged)

The rasterizer still cannot render ViewportFrame 3D previews, the engine's
true font raster/kerning, or motion feel; VLM art reviews of approximation
sheets remain advisory only — in this pass they misread positions on three
occasions ("88 $" unit bug, "ranch drift", "weapon bar mid-left"), each
contradicted by the numeric + pixel evidence. Objective instruments
(audit + geometry + pixel scans) are the source of truth.

### Next-pass candidates

* Ranch panel: TOUT VENDRE right padding + vertical dead zone between slots
  and buttons. Settings: footer clearance + section spacing.
* Codex detail strip vs grid-bottom row margin.

### Post-pass fixes landed in the same session

* **Card factory contract fix (REAL live-game bug)** — `UIComponents.Card`
  silently dropped caller `Position`/`AnchorPoint`/`Size`, so the quest hub's
  three daily cards stacked at (0,0) in the real game (only one card visibly
  readable — the rest z-fighting underneath). Found from the render (all
  three QuestCards shared one rect), confirmed in source, fixed in the
  factory, and locked with four new client-harness assertions (3 cards, distinct
  rows, 112px caller size, 120px row spacing). The seeded quest payload in the
  harness and dump now carries the full 3-daily state.
* **Crosshair contrast rim** — dark shadow duplicates (dot + 4 lines + circle
  ring, `D.FX.CrosshairShadow` token) behind the warm-white reticle; shadows
  follow the spread/aim tweens. Verified in render: the reticle band now
  carries both dark-rim and light marks over the bright world backdrop.

---

# WAVE HUNT — Visual QA report (VISUAL EXCELLENCE WAVE v2, pass 1)

## What this report is (and is not)

This environment has **no Roblox Studio and no Roblox runtime**: nothing here can
produce a true engine raster of the UI. What exists instead is a verified
approximation pipeline, and this report is explicit about which claims rest on
it and which do not.

**Pipeline** (`tools/harness/ui_dump.luau` + `tools/render/ui_render.py`):

1. The REAL server + REAL client controllers boot in the headless harness (the
     same mock environment as the 68/68 server and 78/78 client harnesses — real
   `Config`, real remote contracts, real component factories).
2. A scene gallery drives every surface through the real event pipeline
   (stats, wave warning/sweep, capture, golden hour, tutorial, shop tabs,
   ranch, settings, quests, codex + detail, confirm, boot), then serializes
   the full PlayerGui tree to JSON.
3. A Python rasterizer paints that tree (UDim2 geometry, anchors, rotations,
   ZIndex/DisplayOrder, colors, transparency, corners, strokes, gradients,
   list layouts, wrapped/truncated text) to PNG per scene, including **real
   ScrollingFrame clipping** like the engine.
4. Contact sheets label every image `APPROXIMATION — not Roblox rendering`.

The tree data (geometry/colors/text/layering) IS what the Roblox client would
build. Fonts are metric-compatible substitutes (Liberation Sans for Gotham,
Liberation Mono for RobotoMono) and raster effects differ — so the images are a
layout/contrast/hierarchy inspection instrument, **not** a claim of how the
engine's text raster looks. Nothing in this file treats them as engine output.

## What was rendered

21 scenes at three viewports (1280x720 desktop, 1024x768 tablet, 844x390
landscape phone — Responsive's real clamped scale in effect):

`boot, hud, wave, sweep, capture, notify, tutorial, shop, shop_fence, ranch,
settings, quests, codex, codex_detail, confirm, hud_phone, wave_phone,
shop_phone, codex_phone, capture_phone, hud_tablet`

Codex scenes use a realistic mixed state (7/24 species caught, milestones
partially unlocked); quests show all 3 daily quests with live progress.

## How they were inspected

- Programmatic audit in the rasterizer: text clipping, text vertical overflow,
  out-of-viewport elements → **0 findings** on all 21 scenes.
- Iterated art-direction review of the renders (multiple passes, per scene and
  per contact sheet) with the findings traced back to code and re-rendered
  after each fix.

## What was improved this pass (code, verified by the stack)

- **Panel-open HUD suppression** — the HUD cluster (hunt ledger, wave stack,
  weapon bar, rebirth bar, vignette) stands down while any modal owns the
  screen; event banners no longer collide with panel headers (the bug was
  visible on ranch/settings/shop renders).
- **Toast lane system wired for real** — tutorial card reserves the bottom
  band; open panels pause the stack and the queue drains on close. No more
  toast/tutorial/capture overlap.
- **Wave pill hierarchy** — countdown is now its own mono hero span with a
  pop-tick at 3/2/1; label states the fact, number carries the urgency.
- **Weapon slots** — key numeral top-left, crosshair mark top-right, dice
  read left-aligned (the old centered text double-struck the key numeral).
- **Codex redesigned** — vertical collection cards 4-up with per-card rarity
  rail + RARITE·ZONE meta (locked cards show rarity too — real data), rarity
  dot rows, one counter source (the old floating VARIANTES chip duplicated
  and drifted), stats anchored to the header band (the old 0.5-panel-Y
  floated mid-grid), sort toggle visually disconnected from zone filters,
  grid inset adapts to the detail strip.
- **Ranch empty state** — an enclosure visualization (capacity slot grid in
  a pen with fence stroke) instead of a generic icon placeholder; SHIP-OK
  verdict on re-inspection.
- **Boot splash** — stacked brand lockup (wave crest over wordmark), wave
  motif band, version tag, crosshair suppressed behind the veil.
- **Iconography** — wave glyph is a chevron crest over a swell (was a
  stacked-bars "hamburger"); fence glyph rails stop short of the posts (was a
  "#"-hash); dock glyphs 16px; panel close affordance 16px at full contrast.
- **Settings** — live percentage readout on the volume slider.
- **Shop** — weapon cards carry real cadence data.

## Verified vs unverified (honest split)

Verified by the full stack (check 41 clean · luau-compile 41/41 · type gate
api-critical=0 · server 68/68 · client 75/75 · rojo build OK):
all of the above changes compile, run, and assert green in the headless
harness, including 3 new client assertions (HUD stands down/returns behind
modals, toast queues + drains).

Verified by renders: geometry, layering, color discipline, clipping, spacing
discipline on the 21 listed scenes.

NOT verified here (engine-only):
- Actual font raster, kerning, TextScaled behavior in the Roblox font stack.
- Tween/actual motion feel (Motion presets are harness-asserted, but their
  on-screen feel needs a live session).
- ViewportFrame creature previews (the codex detail builds a real WorldModel —
  the approximation rasterizer cannot render a 3D view).
- Real device touch ergonomics (touch metrics exist and are asserted; the
  physical feel needs device playtests).
- BillboardGui world-space layers (alpha tags, capture markers).

Next-pass candidates already identified from the current renders: HUD mid-
screen dead zone needs a world anchor (zone name/compass), rebirth bar visual
weight vs. the hunt ledger, codex milestone chip contrast for locked tiers.
