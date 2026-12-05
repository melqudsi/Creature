class_name MemphisLayout
extends RefCounted

## Memphis-inspired world layout (map buildout pass 1).
##
## The map is a simplified, not-to-scale Memphis: the Mississippi River runs
## down the west edge (sunken ~0.45 units below the land — Memphis sits on a
## bluff), Mud Island pokes out of it near Downtown, and the Hernando de Soto
## "M" Bridge crosses the river before dead-ending at the west map edge.
## I-40 dead-ends at the east map edge. Major real roads divide the regions.
##
## The pre-Memphis 32x24 world (Dump / BBQ Corner / Bus Stop and all seeded
## objects) is embedded intact inside South Memphis at GameConfig.OLD_WORLD_OFFSET.
##
## IMPORTANT: scattered trees/houses are generated from a FIXED seed so every
## client builds the identical world (blocked tiles must match for pathfinding
## and the smoker's near-house check to agree across players).

const RIVER_W := 15 # river covers tiles x 0..14, full map height
const MUD_ISLAND_RECT := Rect2i(6, 22, 8, 23)
const BRIDGE_RECT := Rect2i(0, 24, 16, 3)
## Where the legacy 32x24 world lives now (see GameConfig.OLD_WORLD_OFFSET).
const OLD_WORLD_RECT := Rect2i(20, 80, 32, 24)
## The Memphis Pyramid — hand-placed landmark in Downtown, south of I-40 and
## east of Front St with a clear pad (no road overlap, room for the wide base).
const PYRAMID_TILE := Vector2i(27, 24)
const PYRAMID_PAD := Rect2i(24, 21, 7, 7)
## Legacy south-side tile (kept as a fallback / docs pointer). Deposit now
## works along the gold bottom rim on all four sides of the Pyramid — see
## is_on_deposit_rim() / nearest_deposit_tile(). The visual plinth is 5.6
## tiles wide (gold trim 5.7) around PYRAMID_TILE, just past the blocked 3x3
## core (26..28, 23..25).
const DEPOSIT_PAD_TILE := Vector2i(27, 27)
## Half-extent of the gold plinth, in tiles, from the Pyramid tile center.
const PYRAMID_RIM_HALF := 2.85
## Traffic-free plaza around the Pyramid and deposit pad. Starts one tile east
## of Front St (x=21-22) and one tile south of I-40 (y=18-19), and extends two
## tiles south of the deposit pad so Union Ave cannot graze depositors.
## Inclusive tiles: x=23..32, y=20..29.
const PYRAMID_PLAZA := Rect2i(23, 20, 10, 10)
## Walkable cargo pad east of the FedEx hub, off the runway (y=90).
const FEDEX_DROP_PAD := Vector2i(71, 84)

## Ordered: first matching rect wins (sub-zones like The Dump are checked by
## GameConfig.region_for_tile before this list). "tint" quads are layered in
## list order (earlier = drawn on top where rects overlap).
const REGIONS: Array = [
	{"name": "Hernando de Soto Bridge", "rect": Rect2i(0, 24, 16, 3)},
	{"name": "Mud Island", "rect": Rect2i(6, 22, 8, 23)},
	{"name": "Mississippi River", "rect": Rect2i(0, 0, 15, 112)},
	{"name": "Downtown", "rect": Rect2i(15, 18, 19, 30), "tint": Color(0.45, 0.46, 0.42)},
	{"name": "North Memphis", "rect": Rect2i(15, 0, 55, 18), "tint": Color(0.40, 0.52, 0.30)},
	{"name": "Bartlett", "rect": Rect2i(70, 0, 90, 18), "tint": Color(0.37, 0.53, 0.34)},
	{"name": "Midtown", "rect": Rect2i(34, 18, 36, 40), "tint": Color(0.38, 0.55, 0.33)},
	{"name": "East Memphis", "rect": Rect2i(70, 18, 30, 40), "tint": Color(0.42, 0.56, 0.31)},
	{"name": "Cordova", "rect": Rect2i(100, 18, 60, 18), "tint": Color(0.41, 0.54, 0.29)},
	{"name": "Germantown", "rect": Rect2i(100, 36, 60, 34), "tint": Color(0.36, 0.57, 0.33)},
	{"name": "Collierville", "rect": Rect2i(100, 70, 60, 42), "tint": Color(0.39, 0.56, 0.35)},
	{"name": "South Memphis", "rect": Rect2i(15, 48, 85, 64), "tint": Color(0.42, 0.50, 0.30)},
]

