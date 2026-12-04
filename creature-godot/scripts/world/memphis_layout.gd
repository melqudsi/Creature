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
	{"name": "Poplar Ave", "rect": Rect2i(16, 34, 140, 2), "kind": "street"},
	# Union / Madison are split around PYRAMID_PLAZA so no asphalt or NPC
	# traffic cuts through the Pyramid or the deposit pad.
	{"name": "Union Ave", "rect": Rect2i(16, 28, 7, 2), "kind": "street"},
	{"name": "Union Ave", "rect": Rect2i(33, 28, 29, 2), "kind": "street"},
	{"name": "Madison Ave", "rect": Rect2i(16, 24, 7, 2), "kind": "street"},
	{"name": "Madison Ave", "rect": Rect2i(33, 24, 27, 2), "kind": "street"},
	{"name": "Beale St", "rect": Rect2i(16, 31, 18, 2), "kind": "street"},
	{"name": "Cooper St", "rect": Rect2i(50, 30, 2, 28), "kind": "street"},
	# Walnut Grove reaches back to E Parkway, which ties it into Union (they
	# connect in the real world; previously disconnected in-game).
	{"name": "Walnut Grove Rd", "rect": Rect2i(60, 24, 70, 2), "kind": "street"},
	{"name": "E Parkway", "rect": Rect2i(60, 24, 2, 6), "kind": "street"},
	{"name": "Summer Ave", "rect": Rect2i(16, 8, 95, 2), "kind": "street"},
	{"name": "Stage Rd", "rect": Rect2i(72, 4, 76, 2), "kind": "street"},
	# Front St sits 4 tiles east of Riverside so sidewalks + a row of Downtown
	# buildings fit between the two (they used to touch).
	{"name": "Front St", "rect": Rect2i(21, 20, 2, 28), "kind": "street"},
	{"name": "Riverside Dr", "rect": Rect2i(15, 20, 2, 32), "kind": "street"},
	{"name": "Elvis Presley Blvd", "rect": Rect2i(54, 58, 2, 54), "kind": "street"},
	{"name": "Winchester Rd", "rect": Rect2i(24, 76, 136, 2), "kind": "street"},
	{"name": "Germantown Rd", "rect": Rect2i(118, 18, 2, 72), "kind": "street"},
	{"name": "Houston Levee Rd", "rect": Rect2i(144, 18, 2, 94), "kind": "street"},
	# Lamar Ave is diagonal in the real world — approximated as a 3-segment
	# staircase from Union down to Winchester. Pothole country.
	{"name": "Lamar Ave", "rect": Rect2i(38, 30, 2, 14), "kind": "street"},
	{"name": "Lamar Ave", "rect": Rect2i(38, 44, 26, 2), "kind": "street"},
	{"name": "Lamar Ave", "rect": Rect2i(62, 46, 2, 30), "kind": "street"},
	# --- Suburban residential side streets (connect to the avenues / interstates) ---
	# Bartlett (north of I-40)
	{"name": "Bartlett St", "rect": Rect2i(80, 0, 2, 18), "kind": "street"},
	{"name": "Bartlett St", "rect": Rect2i(92, 0, 2, 18), "kind": "street"},
	{"name": "Elmore Rd", "rect": Rect2i(104, 0, 2, 18), "kind": "street"},
	{"name": "Appling Rd", "rect": Rect2i(128, 0, 2, 18), "kind": "street"},
	{"name": "Brunswick Rd", "rect": Rect2i(138, 0, 2, 18), "kind": "street"},
	{"name": "Yale Rd", "rect": Rect2i(70, 12, 90, 2), "kind": "street"},
	{"name": "Bartlett Cv", "rect": Rect2i(82, 14, 10, 2), "kind": "street"},
	# East Memphis
	{"name": "Mendenhall Rd", "rect": Rect2i(76, 18, 2, 40), "kind": "street"},
	{"name": "Ridgeway Rd", "rect": Rect2i(88, 18, 2, 40), "kind": "street"},
	{"name": "Kirby Pkwy", "rect": Rect2i(96, 18, 2, 40), "kind": "street"},
	{"name": "Park Ave", "rect": Rect2i(70, 42, 30, 2), "kind": "street"},
	{"name": "Quince Rd", "rect": Rect2i(70, 50, 30, 2), "kind": "street"},
	# Cordova (I-40 to Poplar)
	{"name": "Cordova Rd", "rect": Rect2i(108, 18, 2, 18), "kind": "street"},
	{"name": "Trinity Rd", "rect": Rect2i(128, 18, 2, 18), "kind": "street"},
	{"name": "Berryhill Rd", "rect": Rect2i(152, 18, 2, 18), "kind": "street"},
	{"name": "Dexter Rd", "rect": Rect2i(100, 30, 60, 2), "kind": "street"},
	{"name": "Cordova Cv", "rect": Rect2i(130, 26, 8, 2), "kind": "street"},
	# Germantown (the big empty stretch between Poplar and Winchester)
	{"name": "Farmington Blvd", "rect": Rect2i(100, 44, 60, 2), "kind": "street"},
	{"name": "Poplar Estates", "rect": Rect2i(100, 54, 60, 2), "kind": "street"},
	{"name": "Forest Hill Irene", "rect": Rect2i(100, 64, 60, 2), "kind": "street"},
	{"name": "West St", "rect": Rect2i(108, 34, 2, 42), "kind": "street"},
	{"name": "Hacks Cross Rd", "rect": Rect2i(128, 34, 2, 42), "kind": "street"},
	{"name": "Johnson Rd", "rect": Rect2i(136, 34, 2, 42), "kind": "street"},
	{"name": "Red Banks Rd", "rect": Rect2i(152, 34, 2, 42), "kind": "street"},
	{"name": "Germantown Cv", "rect": Rect2i(110, 48, 8, 2), "kind": "street"},
	# Collierville (Winchester to the south edge)
	{"name": "West St S", "rect": Rect2i(108, 76, 2, 36), "kind": "street"},
	{"name": "Hacks Cross S", "rect": Rect2i(128, 76, 2, 36), "kind": "street"},
	{"name": "Byhalia Rd", "rect": Rect2i(136, 76, 2, 36), "kind": "street"},
	{"name": "Red Banks S", "rect": Rect2i(152, 76, 2, 36), "kind": "street"},
	{"name": "South St", "rect": Rect2i(100, 84, 60, 2), "kind": "street"},
	{"name": "Shelton Rd", "rect": Rect2i(100, 100, 60, 2), "kind": "street"},
	{"name": "Collierville Cv", "rect": Rect2i(130, 88, 8, 2), "kind": "street"},
	# South Memphis residential (avoid the airport + The Dump)
	{"name": "Lauderdale St", "rect": Rect2i(32, 56, 2, 40), "kind": "street"},
	{"name": "Person Ave", "rect": Rect2i(42, 56, 2, 54), "kind": "street"},
	{"name": "Getwell Rd", "rect": Rect2i(64, 56, 2, 20), "kind": "street"},
	{"name": "Perkins Rd", "rect": Rect2i(82, 58, 2, 18), "kind": "street"},
	{"name": "Hickory Hill", "rect": Rect2i(92, 58, 2, 18), "kind": "street"},
	{"name": "Raines Rd", "rect": Rect2i(16, 64, 84, 2), "kind": "street"},
	{"name": "Shelby Dr", "rect": Rect2i(30, 84, 28, 2), "kind": "street"},
	{"name": "Holmes Rd", "rect": Rect2i(30, 108, 70, 2), "kind": "street"},
	{"name": "Whitehaven Ct", "rect": Rect2i(34, 68, 8, 2), "kind": "street"},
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

