# Power the Pyramid — design spec

> Authoritative design for the first incremental loop on the existing Creature sandbox. Read this before implementing the feature. Current live mechanics stay in [`docs/gameplay-features.md`](gameplay-features.md). Networking patterns stay in [`docs/architecture-networking.md`](architecture-networking.md). This document does not change those rules except where it explicitly retunes a constant (ATM reseed, money floor/cap, HUD poll rate).
>
> Do not implement from memory: form IDs, tiles, and money types below are taken from the current Godot client and must be used exactly.

**Status:** implemented in the Godot client. The live feature still needs `supabase/migration-pyramid-runs.sql` run in the Supabase SQL Editor. Until that migration is applied, the client hides the Pyramid HUD and degrades gracefully.


## Current loop (December 2026 — $1,000,000 / 8 stages)

This section is the source of truth for the retune. Older 1,000-charge / 5-stage numbers below are historical.

**Target:** `$1,000,000`. HUD shows remaining charge as a comma-formatted countdown (`$1,000,000 left · Stage 1` → `$0`) plus a filling bar, a next-stage cue, and a `Bag: X/Y` (or `Vaults: X/Y`) pill.

**SQL:** `supabase/migration-million-dollar-pyramid.sql` raises `charge` / `charge_cap` CHECKs to 1,000,000, `stage` to 1–8, retargets cargo to Stage 5 and Overdrive to Stage 8, and adds `p_source = 'choose_buff'` (buffs stored on `player_upgrades`, keyed by player name). `deposit_by_player` jsonb already holds dollar amounts — no new column. Applying the migration does **not** reset charge or wipe `world_objects`.

**Stages (thresholds inclusive of the next cut):**

| Stage | Name | Charge range | Cash | Vault | Crate | Base carry | On-foot speed | Unlocks |
|---|---|---|---|---|---|---|---|---|
| 1 | Street Scavengers | $0–$5,000 | $250 | — | — | 3 cash | 1.0 tiles/s | Alien, Altima, cart, comedy forms |
| 2 | Pitmasters | $5,000–$20,000 | $600 | — | — | 5 cash | 5.2 tiles/s | Charger, BBQ Smoker + 3-buff popup |
| 3 | ATM Bandits | $20,000–$60,000 | $1,200 | — | — | 7 cash | 5.8 tiles/s | ATMs burst 4 cash stacks |
| 4 | Heavy Hauler | $60,000–$150,000 | $2,500 | $12,500 | — | 8 cash or 1 vault | 6.4 tiles/s | Random vault spawns, Truck (2 vaults) |
| 5 | Airport Express | $150,000–$300,000 | $4,000 | $25,000 | $35,000 | 10 cash or 2 vaults | 7.0 tiles/s | FedEx crates; Truck 3 vaults |
| 6 | MATA Takeover | $300,000–$525,000 | $7,500 | $45,000 | $65,000 | 11 cash or 2 vaults | 7.6 tiles/s | MATA Bus (4 vaults), zoo forms |
| 7 | Memphis Tycoons | $525,000–$775,000 | $12,000 | $75,000 | $100,000 | 12 cash or 3 vaults | 8.2 tiles/s | Bus 5 vaults |
| 8 | Mothership Overdrive | $775,000–$1,000,000 | $18,000 | $110,000 | $150,000 | 14 cash or 3 vaults | 8.8 tiles/s | Pyramid form, 2× Overdrive, Blastoff at $1,000,000 |

**Money:** Auto-pickup within `MONEY_PICKUP_RADIUS` (×1.5 with Magnet Hands). A manual Drop arms a 2.75s cooldown and requires stepping away before auto-recollect; a toast confirms the drop. No combining, no `money_bag` spawns (legacy bag rows count as cash). World cash floor ~72 / cap 90, ~6 per region including suburbs. Vault floor/cap starts at Stage 4 (10/16) and scales to 16/22 by Stage 7–8. Cash and vaults/crates do not mix in one bag. Smokers spit stage-scaled cash. Values are taken at deposit time from the current stage (Golden Touch can 2× a pickup).

**Death / respawn:** All carried loot drops around the death tile (no combine). After `0.9s + 3-2-1` (×0.6 with Road Runner), the player respawns on the nearest **roomy** non-road, non-blocked tile (neighbors also clear of solids), never back on top of the lethal object. ~2s post-respawn invulnerability (3s with Road Runner) plus a ~2s auto-pickup grace. Same rule for zoo deaths. Safe-house / Dump choice is gone.

**Houses:** Scenery only (plus a funny walking-house form). Four deterministic suburban styles (ranch, colonial, craftsman, modern) and yard props populate Bartlett, Cordova, Germantown, Collierville, East Memphis, and South Memphis. No claim, upgrade, vault storage, or robbery.

**Built-in stage power (every stage, not a buff pick):** Stage 1 on-foot speed stays 1.0 tiles/s so players rely on cars (Altima 3.0 / 4.05 on road, Karen 3.4 / 4.59, Truck 3.3 / 4.455, Charger 3.8 / 5.13). Stage 2 jumps to 5.2 tiles/s (as fast or faster than those standard cars, including Charger road cruise). Stages 3–8 add +0.6 tiles/s each, ending at 8.8 in Stage 8. Traversal forms (alien, human, vehicles, cart, grill, zoo) use this as a speed floor, so becoming a car never slows a Stage 2+ player. Memphis Hustle (+15%) and the Altima burst still stack on top. Comedy slow forms (tree, house, pothole, propane, smoker, pyramid) keep their own speed. Cash carry is 3 / 5 / 7 / 8 / 10 / 11 / 12 / 14 by stage (strictly increasing); Karen +1 and Deep Pockets +2 stack on top. The `Bag: X/Y` pill, Stats panel, stage-up toast, buff-pick modal, and Help overlay update immediately on stage-up and mid-run join.