## Roads are purely visual (walkable) — they divide regions and aid navigation.
## Every road is 2 tiles wide = two lanes (NPC traffic drives one lane each
## direction, split by the painted divider).
## kind: "interstate" (darker) vs "street"; "bridge" is built as a real 3D deck
## over the water instead of a ground quad.
const ROADS: Array = [
	{"name": "Hernando de Soto Bridge", "rect": Rect2i(0, 24, 16, 3), "kind": "bridge"},
	{"name": "I-40", "rect": Rect2i(15, 18, 145, 2), "kind": "interstate"},
	{"name": "I-240", "rect": Rect2i(16, 56, 54, 2), "kind": "interstate"},
	{"name": "I-240", "rect": Rect2i(68, 18, 2, 40), "kind": "interstate"},
	{"name": "385", "rect": Rect2i(54, 92, 106, 2), "kind": "interstate"},
	# Dec 5 grid cleanup: every T-junction now overlaps the road it meets (no
	# hairline seams), stubs past the last cross street are trimmed, and no two
	# parallel roads sit 0–2 tiles apart (those slivers collected trees, props
	# and parked cars that read as "in the street"). Madison Ave is gone — its
	# block north of Union is the Memphis Zoo + Overton Park now.
	{"name": "Poplar Ave", "rect": Rect2i(16, 34, 138, 2), "kind": "street"},
	# Union is split around PYRAMID_PLAZA so no asphalt or NPC traffic cuts
	# through the Pyramid or the deposit pad.
	{"name": "Union Ave", "rect": Rect2i(16, 28, 7, 2), "kind": "street"},
	{"name": "Union Ave", "rect": Rect2i(33, 28, 29, 2), "kind": "street"},
	# Beale sits a full block south of Poplar (it used to run 1 tile from both
	# Union and Poplar) and ties into Lamar.
	{"name": "Beale St", "rect": Rect2i(16, 40, 24, 2), "kind": "street"},
	{"name": "Cooper St", "rect": Rect2i(50, 28, 2, 30), "kind": "street"},
	# Walnut Grove reaches back to E Parkway, which ties it into Union, and now
	# runs all the way east (it replaces Dexter Rd, which hugged Poplar).
	{"name": "Walnut Grove Rd", "rect": Rect2i(60, 24, 100, 2), "kind": "street"},
	{"name": "E Parkway", "rect": Rect2i(60, 24, 2, 6), "kind": "street"},
	{"name": "Summer Ave", "rect": Rect2i(16, 8, 66, 2), "kind": "street"},
	{"name": "Stage Rd", "rect": Rect2i(80, 4, 60, 2), "kind": "street"},
	# Front St sits 4 tiles east of Riverside so sidewalks + a row of Downtown
	# buildings fit between the two (they used to touch).
	{"name": "Front St", "rect": Rect2i(21, 18, 2, 30), "kind": "street"},
	{"name": "Riverside Dr", "rect": Rect2i(15, 18, 2, 34), "kind": "street"},
	{"name": "Elvis Presley Blvd", "rect": Rect2i(54, 56, 2, 56), "kind": "street"},
	{"name": "Winchester Rd", "rect": Rect2i(24, 76, 136, 2), "kind": "street"},
	{"name": "Germantown Rd", "rect": Rect2i(118, 18, 2, 68), "kind": "street"},
	{"name": "Houston Levee Rd", "rect": Rect2i(144, 18, 2, 94), "kind": "street"},
	# Lamar Ave is diagonal in the real world — approximated as a 3-segment
	# staircase from Union down to Winchester. Pothole country.
	{"name": "Lamar Ave", "rect": Rect2i(38, 28, 2, 18), "kind": "street"},
	{"name": "Lamar Ave", "rect": Rect2i(38, 44, 26, 2), "kind": "street"},
	{"name": "Lamar Ave", "rect": Rect2i(62, 44, 2, 34), "kind": "street"},
	# --- Suburban residential side streets (connect to the avenues / interstates) ---
	# Bartlett (north of I-40)
	{"name": "Bartlett St", "rect": Rect2i(80, 0, 2, 20), "kind": "street"},
	{"name": "Bartlett St", "rect": Rect2i(92, 0, 2, 20), "kind": "street"},
	{"name": "Elmore Rd", "rect": Rect2i(104, 0, 2, 20), "kind": "street"},
	{"name": "Appling Rd", "rect": Rect2i(128, 0, 2, 20), "kind": "street"},
	{"name": "Brunswick Rd", "rect": Rect2i(138, 0, 2, 20), "kind": "street"},
	{"name": "Yale Rd", "rect": Rect2i(80, 12, 80, 2), "kind": "street"},
	# East Memphis
	{"name": "Mendenhall Rd", "rect": Rect2i(76, 18, 2, 60), "kind": "street"},
	{"name": "Ridgeway Rd", "rect": Rect2i(88, 18, 2, 60), "kind": "street"},
	{"name": "Kirby Pkwy", "rect": Rect2i(96, 18, 2, 60), "kind": "street"},
	{"name": "Park Ave", "rect": Rect2i(68, 42, 30, 2), "kind": "street"},
	{"name": "Quince Rd", "rect": Rect2i(68, 50, 30, 2), "kind": "street"},
	# Cordova (I-40 to Poplar)
	{"name": "Cordova Rd", "rect": Rect2i(108, 18, 2, 18), "kind": "street"},
	{"name": "Trinity Rd", "rect": Rect2i(128, 18, 2, 18), "kind": "street"},
	{"name": "Berryhill Rd", "rect": Rect2i(152, 18, 2, 18), "kind": "street"},
	# Germantown (the big empty stretch between Poplar and Winchester)
	# Farmington / Poplar Estates line up with Park Ave / Quince across Kirby
	# (no staggered jogs at the intersection).
	{"name": "Farmington Blvd", "rect": Rect2i(96, 42, 64, 2), "kind": "street"},
	{"name": "Poplar Estates", "rect": Rect2i(96, 50, 64, 2), "kind": "street"},
	{"name": "Forest Hill Irene", "rect": Rect2i(100, 64, 60, 2), "kind": "street"},
	{"name": "West St", "rect": Rect2i(108, 34, 2, 44), "kind": "street"},
	{"name": "Hacks Cross Rd", "rect": Rect2i(128, 34, 2, 44), "kind": "street"},
	{"name": "Johnson Rd", "rect": Rect2i(136, 34, 2, 44), "kind": "street"},
	{"name": "Red Banks Rd", "rect": Rect2i(152, 34, 2, 44), "kind": "street"},
	{"name": "Germantown Cv", "rect": Rect2i(108, 57, 12, 2), "kind": "street"},
	# Collierville (Winchester to the south edge)
	{"name": "West St S", "rect": Rect2i(108, 76, 2, 36), "kind": "street"},
	{"name": "Hacks Cross S", "rect": Rect2i(128, 76, 2, 36), "kind": "street"},
	{"name": "Byhalia Rd", "rect": Rect2i(136, 76, 2, 36), "kind": "street"},
	{"name": "Red Banks S", "rect": Rect2i(152, 76, 2, 36), "kind": "street"},
	{"name": "South St", "rect": Rect2i(108, 84, 52, 2), "kind": "street"},
	{"name": "Shelton Rd", "rect": Rect2i(108, 100, 52, 2), "kind": "street"},
	# South Memphis residential (avoid the airport + The Dump)
	# Lauderdale / Person end at Winchester: south of it is the Dump (old
	# world), whose fixed trees and buildings the streets used to run through.
	{"name": "Lauderdale St", "rect": Rect2i(32, 56, 2, 22), "kind": "street"},
	{"name": "Person Ave", "rect": Rect2i(42, 56, 2, 22), "kind": "street"},
	{"name": "Perkins Rd", "rect": Rect2i(82, 50, 2, 28), "kind": "street"},
	{"name": "Raines Rd", "rect": Rect2i(16, 64, 84, 2), "kind": "street"},
	{"name": "Holmes Rd", "rect": Rect2i(30, 108, 70, 2), "kind": "street"},
	{"name": "Whitehaven Ct", "rect": Rect2i(32, 70, 12, 2), "kind": "street"},
]

## Per-region procedural scatter (houses/trees/towers). Rects stay inside the
## region and away from region-edge roads; water/roads/old-world/crowding are
## rejected at generation time.
const SCATTER_SPECS: Array = [
	# Houses in snap regions come from street-snapped lots, not random scatter.
	{"rect": Rect2i(16, 2, 53, 15), "houses": 0, "trees": 14},    # North Memphis
	{"rect": Rect2i(19, 21, 15, 26), "towers": 0},                # Downtown core (street-snapped)
	{"rect": Rect2i(35, 19, 33, 36), "houses": 0, "trees": 12},   # Midtown
	{"rect": Rect2i(71, 19, 28, 37), "houses": 0, "trees": 16},  # East Memphis
	{"rect": Rect2i(72, 2, 85, 14), "houses": 0, "trees": 16},    # Bartlett
	{"rect": Rect2i(101, 20, 57, 13), "houses": 0, "trees": 14},  # Cordova
	{"rect": Rect2i(101, 37, 57, 31), "houses": 0, "trees": 18},  # Germantown
	{"rect": Rect2i(101, 72, 57, 38), "houses": 0, "trees": 18},  # Collierville
	{"rect": Rect2i(16, 59, 82, 50), "houses": 0, "trees": 16},   # South Memphis
	{"rect": Rect2i(7, 27, 6, 16), "trees": 8},                   # Mud Island park
]

