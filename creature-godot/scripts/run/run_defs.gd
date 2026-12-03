class_name RunDefs
extends RefCounted
## Pure data for Power the Pyramid — $1,000,000 / 8-stage incremental retune.
## No I/O, no autoload state. See docs/power-the-pyramid-design.md.

const CHARGE_CAP := 1_000_000
const DEPOSIT_REACH_TILES := 2.5
const ATM_RESEED_DELAY_SEC := 240.0
const ATM_BURST_STACKS := 4

const TYPE_CARGO_CRATE := "cargo_crate"

## Inclusive thresholds: reaching the number enters that stage immediately.
const STAGE_THRESHOLDS := [0, 5000, 20000, 60000, 150000, 300000, 525000, 775000]
const STAGE_NAMES := {
	1: "Street Scavengers",
	2: "Pitmasters",
	3: "ATM Bandits",
	4: "Heavy Hauler",
	5: "Airport Express",
	6: "MATA Takeover",
	7: "Memphis Tycoons",
	8: "Mothership Overdrive",
}

## Stage-scaled deposit values (cash / vault / crate).
const CASH_VALUE := {1: 250, 2: 600, 3: 1200, 4: 2500, 5: 4000, 6: 7500, 7: 12000, 8: 18000}
const VAULT_VALUE := {1: 0, 2: 0, 3: 0, 4: 12500, 5: 25000, 6: 45000, 7: 75000, 8: 110000}
const CRATE_VALUE := {1: 0, 2: 0, 3: 0, 4: 0, 5: 35000, 6: 65000, 7: 100000, 8: 150000}

## Base cash carry by stage (strictly increasing). Deep Pockets adds +2; Karen adds +1.
const CASH_CARRY := {1: 3, 2: 5, 3: 7, 4: 8, 5: 10, 6: 11, 7: 12, 8: 14}
## Base vault carry by stage (0 until Stage 4). Heavy Lifter adds +1.
## Truck/Bus can raise this further — see vault_carry_cap().
const VAULT_CARRY := {1: 0, 2: 0, 3: 0, 4: 1, 5: 2, 6: 2, 7: 3, 8: 3}
const TRUCK_VAULT_CARRY := {1: 0, 2: 0, 3: 0, 4: 2, 5: 3, 6: 3, 7: 3, 8: 3}
const BUS_VAULT_CARRY := {1: 0, 2: 0, 3: 0, 4: 0, 5: 0, 6: 4, 7: 5, 8: 5}

const VAULT_UNLOCK_STAGE := 4
const CRATE_UNLOCK_STAGE := 5
const OVERDRIVE_UNLOCK_STAGE := 8

const FORM_UNLOCK_STAGE := {
	"alien": 1,
	"altima": 1,
	"karen": 1,
	"shopping_cart": 1,
	"house": 1,
	"tree": 1,
	"magnolia_tree": 1,
	"pothole": 1,
	"propane_tank": 1,
	"bbq_grill": 1,
	"human": 1,
	"bbq_smoker": 2,
	"dodge_charger_temp_tags": 2,
	"truck": 4,
	"mata_bus": 6,
	"memphis_tiger": 6,
	"memphis_bear": 6,
	"pyramid": 8,
}

const SMOKER_INTERVAL := {1: 18.0, 2: 12.0, 3: 8.0}
const SMOKER_UPGRADE_COST := {2: 2, 3: 4}
const PITMASTER_REDUCTION := 0.15
const BUFF_PITMASTER_REDUCTION := 0.30

const CARGO_INTERVAL_SEC := 90.0
const CARGO_MAX_IDLE := 3
const CARGO_EXPIRE_SEC := 240.0
const CARGO_SPAWN_RADIUS := 3.0

const OVERDRIVE_DURATION_SEC := 20.0
const OVERDRIVE_COOLDOWN_SEC := 90.0
const OVERDRIVE_ABDUCT_CD := 15.0
const OVERDRIVE_DEPOSIT_MULT := 2
const ABDUCT_COOLDOWN_SEC := 45.0