**Buffs (Stages 2–8):** Each player picks 1 of 3 from a 10-buff pool (Deep Pockets, Magnet Hands, Memphis Hustle, Double Dip, Golden Touch, Heavy Lifter [Stage 4+], Pitmaster, Road Runner, Hot Streak, Turbo Drop). Choices persist in `pyramid_runs.player_upgrades` and reset on Start New Run.

**Start New Run:** `reset_pyramid_run()` then client `admin_reset_world_objects()` (wipe + reseed). Other clients restore retired scenery houses/trees when they see the new `run_number`. Stunts now pay ~10–15% of the current stage delta; `vault_heist` fires on the run's first vault deposit.

**Compat lighting:** Stage atmosphere is still color-only (fog / horizon). The Pyramid sky-beam and Stage 8 rings are unshaded alpha meshes — no extra OmniLights, no exposure bumps.


## Overview & design goals

Friends (1–4 players) share one Memphis and one run. The mothership parked at **The Pyramid** needs a full charge so it can leave Earth. Players scavenge, cook, steal, heist, and haul physical money to the Pyramid and deposit it into a single shared charge meter. When the meter hits **1000 / 1000**, the run ends in a **Blastoff** finale, a lobby-wide recap, and a fresh run.

Goals:

- A **60–90 minute** co-op arc. Solo leans toward 90 minutes; three or four players who haul efficiently lean toward 60. Goofing off, dying, and robbing each other are expected and should still fit the window.
- A **shared win**. Everyone sees the same stage, the same unlocks, and the same Blastoff. There is no personal prestige ladder this pass.
- **Friendly fire and pranks stay on.** Stealing, robbing, squishing, and exploding your friends remains legal and is rewarded by one-time comedy stunts, not punished.
- Build on the current **Godot 4.7 + Supabase REST-polling** stack. No Realtime, no new netcode style. Kills, combines, and claims stay client-local. Charge is the exception: it increments through an **atomic RPC** so two simultaneous deposits cannot overwrite each other.
- Keep the identity of the game. Money stays physical (`money_stack` / `money_bag` / `vault`). Generators stay contestable. Unlocking a form means you may **Become** an object that is often already sitting in the world.

The core verb is not “collect numbers.” It is **haul loot to Downtown and feed the Pyramid**.

## Existing constants this design hangs off

| Thing | Exact value in current code |
|-------|-----------------------------|
| Form IDs (`form_defs.gd`) | `alien`, `altima`, `magnolia_tree`, `pothole`, `propane_tank`, `bbq_grill`, `shopping_cart`, `mata_bus`, `bbq_smoker`, `dodge_charger_temp_tags`, `truck`, `tree`, `pyramid`, `house`, `memphis_tiger`, `memphis_bear`, `human` |
| Charger display name | “Dodge Charger With Temp Tags” (the form id stays `dodge_charger_temp_tags`) |
| Money types / tiers | `money_stack` (T1), `money_bag` (T2), `vault` (T3). Combine: two of a tier merge one tier up. |
| Smoker | `SMOKER_GEN_INTERVAL_SEC = 18.0`, only while possessed and parked within `SMOKER_NEAR_HOUSE_TILES = 3.0` of a house |
| ATM | A moving vehicle rams it → **3 bags**; `ATM_RESEED_DELAY_SEC = 86400.0` today (retuned below). One ATM is seeded in each of the **10** playable regions (river and Hernando de Soto Bridge excluded). |
| Prop reseed (unchanged) | `PROP_RESEED_DELAY_SEC = 30.0` |
| Big House (unchanged cost) | **2 vaults** to upgrade; **4** stored vaults at the base Big House |
| Pyramid tile | `MemphisLayout.PYRAMID_TILE = (27, 24)` (Downtown, pad `PYRAMID_PAD = (24, 21, 7, 7)`) |
| The Dump | `GameConfig.LANDFILL_CENTER = (23, 101)`, `LANDFILL_RECT = (20, 96, 9, 8)` |
| Airport / FedEx | `AIRPORT_RECT = (58, 82, 15, 10)`, `AIRPORT_TERMINAL = (61, 84)`, `FEDEX_HUB = (68, 84)`, `AIRPORT_RUNWAY = (59, 90, 13, 1)` |
| Memphis Zoo | `ZOO_RECT = (46, 20, 11, 9)` |
| Krogers | `KROGER_SITES = (44, 50), (85, 42), (122, 58)` |
| Poll | `GameConfig.POLL_OTHERS_SEC = 1.5` |
| Kill feed | transient `world_objects` row `type = "kill_event"`, message in `owner_name` (death lines in `FormDefs.DEATH_*`) |
| Other transients already used | `explosion`, `smoke_cloud`, `abduction` |

Carry limits today (for upgrade caps later): Alien 1 stack or 1 bag; Cart 4 stacks or 1 bag; Altima / Charger 3 stacks or 1 bag; Smoker 2 stacks or 1 bag; Truck 2 vaults (or 3 bags / 4 stacks, or one vault plus one bag or stack); Bus 4 vaults or 3 bags.

## Core loop

1. Spawn at The Dump. Scavenge loose stacks, shapeshift into whatever Stage 1 allows, and start hauling toward The Pyramid.
2. Park a `bbq_smoker` next to a claimed house and cook. Ram ATMs for bags. Combine upward when you can.
3. Carry loot to **The Pyramid** and press **Deposit**. Deposits add shared charge through `add_pyramid_charge`. Stage thresholds unlock forms, smoker tiers, Big Houses, and FedEx cargo.
4. Optionally spend vaults on **personal** upgrades at your claimed house (carry, pitmaster, extra vault slots). Spent vaults are consumed, not deposited.
5. Pull one-time comedy stunts. Each stunt is first-write-wins for the whole lobby.
6. At **1000 charge**, Blastoff plays, the lobby sees a recap, and any player can start a new run.

