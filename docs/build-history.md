# Build history

This is the build-by-build record of **Creature**, moved out of `README.md` on 2026-11-30 so the README can stay a short current-state overview.

**Current rules and setup live in the topic docs** (`docs/gameplay-features.md`, `docs/architecture-networking.md`, `docs/build-deploy-testing.md`, and the rest of the routing table in [`_agent_index.md`](../_agent_index.md)). Later builds supersede earlier slice notes in this file — treat this as history, not the live design.

The current shipped build is **`build 2026-12-05b`**.

## Street cleanup, Zoo redesign, minimal HUD text (`build 2026-12-05b`)

Moe's cleanup pass (portrait iPhone playtest feedback). Moe approved a live reset for this build (8:13 AM CT).

- **Live reset (2026-12-05 8:31 AM CT, after Pages served 05b):**
  - Run 7 (Stage 1, $3,500 charged) became **run 8** through `reset_pyramid_run()`.
  - All 336 `world_objects` were replaced with the new build's 327-row seed (`_spread_seed_rows(_build_world_object_seed())`, dumped headless). After the reset, 0 rows sit on a road, in the plaza, or are cars in the Zoo. The only off-road pothole is the Dump's on purpose.
  - Backups: `world_objects_backup_20261205b` (336 rows) and `pyramid_runs_backup_20261205b` (1 row), both with RLS enabled and no policies.

- **Street hygiene.** Nothing but potholes and cones may sit on a road, in an intersection, in the Pyramid plaza, in water, on a solid tile, or in a Zoo habitat.
  - New helpers in `memphis_layout.gd`: `object_tile_ok`, `prop_spot_ok`, `nearest_curb_tile`, `tidy_object_tile`, `in_car_free_park`.
  - Every seed path (`fallback_world_objects`, `_spread_seed_rows`, `random_open_tile_in_rect`, `reseed_tile_for_type`) now runs through them. Parked cars snap to a curb slot beside a road, never inside the Zoo, Overton Park, Shelby Farms, UofM or Tom Lee Park.
  - A car left on a road when a player pops out is moved to the nearest curb and squared to the street.
  - Yard dressing (`MemphisLayout.suburb_dressing_plan()`): mailboxes, hedges, fences, picnic tables, grills and lamps are dropped if their footprint touches a road or solid tile. The yaw fix (`face_yaw_for_dir`) stops E/W-facing houses from putting their mailbox and hedge in the street.
  - Fixed hand-placed constants that sat on streets: Shelby Farms trees on Kirby and Cordova, the East Memphis Kroger on Park Ave, downtown lamps on Front St, two curated towers inside the Pyramid plaza, and Dump trees and houses under Lauderdale, Person and Shelby Dr.
- **Roads re-aligned.**
  - Removed: Madison, the 1-tile medians, the double roads (Lamar/Getwell, Yale/Bartlett Cv), stub coves, and Shelby Dr through The Dump.
  - Lauderdale and Person now end at Winchester. Streets were trimmed so blocks line up.
  - Union is still split around the Pyramid plaza, so no asphalt or traffic crosses it.
- **Memphis Zoo redesign** (`ZOO_RECT` 40,20 20×8, gate on Union at x≈50). It now has:
  - lawn grounds and a gold `MEMPHIS ZOO` arch
  - stone-walled tiger and grizzly habitats with rocks, logs, shade trees and pools
  - a central lagoon with an island and fountain
  - paved cross paths and a plaza
  - two kiosks with awnings, benches, lamps, gardens and an iron perimeter fence
  - The painted TIGERS / GRIZZLIES ground text is gone.
  - Overton Park (33,20 7×8) sits west of the Zoo.
- **Minimal text.**
  - The top HUD is one money/stage line, one short goal line and a Bag pill.
  - Removed: the milestone line, the floating "Become this Altima!" prompt, "DEPOSIT CASH — ANY SIDE", the edge-arrow distance label and the drop-confirm toast.
  - The help box is six short lines.
  - Objectives and toasts are one-liners, for example "Grab cash, bring it to the Pyramid", "Bag full!" and "+$N to the Pyramid".
  - The theme default font went from 14 to 24, the HUD now uses 34/30/26, and the stage-buff picker and recap are larger.
- **Fixed:** the occlusion fade was mutating the shared scenery material, so standing behind one tree made every box tree on the map see-through. Each faded mesh now gets its own material copy.
- **Test:** `godot --headless --path creature-godot -s res://scripts/debug/layout_audit.gd` checks roads, scenery, landmarks, every seed list, random reseeds, yard dressing, house facing and the Zoo. It exits 1 on any problem.

## Brake lights moved to the rear of every vehicle (`build 2026-12-05a`)

Hotfix. No database changes.

- **Bug:** NPC traffic yield/brake lamps (`YieldLights` in `npc_traffic.gd`) were placed at local **+Z**. Vehicle meshes and movement treat **+Z as the nose** (headlights, windshield, and grille already sit there; `Creature` and `NpcTraffic` aim +Z along the travel direction), so the bright red lamps lit up on the front bumper. Moe noticed it first on Altimas. The same helper is used for Chargers, trucks, and MATA buses, so those were wrong too.
- **Fix:** those lamps now sit at **-Z**, on the rear bumper, at the same Z as the mesh taillights for each body. Headlights stay on the front. Parked cars and player-driven forms already used the mesh headlights (+Z) and taillights (-Z) and did not need a change. The shopping cart and BBQ smoker have no lamps.
- **Not in this build:** no Karen ability or perk was added.

## Blastoff freeze fix and main-thread loop guards (`build 2026-12-04c`)

Hotfix after the first live $1,000,000 Blastoff (run 6, 2026-12-04 11:30 PM CT). No database changes. Run 6 stays in `blastoff` until someone taps **Start New Run**.

- **Root cause:** an unbounded recursion in `pyramid_hud.gd`, there since the $1M overhaul (`6b0af86`). While `RunManager.is_blastoff()` was true and the recap was not yet visible, `_refresh()` called `_show_recap()`, which called `_set_buff_chrome_hidden(false)`, which called `_refresh()` again. `_process()` also called `_set_buff_chrome_hidden(false)` every frame, so the loop restarted each frame. The desktop debug build aborted with "Stack overflow" (1,024 errors in 30s in the repro). The web release build froze, first at the final deposit and then on every reload once the HUD came up after spawn. The recap never appeared, and the HUD showed `$0 · BLASTOFF`, which looked like a new round had started.
- **Fix:** `_set_buff_chrome_hidden()` only acts on a hide or show change. It never calls `_refresh()` synchronously: on show it queues one deferred refresh. `_refresh()` and `_show_recap()` have re-entry guards.
- **Reload into Blastoff:** `blastoff_started` (FX, SFX, zoom) fires only on a live `active` → `blastoff` change, not on the first row ingested after a page load. The recap still shows through `run_updated`. Stunts that landed before you loaded are marked seen without replaying toasts.
- **Loop guards:** `GridNav._line_tiles` (Bresenham) is capped at `dx + dy + 2` steps. `_reconstruct_path` is capped at `came_from.size() + 1`. The A* expansion is capped at `MAP_W * MAP_H + 64`.
- **Tested:** the GamePc2 desktop client ran against a local mock of the Supabase REST API, seeded with the live run-6 row and all 364 live `world_objects`. Three paths ran with no errors: refresh into Blastoff (recap and Start New Run visible), final $750 deposit at $999,250 → Blastoff → Start New Run → run 7 (world wiped and reseeded to 326 objects), and refresh into Blastoff → Start New Run → spawn. The old code in the same refresh-into-Blastoff run logged 1,024 recursion errors in 30s.

## Playtest bugfixes for Autopilot, admin close, Drop, hamburger, hijack, and offline seed (`build 2026-12-04b`)

Ships on the live run without a wipe (run 6 kept). No live `world_objects` reset; city parked cars/cash are only topped up via the existing non-wipe insert path if a floor top-up is needed.

