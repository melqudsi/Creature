# Build, export, deploy & testing

> Read this when you need to **compile-check, export the web build, ship to GitHub Pages, or test locally / on a phone**. This is the doc for the end-of-task "ship" routine.

## Environment (dev PC)

- Real Godot editor: `C:\godot47\Godot_v4.7-stable_win64.exe` (console build for CLI: `C:\godot47\Godot_v4.7-stable_win64_console.exe`). If an in-repo `Godot_v4.7/` folder appears, it is an unmaterialized Google Drive FS stub — do not launch it.
- Workspace lives on **Google Drive virtual filesystem**; git can throw phantom "File exists" errors on checkout/merge — retry, or move refs without touching the tree (`git branch -f main <sha>` + push). Exporting large wasm/pck files here also leaves `*~RF*.TMP` leftovers (gitignored) — delete them if they pile up; do not commit them.
- Hostname `GamePc2`; Wi-Fi typically `192.168.1.26`, Ethernet `10.5.0.2`. Phones must use the **Wi-Fi IP**.

## Compile check (do this after code changes)

```powershell
& "C:\godot47\Godot_v4.7-stable_win64_console.exe" --headless --path "F:\GdriveFS\My Drive\_DEV\Game\Creature_game\creature-godot" --quit-after 3
```

A clean boot (no script errors printed) = all scripts compile. Note: `--check-only` on individual scripts false-positives on autoload references (`GameState` etc.) — use the headless boot instead.

**Street-hygiene audit** (run after any change to roads, landmarks, scatter, seeds or yard dressing):

```powershell
& "C:\godot47\Godot_v4.7-stable_win64_console.exe" --headless --path "F:\GdriveFS\My Drive\_DEV\Game\Creature_game\creature-godot" -s res://scripts/debug/layout_audit.gd
```

It must print `[audit] PASS` and exit 0. Each `FAIL` line names the object, the tile and the reason (road, plaza, water, solid tile, crowded parallel roads, or a park).

## Playtest rule (portrait first)

The game is **mainly intended to be played in mobile vertical / portrait**. When you playtest (editor or exported web):

1. **Always start in portrait.** Use a `390×844` (or `412×915`) window and `--rendering-method gl_compatibility` so the pass matches iPhone / WebGL2.
2. Exercise the real HUD states in that portrait view: Stage 1 play, menu dropdown, help, scoreboard, carrying loot (edge arrow + bottom actions), Stage 5 / Overdrive, and the Blastoff recap.
3. **Landscape is optional** (`1280×720` is a good sanity check) — confirm the top header and Beacon cluster still look balanced, but do not treat landscape as the primary layout.

A common gotcha: `project.godot` uses `canvas_items` + `aspect=expand` with a 720-short-side design viewport, so `Control.size.x` may still be ≥ 720 in a tall phone window. Detect portrait by **aspect** (`height > width * 1.15`), not width alone.

## Ship checklist (every shipped build)

1. **Bump `GameConfig.BUILD_ID`** in `creature-godot/scripts/config.gd` AND the matching `#build-stamp` string in `creature-godot/web/custom_shell.html` (format: `build YYYY-MM-DDx`).
2. Export: `powershell -ExecutionPolicy Bypass -File creature-godot/export-web.ps1` (imports, exports Web preset to repo-root `../index.html`, converts/copies the splash). Requires `creature-godot/loading_splash2.jpg`.
3. Verify the exported `index.html` contains the new build stamp.
4. Update the current build id in `README.md`, add a short entry to `docs/build-history.md`, and refresh any other topic docs that changed. Commit the changed root export files + sources. **Push only when the user asks** — Pages redeploys `main` root automatically in ~1–2 min.
5. Verify live: build stamp shows bottom-right on the spawn screen.

## Export settings that must not drift

Godot can silently reserialize `export_presets.cfg` / `project.godot` on export — check the git diff afterwards:

| Setting | Value | Why |
|---------|-------|-----|
| Export path | `../index.html` (repo root) | GitHub Pages serves `main` root |
| Custom HTML shell | `res://web/custom_shell.html` | PWA/CreatureNet/dev-mode survive export |
| `ensure_cross_origin_isolation_headers` | **false** | Supabase fetch from wasm fails otherwise |
| `variant/thread_support` | **false** | Pages can't send COOP/COEP; threaded builds fail live with "SharedArrayBuffer missing" (works locally — production-only bug!) |
| PWA orientation | `0` (any) | Portrait + landscape without flashing |


`.nojekyll` at repo root must stay. **Never hand-edit repo-root `index.html`** — edit `custom_shell.html` and re-export (re-export after ANY shell edit).

## Export outputs and splash

- The Web preset exports to the **repo root** (`../index.html`, plus `index.pck`, `index.wasm`, worklets, icons, `index.service.worker.js`). `serve-web.py` and `serve-web-https.py` serve that root, not `creature-godot/web/`.
- `creature-godot/web/` is only the custom HTML shell: **keep `custom_shell.html` and nothing else.** Do not copy or leave export artifacts (`index.wasm`, `index.pck`, `index.html`, …) in that folder — a stale copy there has been mistaken for the live build before.
- The live PWA manifest is repo-root `manifest.webmanifest` (linked from the exported shell). It is not sourced from `creature-godot/web/`.
- Boot splash source is `creature-godot/loading_splash2.jpg`. `export-web.ps1` converts it to `loading_splash2.png` for Godot (`project.godot` `boot_splash/image`) and copies the JPEG to repo-root `index.png` for a smaller deploy. Older `loading_splash.png` / `loading_splash1.png` files were unused duplicates and have been removed — do not reintroduce them.

## Local / phone testing

Godot wasm requires HTTPS off localhost:

```powershell
cd creature-godot
python serve-web.py         # http://localhost:8080  (desktop only)
python serve-web-https.py   # https://<wifi-ip>:8443 (phone; accept self-signed cert; use 192.168.x, not Ethernet)
```

Ports 8443/8080 auto-enable **dev mode** in the shell (unregisters service workers, clears cached wasm/pck) so re-export → refresh is enough. `?dev=1` forces dev mode on any host; `?dev=0` forces service workers on (to test PWA caching). Installed PWA: fully close and reopen after re-export.

Multiplayer testing: run two sessions (editor F5 + browser, or two phones). Admin → Logs shows fetched row counts and remote-sync counts.

## Build stamp + PWA cache-busting

- `BUILD_ID` is the user-visible freshness check (bottom-right).
- `custom_shell.html` runs `setupServiceWorkerAutoUpdate()` (update check + skipWaiting + one-time reload) to defeat Godot's cache-first service worker. Returning visitors from very old builds may need one hard refresh.
- Don't grep `index.pck` for strings to judge freshness — GDScript exports as `.gdc` bytecode. Use `CACHE_VERSION` in `index.service.worker.js` + timestamps.

## Run in editor

Open `creature-godot/project.godot` → F5. Move + relaunch to verify position persistence; open a second session to see remote players.
