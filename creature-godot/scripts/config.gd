class_name GameConfig
extends RefCounted

## Shared constants ported from js/game.js

## Memphis map (see scripts/world/memphis_layout.gd for the region/road layout).
## At 1 tile/sec an alien crosses east-west in ~2:40 — the target scale.
const MAP_W := 160
const MAP_H := 112
const TILE_SIZE := 1.0

## The original 32x24 world (Dump, BBQ Corner, Bus Stop + seeded objects) is
## embedded intact inside South Memphis at this tile offset. Legacy creature
## positions saved on the old map are remapped by this on session restore.
const OLD_WORLD_OFFSET := Vector2i(20, 80)

const MOVE_TILES_PER_SEC := 1.0
const POLL_OTHERS_SEC := 1.5

const NAME_MAX_LEN := 10

const DEFAULT_CREATURE_COLOR := Color(0.22, 0.22, 0.26, 1.0)
const DEFAULT_CREATURE_NAME := "Creature"

## Visible build stamp so a loaded build can be identified at a glance.
## Keep this in sync with the build-stamp string in web/custom_shell.html.
const BUILD_ID := "build 2026-12-05b"

## Landfill Dump: the spawn/respawn zone (now inside South Memphis — old-world
## coords + OLD_WORLD_OFFSET). All new players and respawns appear here.
const LANDFILL_CENTER := Vector2(23, 101)
const LANDFILL_RECT := Rect2i(20, 96, 9, 8)

## Named sub-zones (Slice 3), offset into South Memphis with the old world.
const BBQ_CORNER_RECT := Rect2i(31, 84, 7, 6)
const BUS_STOP_RECT := Rect2i(46, 98, 6, 6)

## BBQ Smoker economy (Slice 3). The smoker only generates money while a player
## is possessing it AND it's parked near a house — an active, defendable choice,
## not a passive faucet.
const SMOKER_GEN_INTERVAL_SEC := 18.0
const SMOKER_NEAR_HOUSE_TILES := 3.0

## Smoke cloud special (BBQ Smoker): synced to everyone as a temporary
## world_objects row; hides remote players + loose money inside the radius.
const SMOKE_CLOUD_DURATION_SEC := 10.0
const SMOKE_CLOUD_COOLDOWN_SEC := 20.0
const SMOKE_CLOUD_RADIUS_TILES := 3.0

## Legacy hand-placed props in OLD-WORLD coordinates (offset into South Memphis
## via OLD_WORLD_OFFSET by MemphisLayout.tree_tiles()/house_tiles()).
const OLD_WORLD_TREES: Array[Vector2i] = [
	Vector2i(3, 3), Vector2i(7, 4), Vector2i(12, 2), Vector2i(18, 5),
	Vector2i(25, 3), Vector2i(29, 8), Vector2i(5, 10), Vector2i(10, 13),
	Vector2i(16, 11), Vector2i(22, 14), Vector2i(28, 17),
	Vector2i(13, 21), Vector2i(20, 20), Vector2i(27, 22), Vector2i(30, 14),
]

const OLD_WORLD_BUILDINGS: Array[Vector2i] = [
	Vector2i(6, 6), Vector2i(14, 7), Vector2i(23, 9),
	Vector2i(8, 17), Vector2i(18, 16), Vector2i(26, 19),
]

## Dark gray is intentionally first (and the default swatch on the spawn screen).
const CREATURE_COLORS: Array[Color] = [
	DEFAULT_CREATURE_COLOR,
	Color("#ef5350"), Color("#ff7043"), Color("#ffca28"),
	Color("#66bb6a"), Color("#26a69a"), Color("#29b6f6"),
	Color("#5c6bc0"), Color("#ab47bc"), Color("#ec407a"),
	Color("#8d6e63"), Color("#eceff1"),
]