Money on the ground is worthless to the meter until it is deposited at the Pyramid. That haul — especially from the South Memphis airport up to Downtown — is the intended time sink.

## Charge values

| Object `type` | Charge on deposit | Notes |
|---------------|------------------:|-------|
| `money_stack` | **1** | Baseline. |
| `money_bag` | **3** | Better than two raw stacks (which combine into one bag). Encourages combining. |
| `vault` | **8** | Better than two bags (6). Encourages finishing a vault before the last haul. |
| `cargo_crate` | **5** | New world-object type, Stage 3+. Treated as a bag for carry rules. Cannot be combined. |

A player may deposit every depositable item they are carrying in **one** action. The client sums charge and sends a single RPC.

## 5-stage progression

`CHARGE_CAP = 1000`. `stage` is derived from charge (and is also stored on the run row so late joiners do not recompute mid-poll). Thresholds are inclusive: reaching the number enters that stage immediately, for every player, on the next poll (≤ 1.5s).

| Stage | Charge | % of cap | Name | What unlocks at the threshold |
|------:|-------:|---------:|------|-------------------------------|
| 1 | 0 | 0% | Scavengers at The Dump | Starting forms (see below). Smoker **Tier 1** already in the world at the current 18s interval. Loose money and the 10 ATMs exist, but ATM reseed is the retuned 4-minute timer from the start of every run. |
| 2 | **80** | 8% | Pitmasters | Shared smoker **Tier 2** becomes purchasable. Form `dodge_charger_temp_tags` may be worn. Personal upgrades (carry, pitmaster) become purchasable at a claimed house. |
| 3 | **200** | 20% | Heavy Haul | Form `truck` may be worn. **Upgrade House** (Big House, still 2 vaults) unlocks. **FedEx Cargo Drops** begin at `FEDEX_HUB`. Personal vault-slot upgrades unlock, but only after the house is already a Big House. |
| 4 | **450** | 45% | City Takeover | Form `mata_bus` may be worn. Forms `memphis_tiger` and `memphis_bear` may be worn (still only claimable in their zoo pens). Shared smoker **Tier 3** becomes purchasable. |
| 5 | **750** | 75% | Mothership Online | Form `pyramid` may be worn. **Overdrive** special becomes available while wearing it. |
| Blastoff | **1000** | 100% | Blastoff | Meter locks. Finale + recap. No further deposits or stunt charge. Blastoff is a `status`, not a sixth stage; `stage` stays **5**. |

### Form unlocks (exact IDs)

Objects can sit in the world before they are wearable. **Become** on a locked form shows a toast and does not start the 1s hold: `The mothership hasn't unlocked the {display name} yet (Stage {n}).`

| Stage available | Form IDs |
|-----------------|----------|
| 1 (start) | `alien`, `altima`, `shopping_cart`, `house`, `tree`, `magnolia_tree`, `pothole`, `propane_tank`, `bbq_grill`, `bbq_smoker`, `human` |
| 2 | `dodge_charger_temp_tags` |
| 3 | `truck` |
| 4 | `mata_bus`, `memphis_tiger`, `memphis_bear` |
| 5 | `pyramid` |

If a player is still wearing a now-locked form when a new run starts (or when a poll reports `stage` below that form’s requirement), the client **pops them out to `alien`** at their current tile and toasts `New run — you're an alien again.`

Comedy tools (pothole, propane, grill, eat-human) are Stage 1 on purpose. Power haulers and the Pyramid itself are the gated toys.

### Blastoff finale

When `add_pyramid_charge` first reaches `charge >= 1000` it sets `status = 'blastoff'`, `charge = 1000`, and `blastoff_at = now()`. Clients that see the transition:

1. Play a 8-second finale at `PYRAMID_TILE` (reuse the existing abduction beam + saucer FX, scaled up; camera pulls back the same way abduction already does).
2. Freeze Deposit and stunt rewards. Movement, pranks, and shapeshift otherwise keep working.
3. Open a **Run Recap** panel: run number, elapsed time (`blastoff_at - started_at`), charge breakdown (deposits vs stunts), per-player deposit totals, per-player deaths, which stunts landed and who landed them, smoker tier reached, and personal upgrades bought.
4. Show a **Start New Run** button. Any player may press it. The first press calls `reset_pyramid_run` (first-write-wins). Everyone else sees the new `run_number` / `started_at` on the next poll and snaps to the fresh state.

## Physical generators & retunes

### BBQ Smoker (shared tiers)

The existing “possessed + parked within 3 tiles of a house” rule does not change. Intervals apply to every `bbq_smoker` in the world once the shared tier is bought. Anyone can pay the cost at a smoker or at the Pyramid.

Purchase order is always **RPC first, then spend vaults**. If the RPC rejects (already at that tier, stage too low, or blastoff), no vaults are consumed. If it accepts, consume the vaults exactly as today’s Big House upgrade does. Vaults spent this way are **not** deposited.

| Tier | Interval | Unlock | Cost | Notes |
|-----:|---------:|--------|-----:|-------|
| 1 | **18s** (current `SMOKER_GEN_INTERVAL_SEC`) | Stage 1, already seeded | Free | Default at the start of every run. |
| 2 | **12s** | Stage 2 | **2 vaults** | Bought once per run. |
| 3 | **8s** | Stage 4 | **4 vaults** | Bought once per run. |