## Overton Park: trees east of the zoo (not inside the zoo footprint).
const OVERTON_PARK_TREES: Array[Vector2i] = [
	Vector2i(58, 21), Vector2i(60, 22), Vector2i(62, 21),
	Vector2i(58, 23), Vector2i(61, 23), Vector2i(63, 22),
]

# ---------------------------------------------------------------------------
# Landmarks (Slice 6): U of M, Shelby Farms, the Zoo, the Airport + FedEx hub,
# Krogers, Tom Lee Park. Positions approximate the real layout.
# ---------------------------------------------------------------------------

const UOFM_RECT := Rect2i(56, 37, 7, 5)          # south of Poplar, east Midtown
const UOFM_BUILDINGS: Array[Vector2i] = [
	Vector2i(58, 38), Vector2i(61, 38), Vector2i(59, 40),
]
const ZOO_RECT := Rect2i(46, 20, 11, 9)             # expanded north, still south of I-40
const ZOO_GATE_TILE := Vector2i(51, 25)             # centered entrance wall/gate
const TIGER_ENCLOSURE := Rect2i(47, 21, 4, 4)       # west pen — south opening to walkway
const BEAR_ENCLOSURE := Rect2i(52, 21, 4, 4)        # east pen — south opening to walkway
const ZOO_WALKWAY := Rect2i(51, 21, 1, 6)           # center lane between pens and gate
const ZOO_RESPAWN_TILE := Vector2(51.0, 22.5)
const SHELBY_RECT := Rect2i(96, 26, 13, 9)       # off Walnut Grove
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
const SHELBY_TREES: Array[Vector2i] = [
	Vector2i(97, 27), Vector2i(99, 27), Vector2i(106, 27), Vector2i(108, 28),
	Vector2i(96, 29), Vector2i(96, 32), Vector2i(108, 30), Vector2i(108, 33),
	Vector2i(97, 33), Vector2i(100, 33), Vector2i(105, 33), Vector2i(107, 33),
]
## Kroger sites: Midtown, East Memphis, Germantown. Store box + parking lot
## east of it (parked Altimas + carts are seeded there — see slice6 seeds).
const KROGER_SITES: Array[Vector2i] = [
	Vector2i(44, 50), Vector2i(85, 42), Vector2i(122, 58),
]