static func default_player_data() -> Dictionary:
	return {
		"id": "",
		"name": DEFAULT_CREATURE_NAME,
		"color": DEFAULT_CREATURE_COLOR,
		"appearance": "worm",
		"form": "alien",
		"x": LANDFILL_CENTER.x,
		"y": LANDFILL_CENTER.y,
		"size_level": 1,
		"is_player": true,
	}

## A slightly scattered open tile near the landfill center so multiple spawns /
## respawns don't stack on the exact same spot.
static func landfill_spawn_tile() -> Vector2:
	var ox := randi_range(-1, 1)
	var oy := randi_range(-1, 1)
	var t := LANDFILL_CENTER + Vector2(ox, oy)
	t.x = clampf(t.x, 1.0, MAP_W - 2.0)
	t.y = clampf(t.y, 1.0, MAP_H - 2.0)
	return t

## Tiny always-on starter set (Dump junk + a couple of road traps). The live
## seed and the offline fallback both include this, then add parked cars,
## ATMs, cash, etc. — see fallback_world_objects().
## Tiles are OLD-WORLD coordinates, offset into South Memphis here.
## Each entry is {"key": <object key>, "tile": Vector2}. See WorldObject configs
## in world_map.gd for what each key does.
static func interactive_objects() -> Array:
	return [
		# --- Landfill Dump starter objects (spawn zone stays clear of hazards) ---
		{"key": "altima", "tile": _old(Vector2(6, 20))},
		{"key": "cart", "tile": _old(Vector2(2, 22))},
		{"key": "cone", "tile": _old(Vector2(4, 23))},
		{"key": "bus", "tile": _old(Vector2(29, 21))},
		{"key": "smoker", "tile": _old(Vector2(12, 6))},
		# --- Road / open-world traps (solo-testable) ---
		{"key": "pothole", "tile": _old(Vector2(16, 12))},
		# Off the road (was _old(12, 9) = (32, 89) which sat in a traffic lane
		# and pathfinding did not treat it as blocked).
		{"key": "magnolia", "tile": safe_tree_tile(_old(Vector2(10, 8))), "free": true},
		{"key": "altima", "tile": _old(Vector2(24, 13))},
	]

## Slice 5 road hazards + street food: potholes seeded on roads (Lamar Ave gets
## a beating — it's Lamar), BBQ trailers in Midtown and Downtown. Tiles are
## world coordinates (NOT old-world offsets). Pothole tiles sit in a lane of
## the road they belong to; trailer tiles are nudged to a free tile at seed time.
static func slice5_seed_objects() -> Array:
	return [
		# --- Lamar Ave: pothole country ---
		{"key": "pothole", "tile": Vector2(38, 33)},
		{"key": "pothole", "tile": Vector2(39, 37)},
		{"key": "pothole", "tile": Vector2(38, 41)},
		{"key": "pothole", "tile": Vector2(45, 44)},
		{"key": "pothole", "tile": Vector2(51, 45)},
		{"key": "pothole", "tile": Vector2(57, 44)},
		{"key": "pothole", "tile": Vector2(62, 50)},
		{"key": "pothole", "tile": Vector2(63, 58)},
		{"key": "pothole", "tile": Vector2(62, 66)},
		{"key": "pothole", "tile": Vector2(63, 72)},
		# --- A scattering on other roads ---
		{"key": "pothole", "tile": Vector2(30, 34)},   # Poplar
		{"key": "pothole", "tile": Vector2(74, 35)},   # Poplar
		{"key": "pothole", "tile": Vector2(112, 34)},  # Poplar
		{"key": "pothole", "tile": Vector2(19, 29)},   # Union (west of the plaza)
		{"key": "pothole", "tile": Vector2(42, 8)},    # Summer
		{"key": "pothole", "tile": Vector2(88, 13)},   # Yale (Summer ends at Bartlett St)
		{"key": "pothole", "tile": Vector2(64, 77)},   # Winchester
		{"key": "pothole", "tile": Vector2(118, 76)},  # Winchester
		{"key": "pothole", "tile": Vector2(55, 70)},   # Elvis Presley
		# --- BBQ trailers (smokers): Midtown x2, Downtown x2 ---
		{"key": "smoker", "tile": Vector2(47, 31), "free": true},
		{"key": "smoker", "tile": Vector2(58, 40), "free": true},
		{"key": "smoker", "tile": Vector2(24, 31), "free": true},
		{"key": "smoker", "tile": Vector2(28, 42), "free": true},
	]

