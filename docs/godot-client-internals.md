# Godot client internals: code map, UI, input, gotchas

> Read this when working **inside the Godot client**: which script owns what, HUD/UI, onboarding, camera/input, meshes, and the engine gotchas that have bitten before.

Godot **4.7+**, Forward+. Main scene `scenes/main.tscn`. Use `class_name` + typed references (generic `Node3D` + `grid_pos` causes inference errors).

## Key files (all under `creature-godot/`)

| File | Role |
|------|------|
| `scripts/config.gd` | `GameConfig`: constants, `BUILD_ID`, Supabase URL/key, regions, seeding helpers, `default_player_data()` |
| `scripts/main.gd` | Async boot, onboarding/world entry, input forwarding, idle logout |
| `scripts/autoload/game_state.gd` | Shared runtime state, registries (`world_objects`, creatures), signals, toasts, `free_drop_tile()` |
| `scripts/autoload/network_service.gd` | Supabase auth/REST, polling (including `pyramid_runs`), seeds/top-ups/reset, announcements, `CreatureNet` web bridge |
| `scripts/run/run_defs.gd` | `RunDefs`: Power the Pyramid constants, charge/stage/stunt/upgrade tables |
| `scripts/run/run_manager.gd` | Autoload `RunManager`: run snapshot, RPCs, crate spawn, form-unlock / Overdrive helpers; local-mode fallback if `pyramid_runs` is missing. `apply_server_row` treats a new `run_number` or a `blastoff`→`active` status change as a new run (emits `run_reset`). `current_objective_text()` drives the HUD hint. |
| `scripts/run/memphis_lines.gd` | Randomized GTA-style Memphis toast / kill-feed / stunt / stage-up copy (`class_name MemphisLines`) |
| `scripts/autoload/game_sfx.gd` | Autoload `GameSfx`: procedural 16-bit PCM SFX (spawn, pickup, shapeshift, death, explosion, ATM, stage-up, error, deposit) plus a menu mute toggle |

| `scripts/ui/pyramid_hud.gd` (+ `scenes/ui/pyramid_hud.tscn`) | Beacon Charge bar (centered under the top ? help button, y≈80), dynamic objective via `current_objective_text()`, Overdrive indicator, Blastoff recap + Start New Run (`run_reset` hides the recap and refreshes Stage 1) |
| `scripts/world/deposit_pad.gd` | Glowing gold rim around the Pyramid plinth (all four sides), no label except `"BLASTOFF"` during `is_blastoff()` (Dec 5 text pass), charge-scaled Pyramid beacon beam, deposit burst FX at the actual rim; listens to `run_reset` so a new run never leaves a leftover Blastoff label |
| `scripts/forms/form_defs.gd` | `FormDefs`: per-form speed/radius/kind/visual, carry rules, kill matrix, death lines |
| `scripts/forms/object_mesh.gd` | `ObjectMesh`: procedural meshes shared by props + shapeshifted players; human rig + `animate_biped` |
| `scripts/units/creature.gd` | Player/remote creature: movement, shapeshift, contacts/kills, carrying, specials, house actions, death |
| `scripts/world/world_map.gd` | Map build, object spawn/sync, explosions, transient FX, occlusion fade, safe-house index |
| `scripts/world/world_object.gd` | Shared object node: money labels, safe-house/Big-House segments, window glow, occlusion fade. Has no `state` field — idle vs carried is `is_idle_on_ground()` (`consumed` + `carried_by`). |
| `scripts/world/memphis_layout.gd` | `MemphisLayout`: regions, roads, landmarks, scatter (fixed seed), deposit rim / `nearest_deposit_tile()`, vehicle clearance, respawn |
| `scripts/world/grid_nav.gd` | A* pathfinding (8-dir, LOS simplification) around `GameState.blocked_tiles`. Vehicles pass a clearance so paths prefer roomy lanes and will not shortcut through a house/tree radius; a tight start (Dump driveway) first routes to a clear tile. Autopilot also treats potholes as blocked (inflated by vehicle radius); manual drive paths do not. |
| `scripts/world/npc_traffic.gd` / `npc_humans.gd` / `zoo_animals.gd` | Client-local NPCs. Traffic uses speed-scaled look-ahead braking, a hijack hold + 3s resume grace, a ~1.5s Become linger after leaving the claim radius, shrunk lethal hitbox, hazard/brake lights on the rear bumper (-Z; vehicle meshes and movement treat +Z as the nose), and a Become prompt. A walk aimed past a stopped car pauses once in its front zone. |
| `scripts/camera/rts_camera.gd` | Tap-to-move, pinch/wheel zoom, follow, death/abduction zoom |
| `scripts/ui/sc2_hud.gd` (+ `scenes/ui/sc2_hud.tscn`) | HUD buttons, menu dropdown (Unstuck, SFX mute, MOE Admin), announcement popup, redesigned admin panel, respawn choice, toasts, proximity hints, Pyramid Autopilot to the nearest rim, viewport-edge Pyramid arrow, Drop cooldown toast |
| `scripts/ui/creature_create.gd` / `pattern_pad.gd` | Onboarding (login/register/continue) + 3×3 pattern lock |
| `scripts/debug/pain_test.gd` | Mobile stress-test spawner |
| `web/custom_shell.html` | PWA shell, splash/loading UI, dev mode, `CreatureNet` fetch/localStorage bridge |
| `export-web.ps1` / `export_presets.cfg` | Web export helper / preset |