A personal Pitmaster rank (below) stacks **multiplicatively** on the shared interval, and only while that player possesses the smoker: effective interval = `shared_interval * (1 - 0.15 * pitmaster_rank)`. Cap rank 2 → 30% shorter. Tier 3 + rank 2 = **5.6s** per stack.

### ATM heists

`ATM_RESEED_DELAY_SEC` changes from **86400** to **240** (4 minutes). Payout stays **3 `money_bag`**. Reseed still uses a `reseed:<due_unix>` marker in `owner_name` and still relocates to a random open off-road tile in the same region (`GameConfig.reseed_tile_for_type("atm", …)`). The 10-ATM map is unchanged. Farming every ATM is not the intended path; hauling the bags to `(27, 24)` is.

### FedEx Cargo Drops (Stage 3+)

Once `stage >= 3` and `status = 'active'`:

- At most **3** idle `cargo_crate` rows may sit on the pad. If 3 are already idle, no spawn is requested.
- When `now >= cargo_next_unix` and idle crates are below 3, the client calls `add_pyramid_charge` with `p_source = 'cargo_spawn'`, `p_amount = 0`. The RPC is the spawn token: if `cargo_next_unix` is still due, it sets `cargo_next_unix = now + 90` and returns `{ "ok": true, "spawn": true }`; otherwise `{ "ok": true, "spawn": false }`. Only a `spawn: true` client POSTs one `world_objects` row: `type = 'cargo_crate'`, `state = 'idle'`, on a free tile within 3 tiles of `FEDEX_HUB (68, 84)`, off the runway and off roads.
- If a race still posts a 4th idle crate, that posting client deletes it (tombstone + `delete_world_object`).
- An idle crate that is not picked up within **4 minutes** is deleted so the pad cannot silt up across a long run.
- Carry: same as a `money_bag` (Cart / Altima / Charger / Smoker: 1 crate; Truck: up to 3 crates, or 1 crate with a single vault; Bus: cannot mix with vaults, up to 3 crates). Cannot combine with anything. Deposit at the Pyramid for **5** charge.
- Crates despawn on run reset.
- A new run or the first time the lobby enters Stage 3 sets `cargo_next_unix` to `now` so the first crate is due immediately.

## Shared vs personal progression

### Shared (one value for the whole run)

- `charge`, `stage`, `status`, `smoker_tier`, `stunts_done`, `cargo_next_unix`.
- Form unlocks (a function of `stage`).
- FedEx spawn window.
- Blastoff and run recap.
- These reset when `reset_pyramid_run` fires.

### Personal (stored on the run, keyed by `user_id`, reset on a new run)

Purchased at **your claimed safe house** (the existing `safe:NAME` house). If you have no claimed house, the upgrade buttons do not show. Same purchase order as smoker tiers: **RPC first, then consume vaults**. Costs come from vaults stored in that house and/or carried by you (same spend rules as today’s 2-vault Big House upgrade). Vaults spent this way are **not** deposited.

| Upgrade | Ranks | Effect per rank | Rank costs | Cap |
|---------|------:|-----------------|------------|-----|
| Carry | 0–2 | +1 stack slot on every form that already carries stacks. Rank 1 also lets `alien` carry **2 stacks** (still only 1 bag). Does **not** add vault slots to `truck` or `mata_bus`. | Rank 1: **1 vault**. Rank 2: **2 vaults**. | +2 stack slots. Cart 4→6, Altima/Charger 3→5, Smoker 2→4, Truck stacks 4→6, Alien 1→2 stacks. |
| Pitmaster | 0–2 | −15% possessed-smoker interval (see above). | Rank 1: **1 vault**. Rank 2: **2 vaults**. | 30% shorter. |
| Vault slots | 0–2 | +1 stored vault at your Big House. Requires the house to already be a Big House (Stage 3 + the existing 2-vault upgrade). | Rank 1: **2 vaults** (4→5 slots). Rank 2: **3 vaults** (5→6 slots). | **6** stored vaults. |

Personal upgrades never persist into the next run. Claimed houses **do** persist (the building stays yours); stored vaults are emptied on run reset (see Reset).

## Comedy stunt bonuses

Each stunt can succeed **once per run** for the whole lobby. The acting client calls `add_pyramid_charge` with the stunt key immediately after the existing local event fires. If the RPC returns `already_done`, the client toasts nothing extra. If it returns `applied`, every client that later polls the new `stunts_done` entry shows the lobby toast below (the actor also sees it locally).

Stunts never require the victim to agree. Friendly fire counts.

| Key | How it is earned (existing code path) | Bonus | Lobby toast |
|-----|---------------------------------------|------:|-------------|
| `first_atm` | `WorldMap.try_strike_atm` actually bursts an ATM | **10** | `{NAME} knocked over an ATM. Bags everywhere.` |
| `human_eaten` | `Creature.eat_nearest_human` succeeds (alien eats an NPC human) | **10** | `{NAME} ate a human. It wasn't from around here.` |
| `bus_squash` | A player wearing `mata_bus` kills a player (death reason `FormDefs.DEATH_BUS`) or an NPC human (`DEATH_HUMAN_VEHICLE` from a bus) | **15** | `MATA said move. {NAME} just fed the Pyramid.` |
| `pothole_win` | A player wearing `pothole` wrecks a player vehicle or an NPC vehicle (death reason `DEATH_POTHOLE`, or the existing NPC-traffic pothole wreck path) | **15** | `The pothole won. {NAME} sends along 15 charge.` |
| `house_robbed` | `Creature._rob_big_house` succeeds (existing once-per-day-per-house robbery) | **15** | `{NAME} robbed a Big House. The Pyramid does not judge.` |
| `self_detonate` | A player wearing `propane_tank` or `bbq_grill` uses Detonate and dies (`DEATH_SELF_DETONATE`) | **20** | `{NAME} detonated. On purpose. Respect.` |
| `zoo_lunch` | A player wearing `memphis_tiger` or `memphis_bear` kills a player or NPC human (`DEATH_TIGER`, `DEATH_BEAR`, or `DEATH_HUMAN_EATEN`) | **20** | `Nature is metal at the Memphis Zoo. Thanks, {NAME}.` |
| `abduction` | A player wearing `pyramid` lands the abduction special and it actually beams someone (existing `abduction` transient row / `DEATH_ABDUCTED`) | **25** | `{NAME} beamed someone up. The mothership is listening.` |