## Slice 6: every Kroger gets a lived-in parking lot — two parked Altimas and
## two stray shopping carts. World coordinates (lot sits just south of the box).
## Every Kroger lot gets two parked Altimas and two carts (including the
## Germantown / Collierville stores — suburbs are packed with cars now).
static func slice6_seed_objects() -> Array:
	var out: Array = []
	for site in MemphisLayout.KROGER_SITES:
		var s := Vector2(site)
		var candidates: Array[Vector2] = [
			s + Vector2(4, 2), s + Vector2(3, 2), s + Vector2(5, 2),
			s + Vector2(4, 1), s + Vector2(3, 1), s + Vector2(-1, 2),
			s + Vector2(2, 2), s + Vector2(5, 1),
		]
		var parked := 0
		for c in candidates:
			if parked >= 2:
				break
			if not MemphisLayout.vehicle_tile_clear(Vector2i(int(c.x), int(c.y))):
				continue
			out.append({"key": "altima", "tile": c, "free": false})
			parked += 1
		out.append({"key": "cart", "tile": s + Vector2(0, 2)})
		out.append({"key": "cart", "tile": s + Vector2(3, 1)})
	return out

## Slice 8: explosives/cars/trees distribution pass.
## - Propane lives only in North Memphis and Midtown.
## - BBQ grills are near a sparse subset of houses (not every house).
## - Chargers are South Memphis-only.
## - Magnolias are spread across the board as shapeshift targets.
static func slice8_seed_objects() -> Array:
	var out: Array = [
		# Propane: North Memphis + Midtown only.
		{"key": "propane", "tile": Vector2(23, 6), "free": true},
		{"key": "propane", "tile": Vector2(45, 12), "free": true},
		{"key": "propane", "tile": Vector2(42, 31), "free": true},
		{"key": "propane", "tile": Vector2(63, 49), "free": true},
		# Chargers now seed with the suburban parked-vehicle pass (driveways/curbs).
		# Magnolia shapeshift targets across the larger map.
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(22, 14)), "free": true},
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(52, 14)), "free": true},
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(83, 13)), "free": true},
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(123, 12)), "free": true},
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(27, 39)), "free": true},
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(55, 52)), "free": true},
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(88, 54)), "free": true},
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(128, 45)), "free": true},
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(31, 72)), "free": true},
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(76, 88)), "free": true},
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(120, 84)), "free": true},
		{"key": "magnolia", "tile": safe_tree_tile(Vector2(148, 103)), "free": true},
	]
	var houses := MemphisLayout.house_tiles()
	var grill_count := 0
	for i in houses.size():
		if i % 5 != 1:
			continue
		var h := Vector2(houses[i])
		out.append({"key": "bbq_grill", "tile": h + Vector2(1, 0), "free": true})
		grill_count += 1
		if grill_count >= 10:
			break
	return out

## Slice 9: ATMs (one per playable region) and parked Trucks (Bartlett /
## East Memphis only). ATMs burst into 3 money bags when a vehicle rams them,
## then reseed in the same region the next day.
static func slice9_seed_objects() -> Array:
	var out: Array = []
	for entry in money_spawn_regions():
		out.append({"key": "atm", "tile": random_open_tile_in_rect(entry["rect"] as Rect2i, true)})
	# Trucks now seed with the suburban parked-vehicle pass (driveways/curbs).
	return out

static func region_rect(region: String) -> Rect2i:
	for r in MemphisLayout.REGIONS:
		if str(r.get("name", "")) == region:
			return r["rect"] as Rect2i
	# Fallback: the central playable area.
	return Rect2i(15, 18, 130, 90)