## HUD (`sc2_hud.gd`)

The top-left menu dropdown uses `z_index = 80` and an opaque dark panel style so `Unstuck` / `Sign Out` / `Admin` / `SFX` render in front of the Beacon Charge bar on narrow mobile viewports.


- Action buttons live in `$ActionBar` (tscn): Become, Special, Pop Out, Pick Up, Steal, Eat, House (contextual Upgrade/Take Vault/Rob), plus code-built Deposit / Overdrive / personal-upgrade / smoker-upgrade buttons. `house_action()` and money-button updates are throttled to **5 Hz** (every 0.2s) in `_process`.
- While carrying depositable loot, a cyan **Haul to the Pyramid · N tiles** button sits above the action bar and calls `Creature.go_to_deposit_pad()`. Within reach of the gold rim, a large gold **DEPOSIT (+X)** / **ON THE RIM** banner also appears (in addition to auto-deposit when you actually step on the rim). Autopilot and the haul arrow target the nearest rim point. Vehicle Autopilot uses clearance-aware nav (and will not wreck on a building it clipped). **Drop** is a smaller bottom-left control, away from Become; dropping 2+ stacks needs a second tap. Both must stay registered in `consumes_pointer_at()`.
- `pyramid_hud.tscn` is instanced by `sc2_hud.gd` and must stay registered in `consumes_pointer_at()` (especially the Blastoff recap / Start New Run button). The charge bar is offset below the top-left menu / top-right announcement buttons so they no longer overlap.
- Top-left **menu button** (code-drawn hamburger in a scale-aware tap target of at least 48 client pixels) → dropdown with Unstuck (all players, 12s cooldown), Sign Out, and MOE-only Admin. Top-right **loudspeaker button** (code-drawn megaphone icon) re-opens the latest announcement. Icons are procedural `ImageTexture`s because the theme font has no emoji/symbol glyphs.
- **Announcement popup** is a `PanelContainer` that auto-sizes to the message (label wrap width ~500px) and re-centers a frame after the text is set (`_center_announcement_panel`).
- **Every tappable control must be registered in `consumes_pointer_at()`** or taps on it will also move the creature.
- Admin panel (MOE only, `_is_admin_player()`): redesigned in `_build_admin_panel()` as a scrollable portrait/landscape sheet with sections Gameplay (Car crashes toggle, test mode), World (money tools, world reset, ATM reseed), Run (status line, Reset Pyramid Run, grant charge), Broadcast, Players (profiles + delete, clear session), and Debug (pain test, worms/objects spins, logs). The X is a direct child of the panel (top-right, 48-client-px target, above the confirm dimmer). `_input` also closes on X or Escape so a leftover overlay cannot swallow the tap. Escape / back and a tap on the outside dimmer close it (Escape first dismisses a confirm dialog). Destructive actions use a confirm dialog. No working capability was removed.
- Safe-area insets for iPhone notch/home bar applied via `_apply_safe_area()` (CSS px → 720-design-unit conversion).

## Onboarding & input

- Onboarding (`creature_create.gd`): uppercase name (live-uppercased), color palette (no 3D preview), pattern lock (min 4 dots), Continue-as when a session exists.
- Mobile caret gotcha: open the virtual keyboard with `cursor_start`/`cursor_end` at text length; use `KEYBOARD_TYPE_DEFAULT` (NOT `VIRTUAL_KEYBOARD_TYPE_DEFAULT` — 4.7 compile error).
- Tap-to-move fires on **finger down** (solo touch) with emulated-mouse dedupe; input routes `main.gd` → `rts_camera.process_pointer_input()`. Ground pick = raycast on the ground `StaticBody3D` + plane fallback. `emulate_mouse_from_touch=true` stays on.
- Camera: perspective, pitch 38° / yaw 45°, offset scaled by `_desired_distance` (`_camera_offset()`); camera sits to the map's south-east — the **south (+Z) and east (+X) faces of objects are the camera-visible ones** (why houses snap to face south/east). Starts fully zoomed in. Mouse-edge pan is desktop-only.

## Meshes & visuals