- **Vehicle Autopilot / tap-to-drive** — car-form paths keep building and tree clearance (soft A* cost, plus a back-out to a roomy tile from a tight start such as The Dump). Autopilot-driven building/tree contact is always a non-lethal bump, even with Car crashes ON. Tap-drive into a house corner at normal speed should slide or stop, not kill. Autopilot also routes around potholes (inflated by the vehicle radius); manual driving can still aim at a hole.
- **Admin panel close** — the X is a direct top-right child of the panel (scale-aware 48-client-px target) so a full-rect overlay cannot eat the tap. Escape/back closes confirm, then the panel, then the menu. Tapping the outside dimmer also closes the panel.
- **Action bar** — Drop is a smaller bottom-left control, away from Become on the right. Carrying 2+ stacks requires a second tap to confirm.
- **Hamburger** — at least a 48x48 client-pixel tap target (about 90 design units in a 390-wide portrait window) that matches the visual; the name plate shifts to stay clear of it.
- **Hijack window** — walking toward a target past a stopped NPC car pauses once in its front zone, and the Become prompt lingers about 1.5s after leaving the claim radius.
- **Offline fallback world** — `GameConfig.fallback_world_objects()` now includes suburban and city parked cars plus the regional cash seed, so an offline session can reach Stage 2. The live database is unused in that mode.

## Friendlier hijacks, gold-rim drop-off, Unstuck, and a cleaned-up admin (`build 2026-12-04a`)

Ships on the live run without a wipe (run 6 kept). 20 new parked cars were inserted into Downtown and Midtown (`world_objects` 320 → 340: +10 Altima, +5 Charger, +5 Truck):

- **NPC traffic braking and hijack window** — look-ahead scales with speed (stopping distance + 2.15-tile buffer, harder brake when close) so cars stop *before* the player. A stopped or decelerating car is a harmless bump; only a car genuinely moving at speed into you can kill, and the lethal hitbox is 62% of the visual radius so grazes don't count. Yielding cars hold while you are in the danger zone, plus a 3s grace after you leave, then ease away (no more driving through you). Hazards flash, a "Become this car!" prompt appears, and the Become button prefers a stopped car over nearby scenery.
- **Driving crashes** — default **Car crashes ON**, but wrecks now need a minimum impact speed of 1.8 tiles/s and a mostly head-on hit; glances slide off and objects stay solid. An admin **Car crashes** toggle turns wrecks off entirely (buildings/trees/cars remain barriers). Synced via `public.game_settings` when `supabase/migration-game-settings.sql` is applied; until then the toggle is session-local. Propane / ATM rams are unchanged.
- **Unstuck** — in the main menu for every player. Teleports to the nearest roomy off-road tile, keeps carried cash and traversal forms (pops out of a rooted Pyramid/house), 12s cooldown, short traffic shield, and a toast.
- **Admin panel redesign** — grouped, scrollable sections (Gameplay / World / Run / Broadcast / Players / Debug) with consistent buttons, a run-status line, and confirmations for destructive actions (reset run, reset objects, remove money, delete profile, clear session). No working capability was removed.
- **Downtown and Midtown parked cars** — 8 Downtown + 12 Midtown curb slots (10 Altima, 5 Charger, 5 Truck; no Karen) passing the 2.75 / 2.15 clearance rules, off roads and out of the plaza. A floor top-up reseeds them if the city runs dry. Start New Run also includes them in the full seed.
- **Gold-rim drop-off on all four sides** — the Pyramid's gold plinth is the deposit band. Autopilot, the haul arrow, and auto-deposit use the nearest rim point. The rim pulses; Help calls out any-side deposits. The traffic-free plaza already covers the whole rim.

## Pyramid plaza, Drop cooldown, nav-blocked magnolias, wider car clearance (`build 2026-12-03b`)

Ships after a fresh live `reset_pyramid_run()` + `world_objects` re-seed (run 6, Stage 1, `charge = 0`, `charge_cap = 1000000`, 306 objects: 41 Altima, 16 Karen, 14 Charger, 14 Truck, 1 bus, 13 interactive magnolias, 150 cash stacks):

- **Pyramid plaza road split and traffic exclusion** — Madison and Union no longer punch through the Pyramid. A 10×10 `PYRAMID_PLAZA` (`Rect2i(23, 20, 10, 10)`) keeps Front St and I-40 intact, but traffic never enters or u-turns inside the plaza, so the Drop-Off Pad stays walkable.
- **Drop 2.75s cooldown + step-away** — dropped cash is not auto-grabbed instantly. The stack stays blocked until 2.75 seconds have passed *and* the player has stepped off it; a toast confirms the drop.
- **Nav-blocked interactive magnolias + Dump spawn safety** — live magnolias occupy nav tiles and are placed with `safe_tree_tile` (off roads, plaza, and The Dump). The starter Dump tree is no longer on the road at (32, 89), so Become-after-death cannot loop on a blocked magnolia.
- **Widened 2.75-tile parked-car clearance** — Altimas, Karens, Chargers, and Trucks sit 2.75 tiles from buildings and 2.15 from trees, off roads and out of The Dump. Suburban lots use step 6 / setback 4 so that clearance actually fits (~251 houses).
- **Safer off-road respawn** — death now snaps to the nearest roomy non-road tile, never Mud Island, the Hernando de Soto Bridge, water, or a solid, with a short traffic shield and pickup grace so you are not immediately flattened or force-fed cash.
- **Mid-run join context** — joining an in-progress run shows `Joined Run #N (Stage X) — pick a starter buff!` so the buff pick is clearly a join offer, not a new Stage 1 start.
- **`pattern_hash` signup fallback** — if the live `creatures` table has not received `supabase/migration-pattern-lock.sql`, register retries without `pattern_hash` instead of failing with HTTP 400 / PGRST204.
- **Updated Help and camera** — Help names Autopilot-when-carrying, per-stage speed/carry, and the Drop cooldown (stale Stage 3 Autopilot / safe-house copy is gone). The Dump spawn camera starts at zoom 17 so the first view is usable on portrait.

## Per-stage speed and carry-capacity buffs (`build 2026-12-03a`)

Ships on the current live run (no `world_objects` reset) so mid-run joins pick up the new scaling immediately:

- **Stage 1 on-foot stays 1.0 tiles/s**, so players still rely on becoming parked Altimas, Karens, Chargers, and Trucks (road cruise 4.05 / 4.59 / 5.13 / 4.455).
- **Stage 2 jumps to 5.2 tiles/s** — as fast or faster than those standard cars, including Charger road cruise (5.13). **Stages 3–8 add +0.6 tiles/s each**, ending at 8.8 in Stage 8. Movement is still waypoint-pathfound with slightly longer braking at high speed, so Stage 8 stays controllable on portrait touch and does not tunnel through collisions.
- **Cars never slow you down at Stage 2+** — traversal forms (alien, human, vehicles, cart, grill, zoo) use the stage on-foot speed as a floor. Memphis Hustle (+15%) and the Altima burst still stack on top. Comedy slow forms (tree, house, pothole, smoker, pyramid) keep their own speed.
- **Cash carry is now strictly increasing every stage:** 3 / 5 / 7 / 8 / 10 / 11 / 12 / 14, stacking with Karen +1 and Deep Pockets +2. The `Bag: X/Y` pill, Stats panel, stage-up toast, buff-pick modal, and Help overlay all name the built-in speed and bag bump as soon as the stage changes (including mid-run joins).

## Spaced suburbs, cleared parked cars, and a Downtown/Midtown skyline (`build 2026-12-02c`)

Ships the spacing, clearance, and skyline pass on top of `build 2026-12-02b`, after a fresh live `reset_pyramid_run()` + `world_objects` re-seed (run 5, Stage 1, `$1,000,000` cap, 307 objects):

- **64% fewer suburban houses (821 → 292)** with big front, side, and back yards and long driveways to the curb, so streets stay driveable and a little empty space is intentional.
- **Smoother mobile WebGL2** — scene nodes 29,778 → 13,124 (−56%) and MeshInstance3D draw calls 23,933 → 10,664 (−55%), plus shared materials and leaner MultiMesh trees/lights/bushes.
- **86/86 parked drivables with 1.85-tile clearance** — Altimas, Karens, Chargers, and Trucks sit at the street end of the driveway (or curb), not halfway inside a house, so Become no longer instant-crashes. Kroger lot cars sit well off the store box.
- **Downtown and Midtown skyline** — 16 reworked varied-height high-rises (glass spire, art deco limestone, brick-and-steel lofts, charcoal-and-gold modern) and 26 low-rise shops with awnings, plus new Beale St, Madison Ave, and Cooper St, with plazas and empty lots left open for sightlines.