## Historical helper: Germantown + Collierville used to ban Altima / Charger
## spawns. The $1,000,000 retune packs those neighborhoods with parked cars
## (decorative MultiMeshes always, plus shapeshiftable seeds on New Run).
static func is_in_burbs(tile: Vector2) -> bool:
	return MemphisLayout.is_suburb_region(MemphisLayout.region_name(tile))


static func suburb_parked_vehicle_seed_objects() -> Array:
	# Real shapeshiftable parked cars on suburban driveways and curbs.
	# Decorative MultiMesh fake cars were removed so every parked car is drivable.
	# Totals (plus 2 dump Altimas + 6 Kroger Altimas already in other seeds):
	#   Altima 34 here -> ~42 citywide, Karen 16 (suburbs only), Charger 14, Truck 14.
	# Spread evenly across the six suburban districts AND stride through each
	# district's lots so cars aren't all piled on the first hash-sorted corner.
	var want := {"karen": 16, "charger": 14, "truck": 14, "altima": 34}
	var regions := [
		"Bartlett", "Cordova", "Germantown", "Collierville",
		"East Memphis", "South Memphis",
	]
	var by_region: Dictionary = {}
	for r in regions:
		by_region[r] = []
	for h in MemphisLayout.house_tiles():
		var region := MemphisLayout.region_name(Vector2(h))
		if not by_region.has(region):
			continue
		# Prefer the street end of the front-yard driveway; fall back to the curb.
		# Every slot must sit 2 tiles clear of houses / buildings / blocked props.
		var slots_for_h: Array[Vector2i] = [MemphisLayout.house_driveway_tile(h), MemphisLayout.house_curb_tile(h)]
		for slot in slots_for_h:
			if slot == h:
				continue
			# Never seed a parked car inside The Dump spawn zone (a tight Karen
			# next to a house there caused an instant Become-and-crash loop).
			if is_in_landfill(Vector2(slot)):
				continue
			if LANDFILL_RECT.grow(1).has_point(slot):
				continue
			if not MemphisLayout.vehicle_tile_clear(slot):
				continue
			by_region[region].append(Vector2(slot))
			break
	for r in regions:
		var slots: Array = by_region[r]
		slots.sort_custom(func(a, b):
			return (int(a.x) * 131 + int(a.y) * 17) < (int(b.x) * 131 + int(b.y) * 17)
		)
		by_region[r] = slots
	var out: Array = []
	var used: Dictionary = {}
	for kind in want.keys():
		var need := int(want[kind])
		var per := int(ceili(float(need) / float(regions.size())))
		var placed := 0
		# Offset the starting index per kind so Karens/Chargers/Trucks/Altimas
		# don't all land on the same driveways.
		var kind_off := absi(kind.hash()) % 7
		for r in regions:
			if placed >= need:
				break
			var slots: Array = by_region[r]
			if slots.is_empty():
				continue
			var region_need := mini(per, need - placed)
			var stride := maxi(1, int(slots.size() / region_need))
			var region_placed := 0
			var i := kind_off % slots.size()
			var attempts := 0
			while region_placed < region_need and placed < need and attempts < slots.size():
				var tile: Vector2 = slots[i]
				var key := "%d,%d" % [int(tile.x), int(tile.y)]
				if not used.has(key):
					used[key] = true
					out.append({"key": kind, "tile": tile, "free": false})
					placed += 1
					region_placed += 1
				i = (i + stride) % slots.size()
				attempts += 1
		# Remainder: any leftover quota can come from any suburb driveway still free.
		if placed < need:
			for r in regions:
				if placed >= need:
					break
				for tile in by_region[r]:
					if placed >= need:
						break
					var key := "%d,%d" % [int(tile.x), int(tile.y)]
					if used.has(key):
						continue
					used[key] = true
					out.append({"key": kind, "tile": tile, "free": false})
					placed += 1
	return out