## Overton Park: a small wooded green west of the zoo, between the Pyramid
## plaza and Lamar (I-40 to Union). Trees are added AFTER landmark clearing.
const OVERTON_RECT := Rect2i(33, 20, 7, 8)
const OVERTON_PARK_TREES: Array[Vector2i] = [
	Vector2i(34, 21), Vector2i(37, 21), Vector2i(35, 23),
	Vector2i(38, 24), Vector2i(34, 26), Vector2i(37, 26),
]

# ---------------------------------------------------------------------------
# Landmarks (Slice 6): U of M, Shelby Farms, the Zoo, the Airport + FedEx hub,
# Krogers, Tom Lee Park. Positions approximate the real layout.
# ---------------------------------------------------------------------------

const UOFM_RECT := Rect2i(56, 37, 7, 5)          # south of Poplar, east Midtown
const UOFM_BUILDINGS: Array[Vector2i] = [
	Vector2i(58, 38), Vector2i(61, 38), Vector2i(59, 40),
]
## Memphis Zoo (Dec 5 redesign): the whole block between I-40, Union, Overton
## Park and E Parkway. Gate on Union (south, camera side); a cross path joins
## two big habitats with a lagoon between them; gardens flank the entry plaza.
const ZOO_RECT := Rect2i(40, 20, 20, 8)
## Gate posts straddle world x = ZOO_GATE_TILE.x (between tiles 49 and 50).
const ZOO_GATE_TILE := Vector2i(50, 27)
const TIGER_ENCLOSURE := Rect2i(41, 20, 7, 4)       # west habitat, opens onto the cross path
const BEAR_ENCLOSURE := Rect2i(52, 20, 7, 4)        # east habitat, opens onto the cross path
const ZOO_LAGOON := Rect2i(48, 20, 4, 3)            # central lagoon (solid / not walkable)
const ZOO_CROSS_PATH := Rect2i(41, 24, 18, 1)
const ZOO_WALKWAY := Rect2i(49, 24, 2, 4)           # gate -> cross path
const ZOO_PLAZA := Rect2i(46, 25, 8, 2)
const ZOO_KIOSKS: Array[Vector2i] = [Vector2i(43, 26), Vector2i(56, 26)]
const ZOO_RESPAWN_TILE := Vector2(49.0, 24.0)
const SHELBY_RECT := Rect2i(98, 26, 10, 8)       # off Walnut Grove, between Kirby + Cordova Rd
const SHELBY_LAKE_CENTER := Vector2(102.5, 30.5)
const SHELBY_LAKE_RADIUS := 2.6
const AIRPORT_RECT := Rect2i(58, 82, 15, 10)     # east of EP Blvd, South Memphis
const AIRPORT_TERMINAL := Vector2i(61, 84)
const FEDEX_HUB := Vector2i(68, 84)
const AIRPORT_RUNWAY := Rect2i(59, 90, 13, 1)
const TOM_LEE_RECT := Rect2i(17, 42, 3, 9)       # riverfront below Downtown
const TOM_LEE_TREES: Array[Vector2i] = [
	Vector2i(17, 44), Vector2i(18, 47), Vector2i(17, 50),
]
## Hand-placed trees around Shelby Farms park (lake tiles stay clear).
## (Several used to sit on Kirby Pkwy / Cordova Rd asphalt.)
const SHELBY_TREES: Array[Vector2i] = [
	Vector2i(99, 27), Vector2i(106, 27), Vector2i(98, 29), Vector2i(107, 29),
	Vector2i(98, 32), Vector2i(107, 31), Vector2i(99, 33), Vector2i(101, 33),
	Vector2i(104, 33), Vector2i(106, 33),
]
## Kroger sites: Midtown, East Memphis, Germantown. Store box + parking lot
## east of it (parked Altimas + carts are seeded there — see slice6 seeds).
const KROGER_SITES: Array[Vector2i] = [
	# East Memphis store moved off Park Ave / Ridgeway (the old (85, 42) box
	# sat on the asphalt).
	Vector2i(44, 50), Vector2i(82, 45), Vector2i(122, 58),
]

## Landmark footprints: pre-seeded scatter (houses/trees/towers) inside these
## rects is dropped post-generation. Filtering AFTER generation (instead of
## rejecting during sampling) keeps the RNG draw sequence — and therefore every
## OTHER scatter position — identical to pre-landmark builds.
static func landmark_clear_rects() -> Array:
	var rects: Array = [UOFM_RECT, ZOO_RECT, OVERTON_RECT, SHELBY_RECT, AIRPORT_RECT, TOM_LEE_RECT, PYRAMID_PAD]
	for site in KROGER_SITES:
		rects.append(Rect2i(site - Vector2i(1, 1), Vector2i(6, 4)))
	return rects

## Solid (blocked) landmark structures: campus halls, terminal, FedEx, Krogers.
static func landmark_solid_tiles() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.append_array(UOFM_BUILDINGS)
	for d in [Vector2i(0, 0), Vector2i(1, 0)]:
		out.append(AIRPORT_TERMINAL + d)
		out.append(FEDEX_HUB + d)
		for site in KROGER_SITES:
			out.append(site + d)
	out.append_array(zoo_solid_tiles())
	return out

## Zoo structures nav must route around: the lagoon, the two kiosks and the
## two gate pylons (the 2-tile entry between them stays open).
static func zoo_solid_tiles() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(ZOO_LAGOON.position.y, ZOO_LAGOON.end.y):
		for x in range(ZOO_LAGOON.position.x, ZOO_LAGOON.end.x):
			out.append(Vector2i(x, y))
	out.append_array(ZOO_KIOSKS)
	out.append(Vector2i(ZOO_GATE_TILE.x - 2, ZOO_GATE_TILE.y))
	out.append(Vector2i(ZOO_GATE_TILE.x + 1, ZOO_GATE_TILE.y))
	return out

static func zoo_respawn_tile() -> Vector2:
	return ZOO_RESPAWN_TILE