## Karen SUV, suburban side streets, street-snapped houses, and dense cash (`build 2026-12-02b`)

Ships the suburban density and vehicle upgrade on top of `build 2026-12-02a`, after a fresh live `reset_pyramid_run()` + `world_objects` re-seed (run 4, Stage 1, `$1,000,000` cap):

- **Suburbs-only white Karen SUV** — a new Stage 1 shapeshiftable / drivable form (`karen` / display name **Karen**). Boxy white luxury SUV with tinted glass, silver roof rails, and road speed 3.4 (between the Altima and Charger) plus +1 cash carry. Spawns only in Bartlett, Cordova, Germantown, Collierville, East Memphis, and South Memphis.
- **86 drivable parked suburban vehicles** — decorative MultiMesh curb cars are gone. The live seed parks real shapeshiftable vehicles on driveways and curbs: 42 Altimas (mostly suburban, plus Dump and Kroger), 16 Karens, 14 Chargers, and 14 Trucks (307 total `world_objects`, under the 1000-row REST cap).
- **38 new suburban side streets** — residential segments in the same neighborhoods connect into the existing avenues and cul-de-sacs; `MemphisLayout.is_road()` includes them for road-speed bonuses and road-safe respawn.
- **821 street-snapped A-frame houses with driveways** — lots sit beside the streets, rotated to face the curb, with a concrete driveway slab and the four house styles (ranch, colonial, craftsman, modern).
- **MultiMesh foliage and street props** — deciduous, evergreen, and magnolia trees, bushes, streetlights, hydrants, benches, mailboxes, fences, and neighborhood signs fill the previously empty green stretches without adding DB rows.
- **150-stack cash density** — Start New Run seeds 15 stacks per playable region (150 total); clients keep a floor of 150 and a hard cap of 180.

## $1,000,000 8-stage overhaul, portrait HUD, and populated suburbs (`build 2026-12-02a`)

Ships the live **$1,000,000** / 8-stage Power the Pyramid loop on top of `build 2026-12-01c`:

- **Portrait HUD** — the **Stats** button is relabeled and pinned to the top-right so the mobile vertical layout stays clear.
- **$1,000,000 8-stage incremental overhaul** — shared Beacon Charge caps at `$1,000,000` across 8 stages, with stage-scaled cash, vault, and crate values. Live world was reset after [`supabase/migration-million-dollar-pyramid.sql`](../supabase/migration-million-dollar-pyramid.sql).
- **Pick 1 of 3 buffs** — each stage-up (2–8) offers a centered, gold-bordered buff picker; the choice persists in `player_upgrades`.
- **Auto-pickup** — cash stacks are picked up automatically; combining, `money_bag`, and safe-house storage are gone.
- **Road-safe death drop** — carried money drops on death; respawn is on the death tile (or one tile off a road) with a short traffic shield.
- **Populated suburbs** — distinct house styles (ranch, colonial, craftsman, modern) with A-frame roofs, yard props, and **748** parked cars in driveways and along curbs (MultiMesh plus shapeshiftable Altimas/Chargers/Trucks).
- **Full world reset** — Start New Run calls `reset_pyramid_run()` and wipes/reseeds `world_objects` from the Stage 1 seed.

## Co-op feed, stage escalation, and Blastoff finale (`build 2026-12-01c`)

Ships on top of `build 2026-12-01b` plus the already-committed announcement / Stage 1 hint fix (`0b261f0`):

- **Live City Activity Feed** — a compact left-column ticker (max 4 fading lines) reports teammate and local Pyramid deposits (with vault/crate callouts), stage unlocks, stunts, and charge milestones. It sits below the menu and Beacon cluster so it never covers the top bar or mobile controls. Built from diffs of the existing `pyramid_runs.deposit_by_player` / `stage` / `status` fields — no new SQL.
- **Run scoreboard** — a compact **Run** chip opens a collapsible contributor panel (name, charge, share %, MVP, run timer, stage/charge). On portrait it tucks under the Beacon bar so it does not collide with the stage name or Overdrive line.
- **Incremental juice** — the Beacon bar eases and flashes on deposits, haul streaks call out rapid drops, and a gold milestone cue under the bar always shows the next unlock (e.g. `79 to Stage 2 — Pitmasters`).
- **Stage escalation** — the Pyramid sky-beam grows taller, wider, and shifts color each stage (warm pulse → amber → cyan → violet/gold with orbiting rings → Stage 5 gold Overdrive beam plus ground shockwave rings). Atmosphere accents are color-only (horizon/fog) so Compatibility lighting stays at the 01b calibration and mobile WebGL2 does not wash out.
- **Blastoff finale** — hitting 1000 plays a soaring flare, Memphis fireworks burst, fanfare SFX, and a **Run Complete** recap (duration, top contributors / MVP, total charge, **Start New Run**). Start New Run still clears beam, rings, shockwaves, flare FX, HUD labels, feed, bar style, and atmosphere with no leftover finale state.
- **Legibility** — the web `#build-stamp` sits on a dark pill with a light outline so it stays readable over grass; the bottom-left zone label gets a stronger outline/shadow. The recap card shrinks to stay on-screen in portrait.

## Mobile lighting, mounted Zoo sign, and GTA Memphis splash (`build 2026-12-01b`)

Follow-up to `build 2026-12-01a` after iPhone / WebGL2 playtesting:

- **GL Compatibility lighting** — mobile web (`gl_compatibility` / WebGL2) was stacking ProceduralSky ambient, sun energy, filmic exposure, and glow much hotter than desktop Forward+. `main.gd` now detects `RenderingServer.get_current_rendering_method() == "gl_compatibility"` and applies a calibrated lower-energy set (sun 0.82, ambient 0.32, sky contribution 0.40, exposure 0.78, background energy 0.75, glow off) so grass, roads, buildings, and sky match the desktop look instead of washing out.
- **Memphis Zoo sign** — `MEMPHIS ZOO` is no longer billboarded. It is world-aligned and flush-mounted on the south face of the entrance arch crossbar, slightly proud of a dark backing strip, so the letters stay readable and do not float over the zoo yard.
- **Mobile HUD menu** — the top-left dropdown (Sign Out / Admin / SFX) uses `z_index = 80` and an opaque dark backdrop so it no longer visually clashes with the Beacon Charge bar on narrow portrait viewports.
- **Splash** — new gritty GTA-style twilight Memphis cover (`loading_splash2.jpg`), with `object-fit: contain` on the web shell so it never stretches on mobile portrait.

## Power the Pyramid, UX/SFX, and visual polish (`build 2026-12-01a`)

Shipped the shared **Power the Pyramid** loop plus the follow-up UX, audio, humor, and visual passes:

- **Power the Pyramid** — haul stacks, bags, vaults, and FedEx cargo crates to the walkable Drop-Off Pad just south of The Pyramid (`DEPOSIT_PAD_TILE` 27, 27). Shared Beacon Charge (cap 1000) unlocks five stages (0 / 80 / 200 / 450 / 750) and Blastoff. **Start New Run** (and the 1.5s poll for other clients) fully resets the pad label, Stage 1 beacon, and recap — no leftover `BLASTOFF` text.
- **New-player / haul UX** — a cyan/gold viewport-edge Pyramid arrow with a tile-distance readout appears while carrying loot and hides when the pad is on-screen. **Pyramid Autopilot** (auto-walk) unlocks at Stage 3 (Heavy Haul). Spawning or respawning at The Dump guarantees 2 nearby cash stacks if the yard is empty (35s anti-farm cooldown; those 2 are reserved even when the city-wide stack cap is full). Proximity hints cover vaults that only a Truck or MATA Bus can lift, ATM cooldowns, smokers parked away from houses, locked forms, Big House vault cost, and full carry.
- **SFX and humor** — lightweight procedural `GameSfx` autoload (spawn, pickup, shapeshift, death, explosion, ATM, stage-up, error, deposit) with a menu mute. Randomized GTA-style Memphis toast and kill-feed lines (`memphis_lines.gd`).
- **Visual Passes 1–3** (and Pass 4 polish) — deposit pad/banner and charge UX, Stage 3 crate-crash fix, richer Memphis landmarks, Blastoff visual reset on a new run, and an unobstructed billboarded `MEMPHIS ZOO` sign mounted above the arch.

