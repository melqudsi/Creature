class_name RunDefs
extends RefCounted
## Pure data for Power the Pyramid. No I/O, no autoload state.
## See docs/power-the-pyramid-design.md.

const CHARGE_CAP := 1000
const DEPOSIT_REACH_TILES := 2.5
## Walkable plaza tile just south of the Pyramid (outside the 3x3 collider
## and past the 5.6-wide visual base). Distance checks use this tile, not
## PYRAMID_TILE, so the player can stand on a clear pad.
const ATM_RESEED_DELAY_SEC := 240.0

const CHARGE_STACK := 1
const CHARGE_BAG := 3
const CHARGE_VAULT := 8
const CHARGE_CRATE := 5

const TYPE_CARGO_CRATE := "cargo_crate"

const STAGE_THRESHOLDS := [0, 80, 200, 450, 750]
const STAGE_NAMES := {
	1: "Scavengers at The Dump",
	2: "Pitmasters",
	3: "Heavy Haul",
	4: "City Takeover",
	5: "Mothership Online",
}

## Exact form IDs from form_defs.gd. Comedy tools are Stage 1 on purpose.
const FORM_UNLOCK_STAGE := {
	"alien": 1,
	"altima": 1,
	"shopping_cart": 1,
	"house": 1,
	"tree": 1,
	"magnolia_tree": 1,
	"pothole": 1,
	"propane_tank": 1,
	"bbq_grill": 1,
	"bbq_smoker": 1,
	"human": 1,
	"dodge_charger_temp_tags": 2,
	"truck": 3,
	"mata_bus": 4,
	"memphis_tiger": 4,
	"memphis_bear": 4,
	"pyramid": 5,
}

const SMOKER_INTERVAL := {1: 18.0, 2: 12.0, 3: 8.0}
const SMOKER_UPGRADE_COST := {2: 2, 3: 4}
const PITMASTER_REDUCTION := 0.15

const CARGO_INTERVAL_SEC := 90.0
const CARGO_MAX_IDLE := 3
const CARGO_EXPIRE_SEC := 240.0
const CARGO_SPAWN_RADIUS := 3.0

const OVERDRIVE_DURATION_SEC := 20.0
const OVERDRIVE_COOLDOWN_SEC := 90.0
const OVERDRIVE_ABDUCT_CD := 15.0
const OVERDRIVE_DEPOSIT_MULT := 2
const ABDUCT_COOLDOWN_SEC := 45.0

const STUNT_DEFS := {
	"first_atm": {"bonus": 10, "toast": "{NAME} knocked over an ATM. Bags everywhere."},
	"human_eaten": {"bonus": 10, "toast": "{NAME} ate a human. It wasn't from around here."},
	"bus_squash": {"bonus": 15, "toast": "MATA said move. {NAME} just fed the Pyramid."},
	"pothole_win": {"bonus": 15, "toast": "The pothole won. {NAME} sends along 15 charge."},
	"house_robbed": {"bonus": 15, "toast": "{NAME} robbed a Big House. The Pyramid does not judge."},
	"self_detonate": {"bonus": 20, "toast": "{NAME} detonated. On purpose. Respect."},
	"zoo_lunch": {"bonus": 20, "toast": "Nature is metal at the Memphis Zoo. Thanks, {NAME}."},
	"abduction": {"bonus": 25, "toast": "{NAME} beamed someone up. The mothership is listening."},
}

const UPGRADE_CARRY := [
	{"rank": 1, "cost": 1, "stack_bonus": 1, "label": "Carry +1 Stack (1 vault)"},
	{"rank": 2, "cost": 2, "stack_bonus": 2, "label": "Carry +2 Stacks (2 vaults)"},
]
const UPGRADE_PITMASTER := [
	{"rank": 1, "cost": 1, "label": "Pitmaster I (1 vault)"},
	{"rank": 2, "cost": 2, "label": "Pitmaster II (2 vaults)"},
]
const UPGRADE_VAULT := [
	{"rank": 1, "cost": 2, "slots": 5, "label": "Bigger Vault (5 slots, 2 vaults)"},
	{"rank": 2, "cost": 3, "slots": 6, "label": "Biggest Vault (6 slots, 3 vaults)"},
]
const DEFAULT_VAULT_SLOTS := 4
const MAX_VAULT_SLOTS := 6


static func deposit_pad_tile() -> Vector2i:
	return MemphisLayout.DEPOSIT_PAD_TILE


static func stage_for_charge(charge: int) -> int:
	if charge < 80:
		return 1
	if charge < 200:
		return 2
	if charge < 450:
		return 3
	if charge < 750:
		return 4
	return 5


static func stage_name(stage: int) -> String:
	return str(STAGE_NAMES.get(stage, STAGE_NAMES[1]))


static func next_threshold(charge: int) -> int:
	for t in STAGE_THRESHOLDS:
		if charge < int(t):
			return int(t)
	return CHARGE_CAP


static func charge_for_type(type_key: String) -> int:
	match type_key:
		"money_stack":
			return CHARGE_STACK
		"money_bag":
			return CHARGE_BAG
		"vault":
			return CHARGE_VAULT
		TYPE_CARGO_CRATE:
			return CHARGE_CRATE
		_:
			return 0


static func form_unlock_stage(form_key: String) -> int:
	if FORM_UNLOCK_STAGE.has(form_key):
		return int(FORM_UNLOCK_STAGE[form_key])
	return 1


static func stunt_def(key: String) -> Dictionary:
	var d = STUNT_DEFS.get(key, {})
	return d if typeof(d) == TYPE_DICTIONARY else {}


static func stunt_bonus(key: String) -> int:
	return int(stunt_def(key).get("bonus", 0))


static func stunt_toast(key: String, actor: String) -> String:
	var line := MemphisLines.stunt(key, actor)
	if not line.is_empty():
		return line
	return str(stunt_def(key).get("toast", "")).replace("{NAME}", actor)


static func all_stunt_keys() -> Array:
	return STUNT_DEFS.keys()


static func smoker_interval(tier: int) -> float:
	return float(SMOKER_INTERVAL.get(clampi(tier, 1, 3), 18.0))


static func smoker_upgrade_cost(next_tier: int) -> int:
	return int(SMOKER_UPGRADE_COST.get(next_tier, 0))


static func form_lock_toast(form_key: String) -> String:
	var need := form_unlock_stage(form_key)
	return MemphisLines.form_locked(form_key, need)


static func carry_upgrade_cost(next_rank: int) -> int:
	for row in UPGRADE_CARRY:
		if int(row["rank"]) == next_rank:
			return int(row["cost"])
	return 0


static func pitmaster_upgrade_cost(next_rank: int) -> int:
	for row in UPGRADE_PITMASTER:
		if int(row["rank"]) == next_rank:
			return int(row["cost"])
	return 0


static func vault_upgrade_cost(next_rank: int) -> int:
	for row in UPGRADE_VAULT:
		if int(row["rank"]) == next_rank:
			return int(row["cost"])
	return 0


static func vault_slots_for_rank(rank: int) -> int:
	return clampi(DEFAULT_VAULT_SLOTS + rank, DEFAULT_VAULT_SLOTS, MAX_VAULT_SLOTS)