static func enclosure_for_form(form_key: String) -> Rect2i:
	if form_key == FormDefs.MEMPHIS_TIGER:
		return TIGER_ENCLOSURE
	if form_key == FormDefs.MEMPHIS_BEAR:
		return BEAR_ENCLOSURE
	return Rect2i()

static func zoo_enclosure_center(enc: Rect2i) -> Vector2:
	return Vector2(enc.position) + Vector2(enc.size) * 0.5

static func zoo_enclosure_contains(enc: Rect2i, tile: Vector2) -> bool:
	return enc.has_point(Vector2i(int(floor(tile.x)), int(floor(tile.y))))

static func zoo_enclosure_for_tile(tile: Vector2) -> Rect2i:
	if zoo_enclosure_contains(TIGER_ENCLOSURE, tile):
		return TIGER_ENCLOSURE
	if zoo_enclosure_contains(BEAR_ENCLOSURE, tile):
		return BEAR_ENCLOSURE
	return Rect2i()

static func lake_tiles() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var r := int(ceil(SHELBY_LAKE_RADIUS))
	var c := Vector2i(int(SHELBY_LAKE_CENTER.x), int(SHELBY_LAKE_CENTER.y))
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var t := c + Vector2i(dx, dy)
			if Vector2(t) .distance_to(SHELBY_LAKE_CENTER - Vector2(0.5, 0.5)) <= SHELBY_LAKE_RADIUS:
				out.append(t)
	return out

const SCATTER_SEED := 19010 # fixed on purpose — see class docstring

static var _scatter_cache: Dictionary = {}
static var _blocked_cache: Dictionary = {}
static var _tree_cache: Array[Vector2i] = []
static var _house_cache: Array[Vector2i] = []

static func region_name(tile: Vector2) -> String:
	var ti := Vector2i(int(floor(tile.x)), int(floor(tile.y)))
	for r in REGIONS:
		if (r["rect"] as Rect2i).has_point(ti):
			return str(r["name"])
	return "Memphis"

static func is_water(tile: Vector2i) -> bool:
	if tile.x >= RIVER_W:
		return false
	if BRIDGE_RECT.has_point(tile):
		return false
	if MUD_ISLAND_RECT.has_point(tile):
		return false
	return true

const SUBURB_REGION_NAMES := {
	"Bartlett": true, "Cordova": true, "Germantown": true,
	"Collierville": true, "East Memphis": true, "South Memphis": true,
}

static func is_suburb_region(name: String) -> bool:
	return SUBURB_REGION_NAMES.has(name)

static func is_house_snap_region(name: String) -> bool:
	return is_suburb_region(name) or name == "Midtown" or name == "North Memphis"

static func is_road(tile: Vector2i) -> bool:
	for r in ROADS:
		if (r["rect"] as Rect2i).has_point(tile):
			return true
	return false


static func is_pyramid_plaza(tile: Vector2i) -> bool:
	return PYRAMID_PLAZA.has_point(tile)


## World-space / tile-space center of the Pyramid (tile center of PYRAMID_TILE).
static func pyramid_center() -> Vector2:
	return Vector2(PYRAMID_TILE) + Vector2(0.5, 0.5)


## Closest point on the gold bottom-rim square (the plinth edge).
static func nearest_rim_point(from: Vector2) -> Vector2:
	var c := pyramid_center()
	var rel := from - c
	var hx := PYRAMID_RIM_HALF
	var px := clampf(rel.x, -hx, hx)
	var py := clampf(rel.y, -hx, hx)
	var ax := hx - absf(px)
	var ay := hx - absf(py)
	if ax < ay:
		px = hx * signf(px if px != 0.0 else (1.0 if rel.x >= 0.0 else -1.0))
	else:
		py = hx * signf(py if py != 0.0 else (1.0 if rel.y >= 0.0 else -1.0))
	return c + Vector2(px, py)


## True when a tile is on the walkable gold rim (PYRAMID_PAD minus the blocked 3x3 core).
static func is_deposit_rim_tile(tile: Vector2i) -> bool:
	if not PYRAMID_PAD.has_point(tile):
		return false
	if absi(tile.x - PYRAMID_TILE.x) <= 1 and absi(tile.y - PYRAMID_TILE.y) <= 1:
		return false
	return true


## Standing / reach check in tile-space. A walkable pad tile, or close enough
## to the gold perimeter, counts as "on the rim".
static func is_on_deposit_rim(pos: Vector2, reach: float = 1.15) -> bool:
	var ti := Vector2i(int(floor(pos.x)), int(floor(pos.y)))
	if is_deposit_rim_tile(ti):
		return true
	return pos.distance_to(nearest_rim_point(pos)) <= reach


## Walkable rim tile closest to `from` (for Autopilot / the haul arrow).
static func nearest_deposit_tile(from: Vector2) -> Vector2:
	var best := Vector2(DEPOSIT_PAD_TILE)
	var best_d := INF
	for y in range(PYRAMID_PAD.position.y, PYRAMID_PAD.position.y + PYRAMID_PAD.size.y):
		for x in range(PYRAMID_PAD.position.x, PYRAMID_PAD.position.x + PYRAMID_PAD.size.x):
			var ti := Vector2i(x, y)
			if not is_deposit_rim_tile(ti):
				continue
			var d := from.distance_to(Vector2(ti) + Vector2(0.5, 0.5))
			if d < best_d:
				best_d = d
				best = Vector2(ti)
	return best


## True if a respawn/drop may sit here: on the map, not water, not a road, not solid.
static func is_spawn_safe(tile: Vector2i, blocked: Dictionary = {}) -> bool:
	if tile.x < 1 or tile.y < 1 or tile.x > GameConfig.MAP_W - 2 or tile.y > GameConfig.MAP_H - 2:
		return false
	if is_water(tile) or is_road(tile):
		return false
	if blocked.has(tile):
		return false
	return true


## Respawn needs room around the tile so a house/tree/car one step away
## cannot instantly re-kill the player.
static func is_respawn_roomy(tile: Vector2i, blocked: Dictionary = {}) -> bool:
	if not is_spawn_safe(tile, blocked):
		return false
	# Mud Island and the bridge are off-road but trap or expose a fresh spawn to traffic.
	if MUD_ISLAND_RECT.has_point(tile) or BRIDGE_RECT.has_point(tile):
		return false
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var n := tile + Vector2i(dx, dy)
			if is_water(n) or blocked.has(n):
				return false
	return true


## Spiral out from `from` until a spawn-safe tile is found (usually 1 tile off the asphalt).
static func nearest_offroad_tile(from: Vector2, blocked: Dictionary = {}) -> Vector2:
	var start := Vector2i(int(floor(from.x)), int(floor(from.y)))
	if is_spawn_safe(start, blocked):
		return Vector2(start)
	for radius in range(1, 16):
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var tt := start + Vector2i(dx, dy)
				if is_spawn_safe(tt, blocked):
					return Vector2(tt)
	return Vector2(start)