All eight together add **130** charge (13% of the cap). They are a bonus, not a required route. `bus_squash`, `zoo_lunch`, and `abduction` cannot happen before their forms unlock; the earlier stunts can.

If a stunt RPC would push the meter over 1000, charge is clamped to 1000 and Blastoff still triggers.

## Pyramid deposit & Overdrive

**Deposit:** when the local player is within **2.5 tiles** of the gold rim (any side), is not dead, and is carrying at least one `money_stack` / `money_bag` / `vault` / `cargo_crate`, the HUD shows **Deposit**. On press, carried depositable items are consumed (same tombstone + delete / update path as spending vaults on a Big House), then one RPC is sent with the summed charge and `p_source = 'deposit'`. If the RPC fails, the client restores the items (re-seed the same types at the player’s tile via `free_drop_tile`) and toasts `Deposit failed — loot dropped beside you.`

**As built (`build 2026-12-04a`):** the walkable drop-off is the **gold bottom rim on all four sides** of the Pyramid (`MemphisLayout.nearest_rim_point` / `is_on_deposit_rim`, walkable `PYRAMID_PAD` minus the blocked 3×3 core). The legacy `DEPOSIT_PAD_TILE (27, 27)` is just the south midpoint. Reach is measured to the nearest rim point (still 2.5 tiles). Autopilot and the haul arrow route to the nearest rim tile. Stepping onto the rim auto-deposits; a gold **ON THE RIM** banner remains as a manual control; the rim overlay pulses. If `pyramid_runs` is not deployed, RunManager keeps a local (solo) meter so deposits are never silently disabled. FedEx crates prefer `FEDEX_DROP_PAD (71, 84)`, just east of the hub footprint.

**Overdrive** (Stage 5, form `pyramid` only): a second special, label **Overdrive**, 20s duration, 90s cooldown (independent of the existing 45s abduction cooldown). While Overdrive is active for anyone in the lobby (`overdrive_until` timestamptz on the run row):

- Deposits from every player are worth **2×** (computed on the server inside the RPC).
- The wearer’s abduction cooldown is **15s** instead of 45s.

Activating Overdrive is itself an RPC (`add_pyramid_charge` with `p_amount = 0`, `p_source = 'overdrive'`). If Overdrive is already active, the call is a no-op. It does not add free charge.

**As built (`build 2026-12-01c` co-op HUD & finale):** the live city feed and Run scoreboard are derived from the existing `pyramid_runs` row (`deposit_by_player`, `started_at`, `stage`, `status`) — no new migration. The Beacon bar shows a next-milestone cue. The Pyramid beam, rings, and Stage 5 shockwaves escalate visually; sky/fog accents are color-only so Compatibility lighting stays calibrated. Blastoff is a celebratory flare + fireworks + recap (duration, MVP / top contributors, **Start New Run**), and a new run must clear every piece of that spectacle.

## Supabase schema & sync

New file (implementation pass, not this commit): `supabase/migration-pyramid-runs.sql`. Follow the voice of `migration-announcements.sql`: purpose comment, graceful-degradation contract, `create table if not exists`, enable RLS, `*_temp_*` policy names, prototype-temporary write policies.

The Godot client **probes** for `public.pyramid_runs` on first poll the same way it probes `world_objects` and `announcements`. If the table or RPCs are missing, it logs one notice and falls back to a local charge meter (HUD and deposits still work for the solo session) until the SQL is applied. The rest of the game keeps working either way.

### Table `public.pyramid_runs`

One reusable current row (boot inserts it if the table is empty). `reset_pyramid_run` does not delete the row; it increments `run_number` and zeroes the rest.

```sql
create table if not exists public.pyramid_runs (
  id uuid primary key default gen_random_uuid(),
  is_current boolean not null default true,
  run_number integer not null default 1,
  status text not null default 'active'
    check (status in ('active', 'blastoff')),
  charge integer not null default 0 check (charge >= 0 and charge <= 1000),
  charge_cap integer not null default 1000 check (charge_cap = 1000),
  stage integer not null default 1 check (stage between 1 and 5),
  smoker_tier integer not null default 1 check (smoker_tier between 1 and 3),
  stunts_done text[] not null default '{}',
  stunts_by jsonb not null default '{}'::jsonb,
  player_upgrades jsonb not null default '{}'::jsonb,
  deposit_total integer not null default 0,
  deposit_by_player jsonb not null default '{}'::jsonb,
  death_by_player jsonb not null default '{}'::jsonb,
  cargo_next_unix integer not null default 0,
  overdrive_until timestamptz,
  started_at timestamptz not null default now(),
  blastoff_at timestamptz,
  updated_at timestamptz not null default now()
);

create unique index if not exists pyramid_runs_one_current
  on public.pyramid_runs (is_current) where is_current;
```