## Parked, shapeshiftable cars along Downtown and Midtown curbs / lots / plazas
## so Stage 1 players can Become a car without hiking to the burbs. No Karens
## (suburbs-only by design). Every slot must pass vehicle_tile_clear (2.75
## building / 2.15 tree, off roads and out of the Pyramid plaza).
const CITY_PARKED_ALTIMA := 10
const CITY_PARKED_CHARGER := 5
const CITY_PARKED_TRUCK := 5


static func city_parked_vehicle_seed_objects() -> Array:
	var want := {
		"altima": CITY_PARKED_ALTIMA,
		"charger": CITY_PARKED_CHARGER,
		"truck": CITY_PARKED_TRUCK,
	}
	# Downtown is smaller but needs a solid parked-car presence; Midtown gets the rest.
	var region_quota := {"Downtown": 8, "Midtown": 12}
	var slots := city_parked_vehicle_slots()
	var suburb_used: Dictionary = {}
	for entry in suburb_parked_vehicle_seed_objects():
		var tile: Vector2 = entry["tile"]
		suburb_used["%d,%d" % [int(tile.x), int(tile.y)]] = true
	var by_region: Dictionary = {"Downtown": [], "Midtown": []}
	for slot in slots:
		var key := "%d,%d" % [slot.x, slot.y]
		if suburb_used.has(key):
			continue
		var region := MemphisLayout.region_name(Vector2(slot))
		if by_region.has(region):
			by_region[region].append(slot)
	var out: Array = []
	var used: Dictionary = {}
	var placed_kind: Dictionary = {"altima": 0, "charger": 0, "truck": 0}
	var cycle: Array = ["altima", "altima", "charger", "truck"]
	for region in ["Downtown", "Midtown"]:
		var quota := int(region_quota[region])
		var pool: Array = by_region[region]
		if pool.is_empty():
			continue
		var i := 0
		var placed := 0
		var attempts := 0
		while placed < quota and attempts < pool.size() * 3:
			var tile: Vector2i = pool[i % pool.size()]
			var key := "%d,%d" % [tile.x, tile.y]
			i += 2 if region == "Downtown" else 3
			attempts += 1
			if used.has(key):
				continue
			# Next type that still has quota.
			var typ := ""
			for k in cycle:
				if int(placed_kind[k]) < int(want[k]):
					typ = k
					break
			if typ.is_empty():
				break
			used[key] = true
			placed_kind[typ] = int(placed_kind[typ]) + 1
			out.append({"key": typ, "tile": Vector2(tile), "free": false})
			placed += 1
	# Fill any leftover type quota from remaining slots in either region.
	for typ in want.keys():
		while int(placed_kind[typ]) < int(want[typ]):
			var added := false
			for region in ["Downtown", "Midtown"]:
				for tile in by_region[region]:
					var key := "%d,%d" % [tile.x, tile.y]
					if used.has(key):
						continue
					used[key] = true
					placed_kind[typ] = int(placed_kind[typ]) + 1
					out.append({"key": typ, "tile": Vector2(tile), "free": false})
					added = true
					break
				if added:
					break
			if not added:
				break
	return out


## Deterministic curb / lot slots in Downtown and Midtown, already clearance-checked.
static func city_parked_vehicle_slots() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen: Dictionary = {}
	for r in MemphisLayout.ROADS:
		var rect: Rect2i = r["rect"]
		var horizontal: bool = rect.size.x >= rect.size.y
		var candidates: Array[Vector2i] = []
		if horizontal:
			for x in range(rect.position.x, rect.position.x + rect.size.x):
				candidates.append(Vector2i(x, rect.position.y - 1))
				candidates.append(Vector2i(x, rect.position.y + rect.size.y))
		else:
			for y in range(rect.position.y, rect.position.y + rect.size.y):
				candidates.append(Vector2i(rect.position.x - 1, y))
				candidates.append(Vector2i(rect.position.x + rect.size.x, y))
		for tile in candidates:
			var key := "%d,%d" % [tile.x, tile.y]
			if seen.has(key):
				continue
			var region := MemphisLayout.region_name(Vector2(tile))
			if region != "Downtown" and region != "Midtown":
				continue
			if is_in_landfill(Vector2(tile)) or LANDFILL_RECT.grow(1).has_point(tile):
				continue
			if not MemphisLayout.vehicle_tile_clear(tile):
				continue
			seen[key] = true
			out.append(tile)
	out.sort_custom(func(a, b):
		return (a.x * 131 + a.y * 17) < (b.x * 131 + b.y * 17)
	)
	return out