## Nearest tile with clearance around it. Falls back to an off-road tile, then The Dump.
static func nearest_respawn_tile(from: Vector2, blocked: Dictionary = {}) -> Vector2:
	var start := Vector2i(int(floor(from.x)), int(floor(from.y)))
	if is_respawn_roomy(start, blocked):
		return Vector2(start)
	for radius in range(1, 24):
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var tt := start + Vector2i(dx, dy)
				if is_respawn_roomy(tt, blocked):
					return Vector2(tt)
	var off := nearest_offroad_tile(from, blocked)
	if is_spawn_safe(Vector2i(int(floor(off.x)), int(floor(off.y))), blocked):
		return off
	return GameConfig.landfill_spawn_tile()

static func tree_tiles() -> Array[Vector2i]:
	if _tree_cache.is_empty():
		for p in GameConfig.OLD_WORLD_TREES:
			_tree_cache.append(p + GameConfig.OLD_WORLD_OFFSET)
		_tree_cache.append_array(_scatter()["trees"] as Array[Vector2i])
		_tree_cache.append_array(TOM_LEE_TREES)
		_tree_cache.append_array(SHELBY_TREES)
	return _tree_cache

## Cached: is_near_building() walks this list every frame (smoker economy).
static func house_tiles() -> Array[Vector2i]:
	if _house_cache.is_empty():
		for p in GameConfig.OLD_WORLD_BUILDINGS:
			_house_cache.append(p + GameConfig.OLD_WORLD_OFFSET)
		_house_cache.append_array(_scatter()["houses"] as Array[Vector2i])
	return _house_cache

static func tower_tiles() -> Array[Vector2i]:
	return _scatter()["towers"] as Array[Vector2i]


static func shop_tiles() -> Array[Vector2i]:
	return _scatter()["shops"] as Array[Vector2i]

## Water + all solid props, as a Dictionary for O(1) pathfinding lookups.
## (The old Array-based blocked list would make A* crawl at this tile count.)
static func blocked_tiles() -> Dictionary:
	if not _blocked_cache.is_empty():
		return _blocked_cache
	var blocked: Dictionary = {}
	for y in GameConfig.MAP_H:
		for x in RIVER_W:
			var t := Vector2i(x, y)
			if is_water(t):
				blocked[t] = true
	for t in tree_tiles():
		blocked[t] = true
	for t in house_tiles():
		blocked[t] = true
	for t in tower_tiles():
		blocked[t] = true
	for t in shop_tiles():
		blocked[t] = true
	for t in landmark_solid_tiles():
		blocked[t] = true
	for t in lake_tiles():
		blocked[t] = true
	# The Pyramid occupies a wide pad — block the center + immediate ring.
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			blocked[PYRAMID_TILE + Vector2i(dx, dy)] = true
	_blocked_cache = blocked
	return blocked

static func _scatter() -> Dictionary:
	if not _scatter_cache.is_empty():
		return _scatter_cache
	var rng := RandomNumberGenerator.new()
	rng.seed = SCATTER_SEED
	var used: Dictionary = {}
	var trees: Array[Vector2i] = []
	var houses: Array[Vector2i] = []
	var towers: Array[Vector2i] = []
	for dy in range(PYRAMID_PAD.size.y):
		for dx in range(PYRAMID_PAD.size.x):
			used[PYRAMID_PAD.position + Vector2i(dx, dy)] = true
	for t in OVERTON_PARK_TREES:
		used[t] = true
	# Street-snapped suburban / midtown lots first so trees never land on them.
	_register_street_house_lots(used, houses)
	var shops: Array[Vector2i] = []
	_register_city_buildings(used, towers, shops)
	# Fixed iteration order keeps generation deterministic across clients.
	for spec in SCATTER_SPECS:
		var rect: Rect2i = spec["rect"]
		_fill(rng, rect, int(spec.get("houses", 0)), houses, used)
		_fill(rng, rect, int(spec.get("trees", 0)), trees, used)
		_fill(rng, rect, int(spec.get("towers", 0)), towers, used)
	# Landmarks claim their footprints AFTER generation (see landmark_clear_rects).
	var clear := landmark_clear_rects()
	var kept_trees := _outside_rects(trees, clear)
	kept_trees.append_array(OVERTON_PARK_TREES)
	_scatter_cache = {
		"trees": kept_trees,
		"houses": _outside_rects(houses, clear),
		"towers": _outside_rects(towers, clear),
		"shops": _outside_rects(shops, clear),
	}
	return _scatter_cache

static func _outside_rects(tiles: Array[Vector2i], rects: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for t in tiles:
		var inside := false
		for r in rects:
			if (r as Rect2i).has_point(t):
				inside = true
				break
		if not inside:
			out.append(t)
	return out

static func _fill(rng: RandomNumberGenerator, rect: Rect2i, count: int, out: Array[Vector2i], used: Dictionary) -> void:
	var placed := 0
	var attempts := 0
	while placed < count and attempts < count * 60:
		attempts += 1
		var t := Vector2i(
			rng.randi_range(rect.position.x, rect.end.x - 1),
			rng.randi_range(rect.position.y, rect.end.y - 1)
		)
		if used.has(t) or is_water(t) or is_road(t) or OLD_WORLD_RECT.has_point(t):
			continue
		# Keep a 1-tile orthogonal gap so scatter never walls off a path.
		var crowded := false
		for n in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if used.has(t + n):
				crowded = true
				break
		if crowded:
			continue
		used[t] = true
		out.append(t)
		placed += 1


## Facing cache: house tile -> Vector2i direction toward the street it faces.
static var _house_face: Dictionary = {}

# Big front / side / back yards: ~65% fewer houses than the packed 821-lot pass,
# with a 2-tile lawn + driveway strip in front and generous side spacing.
const LOT_STEP := 6
const LOT_SETBACK := 4
const LOT_BACK := 1
const LOT_SIDE := 2

static func house_face_dir(tile: Vector2i) -> Vector2i:
	if _scatter().is_empty():
		pass
	if _house_face.has(tile):
		return _house_face[tile]
	return _nearest_road_dir(tile)


## Yaw that turns a -Z-fronted mesh toward `d` (the street it faces).
## Godot Y rotation maps (0,0,-1) to (-sin a, 0, -cos a): +X needs -PI/2.
## (Before Dec 5 the E/W cases were swapped, so east/west-facing houses and
## shops showed their backs to the street and their driveways, mailboxes and
## hedges were planted behind the house.)
static func face_yaw_for_dir(d: Vector2i) -> float:
	if d.x > 0:
		return -PI * 0.5
	if d.x < 0:
		return PI * 0.5
	if d.y > 0:
		return PI
	return 0.0


static func house_face_yaw(tile: Vector2i) -> float:
	return face_yaw_for_dir(house_face_dir(tile))


static func house_driveway_tile(house: Vector2i) -> Vector2i:
	# Street end of the front-yard driveway — far enough from the house
	# collider that Become + drive-off never instant-crashes.
	var d := house_face_dir(house)
	if d == Vector2i.ZERO:
		return house
	return house + d * (LOT_SETBACK - 1)


static func house_curb_tile(house: Vector2i) -> Vector2i:
	# A curb slot just beside the street-end driveway, still off the asphalt.
	var d := house_face_dir(house)
	if d == Vector2i.ZERO:
		return house
	var side := Vector2i(-d.y, d.x)
	return house + d * (LOT_SETBACK - 1) + side


static func parked_vehicle_yaw(tile: Vector2) -> float:
	var ti := Vector2i(int(floor(tile.x)), int(floor(tile.y)))
	var neighbors: Array[Vector2i] = [
		Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)
	]
	for n in neighbors:
		var h: Vector2i = ti - n
		if _house_face.has(h) and (house_driveway_tile(h) == ti or house_curb_tile(h) == ti or h == ti):
			return house_face_yaw(h)
	# Align parallel to the nearest road.
	var d := _nearest_road_dir(ti)
	if d.x != 0:
		return 0.0 if (absi(hash(ti)) % 2 == 0) else PI
	if d.y != 0:
		return PI * 0.5 if (absi(hash(ti)) % 2 == 0) else -PI * 0.5
	return float(absi(hash(ti)) % 6283) * 0.001