The *shared* lobby meter still needs [`supabase/migration-pyramid-runs.sql`](../supabase/migration-pyramid-runs.sql) run in the Supabase SQL Editor; solo / editor sessions keep a local meter until then.

## Archived web client

The original Phase-1 game was a 2D canvas client. It now lives in `_arc/` (archived; not deployed). It shared the same Supabase project and some table design (`creatures`, `map_objects`, `creature_events`) with the Godot client. The Godot game is the only current client. See also `docs/supabase-multiplayer-guide.md` and `creature-godot/docs/godot-porting-notes.md`.

## Retired checklist (2026-11-30)

The old README “Phase 2 / not implemented” list was removed as stale. Several items had already shipped (eat-human, map expansion, remote names in alien form, etc.) or no longer apply (re-unifying the archived `_arc/` client). New work should be planned from the current docs, not from that list.

## Slice 1 — shapeshifting prototype

The Phase-1 fun loop from the PDF is built in the Godot client:

- **Forms & shapeshifting** — `alien` (default worm) plus `altima`, `magnolia_tree`, `pothole`, `propane_tank`. Stand near an interactive object → **Become** (1s hold) → your body becomes that object with its speed/collision/kill rules. **Pop Out** returns you to alien; the object **stays where you parked it** and you step off beside it (rooted pyramid/safe house: structure stays put, alien steps aside). Forms are defined centrally in [`creature-godot/scripts/forms/form_defs.gd`](creature-godot/scripts/forms/form_defs.gd); shared procedural meshes in [`scripts/forms/object_mesh.gd`](creature-godot/scripts/forms/object_mesh.gd). A shapeshifted form renders at the **same 1:1 size** as its source world prop.
- **Landfill Dump** — spawn/respawn zone (bottom-left) with starter junk. `GameConfig.LANDFILL_RECT` / `LANDFILL_CENTER`.
- **Kill/collision matrix** — Altima squishes aliens; tree/pothole/building/propane wreck an Altima; propane explodes (bright, visible blast + light) with a lethal radius. Death shows a funny line and respawns you at the dump. **Kills are CLIENT-LOCAL:** each client only ever decides whether *its own* player dies (remote blast damage is not synced in Slice 1).
- **World-object shared state (Supabase)** — interactive objects live in a shared `public.world_objects` table so all clients agree on them. Becoming an object marks it `possessed` (hidden as a standalone prop for everyone → no duplicate); popping out releases it `idle` at your current spot so it **persists for everyone, even across disconnect**. The client **degrades gracefully** if the table doesn't exist yet (falls back to client-local placement, logs a notice).
- **Form sync** — `creatures.form` column syncs each player's current form so others see your Altima/tree/etc.
- **Region label** — bottom-left HUD label shows the current region (sub-zones like **"The Dump"** win, then the Memphis regions from `MemphisLayout.REGIONS` — Downtown, Midtown, Mud Island, etc.); extend `GameConfig.region_for_tile()` / `MemphisLayout` for new regions.
- **Toasts** — shapeshift/death/status messages appear as a **top banner** (out of the way).

### Required Supabase migrations

Run in the Supabase SQL Editor (Dashboard → SQL → New query):

| Migration | Purpose | Status |
|-----------|---------|--------|
| [`supabase/schema.sql`](supabase/schema.sql) | Base tables + RLS (now also includes `world_objects`) | applied |
| [`supabase/migration-temp-profile-admin.sql`](supabase/migration-temp-profile-admin.sql) | Temp name-claim + admin delete | applied |
| [`supabase/migration-forms.sql`](supabase/migration-forms.sql) | Adds `creatures.form` (form sync) | **applied** |
| [`supabase/migration-world-objects.sql`](supabase/migration-world-objects.sql) | Adds `public.world_objects` (shared/persistent interactive objects) | **applied** |
| [`supabase/migration-money.sql`](supabase/migration-money.sql) | Adds `world_objects.owner_name` (Slice 2 money labels) | **RUN for owner labels** |
| [`supabase/migration-pattern-lock.sql`](supabase/migration-pattern-lock.sql) | Adds `creatures.pattern_hash` (Slice 7 pattern-lock login/register) | **RUN for pattern auth** |
| [`supabase/migration-announcements.sql`](supabase/migration-announcements.sql) | Adds `public.announcements` (developer broadcasts, seeds a "Test" row) | **RUN for announcements** |

Until `migration-world-objects.sql` is run, interactive objects stay client-local (no cross-player sync / persistence), but the game still works. Without `migration-pattern-lock.sql`, login/register still works but pattern verification is skipped gracefully (client detects missing column).

---

## Slice 2 — money system (current, playtested)

Physical, persistent, synced **money** plus two **transport forms** (Steps 3 & 4 of the PDF). Money objects reuse the same `public.world_objects` table as Slice 1 — new `type` values (`money_stack`, `money_bag`, `vault`), no new table.

- **Three money tiers** — Stack (T1) → Bag (T2) → Vault (T3), distinct procedural meshes (`ObjectMesh`).
- **Pick up / drop** — HUD **Pick Up** / **Drop** buttons (shown when eligible/carrying). Carried money floats attached to your model (no speed penalty).
- **Per-form carrying** (`FormDefs.carry_check()`) — **Alien**: one stack or one bag. **Shopping Cart**: up to 4 stacks or one bag. **Altima**: 3 stacks or one bag. **MATA Bus**: up to 3 bags or one vault (only vault hauler).
- **Combining** — dropping two matching tiers close together merges them (Stack+Stack=Bag, Bag+Bag=Vault) with a green sparkle; the combiner becomes owner.
- **Ownership + stealing** — bags/vaults show a floating **"NAME's Money Bag / Vault"** label. Stacks stay ownerless. **Pick up** or **Steal** someone else's bag/vault and it re-brands to you immediately (Slice 7 — `pick_up_nearest()` / `steal_from_nearest()` PATCH `owner_name` on carry). **Landfill claim zone** is a fallback: drop a bag/vault you still don't own inside the Landfill Dump and it steals on drop. **Combine always stamps the combiner's name** on the result; drop PATCHes are awaited before combine so server rows don't lag behind with the old owner.
- **Drop on death** — dying scatters carried money at the death spot (owner labels preserved) — the revenge/steal loop.
- **New forms + kill matrix** — **Shopping Cart** and **MATA Bus** are shapeshiftable (`cart` / `bus` props). Bus crushes alien/altima/cart when *moving*; dies at buildings/trees and to propane; shrugs off potholes. Every death has a killer-specific message.
- **Squish FX** — squished aliens/carts leave a fading blood splat (client-local).
- **Admin tools (MOE only)** — bigger admin button; **remove all money**, **spawn 5 stacks**, and **reset ALL world objects** (wipe + re-seed the shared table — the fix-everything button for stuck/duplicated objects).

**Sync-robustness rules added after playtest** (see `world_map.gd` / `network_service.gd`):

- **Local-authority grace** — object ids you just changed (pickup/drop/pop-out) ignore stale server rows for ~6s while the PATCH lands (anti-flicker).
- **Tombstones** — ids deleted locally (combines) can never be resurrected by an in-flight poll (~15s window). This fixed "two stacks became two bags".
- **Per-request web bridge** — browser fetch responses are keyed by request id; overlapping requests previously crossed responses and silently dropped PATCHes (root cause of stuck carried money / inconsistent placement).
- **Self-repair** — rows claiming *you* carry/possess something you don't get PATCHed back to idle; a session restore while shapeshifted re-adopts the possessed object (no duplicate).
- **Moving-vehicle kills only** — a parked/stopped Altima or bus (prop **or** player) is safe to approach; only a moving one kills. Remote interpolation speed scales with form speed so a fast Altima can actually hit things.

**Client-local authority (known limitation):** combining, claiming and kills are decided on the acting client; simultaneous actions on the same money can race. Fine for the prototype; server-authoritative pass deferred.

**Supabase — one migration:** [`supabase/migration-money.sql`](supabase/migration-money.sql) adds `world_objects.owner_name` (persistent owner labels). Everything else degrades gracefully without it; pre-Slice-2 worlds auto-top-up money + bus objects on first poll.