# ---------------------------------------------------------------------------
# Destroyed-prop reseeding (July 6 balance pass): a destroyed prop (exploded
# propane/grill, busted ATM) comes back at a RANDOM open tile inside its home
# region(s) after a delay — never instantly on the same spot. Shared rows carry
# a "reseed:<due-unix>" owner_name marker so the delay survives disconnects.
# ---------------------------------------------------------------------------

const PROP_RESEED_DELAY_SEC := 30.0
## ATMs reseed every 4 minutes (Power the Pyramid retune; was 86400).
## Must match RunDefs.ATM_RESEED_DELAY_SEC.
const ATM_RESEED_DELAY_SEC := 240.0
## Hard caps on idle, uncarried, unstored money. Top-up may never push past
## these; heists / combines / smokers may temporarily exceed them.
const MONEY_STACK_WORLD_CAP := 180
const MONEY_BAG_WORLD_CAP := 0  # bags removed; leftover rows are treated as cash
const MONEY_VAULT_WORLD_CAP := 22

static func reseed_delay_for_type(type_key: String) -> float:
	return ATM_RESEED_DELAY_SEC if type_key == "atm" else PROP_RESEED_DELAY_SEC

## Where a destroyed prop of this type reseeds. Home regions mirror the seed
## rules: propane in North Memphis/Midtown, grills near houses, Chargers in
## South Memphis, Trucks in Bartlett/East Memphis, Altimas anywhere but the
## suburbs, everything else (incl. ATMs) in the region it was destroyed in.
static func reseed_tile_for_type(type_key: String, current_tile: Vector2) -> Vector2:
	match type_key:
		"propane":
			var reg: Variant = ["North Memphis", "Midtown"].pick_random()
			return random_open_tile_in_rect(region_rect(str(reg)))
		"bbq_grill":
			var houses := MemphisLayout.house_tiles()
			if not houses.is_empty():
				var h: Vector2i = houses.pick_random()
				return MemphisLayout.tidy_object_tile("bbq_grill", safe_drop_tile(Vector2(h) + Vector2(1, 0)))
			return random_open_tile()
		"charger", "truck", "altima", "karen":
			# Parked cars come back at a curb, never mid-lawn or mid-street.
			var vreg: Variant = [
				"Bartlett", "Cordova", "Germantown", "Collierville",
				"East Memphis", "South Memphis", "Midtown",
			].pick_random()
			return MemphisLayout.nearest_curb_tile(random_open_tile_in_rect(region_rect(str(vreg)), true))
		"atm":
			return random_open_tile_in_rect(
				region_rect(MemphisLayout.region_name(current_tile)), true)
		_:
			return random_open_tile_in_rect(region_rect(MemphisLayout.region_name(current_tile)))

static func random_open_tile_no_burbs() -> Vector2:
	for _i in 12:
		var t := random_open_tile()
		if not is_in_burbs(t):
			return t
	return LANDFILL_CENTER + Vector2(2, 0)

## Starter money piles (Slice 2) — a few stacks in every playable region.
static func money_seed_objects() -> Array:
	var out: Array = []
	for entry in money_spawn_regions():
		var rect: Rect2i = entry["rect"]
		for _i in 15:
			out.append({"key": "money_stack", "tile": random_open_tile_in_rect(rect)})
	return out