static func _nearest_road_dir(tile: Vector2i) -> Vector2i:
	for radius in range(1, 7):
		for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
			if is_road(tile + d * radius):
				return d
	return Vector2i(0, 1)


static func _tile_in_map(t: Vector2i) -> bool:
	return t.x >= 1 and t.y >= 1 and t.x <= GameConfig.MAP_W - 2 and t.y <= GameConfig.MAP_H - 2


static func _lot_reserved(house: Vector2i, face: Vector2i) -> Array[Vector2i]:
	# Reserve the house footprint and the front-yard / driveway tiles so
	# trees and other lots never land on them. Side and back spacing comes
	# from LOT_STEP / LOT_SETBACK so tight blocks still get houses.
	var out: Array[Vector2i] = [house]
	for i in range(1, LOT_SETBACK):
		out.append(house + face * i)
	return out


static func _lot_ok(house: Vector2i, face: Vector2i, used: Dictionary) -> bool:
	if face == Vector2i.ZERO:
		return false
	var drive: Vector2i = house + face * (LOT_SETBACK - 1)
	if not is_road(drive + face):
		return false
	var reserved: Array[Vector2i] = _lot_reserved(house, face)
	for t in reserved:
		if not _tile_in_map(t):
			return false
		if used.has(t) or is_water(t) or is_road(t):
			return false
		if OLD_WORLD_RECT.has_point(t) or GameConfig.LANDFILL_RECT.has_point(t):
			return false
		for r in landmark_clear_rects():
			if (r as Rect2i).has_point(t):
				return false
	return true


static func _register_street_house_lots(used: Dictionary, houses: Array[Vector2i]) -> void:
	_house_face.clear()
	for road in ROADS:
		if str(road.get("kind", "")) != "street":
			continue
		var rect: Rect2i = road["rect"]
		var horizontal := rect.size.x >= rect.size.y
		if horizontal:
			var y0 := rect.position.y
			var y1 := rect.position.y + rect.size.y - 1
			var x := rect.position.x + 1
			while x < rect.position.x + rect.size.x - 1:
				for side in [-1, 1]:
					var edge := y0 if side < 0 else y1
					var face := Vector2i(0, -side)
					var house := Vector2i(x, edge + side * LOT_SETBACK)
					if not is_house_snap_region(region_name(Vector2(house))):
						continue
					if absi(house.x * 7 + house.y) % 5 <= 1:
						continue
					if not _lot_ok(house, face, used):
						continue
					for t in _lot_reserved(house, face):
						used[t] = true
					houses.append(house)
					_house_face[house] = face
				x += LOT_STEP
		else:
			var x0 := rect.position.x
			var x1 := rect.position.x + rect.size.x - 1
			var y := rect.position.y + 1
			while y < rect.position.y + rect.size.y - 1:
				for side in [-1, 1]:
					var edge := x0 if side < 0 else x1
					var face := Vector2i(-side, 0)
					var house := Vector2i(edge + side * LOT_SETBACK, y)
					if not is_house_snap_region(region_name(Vector2(house))):
						continue
					if absi(house.x * 7 + house.y) % 5 <= 1:
						continue
					if not _lot_ok(house, face, used):
						continue
					for t in _lot_reserved(house, face):
						used[t] = true
					houses.append(house)
					_house_face[house] = face
				y += LOT_STEP


## Facing cache for downtown / midtown towers and shops (tile -> toward street).
static var _city_face: Dictionary = {}


static func is_city_region(name: String) -> bool:
	return name == "Downtown" or name == "Midtown"


static func city_face_dir(tile: Vector2i) -> Vector2i:
	if _scatter().is_empty():
		pass
	if _city_face.has(tile):
		return _city_face[tile]
	return _nearest_road_dir(tile)


static func city_face_yaw(tile: Vector2i) -> float:
	return face_yaw_for_dir(city_face_dir(tile))