`player_upgrades` shape: `{ "<user_id>": { "name": "MOE", "carry": 0, "pitmaster": 0, "vault_slots": 0 } }`. Ranks are integers in the ranges above.

`stunts_by` shape: `{ "first_atm": "MOE", ... }` (player display name, UPPERCASE).

### RLS (prototype, matches existing migrations)

```sql
alter table public.pyramid_runs enable row level security;

create policy "pyramid_runs_select" on public.pyramid_runs
  for select to authenticated using (true);

create policy "pyramid_runs_temp_insert" on public.pyramid_runs
  for insert to authenticated with check (true);

create policy "pyramid_runs_temp_update" on public.pyramid_runs
  for update to authenticated using (true) with check (true);
```

Direct inserts/updates are allowed so a missing RPC cannot brick a friends session, but **the Godot client must only write through the RPCs below**. Hardening later is: revoke direct writes, keep `SECURITY DEFINER` RPCs.

### RPC `add_pyramid_charge(p_amount integer, p_source text, p_actor_name text, p_stunt_key text default null) returns jsonb`

`SECURITY DEFINER`, `grant execute` to `authenticated`.

Behavior, in order, inside a single transaction, against the `is_current` row:

1. Lock the row (`select … for update`).
2. If `status = 'blastoff'` and `p_source` is not a no-charge admin path, return `{ "ok": false, "reason": "blastoff" }` without changing charge. Allowed during blastoff: nothing except `reset_pyramid_run` (a separate function). `cargo_spawn`, deposits, stunts, upgrades, overdrive, and death increments all reject once blastoff has started.
3. If `p_source = 'cargo_spawn'`: if `stage < 3` or `now < cargo_next_unix`, return `{ "ok": true, "spawn": false }`. Otherwise set `cargo_next_unix = extract(epoch from now())::int + 90` and return `{ "ok": true, "spawn": true }`.
4. If `p_stunt_key` is not null and already present in `stunts_done`, return `{ "ok": true, "already_done": true, "charge": <current>, "stage": <current> }` with no charge added.
5. If `p_source = 'overdrive'`: set `overdrive_until = now() + interval '20 seconds'` only if it is null or already in the past; return the row. Amount is ignored.
6. If `p_source` is `upgrade_carry`, `upgrade_pitmaster`, `upgrade_vault`, or `upgrade_smoker`: amount is 0. Apply the rank / `smoker_tier` change after checking the current stage and cap. Reject illegal ranks with `{ "ok": false, "reason": "locked" }`. If the requested smoker tier is already reached, reject with `{ "ok": false, "reason": "already" }` so the client does not spend vaults. Return the row.
7. If `p_source = 'death'`: increment `death_by_player[p_actor_name]`, set `updated_at`, add no charge, return the row.
8. Otherwise add charge. If `p_source = 'deposit'` and `overdrive_until` is in the future, multiply `p_amount` by 2 **on the server**. `applied =` that result. `new_charge = least(1000, charge + applied)`. Recompute `stage` from the thresholds: stage 1 when `charge < 80`, stage 2 when `80 <= charge < 200`, stage 3 when `200 <= charge < 450`, stage 4 when `450 <= charge < 750`, stage 5 when `charge >= 750`. If `p_stunt_key` is set, append it to `stunts_done` and `stunts_by`. If `p_source = 'deposit'`, add `applied` to `deposit_total` and `deposit_by_player[p_actor_name]`.
9. If `new_charge` reaches 1000 and `status` was `active`, set `status = 'blastoff'` and `blastoff_at = now()`.
10. Set `updated_at = now()` and return `{ "ok": true, "already_done": false, "applied": <applied>, "charge": <new>, "stage": <new>, "status": <new>, "blastoff": <bool>, "spawn": false, "stunts_done": [...], "smoker_tier": ..., "player_upgrades": ..., "overdrive_until": ... }`.

`p_source` values the client will send: `deposit`, `stunt`, `overdrive`, `upgrade_carry`, `upgrade_pitmaster`, `upgrade_vault`, `upgrade_smoker`, `death`, `cargo_spawn`. Stunt keys are the eight keys in the table above.

### RPC `reset_pyramid_run() returns jsonb`

`SECURITY DEFINER`, `grant execute` to `authenticated`. Locks the current row and sets:

- `run_number = run_number + 1`
- `status = 'active'`, `charge = 0`, `stage = 1`, `smoker_tier = 1`
- `stunts_done = '{}'`, `stunts_by = '{}'`, `player_upgrades = '{}'`
- `deposit_total = 0`, `deposit_by_player = '{}'`, `death_by_player = '{}'`
- `cargo_next_unix = 0`, `overdrive_until = null`
- `started_at = now()`, `blastoff_at = null`, `updated_at = now()`

Returns the new row. UI: offered after Blastoff to every player, and in the **MOE** admin panel as “Reset Pyramid Run” even mid-run.

On the client, after a successful reset (detected by a bumped `run_number` on poll, or as the caller):

- Pop locked forms back to `alien`.
- Delete all idle `cargo_crate` rows.
- Empty vault storage on every Big House (`vaults:N` segment → `vaults:0`; window glow clears through existing helpers in `world_object.gd`). Claimed houses remain claimed. Big House upgrades remain.
- Leave loose money in the world; the money-floor top-up (with the new cap) will refill short regions. Do not wipe the whole `world_objects` table (the existing admin “reset ALL world objects” remains the nuclear option).

### How `network_service.gd` polls it

Piggyback on the existing 1.5s `_poll_remote_creatures` path, after `_poll_world_objects` (so crate spawn/deletion can reuse the fresh object list):

