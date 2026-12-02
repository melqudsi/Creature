# Agent Index — START HERE

This file is the entry point for AI agents working on this project. It holds the general rules and points to topic docs so you only load the context you actually need. **Do not read the whole repo up front.** [`README.md`](README.md) is a short current-state overview; build-by-build history lives in [`docs/build-history.md`](docs/build-history.md).

## What this project is (one paragraph)

**Creature** — a multiplayer alien-shapeshifting sandbox set in a simplified Memphis. Godot 4.7 client (`creature-godot/`), web-exported to the repo root and served by GitHub Pages; Supabase (anonymous auth + Postgres/RLS, REST polling — no realtime) as the shared backend. Players shapeshift into cars/props/animals, collect and steal physical money, shapeshift, collect cash and vaults, and kill each other in funny ways. Live: [https://melqudsi.github.io/Creature/](https://melqudsi.github.io/Creature/). Current shipped build: **`build 2026-12-02b`**.

## Rules for using this index (and in general)

1. **Route by task, load minimally.** Find your task in the routing table below and read only the doc(s) listed. Pull in a second doc only when the task actually crosses topics.
2. **Ask clarifying questions** before implementing if the request is ambiguous, conflicts with existing design, or has meaningful trade-offs. Don't guess at game-design intent — the user (MOE) decides design.
3. **Maintain the docs as you work.** When you change behavior, update the relevant `docs/*.md` topic file in the same task (keep them current, concise, and deduplicated — move detail, don't copy it). When shipping a build, bump the current build id in `README.md` and add a short entry to [`docs/build-history.md`](docs/build-history.md). If you create a genuinely new topic, add a new doc and register it in the routing table here.
4. **Test after code updates when possible.** Minimum: run the headless compile check after any GDScript change (command in `docs/build-deploy-testing.md`). For gameplay changes, boot the game in the editor or dev server and exercise the changed path when practical; for backend/REST changes, verify with a real REST call. Report what you tested and what you couldn't. **Playtests are portrait-first:** the game is mainly played in mobile vertical view, so boot a `390×844` (or `412×915`) window with `--rendering-method gl_compatibility` and walk the HUD/gameplay states there; landscape (`1280×720`) is an optional sanity check. Details in [`docs/build-deploy-testing.md`](docs/build-deploy-testing.md).
5. **Ship discipline:** bump `BUILD_ID` (config + shell) on every export; commit when asked; **never push to GitHub unless the user explicitly asks** (pushing deploys the live game).
6. `_first.txt` (gitignored) holds credentials — never commit it or secrets.

## Routing table — read the right doc for the task

| Task involves…                                                                                                              | Read                                                                                       |
| --------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------ |
| Gameplay: forms, kill rules, money, scenery houses, NPCs, zoo, map content, announcements UX, admin tools                | `[docs/gameplay-features.md](docs/gameplay-features.md)`                                   |
| Multiplayer sync, Supabase calls from the client, world-object state/possession, boot/session/login, polling, seeding/reset | `[docs/architecture-networking.md](docs/architecture-networking.md)`                       |
| DB schema, migrations, RLS, REST recipes (broadcast/clear announcements), security posture                                  | `[docs/supabase-backend.md](docs/supabase-backend.md)`                                     |
| Compile check, web export, GitHub Pages deploy, build stamp/PWA caching, local/phone testing, dev environment paths         | `[docs/build-deploy-testing.md](docs/build-deploy-testing.md)`                             |
| Godot code map (which script owns what), HUD/UI/admin panel, onboarding, camera/input, meshes, engine gotchas, perf rules   | `[docs/godot-client-internals.md](docs/godot-client-internals.md)`                         |
| Supabase multiplayer pattern deep-dive (reusable write-up)                                                                  | `[docs/supabase-multiplayer-guide.md](docs/supabase-multiplayer-guide.md)`                 |
| Original Godot port notes (historical)                                                                                      | `[creature-godot/docs/godot-porting-notes.md](creature-godot/docs/godot-porting-notes.md)` |
| Current-state overview, controls, repo layout, live URL                                                                     | `[README.md](README.md)`                                                                   |
| Power the Pyramid incremental loop (charge, stages, stunts, pyramid RPCs, run HUD)                                 | `[docs/power-the-pyramid-design.md](docs/power-the-pyramid-design.md)`                     |
| Build-by-build history, archived web client (`_arc/`)                                                                       | `[docs/build-history.md](docs/build-history.md)`                                           |

## Universal facts (worth knowing regardless of task)

- Real Godot binary: `C:\godot47\Godot_v4.7-stable_win64_console.exe`. If an in-repo `Godot_v4.7/` folder appears, it is a Drive-FS stub — do not launch it. Workspace is on Google Drive FS (git can hiccup; retry). Drive export temps match `*~RF*.TMP` (gitignored) — delete them if they pile up; do not commit them.
- Dev shell is PowerShell — `&&` doesn't work, use `;`.
- Web export lands at the **repo root** (`index.html`, `index.pck`, `index.wasm`, …); GitHub Pages serves `main`'s root. Never hand-edit root `index.html` — edit `creature-godot/web/custom_shell.html` and re-export. That folder should contain **only** the shell; do not leave export artifacts there.
- Boot splash source is `creature-godot/loading_splash2.jpg` (converted to `loading_splash2.png` for Godot by `export-web.ps1`).
- Kills/combines/claims are **client-local** by design (prototype); sync is REST polling every 1.5s.
- Admin player is **MOE** (uppercase names, max 10 chars).
- Current build id lives in `creature-godot/scripts/config.gd` (`GameConfig.BUILD_ID`) and must match the `#build-stamp` in `custom_shell.html`.
- **Power the Pyramid** is the $1,000,000 / 8-stage incremental loop (`docs/power-the-pyramid-design.md` + `supabase/migration-million-dollar-pyramid.sql`). The million-dollar SQL is applied on the live project as of `build 2026-12-02a`; `build 2026-12-02b` reseeds the live world as run 4 at Stage 1 (307 `world_objects`). Deposits happen at the walkable Drop-Off Pad (`DEPOSIT_PAD_TILE` 27, 27). Cash auto-picks up; combining and `money_bag` / safe houses / house storage are gone. Carried loot drops on death; respawn is on the death tile (or 1 tile off a road) with a short traffic shield. Stage-up (2–8) offers a 3-buff pick persisted in `player_upgrades`. Start New Run wipes and reseeds `world_objects` and restores retired scenery. HUD is a comma-formatted `$` countdown with a `Bag: X/Y` pill and the top-right **Stats** button. Playtests are portrait-first (`390×844`, `gl_compatibility`). Suburban neighborhoods use **street-snapped houses with driveways** along new residential side streets; parked **Altimas**, **Chargers**, **Trucks**, and suburbs-only white **Karen** SUVs are real shapeshiftable `world_objects` (no decorative fake cars). Karen unlocks at Stage 1, has road speed 3.4, and +1 cash carry. Cash stacks seed at a floor of 150 / cap of 180 (~15 per playable region). Keep total `world_objects` comfortably under ~400 rows (Supabase REST default cap is 1000). Do not invent charge values, stage cuts, or form unlocks — follow the design doc. Vaults (Stage 4+) are randomly spawned; FedEx crates unlock at Stage 5; Overdrive / Pyramid form at Stage 8.