static func _urban_reserved(tile: Vector2i, face: Vector2i, side_span: int, back: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = [tile]
	out.append(tile + face)  # sidewalk strip toward the street
	for i in range(1, back + 1):
		out.append(tile - face * i)
	return out


static func _urban_lot_ok(tile: Vector2i, face: Vector2i, used: Dictionary, side_span: int, back: int) -> bool:
	if face == Vector2i.ZERO or not _tile_in_map(tile):
		return false
	if not is_road(tile + face * URBAN_SETBACK):
		return false
	for t in _urban_reserved(tile, face, side_span, back):
		if not _tile_in_map(t):
			return false
		if used.has(t) or is_water(t) or is_road(t):
			return false
		if OLD_WORLD_RECT.has_point(t) or GameConfig.LANDFILL_RECT.has_point(t):
			return false
		for r in landmark_clear_rects():
			if (r as Rect2i).has_point(t):
				return false
	return true


const URBAN_SETBACK := 2
const CITY_STEP := 5


static func _register_city_buildings(used: Dictionary, towers: Array[Vector2i], shops: Array[Vector2i]) -> void:
	_city_face.clear()
	for road in ROADS:
		if str(road.get("kind", "")) != "street":
			continue
		var rect: Rect2i = road["rect"]
		var horizontal := rect.size.x >= rect.size.y
		if horizontal:
			var y0 := rect.position.y
			var y1 := rect.position.y + rect.size.y - 1
			var x := rect.position.x + 2
			while x < rect.position.x + rect.size.x - 2:
				for side in [-1, 1]:
					var edge := y0 if side < 0 else y1
					var face := Vector2i(0, -side)
					var tile := Vector2i(x, edge + side * URBAN_SETBACK)
					_try_city_lot(tile, face, side < 0, used, towers, shops)
				x += CITY_STEP
		else:
			var x0 := rect.position.x
			var x1 := rect.position.x + rect.size.x - 1
			var y := rect.position.y + 2
			while y < rect.position.y + rect.size.y - 2:
				for side in [-1, 1]:
					var edge := x0 if side < 0 else x1
					var face := Vector2i(-side, 0)
					var tile := Vector2i(edge + side * URBAN_SETBACK, y)
					# Prefer the west side (smaller x, side < 0) as the "back" edge.
					_try_city_lot(tile, face, side < 0, used, towers, shops)
				y += CITY_STEP
	# Guaranteed downtown / midtown towers so the skyline reads clearly even
	# when auto-placement on tight blocks is sparse.
	var curated: Array[Vector2i] = [
		Vector2i(18, 22), Vector2i(23, 22), Vector2i(32, 22),
		Vector2i(18, 26), Vector2i(24, 26), Vector2i(30, 26),
		Vector2i(19, 37), Vector2i(24, 37), Vector2i(30, 37),
		Vector2i(24, 41), Vector2i(19, 45), Vector2i(30, 45),
		Vector2i(40, 22), Vector2i(40, 32), Vector2i(40, 40),
		Vector2i(36, 26), Vector2i(54, 26),
		Vector2i(40, 37), Vector2i(58, 37),
		Vector2i(53, 36), Vector2i(53, 44), Vector2i(53, 52),
	]
	for tile in curated:
		if is_pyramid_plaza(tile):
			continue
		if used.has(tile) or is_road(tile) or is_water(tile) or not _tile_in_map(tile):
			continue
		if OLD_WORLD_RECT.has_point(tile) or GameConfig.LANDFILL_RECT.has_point(tile):
			continue
		var blocked_lm := false
		for r in landmark_clear_rects():
			if (r as Rect2i).has_point(tile):
				blocked_lm = true
				break
		if blocked_lm or not is_city_region(region_name(Vector2(tile))):
			continue
		var face: Vector2i = _nearest_road_dir(tile)
		used[tile] = true
		if face != Vector2i.ZERO:
			used[tile + face] = true
			_city_face[tile] = face
		towers.append(tile)


static func _try_city_lot(tile: Vector2i, face: Vector2i, is_back_edge: bool, used: Dictionary, towers: Array[Vector2i], shops: Array[Vector2i]) -> void:
	var region := region_name(Vector2(tile))
	if not is_city_region(region):
		return
	var hsh := absi(tile.x * 131 + tile.y * 17)
	# Leave plazas / empty lots so downtown and midtown stay readable.
	if hsh % 4 == 0:
		return
	var want_tower := false
	var want_shop := false
	if region == "Downtown":
		# Tall towers prefer the north/west (back) edge; shops fill the other side.
		if is_back_edge and hsh % 3 != 1:
			want_tower = true
		elif not is_back_edge:
			want_shop = true
		elif hsh % 5 == 0:
			want_shop = true
	else:
		# Midtown: mostly low shops, a few brick mid-rises, plenty of gaps.
		if hsh % 6 == 0:
			want_tower = true
		elif hsh % 3 != 0:
			want_shop = true
	if not want_tower and not want_shop:
		return
	var side_span := 2 if want_tower else 1
	var back := 1 if want_tower else 0
	if not _urban_lot_ok(tile, face, used, side_span, back):
		return
	for t in _urban_reserved(tile, face, side_span, back):
		used[t] = true
	_city_face[tile] = face
	if want_tower:
		towers.append(tile)
	else:
		shops.append(tile)


## True when a parked vehicle can sit on `tile` without overlapping a house,
## tower, shop, tree, or other blocked prop. The tile itself must not be a
## road (traffic would plow into a parked car). Neighboring roads / open
## front-yard lawn are allowed. Building clearance is 2.75 tiles so a
## Become-and-drive-away (Karen 0.6 + house 0.9, plus the first movement)
## cannot clip a wall; trees use 2.15 (smaller collider).
const VEHICLE_BUILDING_CLEAR := 2.75
const VEHICLE_TREE_CLEAR := 2.15

static func vehicle_tile_clear(tile: Vector2i) -> bool:
	var blocked := blocked_tiles()
	if blocked.has(tile) or is_water(tile) or is_road(tile) or is_pyramid_plaza(tile):
		return false
	# Immediate 8-neighbors must not be a house / tower / shop / tree / landmark.
	var dirs: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
	]
	for d in dirs:
		var n: Vector2i = tile + d
		if is_road(n):
			continue
		if blocked.has(n):
			return false
	var center := Vector2(tile)
	for b in house_tiles():
		if center.distance_to(Vector2(b)) < VEHICLE_BUILDING_CLEAR:
			return false
	for b in tower_tiles():
		if center.distance_to(Vector2(b)) < VEHICLE_BUILDING_CLEAR:
			return false
	for b in shop_tiles():
		if center.distance_to(Vector2(b)) < VEHICLE_BUILDING_CLEAR:
			return false
	for b in landmark_solid_tiles():
		if center.distance_to(Vector2(b)) < VEHICLE_BUILDING_CLEAR:
			return false
	for b in tree_tiles():
		if center.distance_to(Vector2(b)) < VEHICLE_TREE_CLEAR:
			return false
	return true


# ---------------------------------------------------------------------------
# Street hygiene (Dec 5): nothing decorative or seeded may sit on asphalt.
# ---------------------------------------------------------------------------

## Types that legitimately live ON the road (hazards painted into a lane).
const ROAD_OK_TYPES := {"pothole": true, "cone": true}
const PARKED_VEHICLE_TYPES := {"altima": true, "charger": true, "truck": true, "karen": true, "bus": true, "cart": true}

static func _tile_of(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x)), int(floor(p.y)))