## Offline / pre-sync interactive set: same groups as the live world seed
## (Dump junk, slice 5–9, suburban + Downtown/Midtown parked cars, cash).
## Lets a local session reach Stage 2 without a live world_objects poll.
static func fallback_world_objects() -> Array:
	var out: Array = []
	out.append_array(interactive_objects())
	out.append_array(slice5_seed_objects())
	out.append_array(slice6_seed_objects())
	out.append_array(slice8_seed_objects())
	out.append_array(slice9_seed_objects())
	out.append_array(suburb_parked_vehicle_seed_objects())
	out.append_array(city_parked_vehicle_seed_objects())
	out.append_array(money_seed_objects())
	return tidy_seed_entries(out)

## Street hygiene for {"key", "tile"} seed entries: anything but a pothole /
## cone that would land on a road, the plaza, water or a solid tile is moved
## off it (vehicles to a curb slot). LayoutAudit asserts this holds.
static func tidy_seed_entries(entries: Array) -> Array:
	for entry in entries:
		var key := str(entry.get("key", ""))
		var tile: Vector2 = entry["tile"]
		entry["tile"] = MemphisLayout.tidy_object_tile(key, tile)
	return entries

## Playable Memphis regions where money should appear (river + bridge excluded).
static func money_spawn_regions() -> Array:
	var out: Array = []
	for r in MemphisLayout.REGIONS:
		var name := str(r.get("name", ""))
		if name == "Mississippi River" or name == "Hernando de Soto Bridge":
			continue
		out.append({"name": name, "rect": r["rect"] as Rect2i})
	return out

## Pick a walkable tile inside one region rect. Roads and the Pyramid plaza
## are always avoided now (Dec 5: seeded cash / props / cars must never land
## in the street); `avoid_roads` is kept for call-site compatibility.
static func random_open_tile_in_rect(rect: Rect2i, avoid_roads := true) -> Vector2:
	var blocked := MemphisLayout.blocked_tiles()
	# Never the outer map ring (edge tiles are off-limits for objects).
	rect = rect.intersection(Rect2i(1, 1, MAP_W - 2, MAP_H - 2))
	if rect.size.x <= 0 or rect.size.y <= 0:
		return MemphisLayout.tidy_object_tile("money_stack", LANDFILL_CENTER + Vector2(2, 0))
	for _attempt in 64:
		var ti := Vector2i(
			randi_range(rect.position.x, rect.end.x - 1),
			randi_range(rect.position.y, rect.end.y - 1)
		)
		if blocked.has(ti) or not MemphisLayout.object_tile_ok("money_stack", Vector2(ti)):
			continue
		return Vector2(ti)
	return MemphisLayout.tidy_object_tile("money_stack", Vector2(rect.get_center()))

## A random walkable tile anywhere on the map (used for admin spawns / top-up).
static func random_open_tile() -> Vector2:
	var regions := money_spawn_regions()
	if regions.is_empty():
		return LANDFILL_CENTER + Vector2(2, 0)
	var entry: Dictionary = regions.pick_random()
	return random_open_tile_in_rect(entry["rect"] as Rect2i)

static func _old(tile: Vector2) -> Vector2:
	return tile + Vector2(OLD_WORLD_OFFSET)

## Clamp a drop/scatter position to the map AND keep it out of the river —
## money flung into the water would be unreachable forever.
static func safe_drop_tile(tile: Vector2) -> Vector2:
	var t := Vector2(
		clampf(tile.x, 1.0, MAP_W - 2.0),
		clampf(tile.y, 1.0, MAP_H - 2.0)
	)
	var ti := Vector2i(int(floor(t.x)), int(floor(t.y)))
	if not MemphisLayout.is_water(ti):
		return t
	var safe := GridNav.nearest_walkable(ti, ti, MemphisLayout.blocked_tiles(), {})
	if safe.x >= 0:
		return Vector2(safe)
	return LANDFILL_CENTER

## Purely decorative trash piles that dress up the landfill.
static func trash_pile_tiles() -> Array:
	return [_old(Vector2(1, 19)), _old(Vector2(2, 20)), _old(Vector2(5, 23)), _old(Vector2(1, 22)), _old(Vector2(0, 18))]