1. `GET /rest/v1/pyramid_runs?select=*&is_current=eq.true&limit=1`
2. If the table is missing, disable the feature (same `_looks_like_missing_table` helper).
3. If zero rows, `POST` one default row once (guard with a local `_pyramid_seed_attempted` flag, jittered recheck, same anti-double-seed pattern as slice top-up).
4. Hand the row to `RunManager.apply_server_row(row)`.
5. RunManager decides crate spawn (via the `cargo_spawn` RPC), form pop-out, recap, and toasts.

Writes go through `POST /rest/v1/rpc/add_pyramid_charge` and `…/rpc/reset_pyramid_run` with a JSON body, using the existing `_rest_request` / CreatureNet path, including the 401 retry.

## Godot module boundaries

New scripts, no god-object growth if it can be avoided:

| File | Role |
|------|------|
| `creature-godot/scripts/run/run_defs.gd` | `class_name RunDefs`. Charge values, `CHARGE_CAP`, stage thresholds, form-id → required stage map, stunt table (key, bonus, toast template), smoker intervals and upgrade costs, personal upgrade costs and caps, deposit radius, crate cadence/caps/value, ATM reseed 240s as the design constant the config change must match, Overdrive duration/cooldown/multiplier. Pure data and helpers: `charge_for_type(type_key)`, `stage_for_charge(charge)`, `form_unlock_stage(form_key)`, `stunt_def(key)`. |
| `creature-godot/scripts/run/run_manager.gd` | Autoload `RunManager` (register in `project.godot` next to `GameState` / `NetworkService`). Holds the current run snapshot, exposes getters (`charge`, `stage`, `is_form_unlocked`, `effective_smoker_interval(player)`, `stack_bonus(player)`), fires signals (`charge_changed`, `stage_changed`, `stunt_landed`, `blastoff_started`, `run_reset`). Calls the RPCs. Applies server rows. Owns crate-spawn timing. Records deaths by calling the RPC with `p_source = 'death'` when the **local player dies**. |
| `creature-godot/scripts/ui/pyramid_hud.gd` + `scenes/ui/pyramid_hud.tscn` | Shared charge bar, stage name, “next unlock at X”, Overdrive indicator, Blastoff recap panel, Start New Run button. Since build 2026-12-04c, reloading into a run already in Blastoff shows the recap without replaying the finale FX. The recap/refresh path is recursion-guarded. Built to the 720-wide HUD scale and registered in `sc2_hud.consumes_pointer_at()`. |

### Exact, minimal touchpoints in existing files

**`creature.gd`**

- After a successful shapeshift scan, refuse `begin_shapeshift` when `not RunManager.is_form_unlocked(form_key)` and show the locked toast.
- On run reset / stage-incompatible form, pop out to `alien` as specified.
- Deposit action: `can_deposit_now()`, `deposit_label()`, `deposit_carried()` next to the existing pickup/drop helpers, using `RunDefs.charge_for_type` and `RunManager.request_deposit(amount, consumed_ids)`.
- Stunt hooks at the existing success sites only: the `try_strike_atm` caller after a real burst, `eat_nearest_human` after a real eat, player-death resolution when the local wearer caused `DEATH_BUS` / `DEATH_POTHOLE` / `DEATH_SELF_DETONATE` / `DEATH_TIGER` / `DEATH_BEAR` / `DEATH_HUMAN_EATEN` / `DEATH_HUMAN_VEHICLE` (bus), `_rob_big_house` after success, and the abduction special after it actually posts an `abduction` row. Each hook is one `RunManager.request_stunt(key)` call.
- When the **local player dies** (any reason), also call `RunManager.record_death()` once (`p_source = 'death'`) for the recap counter.
- Pass `RunManager.stack_bonus(self)` into `FormDefs.carry_check`.
- Use `RunManager.effective_smoker_interval(self)` in `_update_smoker_economy` instead of the raw 18s constant when the feature is live.
- Overdrive button path calls `RunManager.request_overdrive()` then uses `RunManager.abduction_cooldown()` (15s vs 45s).

**`form_defs.gd`**

- Add an optional `stack_bonus: int = 0` argument to `carry_check`. When `new_tier == TIER_STACK`, allowed stack counts increase by that bonus for forms that already accept stacks. No stage logic and no Pyramid knowledge in this file.

**`sc2_hud.gd`**

- Instance `pyramid_hud.tscn` into the HUD and hook RunManager signals.
- Add a Deposit button to `$ActionBar`, shown from `_update_money_buttons` (now throttled). Register it in `consumes_pointer_at()`.
- House upgrade buttons for the three personal ranks, visible only at your claimed house when the stage allows, labels and costs from `RunDefs`.
- Shared smoker Tier 2/3 purchase affordance on the Pyramid / smoker context action, costs from `RunDefs`.
- Throttle `_update_money_buttons` / `house_action()` to **5 Hz** (every 0.2s), not every frame.

**`network_service.gd`**

- Probe, poll, seed-if-empty, and RPC wrappers only: `fetch_pyramid_run()`, `rpc_add_pyramid_charge(...)`, `rpc_reset_pyramid_run()`. No stage arithmetic here. Hook the poll into `_poll_remote_creatures` as specified.

**`config.gd`**

- `ATM_RESEED_DELAY_SEC := 240.0` (the one-line ATM retune; `reseed_delay_for_type` already reads this constant).
- New money cap constants listed in the next section, next to the existing floor constants.

## Targeted bugfixes & performance (ship in the same implementation pass)

### Money floor overshoot + hard cap

Today `_maybe_topup_money_stacks` in `network_service.gd` first appends regional stacks to hit `MONEY_PER_REGION_FLOOR = 2`, then appends global stacks to hit `MONEY_STACK_FLOOR = 36` using the **pre-regional** count, so one pass can exceed 36. Two clients can also both seed. There is no world cap.