## True when a prop of `radius` (world units) centered at world xz `p` stays
## off every road, the river, the Pyramid plaza and solid tiles. World xz and
## tile space share units (TILE_SIZE 1): tile t spans [t, t+1).
static func prop_spot_ok(p: Vector2, radius: float = 0.25, allow_blocked: bool = false) -> bool:
	var pts: Array[Vector2] = [p]
	if radius > 0.0:
		pts.append_array([p + Vector2(radius, 0), p - Vector2(radius, 0),
			p + Vector2(0, radius), p - Vector2(0, radius)])
	var blocked := blocked_tiles()
	for q in pts:
		var t := _tile_of(q)
		if not _tile_in_map(t) or is_road(t) or is_water(t) or is_pyramid_plaza(t):
			return false
		if not allow_blocked and blocked.has(t):
			return false
	return true


## True when a world_objects row of `type_key` may rest on `tile` (tile space).
static func object_tile_ok(type_key: String, tile: Vector2) -> bool:
	if ROAD_OK_TYPES.has(type_key):
		return true
	var t := _tile_of(tile)
	if not _tile_in_map(t) or is_road(t) or is_water(t) or is_pyramid_plaza(t):
		return false
	if TIGER_ENCLOSURE.has_point(t) or BEAR_ENCLOSURE.has_point(t):
		return false
	if PARKED_VEHICLE_TYPES.has(type_key) and in_car_free_park(t):
		return false
	return not blocked_tiles().has(t)


## Fenced parks / campus where no car is ever parked (Zoo, Overton, Shelby
## Farms, UofM, Tom Lee).
static func in_car_free_park(t: Vector2i) -> bool:
	for r in [ZOO_RECT, OVERTON_RECT, SHELBY_RECT, UOFM_RECT, TOM_LEE_RECT]:
		if (r as Rect2i).has_point(t):
			return true
	return false


## Off-road tile right beside a road (a curb slot) nearest to `from`, for a
## parked vehicle. Prefers slots with full building/tree clearance; falls back
## to any open off-road tile so we never return asphalt.
static func nearest_curb_tile(from: Vector2, max_radius: int = 8) -> Vector2:
	var start := _tile_of(from)
	var fallback := Vector2(-1, -1)
	var blocked := blocked_tiles()
	for radius in range(0, max_radius + 1):
		var best := Vector2(-1, -1)
		var best_d := INF
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var t := start + Vector2i(dx, dy)
				if not _tile_in_map(t) or is_road(t) or is_water(t) or is_pyramid_plaza(t) or blocked.has(t):
					continue
				if GameConfig.LANDFILL_RECT.has_point(t) or in_car_free_park(t):
					continue
				if TIGER_ENCLOSURE.has_point(t) or BEAR_ENCLOSURE.has_point(t):
					continue
				var beside_road := false
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if is_road(t + d):
						beside_road = true
						break
				if not beside_road:
					if fallback.x < 0:
						fallback = Vector2(t)
					continue
				var dist := from.distance_to(Vector2(t) + Vector2(0.5, 0.5))
				if dist < best_d and vehicle_tile_clear(t):
					best_d = dist
					best = Vector2(t)
				elif fallback.x < 0:
					fallback = Vector2(t)
		if best.x >= 0:
			return best
	if fallback.x >= 0:
		return fallback
	return nearest_offroad_tile(from, blocked)


## Where a world_objects row should rest so it never sits on a road: vehicles
## snap to a curb slot, everything else to the nearest open off-road tile.
## Returns `tile` unchanged when it is already fine.
static func tidy_object_tile(type_key: String, tile: Vector2) -> Vector2:
	if object_tile_ok(type_key, tile):
		return tile
	if PARKED_VEHICLE_TYPES.has(type_key):
		var c := nearest_curb_tile(tile)
		if object_tile_ok(type_key, c):
			return c
	# Nearest tile this type may rest on (spiral out from the original tile).
	var start := _tile_of(tile)
	for radius in range(1, 24):
		var best := Vector2i(-1, -1)
		var best_d := INF
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var t := start + Vector2i(dx, dy)
				if not object_tile_ok(type_key, Vector2(t)):
					continue
				var d := Vector2(t).distance_squared_to(Vector2(start))
				if d < best_d:
					best_d = d
					best = t
		if best.x >= 0:
			return Vector2(best)
	return nearest_offroad_tile(tile, blocked_tiles())


## Deterministic per-house yard props: [{kind, pos (world), yaw, radius}].
## Shared by WorldMap and scripts/debug/layout_audit.gd (kept here, not in
## WorldMap, so the headless audit loads it without autoloads). `radius` is the
## footprint _add_prop checks against roads / solid tiles (driveways: center
## only — flat paving meets the curb on purpose, but never sits on asphalt).
static func suburb_dressing_plan() -> Array:
	var out: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = SCATTER_SEED + 77
	var house_i := 0
	for pos in house_tiles():
		var region := region_name(Vector2(pos))
		if not is_house_snap_region(region):
			continue
		if GameConfig.LANDFILL_RECT.has_point(pos):
			continue
		house_i += 1
		var wp := GameConfig.tile_to_world(Vector2(pos))
		var yaw := house_face_yaw(pos)
		var forward := Vector3(0, 0, -1).rotated(Vector3.UP, yaw)
		var right := Vector3(1, 0, 0).rotated(Vector3.UP, yaw)
		var drive_len := float(LOT_SETBACK) - 0.85
		# Driveway from the front door across the front yard to the curb.
		out.append({"kind": "driveway", "pos": wp + forward * (0.55 + drive_len * 0.5), "yaw": yaw, "radius": 0.0})
		# Mailbox at the street end of the driveway, on the lawn by the sidewalk.
		out.append({"kind": "mailbox", "pos": wp + forward * (float(LOT_SETBACK) - 1.15) - right * 0.7, "yaw": yaw, "radius": 0.15})
		# Every rng draw happens whether or not the prop survives the road
		# check, so the dressing stays identical on every client.
		var r_hedge := rng.randf()
		var r_fence := rng.randf()
		var r_picnic := rng.randf()
		var r_bbq := rng.randf()
		if r_hedge < 0.22:
			out.append({"kind": "hedge", "pos": wp + right * 2.0 - forward * 0.2, "yaw": yaw, "radius": 0.45})
		if r_fence < 0.16:
			out.append({"kind": "fence", "alt": house_i % 2 == 0, "pos": wp - forward * 1.6 + right * 0.4, "yaw": yaw + PI * 0.5, "radius": 0.5})
		if r_picnic < 0.10:
			out.append({"kind": "picnic", "pos": wp - forward * 1.6 - right * 1.4, "yaw": yaw, "radius": 0.4})
		elif r_bbq < 0.12:
			out.append({"kind": "bbq", "pos": wp - forward * 1.5 - right * 1.2, "yaw": yaw, "radius": 0.3})
		if house_i % 8 == 0:
			out.append({"kind": "yard_lamp", "pos": wp + forward * 1.4 + right * 1.8, "yaw": yaw, "radius": 0.2})
	return out
