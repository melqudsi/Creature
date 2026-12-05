# Gameplay features & mechanics

> Read this when changing **gameplay**: forms, money, houses, NPCs, map content, kill rules, announcements. Organized by system, with the build history that shaped each. The authoritative design doc is `Multiplayer Alien Shapeshifting Prototype.pdf` in the repo root — read it before changing gameplay rules.

**Game:** multiplayer alien shapeshifting sandbox. Players spawn as aliens at a landfill (The Dump), shapeshift into Memphis world objects, and kill/counter each other. Deaths are funny; money is physical and stealable.

---


## $1,000,000 retune (current)

- **Auto-pickup** cash, vaults (Stage 4+), and FedEx crates (Stage 5+). The Pick Up button is gone; Drop and Steal remain. Drop sits as a smaller button on the bottom-left (away from Become on the right action bar). Carrying 2+ stacks requires a second tap to confirm. Drop arms a 2.75s pickup cooldown and requires stepping outside pickup radius before cash auto-recollects, and shows a "Dropped X cash stacks" toast. A top-of-screen `Bag: X/Y` pill pulses when full. Base cash carry is **3 / 5 / 7 / 8 / 10 / 11 / 12 / 14** by stage (strictly increasing), plus Karen +1 and Deep Pockets +2.
- **No combining** and no new `money_bag` spawns. ATMs burst **4 stage-scaled cash stacks**. Vaults spawn randomly from Stage 4.
- **No safe houses, house upgrades, or house storage.** Scenery houses remain (BBQ smokers still cook when parked nearby). The walking House form remains, without claim/storage perks. Suburban (and Midtown / North Memphis) houses **snap to streets with a long front-yard driveway** and generous side/back yards (about **251** houses after widening lots so parked cars can sit 2.75 tiles from buildings), using the four A-frame styles (ranch, colonial, craftsman, modern). New residential side streets connect those neighborhoods to the existing avenues. Parked cars sit at the **street end of the driveway** or on the curb, **2.75 tiles** clear of house/building colliders and 2.15 tiles clear of trees, never on a road or inside The Dump spawn zone (mostly Altimas, plus Chargers, Trucks, and suburbs-only white **Karen** SUVs). Interactive magnolias are nav-blocked and never seeded on roads. Downtown and Midtown are filled with **4 distinct high-rise styles** at varied heights and **low-rise shops** (awnings, display windows) along Beale, Union, Cooper, and the existing avenues, with plazas and empty lots left open so driving stays readable and draw calls stay lean.
- **Death:** carried loot drops at the death tile. Respawn is the nearest **roomy** non-road, non-blocked tile (clear of neighboring solids), with a short traffic shield and a ~2s auto-pickup grace so a death cannot loop immediately.
- Economy, stages, buffs, HUD countdown, and Start New Run object reset: see [`power-the-pyramid-design.md`](power-the-pyramid-design.md).


## Forms & shapeshifting (Slice 1)

