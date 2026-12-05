# Creature

Multiplayer **alien-shapeshifting** sandbox set in a simplified Memphis. You crash-land at The Dump, shapeshift into cars, props, and animals, collect and steal physical money, claim houses, and kill each other in funny ways.

**Live:** [https://melqudsi.github.io/Creature/](https://melqudsi.github.io/Creature/)  
**Current build:** `build 2026-12-05b`  
**Stack:** Godot 4.7 client (`creature-godot/`), web-exported to the repo root and served by GitHub Pages; Supabase (anonymous auth + Postgres/RLS, REST polling every 1.5s — no Realtime).

> **AI agents:** start at [`_agent_index.md`](_agent_index.md) and load only the [`docs/`](docs/) topic you need. Do not read this repo linearly.

## Design sources

- **Authoritative design:** [`Multiplayer Alien Shapeshifting Prototype.pdf`](Multiplayer%20Alien%20Shapeshifting%20Prototype.pdf) in the repo root. Read it before changing gameplay rules.
- **Looser notes:** `_moe_brainstorming.txt` (git history / working tree — do not delete or commit a removal unless MOE asks).
- **Credentials / project ref:** gitignored `_first.txt`. Never commit secrets.

## Current game

Players spawn as a worm-alien at The Dump on a **160×112** Memphis map (Downtown, Midtown, South Memphis, the river and M-Bridge, Zoo, Pyramid, Krogers, airport/FedEx, and more). Stand near an object and **Become** it; **Pop Out** leaves the object parked and steps you aside. Forms live in [`creature-godot/scripts/forms/form_defs.gd`](creature-godot/scripts/forms/form_defs.gd) and include the Rusty Altima, Dodge Charger, Truck, MATA bus, shopping cart, trees, pothole, propane tank, BBQ grill and smoker, house, Pyramid, zoo tiger/bear, and human.

Money is physical and stealable: Stack → Bag → Vault, with per-form carry limits. A possessed BBQ smoker parked near houses prints a stack on a shared interval (18s, then 12s / 8s after lobby upgrades). Ramming an ATM bursts 3 bags and the ATM reseeds after **4 minutes**. You can claim a house, upgrade it to a Big House for **2 vaults**, store up to 4 (then 5–6 with personal upgrades) vaults, and rob another player's loaded Big House once per day.

Kills, combines, claims, and robberies are **client-local** (prototype). Player positions, forms, world objects, and money sync over Supabase. NPC traffic, pedestrians, and zoo animals are client-local. The admin player is **MOE**. Names are forced UPPERCASE, max 10 characters.

The shared **Power the Pyramid** loop is the longer goal: haul loot to The Pyramid, charge a shared **$1,000,000** Beacon across **8 stages**, pick a buff at each stage-up, and Blastoff. Design and numbers: [`docs/power-the-pyramid-design.md`](docs/power-the-pyramid-design.md). Live `build 2026-12-04b` keeps run 6 (no wipe) and fixes the 04a playtest bugs: vehicle Autopilot clearance (and pothole avoidance), non-lethal Autopilot scenery bumps, a reliable admin X + Escape / tap-outside close, Drop moved away from Become (confirm when carrying 2+), a 48-client-px hamburger, a hijack Become linger, and an offline fallback world seeded with city cash and parked cars. `build 2026-12-04a` added Downtown/Midtown parked cars, friendlier NPC hijacking, a gold-rim drop-off on every side of the Pyramid, an Unstuck menu button, more forgiving driving, and an admin Car crashes toggle (default ON). Per-stage speed and carry from `build 2026-12-03a` still apply: Stage 1 stays slow on foot so you rely on cars; Stage 2+ you outrun them, and your bag grows every stage. Full mechanics: [`docs/gameplay-features.md`](docs/gameplay-features.md). Build-by-build history (including the archived `_arc/` web client): [`docs/build-history.md`](docs/build-history.md).

## Docs map

| Topic | Doc |
|-------|-----|
| Gameplay, forms, money, houses, NPCs, map, announcements | [`docs/gameplay-features.md`](docs/gameplay-features.md) |
| Power the Pyramid incremental loop | [`docs/power-the-pyramid-design.md`](docs/power-the-pyramid-design.md) |
| Multiplayer sync, boot/session, polling, seeding | [`docs/architecture-networking.md`](docs/architecture-networking.md) |
| Schema, migrations, RLS, REST recipes, security | [`docs/supabase-backend.md`](docs/supabase-backend.md) |
| Compile check, export, Pages deploy, local/phone testing | [`docs/build-deploy-testing.md`](docs/build-deploy-testing.md) |
| Godot code map, HUD, input, meshes, engine/perf gotchas | [`docs/godot-client-internals.md`](docs/godot-client-internals.md) |
| Reusable Supabase multiplayer pattern | [`docs/supabase-multiplayer-guide.md`](docs/supabase-multiplayer-guide.md) |
| Original Godot port notes (historical) | [`creature-godot/docs/godot-porting-notes.md`](creature-godot/docs/godot-porting-notes.md) |
| Build-by-build history, archived `_arc/` client | [`docs/build-history.md`](docs/build-history.md) |

## Repository layout

```
Creature_game/
├── _agent_index.md                      # Start here (agents)
├── README.md                            # Current-state overview (this file)
├── Multiplayer Alien Shapeshifting Prototype.pdf
├── docs/                                # Topic docs + build history
├── supabase/                            # schema.sql + migrations
├── index.html, index.pck, index.wasm, … # Godot web export (GitHub Pages)
├── manifest.webmanifest                 # Live PWA manifest (repo root)
├── .nojekyll                            # Keep Pages from running Jekyll
├── _arc/                                # Archived Phase-1 2D web client
└── creature-godot/                      # Godot 4.7 project
    ├── project.godot
    ├── scenes/, scripts/, assets/
    ├── loading_splash2.jpg / .png       # Boot splash (jpg is the source)
    ├── web/custom_shell.html            # Export HTML shell — edit this, then re-export
    ├── export-web.ps1, export_presets.cfg
    ├── serve-web.py                     # http://localhost:8080 (serves repo root)
    └── serve-web-https.py               # https://<wifi-ip>:8443 (serves repo root)
```

**Gitignored:** `_first.txt`, `.env`, `config.js`, `*~RF*.TMP` (Google Drive FS temps), `creature-godot/.godot/`, `creature-godot/web-certs/`, `creature-godot/*.import`.

Web export artifacts belong **only at the repo root**. `creature-godot/web/` should contain `custom_shell.html` and nothing else.

## Run, export, test

Details and exact commands: [`docs/build-deploy-testing.md`](docs/build-deploy-testing.md).

- **Editor:** real binary is `C:\godot47\Godot_v4.7-stable_win64.exe` (console: `...\Godot_v4.7-stable_win64_console.exe`). Open `creature-godot/project.godot` and press F5. If an in-repo `Godot_v4.7/` folder appears, it is a Drive-FS stub — do not launch it.
- **Compile check:** headless boot of `creature-godot` (command in the build doc).
- **Ship:** bump `GameConfig.BUILD_ID` in `creature-godot/scripts/config.gd` **and** the `#build-stamp` string in `creature-godot/web/custom_shell.html`, then run `creature-godot/export-web.ps1`. Never hand-edit repo-root `index.html`. **Do not push to GitHub unless MOE explicitly asks** — pushing `main` deploys the live game.
- **Local / phone:** `python serve-web.py` (desktop localhost :8080) or `python serve-web-https.py` (LAN/phone :8443; accept the self-signed cert). Both serve the **repo root**. Ports 8080/8443 enable dev mode (no stale service-worker cache). The dev PC is `GamePc2`; phones should use the Wi-Fi IP (typically `192.168.1.26`), not the Ethernet address (`10.5.0.2`).
- After export, confirm `export_presets.cfg` still has `ensure_cross_origin_isolation_headers=false`, `variant/thread_support=false`, and `orientation=0`.

## Controls (Godot)

| Input | Action |
|-------|--------|
| Tap / click ground | Move (retargets immediately; mobile uses finger down) |
| Pinch / mouse wheel | Zoom |
| WASD / screen edge (desktop) | Pan camera |
| Top-left hamburger | Menu: Sign Out; **Admin** if your name is `MOE` |
| Top-right loudspeaker | Re-open the latest announcement |
| Action bar (contextual) | Become, Special, Pop Out, Pick Up, Drop, Steal, Eat, Upgrade / Take Vault / Rob |

Idle logout is 40 minutes. Admin tools (MOE only) include test-mode teleport, pain test, money tools, world-object reset, profile list/delete, and announcement broadcast.

## Security (prototype / friends-only)

The shipped web build includes the **publishable (anon) key only**. `_first.txt`, `.env`, and the Postgres password must stay gitignored. `creature-godot/web-certs/` is dev-only self-signed TLS.

Row-level policies for world objects, name-claim, admin profile delete, and announcements are **intentionally permissive** in this prototype. The Admin UI is hidden unless the player name is `MOE`, but the API is not server-gated to that name. Pattern-lock hashes are not real account security. Tighten this before any public ship — see [`docs/supabase-backend.md`](docs/supabase-backend.md).
