# WAVE HUNT — Visual QA report (VISUAL EXCELLENCE WAVE v2, pass 1)

## What this report is (and is not)

This environment has **no Roblox Studio and no Roblox runtime**: nothing here can
produce a true engine raster of the UI. What exists instead is a verified
approximation pipeline, and this report is explicit about which claims rest on
it and which do not.

**Pipeline** (`tools/harness/ui_dump.luau` + `tools/render/ui_render.py`):

1. The REAL server + REAL client controllers boot in the headless harness (the
   same mock environment as the 68/68 server and 75/75 client harnesses — real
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