## Stunt fraction of the current stage's dollar-delta (first vault deposited = vault_heist).
const STUNT_DEFS := {
	"first_atm": {"frac": 0.10, "toast": "{NAME} knocked over an ATM. Cash everywhere."},
	"human_eaten": {"frac": 0.10, "toast": "{NAME} ate a human. It wasn't from around here."},
	"bus_squash": {"frac": 0.12, "toast": "MATA said move. {NAME} just fed the Pyramid."},
	"pothole_win": {"frac": 0.12, "toast": "The pothole won. {NAME} sends along a cut."},
	"vault_heist": {"frac": 0.12, "toast": "{NAME} banked the run's first vault. The Pyramid noticed."},
	"self_detonate": {"frac": 0.15, "toast": "{NAME} detonated. On purpose. Respect."},
	"zoo_lunch": {"frac": 0.15, "toast": "Nature is metal at the Memphis Zoo. Thanks, {NAME}."},
	"abduction": {"frac": 0.15, "toast": "{NAME} beamed someone up. The mothership is listening."},
}

const BUFF_DEFS := {
	"deep_pockets": {
		"title": "Deep Pockets",
		"effect": "+2 cash carry cap",
		"icon": "BAG",
	},
	"magnet_hands": {
		"title": "Magnet Hands",
		"effect": "+50% auto-pickup radius",
		"icon": "MAG",
	},
	"memphis_hustle": {
		"title": "Memphis Hustle",
		"effect": "+15% move speed",
		"icon": "SPD",
	},
	"double_dip": {
		"title": "Double Dip",
		"effect": "+20% deposit value",
		"icon": "2X",
	},
	"golden_touch": {
		"title": "Golden Touch",
		"effect": "20% chance a pickup is a 2x Golden Haul",
		"icon": "GLD",
	},
	"heavy_lifter": {
		"title": "Heavy Lifter",
		"effect": "+1 vault carry capacity",
		"icon": "VLT",
		"min_stage": 4,
	},
	"pitmaster": {
		"title": "Pitmaster",
		"effect": "30% faster BBQ smoker output",
		"icon": "BBQ",
	},
	"road_runner": {
		"title": "Road Runner",
		"effect": "-40% respawn timer + 3s traffic shield",
		"icon": "RUN",
	},
	"hot_streak": {
		"title": "Hot Streak",
		"effect": "Deposits within 45s stack up to +50%",
		"icon": "HOT",
	},
	"turbo_drop": {
		"title": "Turbo Drop",
		"effect": "+50% Pyramid drop-off radius",
		"icon": "PAD",
	},
}

const BUFF_IDS: Array[String] = [
	"deep_pockets", "magnet_hands", "memphis_hustle", "double_dip", "golden_touch",
	"heavy_lifter", "pitmaster", "road_runner", "hot_streak", "turbo_drop",
]

const MONEY_STACK_WORLD_CAP := 90
const MONEY_STACK_FLOOR := 72
const MONEY_PER_REGION_FLOOR := 6
const VAULT_WORLD_FLOOR := {1: 0, 2: 0, 3: 0, 4: 10, 5: 12, 6: 14, 7: 16, 8: 16}
const VAULT_WORLD_CAP := {1: 0, 2: 0, 3: 0, 4: 16, 5: 18, 6: 20, 7: 22, 8: 22}

## Built-in on-foot speed by stage (tiles/sec at MOVE_TILES_PER_SEC = 1.0).
## Stage 1 stays at the modest alien 1.0 so players rely on cars. Stage 2 jumps
## to 5.2 — as fast or faster than standard car cruise (Altima 4.05, Karen 4.59,
## Truck 4.455, Charger 5.13 on-road). Stages 3-8 add a clear +0.6 each, ending
## at 8.8 (still waypoint-pathfound, so it does not tunnel through collisions).
const STAGE_SPEED_MULT := {1: 1.0, 2: 5.2, 3: 5.8, 4: 6.4, 5: 7.0, 6: 7.6, 7: 8.2, 8: 8.8}