- Stand near an interactive object → **Become** (1s hold) → your body becomes that object with its speed/collision/kill rules. **Pop Out** returns to alien; the object **stays where you parked it** (same tile AND rotation) and you step off beside it. Rooted forms (Pyramid, claimed safe house) stay put; the alien steps aside.
- Forms are defined centrally in `creature-godot/scripts/forms/form_defs.gd` (speed, radius, kind, visual, carry rules, kill matrix). Procedural meshes in `scripts/forms/object_mesh.gd` are shared by world props and shapeshifted players (1:1 scale).
- Current shapeshiftables: alien (worm), Rusty Altima, **Karen** (white suburban SUV, Stage 1, suburbs-only spawn, speed 3.4, +1 cash carry, can haul a vault once Stage 4 unlocks), Dodge Charger, **Truck**, MATA bus, shopping cart, magnolia/tree, pothole, propane tank, BBQ grill, BBQ smoker, house, Pyramid, ATM (prop only), zoo tiger/bear, human.
- **Kill/collision matrix** (in `FormDefs.resolve_player_death`) — vehicles squish aliens; trees/potholes/buildings wreck vehicles; propane/grills explode. **Kills are CLIENT-LOCAL:** each client only decides whether *its own* player dies. Player-driven wrecks also need a **minimum impact speed** (1.8 tiles/s) and a mostly head-on hit (glances slide off). Building/tree hits are stricter still (about 3.5 tiles/s and a clearly head-on ram); **Autopilot-driven building/tree contact is always a bump**, even with crashes ON. Autopilot vehicle paths also keep building/tree clearance and **route around potholes** (manual tap-drive can still aim at a hole). An admin **Car crashes** toggle (default ON) can disable wrecks entirely while objects stay solid barriers.
- **Vehicle crash ranking:** bus > truck > car. A player truck wrecks NPC/player cars; the MATA bus beats a truck; truck-vs-truck totals both. NPC-vs-NPC crashes use the same ranking. Only a vehicle **genuinely moving at speed into you** can kill — parked, stopped, or braking/yielding NPCs are a harmless bump (shrunk lethal hitbox, look-ahead braking, 3s resume grace, hazard/brake lights on the rear bumper + Become prompt). Walking toward a stopped car pauses once in its front zone, and the Become prompt lingers ~1.5s after you leave the claim radius so you can actually press it.
- **Owned-house immunity:** you never crash into a house you own.
- **Rotation feel:** player forms ease toward travel direction with a per-frame step cap and ~31° max trail (`MAX_TURN_LAG` in `creature.gd`) — intentional "slop" without looking sideways.
- Region label (bottom-left HUD) via `GameConfig.region_for_tile()` / `MemphisLayout.REGIONS`.
- **Unstuck** (menu, all players) teleports to `nearest_respawn_tile()`, keeps carried cash and traversal forms, pops out of a rooted Pyramid/house, 12s cooldown, short traffic shield.
- Downtown and Midtown have parked Altimas, Chargers, and Trucks on clear curbs (no Karen — suburbs only). A floor top-up reseeds them if the city runs dry.

## Money economy (Slices 2–3)