## Landmark footprints: pre-seeded scatter (houses/trees/towers) inside these
## rects is dropped post-generation. Filtering AFTER generation (instead of
## rejecting during sampling) keeps the RNG draw sequence — and therefore every
## OTHER scatter position — identical to pre-landmark builds.
static func landmark_clear_rects() -> Array:
	var rects: Array = [UOFM_RECT, ZOO_RECT, SHELBY_RECT, AIRPORT_RECT, TOM_LEE_RECT, PYRAMID_PAD]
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
	return out

static func zoo_respawn_tile() -> Vector2:
	return ZOO_RESPAWN_TILE

static func enclosure_for_form(form_key: String) -> Rect2i:
	if form_key == FormDefs.MEMPHIS_TIGER:
		return TIGER_ENCLOSURE
	if form_key == FormDefs.MEMPHIS_BEAR:
		return BEAR_ENCLOSURE
	return Rect2i()

## Pen fences with explicit south-side openings so players/animals can pass.
## Segments are in world tile coordinates (same space as ground quads).
static func zoo_fence_segments() -> Array:
	var segs: Array = []
	for enc in [TIGER_ENCLOSURE, BEAR_ENCLOSURE]:
		var x0 := float(enc.position.x)
		var x1 := float(enc.end.x)
		var y0 := float(enc.position.y)
		var y1 := float(enc.end.y)
		var gap_center := (x0 + x1) * 0.5
		var gap_half := 0.45
		# North full span.
		segs.append([Vector3(x0, 0, y0), Vector3(x1, 0, y0)])
		# West + east full spans.
		segs.append([Vector3(x0, 0, y0), Vector3(x0, 0, y1)])
		segs.append([Vector3(x1, 0, y0), Vector3(x1, 0, y1)])
		# South split into two rails with a center opening.
		segs.append([Vector3(x0, 0, y1), Vector3(gap_center - gap_half, 0, y1)])
		segs.append([Vector3(gap_center + gap_half, 0, y1), Vector3(x1, 0, y1)])
	# Center divider/walkway rail keeps the pens visually separate.
	var wx := float(ZOO_WALKWAY.position.x)
	var wy0 := float(ZOO_WALKWAY.position.y)
	var wy1 := float(ZOO_WALKWAY.end.y)
	segs.append([Vector3(wx, 0, wy0), Vector3(wx, 0, wy1)])
	segs.append([Vector3(wx + 1.0, 0, wy0), Vector3(wx + 1.0, 0, wy1)])
	return segs

static func zoo_pen_posts() -> Array:
	# Corner posts + opening-edge posts (no floating spheres).
	var posts: Array = []
	for enc in [TIGER_ENCLOSURE, BEAR_ENCLOSURE]:
		var x0 := float(enc.position.x)
		var x1 := float(enc.end.x)
		var y0 := float(enc.position.y)
		var y1 := float(enc.end.y)
		var gap_center := (x0 + x1) * 0.5
		var gap_half := 0.45
		posts.append(Vector3(x0, 0, y0))
		posts.append(Vector3(x1, 0, y0))
		posts.append(Vector3(x0, 0, y1))
		posts.append(Vector3(x1, 0, y1))
		posts.append(Vector3(gap_center - gap_half, 0, y1))
		posts.append(Vector3(gap_center + gap_half, 0, y1))
	return posts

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
		trees.append(t)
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
	_scatter_cache = {
		"trees": _outside_rects(trees, clear),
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


static func house_face_yaw(tile: Vector2i) -> float:
	var d := house_face_dir(tile)
	if d.x > 0:
		return PI * 0.5
	if d.x < 0:
		return -PI * 0.5
	if d.y > 0:
		return PI
	return 0.0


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
	var d := city_face_dir(tile)
	if d.x > 0:
		return PI * 0.5
	if d.x < 0:
		return -PI * 0.5
	if d.y > 0:
		return PI
	return 0.0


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