- Worm: five overlapping `CapsuleMesh` segments along local +Z on `$Body`; `body_root` must stay at zero rotation (rotating it 90° on X stacks segments into a vertical "snowman"). Tune via `SEGMENT_SPECS` in code, not the scene.
- All props/forms are procedural in `ObjectMesh.build(visual)` — add new visuals there so props and worn forms match 1:1.
- Buildings: box body + flat roof slab (regular houses); the Big House uses a `PrismMesh` gable roof (rotated 90° on Y for a ridge along X). Meshes with self-managed materials (window panes, light beams) carry a `no_fade` meta so the occlusion fade doesn't stomp them.
- Idle animations: local "breathing" vs remote "sway" with per-creature phase offsets; remote facing is seeded per `user_id`.
- Lighting is set in `main.gd` `_setup_environment()`. Desktop Forward+ keeps the richer values (sun energy 1.45, ambient 0.62, filmic exposure 1.08, glow on). The live web / `--rendering-method gl_compatibility` path detects `RenderingServer.get_current_rendering_method() == "gl_compatibility"` and applies a lower-energy set (sun 0.82, ambient 0.32, sky contribution 0.40, exposure 0.78, background energy 0.75, glow off) so mobile WebGL2 matches the desktop look instead of washing out.
- The Memphis Zoo `MEMPHIS ZOO` Label3D is world-aligned (no billboard, depth-tested) on the south face of the entrance crossbar, slightly proud of a dark backing strip.

## Engine / platform gotchas (hard-won — do not rediscover)

1. **Never name methods after engine virtuals** (`_enter_world`, `_exit_world`, `_ready`, `_process`, `_input`, …) — the engine auto-invokes them. World entry is `_begin_world()` for this reason.
2. Worm "snowman" if `body_root` rotated on X (see above).
3. `queue_free()` is deferred — a freed child still passes `is_instance_valid()` in the same frame. Null cached child references (e.g. labels) when rebuilding a node's children.
4. HUD buttons need `focus_mode = FOCUS_NONE` and registration in `consumes_pointer_at()`.
5. Theme font lacks emoji/symbol glyphs — draw icons as procedural `ImageTexture`s.
6. iOS browser fullscreen API doesn't work — PWA Add to Home Screen. Don't call `screen.orientation.lock()` (portrait/landscape flashing).
7. Display: 720×720 base + `stretch/aspect="expand"` (short side = 720 design px); camera flips `KEEP_WIDTH`/`KEEP_HEIGHT` by aspect.
8. PowerShell (this dev shell) doesn't support `&&` — use `;` to chain commands.
9. On `gl_compatibility` / WebGL2, ProceduralSky ambient + DirectionalLight energy + filmic exposure + glow stacks much brighter than Forward+. Always retune those in `_setup_environment()` when changing lighting; verify with `--rendering-method gl_compatibility`, not just the editor's Forward+ view.

## Performance rules

- `GameState.blocked_tiles` is a Dictionary (Array lookup made A* crawl on ~1,600 water tiles).
- Per-frame loops over NPCs must not nest scans (past bug: `npc_humans._check_kills()` ran per human per frame → ~98k distance checks). Keep O(n) per frame.
- Occlusion fade runs at 10Hz, not per frame. HUD `house_action()` / money buttons run at 5 Hz. Follow that pattern for new periodic scans.

## Main-thread safety rules (build 2026-12-04c)

- HUD helpers that run every frame (for example `pyramid_hud._set_buff_chrome_hidden`) must stay cheap and must never call `_refresh()` synchronously. Act only on a state change and use `call_deferred`. `_refresh()` and `_show_recap()` have re-entry guards. A sync cycle `_refresh → _show_recap → _set_buff_chrome_hidden → _refresh` froze the web build at Blastoff.
- Every `while` loop needs an explicit bound. GridNav caps Bresenham at `dx + dy + 2`, path reconstruction at `came_from.size() + 1`, and A* expansions at `MAP_W * MAP_H + 64`. Await loops that yield a frame (`await get_tree().process_frame`) are fine.
- `RunManager.blastoff_started` fires only on a live transition (a row had already been ingested). A page load into an existing Blastoff shows the recap through `run_updated`.

### Street hygiene and layout audit (build 2026-12-05b)

- `MemphisLayout` has these helpers:
  - `object_tile_ok(type, tile)` is the single rule for where a `world_objects` row may rest. It rejects roads (except potholes and cones), water, the plaza, blocked tiles and Zoo habitats, and it keeps vehicles out of parks.
  - `prop_spot_ok(p, radius)` checks decorative props.
  - `nearest_curb_tile(from)` finds parked-car slots.
  - `tidy_object_tile(type, tile)` gives the nearest legal tile.
  - `suburb_dressing_plan()` is the deterministic yard-prop list. `WorldMap._build_suburb_dressing` builds from it.
- These callers go through the helpers: `GameConfig.random_open_tile_in_rect`, `reseed_tile_for_type`, `tidy_seed_entries` (fallback seed), `NetworkService._spread_seed_rows` (live seed and Start New Run), and `Creature` pop-out (curbs a car left on a road).
- `scripts/debug/layout_audit.gd` (`extends SceneTree`) is the regression test: `godot --headless --path creature-godot -s res://scripts/debug/layout_audit.gd`. It prints `[audit] PASS` and exits 0, or lists each `FAIL` and exits 1. Autoload identifiers are not available under `-s`, so anything the audit calls must live in `MemphisLayout` or `GameConfig`, not `WorldMap`.
- `WorldObject._apply_fade` gives each faded mesh its own material copy, because `ObjectMesh._mat()` materials are shared cache entries.