- **Three tiers:** Stack (T1) → Bag (T2) → Vault (T3); same `world_objects` table, types `money_stack`/`money_bag`/`vault`.
- **Carrying** (`FormDefs.carry_check()`): Alien 1 stack/bag · Cart 4 stacks or 1 bag · Altima 3 stacks or 1 bag · Bus 3 bags or **4 vaults in a row on the roof** · **Truck 2 vaults in the bed** (or 3 bags / 4 stacks; one vault + one bag OR stack may mix). At capacity the Pick Up button stays visible and pressing it toasts the reason.
- **Combining:** two matching tiers dropped close merge upward (Stack+Stack=Bag, Bag+Bag=Vault); combiner becomes owner (drop PATCHes are awaited first so labels don't lag).
- **Ownership + stealing:** bags/vaults show "NAME's Money Bag/Vault" labels; pick-up/steal re-brands immediately. **Steal** button works on remote carriers. Dying scatters carried money at the death spot (labels preserved).
- **Money enters via:** BBQ smoker (shared interval starts at 18s, then 12s / 8s after lobby smoker-tier upgrades; a personal Pitmaster rank can shorten that further for the possessor), **ATMs** (a moving vehicle ramming one bursts 3 money bags; ATM goes dark and reseeds **4 minutes** later at a new random tile in its region via a `reseed:<due_unix>` marker in `owner_name`), and Stage 3+ **FedEx cargo crates** (up to 3 idle crates near the hub, deposit for 5 charge).
- **Money floor:** clients keep ≥150 idle stacks world-wide + 15 per playable region, re-seeded every ~60s jittered (`network_service.gd::_maybe_topup_money_stacks`). Start New Run seeds 15 stacks per region (150 total). Hard cap on idle uncarried stacks is 180 (`GameConfig.MONEY_STACK_WORLD_CAP`). Bags are no longer seeded. Vault floor/cap still scale with stage from Stage 4. Top-up will not push past the cap or delete loot that is already over cap. Total `world_objects` (cash + vehicles + props) is kept under ~400 rows so REST polls never hit the 1000-row default cap.
- **Explosions & money:** blasts fling loose money 1.5–3 tiles (never destroyed); combined money demotes one tier (vault → 2 bags, bag → 2 stacks, owners kept) — `world_map.gd::_demote_money/_fling_money`.
- Safe placement: every drop/scatter goes through `GameState.free_drop_tile()` (spiral search avoiding blocked tiles, water, solid objects).

## Safe houses & Big Houses (Slice 7 + builds 2026-07-07a–2026-07-11a)

- Shapeshift into a house → **Claim** roots it (only the owner may wear it); **Unclaim** frees it. Tracked in `world_map.gd::safe_house_for()`. Respawn choice (Safe House vs The Dump) after death.
- **Big House upgrade:** near your claimed safe house an **Upgrade House** button always shows; costs **2 vaults** (dropped nearby and/or carried). Insufficient funds → toast "You need 2 vaults for this mane". On purchase: vaults consumed, synced smoke puff, house rebuilds as a Big House (two stories, gable roof, front door, 4 dark windows).
- **Vault storage:** vaults dropped near your own Big House **auto-deposit** (up to 4); one window glows gold with a light beam per stored vault — visible to all players. **Take Vault** withdraws (only while in a vault-capable form). Full house ignores extra drops.
- **Robbery:** near another player's loaded Big House → **Rob**: removes one vault, scatters **4 money stacks** outside. Once per day per house (`robbed:<unix>:<name>` marker). Owner gets a toast when the robbery syncs; everyone gets a broadcast toast.
- **Unclaim guard:** a loaded Big House refuses to unclaim. An empty unclaimed Big House keeps its upgrade and is claimable by anyone.
- **Data model:** everything rides `world_objects.owner_name` pipe segments — `home:x,y|safe:NAME|big|vaults:N|robbed:<unix>:<NAME>` (parse/set helpers in `world_object.gd`, e.g. `set_owner_segment()`). No schema change.
- **House facing:** ALL houses snap to face **south or east** (tile-hashed — `WorldMap.house_yaw()`/`snap_house_yaw()`) so doors/windows face the camera; pop-out snaps to the nearest allowed facing.

## Map & world content (Slices 4, 6)

- **Memphis, 160×112 tiles.** All layout in `scripts/world/memphis_layout.gd`: regions (Downtown, Midtown, Mud Island, Bartlett, Germantown, Collierville, …), two-lane main roads plus a residential side-street grid in the suburbs (cul-de-sacs included) that `is_road()` treats like any other street (road-speed bonus + road-safe respawn). Sidewalks, painted names, the sunken Mississippi + M Bridge (dead-ends west), landmarks (U of M campus halls, Shelby Farms, Memphis Zoo, Airport/FedEx, Krogers with parked carts/Altimas, The Pyramid). Empty green stretches are filled with lightweight MultiMesh trees, bushes, streetlights, hydrants, and park benches (decorative only — they do not block or enter `world_objects`). The Zoo entrance sign is a world-aligned gold `MEMPHIS ZOO` Label3D (no billboard) mounted on the south face of the arch crossbar, slightly proud of a dark backing strip so every letter stays readable and nothing floats over the zoo yard.
- Scatter (houses/trees/towers) uses fixed seed `MemphisLayout.SCATTER_SEED` so all clients build identical worlds (blocked tiles must agree).
- The original 32×24 world (Dump, BBQ Corner, Bus Stop) is embedded at `GameConfig.OLD_WORLD_OFFSET` inside South Memphis.
- **The Pyramid:** shapeshiftable, speed 0; special = abduction (sky beam + saucer, NPC beam-up, nearby player kill), synced via transient `abduction` rows.
- **Occlusion fade:** buildings between camera and player fade to ~30% alpha (`world_map.gd::_update_occlusion_fades()`). Window panes/light beams carry a `no_fade` meta so fade doesn't stomp their materials.
- **Seeding rules:** parked vehicles/ATMs avoid road tiles; seed POSTs run a spreading pass (no two seeds share a tile / no seeds inside solid objects); parked vehicles face their driveway / the nearest street and are rejected unless a **2.75-tile** radius is free of houses, towers, shops, and landmark solids (2.15 tiles from trees). Suburb parked-car seeding skips LANDFILL_RECT (and a 1-tile buffer). Shapeshift trees are nudged off roads/plaza/Dump via safe_tree_tile and added to nav locked_tiles when spawned. **Karen** SUVs seed only in suburban regions (Bartlett, Cordova, Germantown, Collierville, East Memphis, South Memphis). Altimas (most of the parked-car mix), Chargers, and Trucks sprinkle across those same neighborhoods, plus the existing Dump and Kroger Altimas (Kroger lot cars sit well off the store box). Propane stays North Memphis + Midtown. Keep the live table under ~400 rows.
- **Respawn rules:** destroyed propane/grills reseed ~30s later at randomized tiles; zoo animals respawn in their enclosures; claimed houses reseed a replacement elsewhere; carts respawn at their Kroger; ATMs reseed every 4 minutes.

## NPCs

- **Traffic** (`npc_traffic.gd`, client-local): Altimas, Chargers, buses, trucks drive every road (right-hand, counter-clockwise U-turns at dead ends). They brake for players (~4s patience, then drive through), brake for each other, and crash by ranking (bus > truck > car). A fully-stopped NPC vehicle is claimable (Become) — claiming creates a shared possessed `world_objects` row. NPCs never brake for pothole-players (driving over one wrecks the vehicle); ramming propane/grill players kills the vehicle in the blast.
- **Humans** (`npc_humans.gd`, client-local, target 64): randomized outfits, sidewalk pathing with crossings/roaming, **panic** when an alien-form player enters their forward vision cone; fully mortal (traffic, vehicles, predators, explosions). Become Human (wear that outfit) or **Eat Human** as an alien. Replacements step out of building doors. PERF: `_check_kills()` must run once per frame, NOT per human (past bug).
- **Zoo animals** (`zoo_animals.gd`): tiger + grizzly wander open pens; claimable in-pen. Tiger is the fastest form and eats aliens/humans/carts while moving; bear is slower with a Climb Tree special. Animals respawn at the zoo when killed.
- **Remote player name tags** show only in alien form — disguises hide the tag.

## Announcements & menu (builds 2026-07-07a–2026-07-11a)

- **Top-left menu** (hamburger icon, drawn in code; at least a 48×48 *client-pixel* tap target, which is ~90 design units in a 390-wide portrait window): Unstuck (all players), Sign Out, SFX mute, and Admin (MOE only). No top-right X anymore; the loudspeaker (megaphone icon) button top-right re-opens the latest announcement.
- **Announcements:** `public.announcements` table; clients poll the newest row ~30s (`NetworkService._poll_announcements`). Unseen id → auto-popup with OK (mid-session too); OK persists the seen id locally (web localStorage key `creature_announcement_seen`, desktop `user://announcement_seen.txt`). The popup is a `PanelContainer` that auto-sizes to the message (~500px wrap width) and re-centers after layout.
- Admin panel has a broadcast composer. REST broadcast/clear commands: see `docs/supabase-backend.md`.

## Death, explosions & FX

- Death: camera zooms the corpse, red 3-2-1 countdown, respawn on the nearest roomy safe tile (with traffic shield + short pickup grace). Kill feed broadcast via transient `kill_event` rows.
- Explosions are synced via transient `explosion` rows — same lethal radius on every client (players, NPCs, zoo animals). Propane/grills chain-detonate (cap 32 blasts/wave). Non-vehicle contact does NOT detonate explosives; only moving vehicles, chain blasts, or manual Detonate.
- Squish deaths leave blood splats; vehicle deaths scatter wreck chunks; smoke clouds (smoker special) hide players/money inside ~3 tiles from everyone else, synced via transient `smoke_cloud` rows.

## Admin tools (MOE only)

In the menu → Admin: test-mode tap-to-teleport, pain test, remove all money / spawn 20 stacks, **reset ALL world objects** (wipe + reseed — the fix-everything button), profile list with last-login timestamps + delete, broadcast announcement composer, logs panel, clear session/reload. The X is a top-right close on the panel itself (scale-aware 48-client-px target); Escape/back and a tap on the outside dimmer also close it.

## Shared gameplay constants

| Rule | Value |
|------|-------|
| Map | 160×112 tiles (~2:40 walk east-west) |
| Move speed | Stage 1 on-foot 1.0 tiles/s (rely on cars). Built-in on-foot floor each stage: 1.0 / 5.2 / 5.8 / 6.4 / 7.0 / 7.6 / 8.2 / 8.8. Stage 2+ outruns standard car cruise. Vehicles +35% on roads (`ROAD_SPEED_MULT`) but never slower than the stage floor. Memphis Hustle +15% and Altima burst stack on top. |
| Name | Max 10 chars, forced UPPERCASE |
| Poll interval | 1.5s (`GameConfig.POLL_OTHERS_SEC`) |
| Idle logout | 40 min (`main.gd::IDLE_LOGOUT_SEC`) |

## Power the Pyramid

Shared incremental loop. Authoritative numbers, form IDs, stunt keys, and RPC contracts live in `docs/power-the-pyramid-design.md` — do not invent new values.

- Carry loot to the glowing **gold bottom rim** of the Pyramid (any of the four sides — `MemphisLayout.is_on_deposit_rim()` / `nearest_deposit_tile()`). Stepping onto the rim while carrying money / cargo **auto-deposits**. A large gold **DEPOSIT (+X)** / **ON THE RIM** banner also appears within reach of the rim; a cyan **Pyramid Autopilot · N tiles** button (when carrying loot farther away) pathfinds you to the **nearest** rim point. Successful deposits play a "+X  CHARGE!" popup, spark burst, and chime. Charge is shared (`pyramid_runs.charge`, cap 1000). Stages 1–5 unlock at 0 / 80 / 200 / 450 / 750. Hitting 1000 sets `status = blastoff` (stage stays 5) and plays the finale / recap. **Start New Run** (or MOE admin Reset Pyramid Run) calls `reset_pyramid_run`. A new run (detected by a bumped `run_number` **or** a `blastoff` → `active` status change, so other connected players pick it up on the next 1.5s poll) emits `run_reset`: the rim label returns to `"DEPOSIT CASH — ANY SIDE"`, the Pyramid beacon / rings / beam reset to Stage 1, mid-flight Blastoff FX are cleared, the recap overlay hides, the meter shows `0 / 1000`, personal upgrades and stunt toasts reset, and leftover cargo crates are cleaned up. The HUD shows a short dynamic objective (Stage 1: "Grab cash around Memphis & haul it to the Pyramid"; it updates when carrying loot, standing on the rim, or reaching later stages) plus a next-milestone cue under the Beacon bar (e.g. `79 to Stage 2 — Pitmasters`). A compact left-column city activity feed (max 4 fading lines) calls out deposits, stage unlocks, stunts, and charge milestones from the existing `pyramid_runs` row. A collapsible **Run** scoreboard lists current-run contributors (charge, share %, MVP) with the run timer. The Pyramid beam, rings, and (at Stage 5 / Blastoff) ground shockwaves escalate visually each stage; atmosphere tints stay color-only so Compatibility / WebGL2 lighting is unchanged. Hitting 1000 plays a flare + fireworks finale and a recap card (duration, top contributors, **Start New Run**); starting a new run clears all of that state. FedEx cargo crates always display as `"Cargo Crate (+5)"`. The `?` help overlay covers Power the Pyramid, depositing at the gold rim (any side), stages, houses, smokers, ATMs, the edge-of-screen Pyramid arrow, Stage 3 Pyramid Autopilot, and controls. While carrying loot, a cyan/gold arrow pins to the viewport edge and points at the nearest rim point (with a tile distance); it hides when the rim is on-screen. The auto-walk **Pyramid Autopilot** button is available whenever you are carrying cash. Madison Ave and Union Ave are split around a traffic-free PYRAMID_PLAZA (Rect2i(23, 20, 10, 10)) so no road tile and no NPC traffic overlaps PYRAMID_PAD or the gold rim. Vaults can only be lifted by a Truck or MATA Bus; standing next to one as a lighter form shows `"Vault too heavy — Become a Truck or MATA Bus"`. Other proximity hints cover ATM cooldowns, locked forms, Big House vault requirements, full carry, and smokers parked away from houses. Spawning or respawning at The Dump seeds 2 cash stacks in the yard if fewer than 2 idle stacks are within 12 tiles (35s anti-farm cooldown, reserves those 2 even if the city-wide stack cap is full). Kill/stunt/event toasts are randomized GTA-style Memphis one-liners. Lightweight procedural SFX (spawn, pickup, shapeshift, death, explosion, ATM, stage-up, errors, deposit) play through `GameSfx` and can be muted from the menu.

- Form unlocks are gated by stage. Become on a locked form toasts and does not start the 1s hold. Comedy tools (pothole, propane, grill, eat-human) are Stage 1; `dodge_charger_temp_tags` is Stage 2; `truck` is Stage 3; `mata_bus` / zoo predators are Stage 4; `pyramid` is Stage 5.
- Personal upgrades (Carry, Pitmaster, Big House vault slots 4→5→6) are bought at your claimed house, RPC-first, then vaults are spent. Shared smoker T2/T3 is bought at a possessed smoker or at the Pyramid.
- Eight once-per-run comedy stunts add lobby charge. Stage 5 Pyramid **Overdrive** (20s, 90s CD) doubles deposits and cuts abduction cooldown to 15s.
- Modules: `scripts/run/run_defs.gd` (pure data), autoload `RunManager` (`scripts/run/run_manager.gd`), `scripts/ui/pyramid_hud.gd`, `scripts/world/deposit_pad.gd`. If `pyramid_runs` is not deployed, RunManager falls back to a local (solo) charge meter so depositing still works, with a one-time "Beacon is running locally until the shared table is online." toast. The shared lobby meter starts after `supabase/migration-pyramid-runs.sql` is applied.

## Street hygiene, Zoo and minimal text (build 2026-12-05b)

- **Nothing in the street.** Only potholes and cones may sit on a road. Cash, props, ATMs, grills, trees and parked cars are kept off roads, intersections, the Pyramid plaza, water, solid tiles and Zoo habitats (`MemphisLayout.object_tile_ok`). Parked cars sit at a curb slot beside a road (`nearest_curb_tile`), never inside the Zoo or a park (`in_car_free_park`). A car abandoned on a road is moved to the curb when its driver pops out.
- **Yard props** (`MemphisLayout.suburb_dressing_plan()`) are dropped if their footprint touches a road or solid tile.
- **Audit:** run `scripts/debug/layout_audit.gd` headless after any layout or seed change (see `build-deploy-testing.md`).
- **Zoo:** the Memphis Zoo is at `ZOO_RECT` (40,20 20×8), entered from Union through the gold arch. It has tiger and grizzly habitats (stone walls, rocks, pools), a central lagoon with a fountain, kiosks, benches, lamps and an iron fence. Overton Park is just west of it.
- **Text is minimal.** The top HUD shows the money left and stage, one short goal line and a Bag pill. The help box has six short lines. Objectives and toasts are one-liners, there are no floating world prompts, and the smallest HUD font is about 24 design px on the 720 short side.