static func color_to_hex(color: Color) -> String:
	return "#%02x%02x%02x" % [int(color.r * 255), int(color.g * 255), int(color.b * 255)]

static func color_from_hex(hex: String) -> Color:
	var s := hex.strip_edges()
	if s.is_empty():
		return DEFAULT_CREATURE_COLOR
	if not s.begins_with("#"):
		s = "#" + s
	if not Color.html_is_valid(s):
		return DEFAULT_CREATURE_COLOR
	return Color.from_string(s, DEFAULT_CREATURE_COLOR)

## Future Supabase (Phase 5)
const SUPABASE_URL := "https://gimlaqcnfdbzwdaitfec.supabase.co"
const SUPABASE_ANON_KEY := "sb_publishable_k7dql39Flel10idLrETV_g_u-JMYczq"

static func tile_to_world(tile: Vector2) -> Vector3:
	return Vector3(tile.x * TILE_SIZE + TILE_SIZE * 0.5, 0.0, tile.y * TILE_SIZE + TILE_SIZE * 0.5)

static func world_to_tile(world: Vector3) -> Vector2i:
	return Vector2i(int(floor(world.x / TILE_SIZE)), int(floor(world.z / TILE_SIZE)))

## True while a tile is inside the Landfill Dump spawn zone.
## Nudge a shapeshift-tree seed off roads, water, the Pyramid plaza, The Dump,
## and other solid tiles so pathfinding never routes a car into it.
static func safe_tree_tile(preferred: Vector2) -> Vector2:
	var blocked := MemphisLayout.blocked_tiles()
	var start := Vector2i(int(floor(preferred.x)), int(floor(preferred.y)))
	if _tree_tile_ok(start, blocked):
		return Vector2(start)
	for radius in range(1, 16):
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var cand := start + Vector2i(dx, dy)
				if _tree_tile_ok(cand, blocked):
					return Vector2(cand)
	return preferred


static func _tree_tile_ok(tile: Vector2i, blocked: Dictionary) -> bool:
	if tile.x < 1 or tile.y < 1 or tile.x > MAP_W - 2 or tile.y > MAP_H - 2:
		return false
	if blocked.has(tile) or MemphisLayout.is_water(tile) or MemphisLayout.is_road(tile):
		return false
	if MemphisLayout.is_pyramid_plaza(tile) or is_in_landfill(Vector2(tile)):
		return false
	return true


static func is_in_landfill(tile: Vector2) -> bool:
	return LANDFILL_RECT.has_point(Vector2i(int(floor(tile.x)), int(floor(tile.y))))

## Shared-world rows that should not live in the spawn zone (legacy seeds).
static func is_landfill_junk_row(row: Dictionary) -> bool:
	var t := str(row.get("type", ""))
	if t != "pothole" and t != "magnolia" and t != "propane" and t != "tree":
		return false
	var x := float(row.get("x", -999.0))
	var y := float(row.get("y", -999.0))
	return is_in_landfill(Vector2(x, y))

## Map a world/tile position to a human-readable region name for the HUD.
## Sub-zones (The Dump / BBQ Corner / Bus Stop) win over the big Memphis regions.
static func region_for_tile(tile: Vector2) -> String:
	var ti := Vector2i(int(floor(tile.x)), int(floor(tile.y)))
	if is_in_landfill(tile):
		return "The Dump"
	if BBQ_CORNER_RECT.has_point(ti):
		return "BBQ Corner"
	if BUS_STOP_RECT.has_point(ti):
		return "Bus Stop"
	return MemphisLayout.region_name(tile)

## True when a tile is within `max_tiles` of any house or downtown tower
## (smoker money generation).
static func is_near_building(tile: Vector2, max_tiles: float) -> bool:
	for b in MemphisLayout.house_tiles():
		if tile.distance_to(Vector2(b)) <= max_tiles:
			return true
	for b in MemphisLayout.tower_tiles():
		if tile.distance_to(Vector2(b)) <= max_tiles:
			return true
	return false