**Live web build:** [https://melqudsi.github.io/Creature/](https://melqudsi.github.io/Creature/) (GitHub Pages from `main` root — see Deployment below)  
**GitHub:** [https://github.com/melqudsi/Creature](https://github.com/melqudsi/Creature)

---

## Slice 3 — BBQ Smoker economy (current)

Step 6 of the PDF (the last Phase-1 system) plus the Step-5 leftover. Money now ENTERS the economy instead of just circulating:

- **BBQ Smoker** — new shapeshiftable prop seeded at the new **BBQ Corner** region (near the houses at the top of the map; the HUD region label knows it, and **Bus Stop** too). Slow (0.6x), can't kill anything, dies to a **moving bus** or explosions — but an Altima **can't** kill it (per the PDF it's vulnerable to *theft*, not squishing: raiders must stop and grab).
- **Money generation** — the smoker earns a **money stack every ~18s ONLY while player-possessed AND parked near a house** (`SMOKER_GEN_INTERVAL_SEC`, `SMOKER_NEAR_HOUSE_TILES`). Parked in the open it toasts "Park near houses to sell BBQ". Going AFK-asleep stops the earning (no idle farming). There is no world-wide cap on loose stacks.
- **Smoke Cloud special** — 10s cloud on a 20s cooldown, synced to all players via a temporary `smoke_cloud` world-object row (no schema change). Remote players and loose money inside the ~3-tile radius are **invisible to everyone else**; the deployer deletes the row when it ends, and any client cleans up stale clouds from a deployer who died/disconnected (row age via `updated_at`).
- **Carrying** — smoker hauls 1 bag or up to 2 stacks (a raider can't kill the owner AND drive off with everything in one trip).
- **Explosion money scatter (Step 5 gap)** — explosions now fling nearby loose money 1.5–3 tiles outward to synced positions. Scattered, never destroyed (design rule).

No new Supabase migration needed — the smoker and smoke clouds reuse `world_objects` as-is; existing worlds top-up-seed the smoker automatically on first poll.

---

## Slice 4 — Memphis map (current)

The world is now a simplified, walkable-scale Memphis: **160×112 tiles** (~2:40 east-west on foot at 1 tile/sec). All layout data lives in [`scripts/world/memphis_layout.gd`](creature-godot/scripts/world/memphis_layout.gd) (`MemphisLayout`):

- **Regions** (first-match rects, drive the HUD label + ground tints): Downtown, North Memphis, Midtown, East Memphis, South Memphis, Bartlett, Cordova, Germantown, Collierville, Mud Island, Mississippi River, Hernando de Soto Bridge.
- **Roads** (visual strips, walkable, divide the regions): I-40 (dead-ends at the east map edge), the I-240 loop, 385, Poplar, Union, Walnut Grove, Summer Ave, Stage Rd, Front St, Riverside Dr, Elvis Presley Blvd, Winchester Rd, Germantown Rd, Houston Levee Rd. Every road is **two lanes** with a yellow center divider and **street names painted flat on the asphalt** (repeated along long roads).
- **NPC traffic** — ambient Altimas (26) and MATA buses (5) drive both lanes of every road (right-hand traffic, u-turns at dead ends, including over the M Bridge). **Client-local** like kills: each client simulates its own traffic; only whether *your* player gets run over matters. A moving NPC kills exactly what a moving player-driven vehicle would (`FormDefs.resolve_player_death`) — crossing the street is now genuinely dangerous. See [`scripts/world/npc_traffic.gd`](creature-godot/scripts/world/npc_traffic.gd).
- **Occlusion fade** — any building/tower/tree/pyramid sitting between the camera and your player fades to ~30% alpha (shadow dropped too) so you're never hidden behind Downtown towers. Cheap XZ segment + height test at 10Hz in `world_map.gd::_update_occlusion_fades()`.
- **The river & elevation** — the Mississippi runs down the west edge as a **sunken water plane** (~0.45 below land, with a bluff bank wall); land stays flat at y=0 so movement/collision is untouched. Water tiles are blocked (pathfinding routes to the bank; `GameConfig.safe_drop_tile()` keeps dropped/scattered money out of the water).
- **Hernando de Soto "M" Bridge** — walkable deck over the river at Downtown's north end with the two white arches; **dead-ends at the west map edge**. It also passes over **Mud Island** (a park peninsula in the river), which is how you walk onto the island.
- **Old world = South Memphis** — the original 32×24 map (Dump, BBQ Corner, Bus Stop, all seeded objects, trees, houses) is embedded intact at `GameConfig.OLD_WORLD_OFFSET` (tile +20,+80). Legacy saved creature positions are auto-remapped on session restore (`db_row_to_player_data`, local player only, flushed back on the next save/heartbeat).
- **Scatter** — per-region houses/trees (plus Downtown towers, the Pyramid landmark, and an Overton Park tree cluster) are generated from a **fixed seed** (`MemphisLayout.SCATTER_SEED`) so every client builds the identical world — blocked tiles must agree across players.
- **Perf** — `GameState.blocked_tiles` became a Dictionary (water alone is ~1,600 tiles; the old Array would make A* crawl). Worst-case cross-map path ≈ 220ms once per click; typical clicks are ≤ 1ms.

**Post-deploy, one-time:** old `world_objects` rows hold old-map coordinates. Log in as `MOE` → admin panel → **Reset ALL World Objects** to wipe + re-seed them at the South Memphis positions. (Already done for the current shared DB.)

---

## Slice 5 — Phase 1 polish (current)

Game-feel batch from the July feature list (Phase 1 of 4 — see the todo phases at the bottom):

- **Safe money placement** — every drop/combine/scatter/generate goes through `GameState.free_drop_tile()`: a spiral search that rejects blocked tiles, water, and tiles holding any solid world object. Fixes the "vault dropped inside an Altima" soft-lock.
- **Contextual money buttons** — Pick Up/Drop buttons now name the item and telegraph combines: "Pick Up Money Bag", "Combine → Vault" (`creature.gd::pickup_label()/drop_label()`). Carried loot renders full-size overhead instead of shrunken.
- **Death rework** — on death the camera zooms in on the corpse, a short pause + red "Respawning in 3/2/1…" countdown plays before the respawn at The Dump (`apply_death` → `_run_respawn_countdown`).
- **Kill feed for everyone** — deaths broadcast a transient `kill_event` row through `world_objects` (message in `owner_name`, victim uid in `possessed_by` so the victim isn't double-toasted). Every other client toasts it once (`_kill_events_seen`) and any client garbage-collects rows older than 20s. No schema change.
- **Propane detonate** — possessing a propane tank turns the special button into **Detonate**: kills the player ("You detonated. On purpose. Respect.") and triggers the normal explosion (with chain reaction — see `build 2026-07-06c`). Propane players also die when a **moving vehicle** rams them.
- **Explosion money demotion** — combined money near a blast splits down one tier (vault → 2 bags, bag → 2 stacks; bags keep the owner) and the pieces fling outward to free tiles; loose stacks just scatter (`world_map.gd::_demote_money/_fling_money`).
- **Movement feel** — ease-in/ease-out on start/stop (`_move_ease`), prop speed bump (pothole 0.45, magnolia 0.5, propane 0.8, smoker 0.9, bus 1.3, cart 1.6), Altima burst 2.2x, and vehicles get **+35% on roads** (`ROAD_SPEED_MULT`).
- **Pinch-zoom tap fix** — legacy release-gating removed; mobile now issues move on finger down with emulated-mouse dedupe (see Slice 7).

**Phase 2 — traffic & streets** (build 2026-07-03a):

- **NPC vehicles brake for players** — a live player in a vehicle's lane within ~2.4 tiles makes it brake to a stop (`npc_traffic.gd`: `STOP_LOOKAHEAD`, `BRAKE`). The driver has 5s of patience (`PATIENCE_SEC`); block longer and it drives through you. A stopped/crawling NPC is harmless (parked-vehicle rule).
- **Shapeshift into stopped traffic** — an alien within 1.6 tiles of a fully-stopped NPC gets the Become prompt. Claiming removes the local NPC (a replacement spawns elsewhere to hold density) and creates a **shared `world_objects` row already possessed by the claimer** — pop out later and the car persists for everyone. Traffic stays client-local; only claimed vehicles are synced.
- **Road cleanup** — Union now connects to Walnut Grove via a short **E Parkway** link (they meet in the real world); **Front St moved 4 tiles east of Riverside** so sidewalks + a building row fit between them; the center divider is now **dashed per-tile and skips intersection tiles** (no more yellow lines crossing each other) plus a gap under each painted street name (readability).
- **Sidewalks** — light concrete strips along both edges of every street (not interstates), drawn under the asphalt layer so crossings pave over them. Future human-NPC turf.
- **Lamar Ave** — 3-segment staircase (diagonal in real life) from Union down to Winchester, seeded with 10 potholes; ~9 more potholes scattered on Poplar/Union/Summer/Winchester/EP Blvd. 4 BBQ trailers seeded: 2 Midtown, 2 Downtown. Existing worlds top-up automatically (slice-5 marker: any smoker north of the old world).

---

## Slice 6 — Trees, landmarks & The Pyramid (current)

Phase 3 of the feature batch (`build 2026-07-03c`):

- **Tree shapeshift** — scenery trees (`tree_decor`) are claimable. Becoming one creates a shared `tree` row whose `owner_name` carries the home tile (`home:x,y`); every client hides the scenery original and unblocks its tile (`WorldMap.retire_scenery_tree()`).
- **Landmarks** (`memphis_layout.gd`) — U of M, Shelby Farms, Memphis Zoo, Airport + FedEx hub, Tom Lee Park, three Krogers (brand big-box + parking). Landmark footprints reserve clearance so scatter doesn't overlap them.
- **Kroger lots** — parked Altimas + shopping carts as shared seed rows; slice-6 top-up marker detects already-seeded worlds.
- **The Pyramid** — shapeshiftable landmark (`FormDefs.PYRAMID`, speed 0). Special = alien-glyphs abduction (sky beam + saucer FX, NPC beam-up, nearby player kill), synced via transient `abduction` rows. Abduction camera pulls back so the FX is in frame.

---

## Slice 7 — Pattern lock, safe houses, polish

Phase 4 + mobile input fixes (`build 2026-07-03i`):

- **Pattern-lock onboarding** — Login / Register flow with an Android-style 3×3 swipe pad ([`pattern_pad.gd`](creature-godot/scripts/ui/pattern_pad.gd)). Pattern stored as `sha256("creature:<NAME>:<dot-sequence>")` in `creatures.pattern_hash` ([`migration-pattern-lock.sql`](supabase/migration-pattern-lock.sql)). `NetworkService.register_profile()` / `login_profile()` replace the old name-only claim path. Friendly lock, not real security — still rides the temporary name-claim RLS policy.
- **Safe houses** — shapeshift into a house (`FormDefs.HOUSE`); **Claim** / **Unclaim** via the special button roots you in place until unclaimed. Claimed houses tracked per owner in `world_map.gd` (`safe_house_for()`).
- **Steal** — HUD **Steal** button when near a remote player hauling loot (`creature.gd::_steal_target()`); snatches one carried tier.
- **Respawn choice** — safe-house owners pick **Safe House** vs **The Dump** after the death countdown (`respawn_choice_requested` → HUD buttons).
- **Exit + idle logout** — top-right **X** logs out to onboarding (clears session, reloads). **admin** (MOE only) sits to its left. **40-minute idle** auto-logout (`main.gd::IDLE_LOGOUT_SEC`, any pointer/camera/move input resets the clock).
- **Pyramid** — larger squat mesh, wider base, moved off roads with a 7×7 clearance pad (`PYRAMID_TILE`, `PYRAMID_PAD` in `memphis_layout.gd`).
- **Vehicle wreck FX** — non-explosion vehicle deaths scatter body chunks + wheels that fade (`spawn_vehicle_wreck()`).
- **Big-box shimmer fix** — Kroger/airport sign band raised off the roof slab (no z-fight when camera pans).
- **Tap-to-move vs Supabase** — movement is **fully local and immediate**; position PATCHes run on a fixed **1.5s timer** (`NetworkService._autosave_player_position()`), plus flush on path complete / respawn / exit. Rapid retargeting never waits on network.
- **Mobile tap-to-move** — move fires on **finger down** (solo touch); emulated-mouse taps use the same viewport coords (no `get_screen_transform()` — that was shifting taps upward on mobile). Orphaned mouse-only taps on coarse-pointer devices still issue moves.

---

## Polish batch — UX, splash, admin (`build 2026-07-04f`)

- **Boot splash** — custom art via `creature-godot/loading_splash2.jpg`; `export-web.ps1` converts to PNG for Godot and copies the JPG to repo-root `index.png` for a smaller web deploy.
- **Loading UI** — web shell shows a bottom **Loading…** label + cyan progress bar above the splash (`#status-load-footer` in `custom_shell.html`).
- **Onboarding** — **Continue as [name]** when a valid session exists; **X** returns to login without clearing the session until a different player signs in.
- **Pattern lock** — stricter verify when `pattern_hash` column is present; pad copy mentions swipe; minimum 4 dots.
- **HUD** — larger region label, auto-hide move hint, narrower name bar.
- **Gameplay** — pyramid rotation locked while shapeshifted; blood splat on all non-explosion deaths; money-combine crash fix; Shelby Farms trees; longer NPC vehicle stop time.
- **Admin (MOE)** — test-mode tap-to-teleport, spawn 20 stacks, pain-test max defaults.

---

## Memphis Zoo redo (`build 2026-07-05f`)

- **Egyptian-style entrance** — sloped pylons, colored bands, lintel sign, plaza silhouettes (inspired by the real Memphis Zoo gate; not a replica).
- **Expanded grounds** — larger zoo footprint in Overton Park with two **open-air** tiger and grizzly pens (low 3-sided fences; south openings so players and animals can walk in/out).
- **Exhibit animals** — client-local NPC tiger + bear wander their pens with **leg animations**.
- **Shapeshift** — aliens **Become** the exhibit animals in-pen; pop out respawns the NPC back in its enclosure.
- **Memphis Tiger** — runs at boosted-Altima speed (6.6 tiles/s); can eat aliens, human-disguised players, shopping carts, NPC humans, and the other exhibit animal while moving.
- **Memphis Grizzly Bear** — slower; **Climb Tree** special perches on nearby trees; same predator eat rules (while moving).
- **Death** — vehicles kill animals; animals respawn at the zoo plaza when eaten or killed.
- **Entrance polish** — "MEMPHIS ZOO" beam sign now faces south correctly, sits centered on the beam face, and is slightly larger for readability.
- **NPC heading fix** — roaming tiger/bear now rotate to face their movement direction reliably (player-controlled shapeshifts were already correct).

---

## Big Houses, menu, announcements (`builds 2026-07-07a`–`2026-07-11a`, current)

Vault storage endgame + HUD reshuffle + developer broadcasts:

### Big House (safe house upgrade)

- **Upgrade** — near your claimed safe house an **"Upgrade House"** button always shows. Costs **2 vaults** (dropped near the house and/or carried); insufficient funds toasts *"You need 2 vaults for this mane"*. On purchase the two vaults are consumed, a smoke puff plays (synced), and the house rebuilds as a **Big House**: two stories, American gable roof, front door, and **4 dark windows**.
- **Vault storage** — drop a vault near your own Big House and it **auto-deposits** (up to 4); one window per stored vault glows **gold with a light beam** — visible to every player (theft bait). At max capacity dropped vaults just sit there.
- **Withdraw** — a **"Take Vault"** button appears near your own loaded Big House **only while in a form that can haul a vault** (truck/bus); it decrements the count and puts a carried vault on you.
- **Robbery** — near another player's loaded Big House you get **"Rob"**: one stored vault is removed and **4 money stacks scatter around the outside**. Each Big House can be robbed **once per day** (`robbed:<unix>:<name>` marker); the owner gets a toast (*"X robbed your Big House!"*) when the robbery syncs to them.
- **Unclaim guard** — a Big House refuses to unclaim while vaults are stored. An empty unclaimed Big House keeps its upgrade and can be claimed by anyone.
- **House facing** — ALL houses (regular + Big) now snap to face **south or east** (tile-hashed, stable across clients) so the front door/windows always face the camera; pop-out snaps a worn house to the nearest allowed facing. Random 4-way mesh rotation removed.
- **Owned-house immunity** — you never crash into a house **you own** (any vehicle form).
- Data model: all state rides the existing `world_objects.owner_name` pipe segments (`home:x,y|safe:NAME|big|vaults:N|robbed:<unix>:<NAME>`) — **no schema change**.

### Menu + announcements

- **Top-left menu (≡)** — dropdown with **Sign Out** (replaces the top-right X) and **Admin** (MOE only; replaces the standalone admin button).
- **Announcements** — new `public.announcements` table ([`supabase/migration-announcements.sql`](supabase/migration-announcements.sql) — **run it in the Supabase SQL editor**; seeds a first "Test" row). Clients poll the newest row every ~30s: unseen announcements pop a centered panel with **OK** (mid-session too); OK stores the id locally (web `localStorage` / desktop `user://`) so it never auto-pops again. A **loudspeaker button** (top-right) re-opens the latest announcement anytime.
- **Broadcasting** — admin panel has a message field + **broadcast** button. Dev path without the game: `POST {SUPABASE_URL}/rest/v1/announcements` with `apikey`/`Authorization: Bearer <anon key>` headers and body `{"message":"..."}` (PowerShell: `Invoke-RestMethod -Method Post -Uri "$url/rest/v1/announcements" -Headers @{apikey=$k; Authorization="Bearer $k"; "Content-Type"="application/json"} -Body '{"message":"Hello Memphis"}'`).
- **Clearing announcements** — the migration now includes a temp **delete** policy so old/test rows can be wiped over REST: `Invoke-RestMethod -Method Delete -Uri "$url/rest/v1/announcements?id=not.is.null" -Headers @{apikey=$k; Authorization="Bearer $jwt"}` (needs an authed JWT from `POST /auth/v1/signup`, or just run `delete from public.announcements;` in the SQL editor). **If the table was created before this policy existed, run the `announcements_temp_delete` policy statement from [`supabase/migration-announcements.sql`](supabase/migration-announcements.sql) once.**

### Testing follow-ups (`build 2026-07-07b`)

- **Admin panel close button** — "X" pinned top-right of the panel.
- **Profile list timestamps** — admin profile rows show `NAME - YYYY-MM-DD HH:MM` (last seen, `creatures.last_active` converted to device-local time) instead of last known coordinates.
- **Megaphone icon** — the announcement button icon gained a pistol-grip handle so it reads as a handheld loudspeaker.

### Popup auto-size (`build 2026-07-11a`)

- **Announcement popup sizes to its message** — rebuilt as a `PanelContainer` (fixed ~500px wrap width, height grows with the wrapped text) that re-centers itself a frame after the text is set. Long multi-line broadcasts no longer spill out of the box.

---

## Trucks, ATMs, respawn rules, perf (`builds 2026-07-06d`–`g`)

Second July 6 pass — new Truck form, ATM machines, reseed overhaul, NPC upgrades, and a big perf fix:

### New content (`build 2026-07-06d`)

- **Truck** — new shapeshiftable vehicle (speed **3.3**, radius **0.65**): bigger than the Altima/Charger, smaller than the MATA bus, slightly faster than the Altima. Carries **2 vaults in the truck bed** (nose-to-tail, not roof-stacked), or 3 bags / 4 stacks. Seeds parked in **Bartlett** and **East Memphis** only (3 each); 4 NPC trucks drive Stage/Summer/Walnut Grove/Poplar.
- **ATM machines** — one per playable region. Any **moving vehicle** (player or NPC) that rams one bursts out **3 money bags**; the ATM goes dark ("spent") and respawns **24h later at a new random tile** in its region (`reseed:<due_unix>` marker in `owner_name`; any client past due processes it). Kiosk mesh with screen, keypad, cash slot — and an **"ATM" sign** on the hood band above the screen (`build 2026-07-06e`).
- **MATA bus capacity** — now carries **4 vaults in a row along the roof** (never stacked vertically).
- **Vault visual** — round door handle (ring + hub + spokes) and a combination dial.
- **Pop-out / shapeshift rotation** — objects keep their parked rotation when the player pops out; shapeshifting into an object inherits its heading (NPC vehicle claims inherit the NPC's yaw).
- **Respawn rules overhaul** — destroyed propane tanks/BBQ grills reseed **~30s later at a randomized tile** (no more instant same-spot respawns); zoo animals still respawn in their enclosures; claimed houses reseed a replacement house elsewhere; shopping carts still respawn at their Kroger.
- **NPC-vs-NPC collisions** — NPC vehicles brake for each other and crash when contact happens (2s spawn grace).
- **Human reseeds** — replacement humans step out of a house/tower door and wander before rejoining sidewalks.
- **Suburb rule** — Altimas and Chargers no longer seed or drive in **Germantown/Collierville** (one-time cleanup relocates legacy ones).

### Follow-ups (`builds 2026-07-06e`–`g`)

- **Seeding hygiene** (`e`) — parked trucks/ATMs never seed on road tiles; every seed POST runs a spreading pass (no two seeds share a tile, none inside an existing solid object); parked vehicles spawn with a stable pseudo-random rotation (hashed from their tile) instead of identical default poses.
- **Truck crash dominance** (`e`) — a player truck wrecks NPC and player cars ("A truck totaled you."); the **MATA bus wins** against a truck; truck-vs-truck totals both. NPC-vs-NPC crashes use the same ranking (bus > truck > car; equal wrecks both).
- **Truck mixed cargo** (`e`) — one vault + one bag OR one stack may ride together (either pickup order). At capacity the **Pick Up button still shows** and pressing it toasts the reason ("Truck bed is full").
- **More humans** (`e`) — pedestrian population raised 40 → **64**.
- **NPC U-turns** (`e`) — always sweep **counter-clockwise** at dead ends (left turn across the road, right-hand traffic).
- **Turn slop fix** (`f`) — player-form rotation eases toward the travel direction with a per-frame step cap (no more decaying overshoot oscillation on slow frames) and a **~31° max trail** (`MAX_TURN_LAG`) so sharp turns don't read as driving sideways.
- **Perf fix** (`g`) — `npc_humans._check_kills()` accidentally ran once **per human** per frame instead of once per frame (O(humans² × vehicles) ≈ 98k distance checks/frame after the population bump). Now runs once per frame; the constant global stutter is gone.

---

## Gameplay polish batch (`build 2026-07-06c`)

July 6 pass — speed, money, explosions, pop-out, and ownership fixes:

- **Form speeds** — MATA bus **2.2**, pothole **0.85**, magnolia/tree **0.9**, BBQ grill **2.0** (was slower across the board).
- **Browser tab title** — **CREATURE** everywhere (`project.godot`, PWA manifest, web shell/service worker).
- **Money economy** — removed the world-wide loose-stack cap (`MONEY_STACK_WORLD_CAP`); smoker generation no longer stops at a flood limit. Floor raised to **36 global + 2 per region**; seed/top-up uses all playable Memphis regions, not just Downtown/Midtown.
- **Carry speed** — carrying money no longer slows movement.
- **Money ownership** — pickup/steal PATCHes `owner_name` immediately; combine always stamps the combiner and **awaits drop PATCHes** before merging so vault labels don't lag behind with the victim's name.
- **Human NPC facing** — sidewalk/roam humans now lerp-rotate to face travel direction (`npc_humans.gd::_update_facing()`); lane-based facing during sidewalk walks.
- **Explosions (synced + lethal)** — blasts broadcast via transient `explosion` world-object rows so every client applies the same lethal radius to **their own player**, **NPC traffic**, **NPC humans**, and **zoo exhibit animals**. Alien-form players die in blast range.
- **Explosion chain reaction** — propane tanks and BBQ grills inside a blast radius **domino-detonate** (idle props consumed + respawn ~3s later; shapeshifted propane/grill players die). Capped at 32 blasts per wave.
- **Propane contact rule** — walking into a propane tank or BBQ grill as an alien (or other non-vehicle) **does not** detonate it. Only **moving vehicles/buses** ramming them (plus chain blasts and manual **Detonate**) trigger explosions.
- **Pop out** — non-rooted forms: the object **stays at its parked tile/rotation**; only the alien relocates to a free tile beside it. Position sync flushes immediately after pop-out.

---

## Traffic hazards, campus, money floor (`build 2026-07-05j`)

- **Impatient drivers** — NPC vehicle patience at a full stop cut from 8.5s to **4s** before they drive through whoever's blocking the lane.
- **Pothole trap** — NPC vehicles never brake for a player shapeshifted into a pothole (nobody sees a hole in the road); driving over one **wrecks the vehicle** (wreck FX + toast), and a replacement spawns ~12s later.
- **Propane/grill ram** — an NPC vehicle that rams a player-propane/BBQ-grill now dies in the blast too: the explosion plays, the vehicle is removed, and a replacement spawns ~12s later.
- **U of M campus halls** — the three campus buildings swapped from generic houses to a dedicated multi-story hall/dorm mesh (red brick, limestone trim, window rows, columned entrance).
- **Smart money floor** — clients keep a minimum of **36 idle money stacks** world-wide plus **2 per playable region** (every Memphis region except the river/bridge): every ~60s (jittered, with a fresh recount to avoid double-seeding between clients) the shortfall is reseeded at random open tiles in the short region (`network_service.gd::_maybe_topup_money_stacks`). Initial world seed also places **2 stacks per region**.

---

## Human NPCs (`build 2026-07-05i`)

- **Human pedestrians** — ~40 client-local NPC humans (`npc_humans.gd`) with randomized gender, skin tone, shirt/pants/shoe colors, and shared-per-gender hairstyles; ~a third of the women wear a crop top + short skirt variant. Procedural biped rig with hip/shoulder limb pivots (`object_mesh.gd::build_human/animate_biped`) drives a proper walk cycle.
- **Sidewalk pathing** — humans walk the sidewalk lanes flanking every street; at a lane end (or on a random whim) they hop to a crossing sidewalk, turn around, or detour into open ground before rejoining. ~30% are full-time open-ground roamers. Calm humans never path onto roads.
- **Panic mode** — an **alien-form** creature inside a human's forward vision cone (~4.5 tiles, 140°) sends them sprinting away with both arms waving overhead; sneak up from behind and they never see you. Panicked humans ignore road avoidance and can get squished by traffic (which doesn't brake for them). Players disguised as vehicles/objects/humans trigger nothing.
- **Fully mortal** — humans die to NPC vehicles, moving player vehicles/buses, moving player tiger/bear, and explosions. Every squish/eat leaves a **blood splat**; a replacement human reseeds elsewhere after ~14s (shapeshift claims backfill in ~4s) so the population holds.
- **Become / Eat** — an alien next to a human gets the usual **Become Human** prompt (you wear that NPC's exact outfit; new `human` form, 1.2x speed, dies to everything lethal) plus a new **Eat Human** button.
- **Alien-only name tags** — remote players now show their name floating overhead **only while in alien form**; any disguise (vehicle, object, zoo animal, human) hides the tag so disguises actually work against other players.

---

## Predator eats & bus squish (`build 2026-07-05l`)

- **Tiger / bear players** — while moving, zoo-predator players can run down **other players** (aliens, human-disguised players, shopping carts) and **NPC humans**; victims resolve on their own client via the kill matrix. Exhibit tigers/bears remain edible too. Hunt gate is **moving** (not a speed burst), so slow bear shuffles still count.
- **MATA bus squish** — a moving **MATA bus** (player-driven or NPC traffic) squishes **aliens**, **human-disguised players**, **shopping carts**, and **NPC humans**. Parked buses remain harmless.

---

## Explosives, Chargers, and map-tree pass (`build 2026-07-05g`)

- **Propane** — tank mesh is now red; fresh/reset seeds place propane only in **North Memphis** and **Midtown**.
- **BBQ Grill** — new shapeshiftable explosive unit seeded near a sparse subset of houses. It uses the same red propane tank in its mesh, has a **Detonate** special, and moves faster than the propane tank.
- **Dodge Charger With Temp Tags** — new South Memphis-only parked seed plus NPC traffic on **385** and **Winchester Rd**; faster and sleeker than the Rusty Altima with a distinct dark/red look.
- **Charger polish** — wider body, larger wheels, rear temp tag, and angled windshield so the silhouette reads more like a sports car.
- **Explosions** — propane/grill blasts now kill any player-controlled form caught in range, including future forms; vehicles that crash into propane/grills trigger the same explosion path.
- **World seeds/reset** — admin **reset ALL world objects** now reseeds from the full current seed list, including new/future seed groups, so newly added units are included after a reset.
- **Magnolias** — additional shapeshiftable magnolia trees are seeded across the full Memphis map.

---

---

## Handoff checklist that later shipped

**Done since initial handoff:**

- [x] Godot custom HTML shell (`web/custom_shell.html`)
- [x] Mobile tap-to-move + pinch zoom on Godot web
- [x] Dev mode to avoid clearing site data between exports
- [x] Simplified Godot HUD (name only; health/stamina removed)
- [x] Default worm, fluid movement, A* pathfinding, pain test
- [x] Supabase session + position persistence (editor + web via CreatureNet)
- [x] Live field: poll + render other players (1.5s REST)
- [x] Camera starts fully zoomed in; silent boot (no save/restore toasts)
- [x] PWA any orientation (portrait + landscape without glitch)
- [x] Onboarding name/color spawn screen + temporary name-claim login
- [x] Admin panel with configurable pain test, profile deletion, and logs
- [x] Larger 32×24 map with more trees and buildings
- [x] Fix incognito/no-profile onboarding by not creating default local player on successful auth with no row
- [x] Fix admin delete success reporting by checking returned deleted rows
- [x] Fix odd house roof mesh by replacing prism roof with two box roof panels
- [x] Fix engine-virtual name collision: renamed `_enter_world` → `_begin_world` (was auto-invoked by the engine, spawned a gray creature and hid the HUD)
- [x] Chosen creature color now propagates on create/claim (`register_or_claim_profile()` forces `player_data["color"]`; `claim_creature()` PATCHes the color; `color_from_hex()` hardened); onboarding preview reframed so the color is visible
- [x] PWA service-worker auto-update (`setupServiceWorkerAutoUpdate()`) + visible `BUILD_ID` stamp to defeat stale cached builds
- [x] Temporary RLS migration (`migration-temp-profile-admin.sql`) for admin delete + name-claim (applied)
- [x] Idle rest animations — local "breathing" vs remote "sway", with per-creature phase offset so they aren't synchronized (asleep unchanged)
- [x] Remote/offline creatures spawn with a stable randomized facing (seeded per `user_id`) instead of all facing the same way
- [x] Spawn-screen redesign — removed 3D creature preview; 52px color swatch grid with bright cyan selected-border; expanded `CREATURE_COLORS` palette led by dark gray (default selection)
- [x] Player names forced UPPERCASE (submit + live typing + stored/lookup uppercased) — dedupes case-variant profiles and matches returning users regardless of typed case
- [x] Name field caret fixes — desktop caret to end on refocus; mobile virtual keyboard opens with caret at END of existing text (fixed mobile-only prepend-only bug)
- [x] Admin button visible/openable only for the player named `MOE`
- [x] Slice 6 — tree shapeshift, Memphis landmarks, Pyramid abduction special
- [x] Slice 7 — pattern-lock login/register, safe houses, steal, respawn choice, exit/idle logout, pyramid resize, vehicle wreck FX, decoupled position sync, mobile tap-to-move fixes (`build 2026-07-03i`)
- [x] Gameplay polish — form speed bumps, CREATURE tab title, all-region money seed/floor, no carry slowdown, synced lethal explosions + chain reaction, propane vehicle-only contact, pop-out object-stays fix, money ownership on pickup/combine (`build 2026-07-06c`)
- [x] Trucks + ATMs + respawn overhaul — Truck form (bed cargo, crash dominance, mixed vault+bag/stack), ATMs with daily reseed + "ATM" sign, 4-vault bus roof, randomized prop reseeds, NPC-vs-NPC crashes, seed spreading/off-road parking/random parked rotation, 64 humans, CCW U-turns, turn-slop cap, humans kill-check perf fix (`builds 2026-07-06d`–`g`)
- [x] Big Houses + menu + announcements — 2-vault safe-house upgrade, 4-vault storage with glowing windows, auto-deposit/withdraw, once-a-day robbery with scattered stacks + owner toast, south/east house facing snap, owned-house crash immunity, top-left menu (Sign Out + MOE-only Admin), `public.announcements` broadcasts with popup/OK/loudspeaker; admin close button + last-login profile list + megaphone icon + auto-sizing announcement popup (`builds 2026-07-07a`–`2026-07-11a`)

---