Fix, exactly:

1. After building the regional payload, compute `projected = current_idle_stacks + regional_payload.size()` and only add global stacks for `max(0, MONEY_STACK_FLOOR - projected)`.
2. Keep the jittered re-fetch before seeding.
3. Add hard caps on **idle, uncarried, unstored** money, also in `GameConfig`:
   - `MONEY_STACK_WORLD_CAP = 48`
   - `MONEY_BAG_WORLD_CAP = 16`
   - `MONEY_VAULT_WORLD_CAP = 8` (vaults stored in a Big House do not count)
4. Top-up may never push idle stacks above the cap. Fill toward the floor, but **never above the cap**. If the world is already over cap, do not delete other players’ loot; just skip top-up.
5. Combining, smoker output, ATM bursts, and FedEx crates may still temporarily exceed caps (do not void a heist). Top-up is the only system that is cap-gated. Crate idle count is separately capped at 3.

### HUD `house_action()` throttle

In `sc2_hud.gd::_process`, accumulate delta and only call `_update_money_buttons` (which calls `c.house_action()`) when at least **0.2s** has elapsed (5 Hz). Region-label updates may stay in the same 5 Hz tick. This matches the 10 Hz occlusion and 1 Hz deposit-scan pattern already documented in `docs/godot-client-internals.md`.

## Testing & verification plan

Do this before any GitHub Pages deploy. Pushing `main` is still reserved for an explicit ask.

1. **SQL:** run `supabase/migration-pyramid-runs.sql` in the Supabase SQL editor on the existing project. Confirm the table and both RPCs exist (`select * from public.pyramid_runs`; a dry `add_pyramid_charge` call with amount 0).
2. **Headless compile:** the command in `docs/build-deploy-testing.md` after every GDScript change.
3. **Solo Godot editor (F5):**
   - HUD shows 0/1000, Stage 1. Become on a parked `truck` or `mata_bus` or the Pyramid is refused with the locked toast.
   - Deposit 1 stack at `(27, 24)` → charge 1. Combine two stacks, deposit the bag → charge +3.
   - Park a smoker by a house; interval is 18s. After reaching Stage 2 (deposit enough, or a temporary MOE admin “grant charge” control for this test), buy Tier 2 for 2 vaults; interval becomes 12s. Pitmaster rank 1 makes it 10.2s for you only.
   - ATM: bust one, confirm 3 bags, confirm it is still dark 3 minutes later and back by 4 minutes (a short MOE admin “force ATM reseed due” control is allowed for this test so we do not sit for 4 minutes).
   - Stage 3: a crate appears near `(68, 84)` within 90s, hauls as a bag, deposits for 5. A fourth idle crate does not spawn.
   - Stage 5: Become the Pyramid, Overdrive doubles the next deposit, abduction CD is 15s during the 20s window.
   - Hit 1000 → finale + recap. Start New Run → charge 0, Stage 1, locked forms pop off, crates gone, house vaults empty, claimed house still claimed, personal ranks at 0.
   - Confirm loose stacks are not topped up past 48.
   - Confirm the house/Deposit buttons still work while tapping the bar does not also move the creature (`consumes_pointer_at`).
4. **Local web export:** `export-web.ps1` then `python serve-web.py`. One browser tab: deposit, stage toast, refresh the tab mid-run and see the same charge (session restore).
5. **Two-tab concurrent test** (editor F5 + `http://localhost:8080`, or two browsers):
   - Both players deposit a bag in the same second → charge goes up by 6, never by 3 (RPC atomicity).
   - Both trigger `first_atm` on two different ATMs in the same second → exactly one stunt lands, both tabs show the same toast and one +10, not +20.
   - Player A buys smoker Tier 2; player B’s next smoker tick uses 12s.
   - Player A reaches Stage 3; player B can Become a `truck` without refreshing.
   - Player A starts Blastoff; player B sees the recap. Player B hits Start New Run; player A snaps to run_number+1 without a reload.
6. Only after the above is green, bump `BUILD_ID` / `#build-stamp`, export, and wait for an explicit ask before pushing `main`.

## Pacing model (why these numbers)

Charge cap 1000, values 1 / 3 / 8 / 5, and the stage cuts at 80 / 200 / 450 / 750 are tuned for a sloppy two-player session:

- Minutes 0–15 (Stage 1, 18s smoker, walking or an `altima` haul): about 4 deposited charge/min → ~60, crossing Stage 2 around minute 20.
- Minutes 20–40 (Tier 2 smoker, Charger, personal carry): about 8/min → Stage 3 near minute 35–40.
- Minutes 40–60 (Truck + FedEx crates + ATMs, still 12s smokers): about 11 deposited charge/min → Stage 4 near minute 60.
- Minutes 60–80 (Tier 3, bus, late stunts): about 14/min → Stage 5 then Blastoff near minute 75–85.

Solo loses parallel smokers and parallel hauls and lands nearer 90 minutes. Three or four players who stay on task land nearer 60. Vaults spent on upgrades and loot lost to pranks are the intended slack. All eight stunts are at most 130 bonus charge and are not required.

## Out of scope this pass

- Offline / idle generation while no client is in the session (a parked smoker only cooks when a player is possessing it, as today).
- Server-authoritative kills, combines, or claims.
- Passkeys, tightening RLS beyond the prototype posture, or public matchmaking.
- New maps, new money tiers, or a second meta-currency.
- Changing the charger form id (`dodge_charger_temp_tags`). That rename can be a later cleanup with a data migration.
- Splitting `creature.gd` / `world_map.gd` / `network_service.gd` beyond the touchpoints above.