const SPAWN_PROTECT_SEC := 2.0
const ROAD_RUNNER_PROTECT_SEC := 3.0
const ROAD_RUNNER_TIMER_MULT := 0.6
const MAGNET_MULT := 1.5
const HUSTLE_SPEED_MULT := 1.15
const DOUBLE_DIP_MULT := 1.20
const GOLDEN_CHANCE := 0.20
const TURBO_DROP_MULT := 1.5
const HOT_STREAK_WINDOW_SEC := 45.0
const HOT_STREAK_MAX := 0.50
const HOT_STREAK_STEP := 0.10


static func deposit_pad_tile() -> Vector2i:
	return MemphisLayout.DEPOSIT_PAD_TILE


static func stage_for_charge(charge: int) -> int:
	if charge < 5000:
		return 1
	if charge < 20000:
		return 2
	if charge < 60000:
		return 3
	if charge < 150000:
		return 4
	if charge < 300000:
		return 5
	if charge < 525000:
		return 6
	if charge < 775000:
		return 7
	return 8


static func stage_name(stage: int) -> String:
	return str(STAGE_NAMES.get(clampi(stage, 1, 8), STAGE_NAMES[1]))


static func next_threshold(charge: int) -> int:
	for t in STAGE_THRESHOLDS:
		if charge < int(t):
			return int(t)
	return CHARGE_CAP


static func stage_delta(stage: int) -> int:
	var s := clampi(stage, 1, 8)
	var start := int(STAGE_THRESHOLDS[s - 1])
	var finish := CHARGE_CAP if s >= 8 else int(STAGE_THRESHOLDS[s])
	return maxi(1, finish - start)


static func cash_value(stage: int = 1) -> int:
	return int(CASH_VALUE.get(clampi(stage, 1, 8), 250))


static func vault_value(stage: int = 1) -> int:
	return int(VAULT_VALUE.get(clampi(stage, 1, 8), 0))


static func crate_value(stage: int = 1) -> int:
	return int(CRATE_VALUE.get(clampi(stage, 1, 8), 0))


static func charge_for_type(type_key: String, stage: int = 1) -> int:
	match type_key:
		"money_stack", "money_bag":
			return cash_value(stage)
		"vault":
			return vault_value(stage)
		TYPE_CARGO_CRATE:
			return crate_value(stage)
		_:
			return 0


static func cash_carry_cap(stage: int) -> int:
	return int(CASH_CARRY.get(clampi(stage, 1, 8), 3))


static func stage_speed_mult(stage: int) -> float:
	return float(STAGE_SPEED_MULT.get(clampi(stage, 1, 8), 1.0))


## Composed movement multiplier in tiles/sec (GameConfig.MOVE_TILES_PER_SEC = 1).
## Traversal forms use the stage on-foot speed as a floor so becoming a car
## never slows a Stage 2+ player. Memphis Hustle and an Altima burst stack
## on top. Comedy slow forms keep their own speed.
static func effective_move_mult(stage: int, form_key: String, on_road: bool = false, hustle: bool = false, burst_mult: float = 1.0) -> float:
	var form := FormDefs.speed_mult(form_key)
	if burst_mult > 1.0:
		form *= burst_mult
	if on_road and FormDefs.is_vehicle(form_key):
		form *= FormDefs.ROAD_SPEED_MULT
	if FormDefs.uses_stage_speed_floor(form_key):
		form = maxf(form, stage_speed_mult(stage))
	if hustle:
		form *= HUSTLE_SPEED_MULT
	return form


## One-line stage-up / Stats / buff-modal copy for the built-in bonuses.
static func stage_builtin_blurb(stage: int) -> String:
	var s := clampi(stage, 1, 8)
	var spd := stage_speed_mult(s)
	var bag := cash_carry_cap(s)
	if s <= 1:
		return "On foot you're still slow — Become a car to get around. Bag holds %d cash." % bag
	if s == 2:
		return "Built-in: on-foot speed %.1f (you outrun the cars) · bag holds %d cash." % [spd, bag]
	return "Built-in: on-foot speed %.1f · bag holds %d cash." % [spd, bag]


static func cash_carry_cap_with_bonuses(stage: int, karen: bool = false, deep_pockets: bool = false) -> int:
	var cap := cash_carry_cap(stage)
	if karen:
		cap += 1
	if deep_pockets:
		cap += 2
	return cap


static func base_vault_carry(stage: int) -> int:
	return int(VAULT_CARRY.get(clampi(stage, 1, 8), 0))


static func vaults_unlocked(stage: int) -> bool:
	return stage >= VAULT_UNLOCK_STAGE


static func crates_unlocked(stage: int) -> bool:
	return stage >= CRATE_UNLOCK_STAGE


static func vault_carry_cap(stage: int, form_key: String = "") -> int:
	var cap := base_vault_carry(stage)
	if form_key == "truck":
		cap = maxi(cap, int(TRUCK_VAULT_CARRY.get(clampi(stage, 1, 8), 0)))
	elif form_key == "mata_bus":
		cap = maxi(cap, int(BUS_VAULT_CARRY.get(clampi(stage, 1, 8), 0)))
	return cap


static func vault_world_floor(stage: int) -> int:
	return int(VAULT_WORLD_FLOOR.get(clampi(stage, 1, 8), 0))


static func vault_world_cap(stage: int) -> int:
	return int(VAULT_WORLD_CAP.get(clampi(stage, 1, 8), 0))


static func form_unlock_stage(form_key: String) -> int:
	if FORM_UNLOCK_STAGE.has(form_key):
		return int(FORM_UNLOCK_STAGE[form_key])
	return 1


static func stunt_def(key: String) -> Dictionary:
	var d = STUNT_DEFS.get(key, {})
	return d if typeof(d) == TYPE_DICTIONARY else {}


static func stunt_bonus(key: String, stage: int = 1) -> int:
	var frac := float(stunt_def(key).get("frac", 0.10))
	var raw := int(round(float(stage_delta(stage)) * frac))
	# Keep a readable payout: never below $250, snap to $50.
	return maxi(250, int(round(float(raw) / 50.0) * 50))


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


static func dollars_left(charge: int) -> int:
	return maxi(0, CHARGE_CAP - maxi(0, charge))


static func format_dollars(amount: int) -> String:
	var n := amount
	var sign := "-" if n < 0 else ""
	n = absi(n)
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3, 3) + out
		s = s.substr(0, s.length() - 3)
	return "$%s%s%s" % [sign, s, out]


static func money_tint(stage: int, golden: bool = false) -> Color:
	if golden:
		return Color(1.0, 0.86, 0.25)
	match clampi(stage, 1, 8):
		1, 2:
			return Color(0.28, 0.86, 0.38)
		3, 4:
			return Color(0.96, 0.78, 0.18)
		5, 6:
			return Color(0.28, 0.88, 0.96)
		_:
			return Color(0.78, 0.48, 1.0)


static func vault_tint(stage: int, golden: bool = false) -> Color:
	if golden:
		return Color(1.0, 0.82, 0.2)
	match clampi(stage, 1, 8):
		4:
			return Color(0.55, 0.58, 0.62)
		5, 6:
			return Color(0.35, 0.7, 0.82)
		_:
			return Color(0.62, 0.4, 0.95)


static func buff_def(id: String) -> Dictionary:
	var d = BUFF_DEFS.get(id, {})
	return d if typeof(d) == TYPE_DICTIONARY else {}


static func buff_title(id: String) -> String:
	return str(buff_def(id).get("title", id))


static func buff_effect(id: String) -> String:
	return str(buff_def(id).get("effect", ""))


static func buff_min_stage(id: String) -> int:
	return int(buff_def(id).get("min_stage", 2))


## Deterministic 3-offer for a player at a given stage / run, skipping owned buffs
## and stage-locked ones (Heavy Lifter before Stage 4).
static func offer_buffs(owned: Array, stage: int, run_number: int, player_name: String) -> Array[String]:
	var pool: Array[String] = []
	for id in BUFF_IDS:
		if owned.has(id):
			continue
		if stage < buff_min_stage(id):
			continue
		pool.append(id)
	if pool.is_empty():
		return []
	var rng := RandomNumberGenerator.new()
	var seed_s := "%s-%d-%d" % [player_name.to_upper(), run_number, stage]
	rng.seed = int(hash(seed_s))
	# Fisher-Yates shuffle of the eligible pool, take up to 3.
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	var out: Array[String] = []
	for i in mini(3, pool.size()):
		out.append(pool[i])
	return out
