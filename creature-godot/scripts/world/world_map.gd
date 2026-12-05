class_name WorldMap
extends Node3D

@onready var ground: MeshInstance3D = $Ground
@onready var trees_root: Node3D = $Trees
@onready var creatures_root: Node3D = $Creatures
@onready var click_marker: MeshInstance3D = $ClickMarker

const CREATURE_SCENE := preload("res://scenes/units/creature.tscn")

var _remote_by_user: Dictionary = {} # user_id -> Creature
var _buildings_root: Node3D
var _objects_root: Node3D
var _last_remote_log := Vector2i(-1, -1)

## Shared/persistent interactive world objects (Fix 3).
## `_shared_objects` maps a Supabase world_objects row id -> its WorldObject node.
## `_fallback_interactive` holds the client-config objects we build at boot so the
## game works offline / before the table exists; they're swapped out for the
## shared set the first time a world_objects poll succeeds.
## `_known_user_ids` is the set of user_ids seen in the latest creature poll, used
## to decide whether a "possessed" object's controller is still present.
var _shared_objects: Dictionary = {}
var _fallback_interactive: Array[WorldObject] = []
var _shared_active := false
var _known_user_ids: Dictionary = {}
## Anti-flicker: object ids we changed locally (drop/pickup) get a grace window
## during which stale server rows are ignored (the PATCH is still in flight).
## `_tombstones` are ids we deleted locally (combines) — never resurrect those
## from a stale poll, which is what produced duplicate money bags.
var _local_authority: Dictionary = {} # object_id -> expiry msec
var _tombstones: Dictionary = {}      # object_id -> expiry msec

## Active smoke clouds (Slice 3): row id (or local key) -> {pos, until_msec, node}.
## Everything inside a cloud's radius (remote players + loose money) is hidden.
var _smoke_clouds: Dictionary = {}

## Kill-feed rows already toasted (never repeat a broadcast on later polls).
var _kill_events_seen: Dictionary = {}

## Slice 6: scenery trees by tile (claimable via shapeshift), retired home
## tiles already processed, the Pyramid landmark node, and abduction events
## already played.
var _scenery_trees: Dictionary = {}   # Vector2i -> WorldObject
var _tree_homes_done: Dictionary = {} # row id -> true
var _pyramid_obj: WorldObject = null
var _abductions_seen: Dictionary = {}
var _live_blastoff_fx: Array = []
var _live_abduction_fx: Array[Node3D] = []
var _dump_cash_next_ok_msec := 0
const DUMP_CASH_RADIUS_TILES := 12.0
const DUMP_CASH_MIN := 2
const DUMP_CASH_COOLDOWN_MSEC := 35000
## Explosion sync rows already played (transient world_objects type "explosion").
var _explosions_seen: Dictionary = {}
## Chain-reaction guard for the current blast wave (object/creature keys).
var _explosion_chain_guard: Dictionary = {}
var _explosion_chain_depth: int = 0
var _explosion_chain_count: int = 0
const EXPLOSION_CHAIN_MAX := 32

## Slice 7: scenery houses by tile (claimable like trees), retired house home
## tiles, per-player carried loot rows from the latest poll (drives the Steal
## button), and known safe-house claims (owner name -> {id, tile}).
var _scenery_houses: Dictionary = {}     # Vector2i -> WorldObject
var _house_homes_done: Dictionary = {}   # row id -> true
var _carried_rows_by_user: Dictionary = {} # user_id -> Array[{id, tier, type, owner}]
var _safe_houses: Dictionary = {}        # owner name -> {"id": String, "tile": Vector2}

func note_local_authority(object_id: String, secs: float = 6.0) -> void:
	if object_id.is_empty():
		return
	_local_authority[object_id] = Time.get_ticks_msec() + int(secs * 1000.0)

func note_deleted(object_id: String, secs: float = 15.0) -> void:
	if object_id.is_empty():
		return
	_tombstones[object_id] = Time.get_ticks_msec() + int(secs * 1000.0)
	_local_authority.erase(object_id)
	var dead = _shared_objects.get(object_id)
	if dead != null and is_instance_valid(dead):
		dead.queue_free()
	_shared_objects.erase(object_id)

func _prune_invalid_shared_objects() -> void:
	for id in _shared_objects.keys():
		var obj = _shared_objects[id]
		if obj == null or not is_instance_valid(obj):
			_shared_objects.erase(id)

func _get_shared_object(id: String) -> WorldObject:
	var obj = _shared_objects.get(id)
	if obj != null and is_instance_valid(obj):
		return obj
	if _shared_objects.has(id):
		_shared_objects.erase(id)
	return null

func _expire_grace_maps() -> void:
	var now := Time.get_ticks_msec()
	for id in _local_authority.keys():
		if now > int(_local_authority[id]):
			_local_authority.erase(id)
	for id in _tombstones.keys():
		if now > int(_tombstones[id]):
			_tombstones.erase(id)

func _ready() -> void:
	GameState.world_map = self
	_resolve_child_roots()
	_ensure_buildings_root()
	_ensure_objects_root()
	_build_ground()
	_build_landfill()
	_build_trees()
	_build_buildings()
	_build_landmarks()
	_build_interactive_objects()
	var traffic := NpcTraffic.new()
	traffic.name = "Traffic"
	add_child(traffic)
	GameState.npc_traffic = traffic
	var zoo := ZooAnimals.new()
	zoo.name = "ZooAnimals"
	add_child(zoo)
	GameState.zoo_animals = zoo
	var humans := NpcHumans.new()
	humans.name = "Pedestrians"
	add_child(humans)
	GameState.npc_humans = humans
	# Propane tanks and other blasts ask the world to spawn an explosion here.
	GameState.explosion_requested.connect(spawn_explosion)
	GameState.money_combined.connect(spawn_money_combine_fx)
	GameState.loot_picked_requested.connect(spawn_loot_pickup_fx)
	GameState.blood_splat_requested.connect(spawn_blood_splat)
	GameState.vehicle_wreck_requested.connect(spawn_vehicle_wreck)
	if click_marker:
		click_marker.visible = false
	if RunManager.has_signal("run_reset"):
		RunManager.run_reset.connect(_on_run_reset)
	_log_scene_stats()

func _resolve_child_roots() -> void:
	ground = get_node_or_null("Ground") as MeshInstance3D
	trees_root = get_node_or_null("Trees") as Node3D
	creatures_root = get_node_or_null("Creatures") as Node3D
	click_marker = get_node_or_null("ClickMarker") as MeshInstance3D
	if trees_root == null:
		trees_root = Node3D.new()
		trees_root.name = "Trees"
		add_child(trees_root)
	if creatures_root == null:
		creatures_root = Node3D.new()
		creatures_root.name = "Creatures"
		add_child(creatures_root)

func spawn_player() -> void:
	_resolve_child_roots()
	var data := GameState.player_data
	if data.is_empty():
		data = GameConfig.default_player_data()
		GameState.player_data = data
	var player: Creature = CREATURE_SCENE.instantiate() as Creature
	creatures_root.add_child(player)
	player.setup(data)

## Land plane (east of the river) + the sunken Mississippi, Mud Island, the
## M Bridge, region ground tints and road strips. Land stays at y=0 everywhere
## (movement/collision untouched); the "elevation" is the river sitting ~0.45
## below the bluff with a visible bank wall.
func _build_ground() -> void:
	var land_w := (GameConfig.MAP_W - MemphisLayout.RIVER_W) * GameConfig.TILE_SIZE
	var map_h := GameConfig.MAP_H * GameConfig.TILE_SIZE
	var plane := PlaneMesh.new()
	plane.size = Vector2(land_w, map_h)
	ground.mesh = plane
	ground.position = Vector3(MemphisLayout.RIVER_W + land_w * 0.5, 0, map_h * 0.5)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.30, 0.48, 0.28)
	mat.roughness = 0.92
	ground.material_override = mat

	var body := StaticBody3D.new()
	body.name = "GroundBody"
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(plane.size.x, 0.2, plane.size.y)
	col.shape = shape
	body.add_child(col)
	ground.add_child(body)

	_build_river()
	_build_mud_island()
	_build_bridge()
	_build_region_tints()
	_build_roads()

func _quad_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	return mat

## A flat colored quad covering a tile rect at a given height (region tints,
## road strips). Heights are spaced so overlapping layers never z-fight.
func _add_ground_quad(rect: Rect2i, color: Color, y: float, parent: Node3D, label: String) -> void:
	var quad := MeshInstance3D.new()
	quad.name = label
	var plane := PlaneMesh.new()
	plane.size = Vector2(rect.size.x * GameConfig.TILE_SIZE, rect.size.y * GameConfig.TILE_SIZE)
	quad.mesh = plane
	quad.material_override = _quad_mat(color)
	quad.position = Vector3(
		(rect.position.x + rect.size.x * 0.5) * GameConfig.TILE_SIZE,
		y,
		(rect.position.y + rect.size.y * 0.5) * GameConfig.TILE_SIZE
	)
	parent.add_child(quad)

func _build_river() -> void:
	var root := Node3D.new()
	root.name = "River"
	add_child(root)
	var map_h := GameConfig.MAP_H * GameConfig.TILE_SIZE
	var river_w := MemphisLayout.RIVER_W * GameConfig.TILE_SIZE

	var water := MeshInstance3D.new()
	water.name = "Water"
	var plane := PlaneMesh.new()
	plane.size = Vector2(river_w, map_h)
	water.mesh = plane
	water.material_override = _water_material(8.0)
	water.position = Vector3(river_w * 0.5, -0.45, map_h * 0.5)
	root.add_child(water)

	# Taps on the water still raycast to a ground point (path ends at the bank).
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(river_w, 0.1, map_h)
	col.shape = shape
	body.add_child(col)
	water.add_child(body)

	# Bluff wall along the east bank.
	var bank := MeshInstance3D.new()
	bank.name = "Bluff"
	var wall := BoxMesh.new()
	wall.size = Vector3(0.3, 0.6, map_h)
	bank.mesh = wall
	bank.material_override = _quad_mat(Color(0.45, 0.38, 0.26))
	bank.position = Vector3(MemphisLayout.RIVER_W * GameConfig.TILE_SIZE - 0.1, -0.3, map_h * 0.5)
	root.add_child(bank)

func _build_mud_island() -> void:
	var rect := MemphisLayout.MUD_ISLAND_RECT
	var island := MeshInstance3D.new()
	island.name = "MudIsland"
	var box := BoxMesh.new()
	# Top at y=0 (walkable height), sides visible above the sunken water.
	box.size = Vector3(rect.size.x * GameConfig.TILE_SIZE, 0.6, rect.size.y * GameConfig.TILE_SIZE)
	island.mesh = box
	island.material_override = _quad_mat(Color(0.34, 0.58, 0.36))
	island.position = Vector3(
		(rect.position.x + rect.size.x * 0.5) * GameConfig.TILE_SIZE,
		-0.3,
		(rect.position.y + rect.size.y * 0.5) * GameConfig.TILE_SIZE
	)
	add_child(island)
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box.size
	col.shape = shape
	body.add_child(col)
	island.add_child(body)

## The Hernando de Soto "M" Bridge: deck at walkable height over the sunken
## river, rails, piers, and two arch prisms that read as the M.
func _build_bridge() -> void:
	var root := Node3D.new()
	root.name = "Bridge"
	add_child(root)
	var rect := MemphisLayout.BRIDGE_RECT
	var cx := (rect.position.x + rect.size.x * 0.5) * GameConfig.TILE_SIZE
	var cz := (rect.position.y + rect.size.y * 0.5) * GameConfig.TILE_SIZE
	var deck_w := rect.size.x * GameConfig.TILE_SIZE
	var deck_d := rect.size.y * GameConfig.TILE_SIZE

	var deck := MeshInstance3D.new()
	deck.name = "Deck"
	var deck_mesh := BoxMesh.new()
	deck_mesh.size = Vector3(deck_w, 0.2, deck_d)
	deck.mesh = deck_mesh
	deck.material_override = _mat_lit(Color(0.32, 0.33, 0.36), 0.55, 0.25)
	deck.position = Vector3(cx, -0.08, cz)
	root.add_child(deck)
	# Dark fascia so the deck silhouette reads against the water.
	var fascia := MeshInstance3D.new()
	var fascia_mesh := BoxMesh.new()
	fascia_mesh.size = Vector3(deck_w + 0.08, 0.28, deck_d + 0.08)
	fascia.mesh = fascia_mesh
	fascia.material_override = _mat_lit(Color(0.18, 0.19, 0.22), 0.6, 0.2)
	fascia.position = Vector3(cx, -0.22, cz)
	root.add_child(fascia)
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = deck_mesh.size
	col.shape = shape
	body.add_child(col)
	deck.add_child(body)

	var rail_mat := _mat_lit(Color(0.72, 0.74, 0.8), 0.35, 0.55)
	for dz in [-deck_d * 0.5 + 0.1, deck_d * 0.5 - 0.1]:
		var rail := MeshInstance3D.new()
		var rail_mesh := BoxMesh.new()
		rail_mesh.size = Vector3(deck_w, 0.28, 0.14)
		rail.mesh = rail_mesh
		rail.material_override = rail_mat
		rail.position = Vector3(cx, 0.16, cz + dz)
		root.add_child(rail)

	var pier_mat := _mat_lit(Color(0.42, 0.43, 0.46), 0.55, 0.3)
	for px in [3.0, 8.0, 13.0]:
		var pier := MeshInstance3D.new()
		var pier_mesh := BoxMesh.new()
		pier_mesh.size = Vector3(0.6, 0.7, deck_d - 0.5)
		pier.mesh = pier_mesh
		pier.material_override = pier_mat
		pier.position = Vector3(px, -0.45, cz)
		root.add_child(pier)

	# The two arches of the "M" — brighter steel so they silhouette the sky.
	var arch_mat := _mat_lit(Color(0.9, 0.92, 0.96), 0.22, 0.7)
	arch_mat.emission_enabled = true
	arch_mat.emission = Color(0.75, 0.8, 0.9)
	arch_mat.emission_energy_multiplier = 0.25
	for ax in [4.2, 11.6]:
		var arch := MeshInstance3D.new()
		var prism := PrismMesh.new()
		prism.size = Vector3(6.6, 1.85, 0.22)
		arch.mesh = prism
		arch.material_override = arch_mat
		arch.position = Vector3(ax, 0.95, cz)
		root.add_child(arch)
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.92, 0.75)
		lamp.light_energy = 1.6
		lamp.omni_range = 8.0
		lamp.shadow_enabled = false
		lamp.position = Vector3(ax, 1.7, cz)
		root.add_child(lamp)

	# Center divider + painted name on the deck.
	var stripe := MeshInstance3D.new()
	var stripe_mesh := PlaneMesh.new()
	stripe_mesh.size = Vector2(deck_w, 0.14)
	stripe.mesh = stripe_mesh
	stripe.material_override = _quad_mat(Color(0.82, 0.72, 0.24))
	stripe.position = Vector3(cx, 0.03, cz)
	root.add_child(stripe)
	var lbl := Label3D.new()
	lbl.text = "HERNANDO DE SOTO BR"
	lbl.font_size = 48
	lbl.pixel_size = 0.01
	lbl.modulate = Color(0.95, 0.95, 0.9, 0.9)
	lbl.outline_size = 6
	lbl.rotation_degrees = Vector3(-90, 0, 0)
	lbl.position = Vector3(cx, 0.05, cz)
	root.add_child(lbl)

func _build_region_tints() -> void:
	var root := Node3D.new()
	root.name = "RegionTints"
	add_child(root)
	# Earlier regions in the list win label-wise, so draw them ON TOP (higher y)
	# where rects overlap.
	var idx := 0
	for r in MemphisLayout.REGIONS:
		if not r.has("tint"):
			idx += 1
			continue
		var y := 0.030 - float(idx) * 0.001
		_add_ground_quad(r["rect"] as Rect2i, r["tint"] as Color, y, root, str(r["name"]).replace(" ", ""))
		idx += 1

## Roads: asphalt quad + sidewalks (streets only) + dashed yellow center divider
## (two lanes) + flat painted street-name labels. Heights are staggered
## (sidewalk < interstate < street, horizontal < vertical) so crossing quads
## never z-fight at intersections. Divider dashes SKIP intersection tiles and
## the tiles under name labels, so crossings and text stay clean.
func _build_roads() -> void:
	var root := Node3D.new()
	root.name = "Roads"
	add_child(root)
	for r in MemphisLayout.ROADS:
		var kind := str(r["kind"])
		if kind == "bridge":
			continue # built as a real deck in _build_bridge()
		var rect: Rect2i = r["rect"]
		var horizontal := rect.size.x >= rect.size.y
		var color := Color(0.22, 0.22, 0.24) if kind == "interstate" else Color(0.31, 0.31, 0.33)
		var y: float
		if kind == "interstate":
			y = 0.036 if horizontal else 0.038
		else:
			y = 0.044 if horizontal else 0.046
		var label := str(r["name"]).replace(" ", "")
		_add_ground_quad(rect, color, y, root, label)
		if kind == "street":
			_add_sidewalks(rect, horizontal, root)
		var label_alongs := _label_alongs(rect, horizontal)
		_add_road_divider(rect, horizontal, y + 0.004, root, label_alongs)
		_add_road_labels(rect, horizontal, str(r["name"]), label_alongs, root)

## Where along the road (tile offsets from rect origin) name labels sit.
## Dec 5: fewer, sparser names (one per ~40 tiles; none on short stubs) so the
## streets read clean and the lane paint stays continuous.
func _label_alongs(rect: Rect2i, horizontal: bool) -> Array[float]:
	var len_tiles := rect.size.x if horizontal else rect.size.y
	var out: Array[float] = []
	if len_tiles < 12:
		return out
	var count := maxi(1, int(len_tiles / 40.0))
	for i in count:
		out.append((float(i) + 0.5) * float(len_tiles) / float(count))
	return out

## Dashed yellow center line, one dash per tile — skipping tiles that belong to
## another road (intersections) and a gap around each painted name label.
func _add_road_divider(rect: Rect2i, horizontal: bool, y: float, parent: Node3D, label_alongs: Array[float]) -> void:
	var len_tiles := rect.size.x if horizontal else rect.size.y
	var dash_mat := _quad_mat(Color(0.82, 0.72, 0.24))
	var cx_center := (rect.position.x + rect.size.x * 0.5) * GameConfig.TILE_SIZE
	var cz_center := (rect.position.y + rect.size.y * 0.5) * GameConfig.TILE_SIZE
	for i in len_tiles:
		var along := float(i) + 0.5
		# Gap under the street-name text so the paint doesn't fight the letters.
		var near_label := false
		for la in label_alongs:
			if absf(along - la) < 2.6:
				near_label = true
				break
		if near_label:
			continue
		# Skip intersection tiles (either lane tile inside ANOTHER road's rect).
		var t_a: Vector2i
		var t_b: Vector2i
		if horizontal:
			t_a = Vector2i(rect.position.x + i, rect.position.y)
			t_b = Vector2i(rect.position.x + i, rect.position.y + rect.size.y - 1)
		else:
			t_a = Vector2i(rect.position.x, rect.position.y + i)
			t_b = Vector2i(rect.position.x + rect.size.x - 1, rect.position.y + i)
		if _tile_on_other_road(t_a, rect) or _tile_on_other_road(t_b, rect):
			continue
		var dash := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(0.55, 0.13) if horizontal else Vector2(0.13, 0.55)
		dash.mesh = plane
		dash.material_override = dash_mat
		if horizontal:
			dash.position = Vector3((rect.position.x + along) * GameConfig.TILE_SIZE, y, cz_center)
		else:
			dash.position = Vector3(cx_center, y, (rect.position.y + along) * GameConfig.TILE_SIZE)
		parent.add_child(dash)

func _tile_on_other_road(tile: Vector2i, own_rect: Rect2i) -> bool:
	for r in MemphisLayout.ROADS:
		var rr: Rect2i = r["rect"]
		if rr == own_rect:
			continue
		if rr.has_point(tile):
			return true
	return false

## Light concrete strips along both edges of a street (future human-NPC turf).
## Drawn BELOW all road asphalt so crossing roads pave over them cleanly.
func _add_sidewalks(rect: Rect2i, horizontal: bool, parent: Node3D) -> void:
	var walk_mat := _quad_mat(Color(0.68, 0.66, 0.62))
	var curb_mat := _quad_mat(Color(0.38, 0.37, 0.35))
	var length := (rect.size.x if horizontal else rect.size.y) * GameConfig.TILE_SIZE
	var half_w := (rect.size.y if horizontal else rect.size.x) * 0.5 * GameConfig.TILE_SIZE
	var offset := half_w + 0.16
	var cx := (rect.position.x + rect.size.x * 0.5) * GameConfig.TILE_SIZE
	var cz := (rect.position.y + rect.size.y * 0.5) * GameConfig.TILE_SIZE
	for side in [-1.0, 1.0]:
		var walk := MeshInstance3D.new()
		walk.name = "Sidewalk"
		var plane := PlaneMesh.new()
		plane.size = Vector2(length, 0.32) if horizontal else Vector2(0.32, length)
		walk.mesh = plane
		walk.material_override = walk_mat
		if horizontal:
			walk.position = Vector3(cx, 0.034, cz + side * offset)
		else:
			walk.position = Vector3(cx + side * offset, 0.034, cz)
		parent.add_child(walk)
		var curb := MeshInstance3D.new()
		var curb_plane := PlaneMesh.new()
		curb_plane.size = Vector2(length, 0.07) if horizontal else Vector2(0.07, length)
		curb.mesh = curb_plane
		curb.material_override = curb_mat
		var curb_off := offset - 0.16
		if horizontal:
			curb.position = Vector3(cx, 0.037, cz + side * curb_off)
		else:
			curb.position = Vector3(cx + side * curb_off, 0.037, cz)
		parent.add_child(curb)

## Street names painted flat on the asphalt, repeated along long roads.
func _add_road_labels(rect: Rect2i, horizontal: bool, road_name: String, label_alongs: Array[float], parent: Node3D) -> void:
	for la in label_alongs:
		var lbl := Label3D.new()
		lbl.text = road_name.to_upper()
		lbl.font_size = 64
		lbl.pixel_size = 0.01
		lbl.modulate = Color(0.98, 0.98, 0.94, 0.95)
		lbl.outline_size = 10
		lbl.outline_modulate = Color(0.05, 0.05, 0.06, 0.9)
		# Lie flat on the road, text running along the road's axis.
		lbl.rotation_degrees = Vector3(-90, 0, 0) if horizontal else Vector3(-90, 90, 0)
		var along := (rect.position.x if horizontal else rect.position.y) + la
		var cx := along * GameConfig.TILE_SIZE if horizontal else (rect.position.x + rect.size.x * 0.5) * GameConfig.TILE_SIZE
		var cz := (rect.position.y + rect.size.y * 0.5) * GameConfig.TILE_SIZE if horizontal else along * GameConfig.TILE_SIZE
		lbl.position = Vector3(cx, 0.065, cz)
		parent.add_child(lbl)

func _ensure_buildings_root() -> void:
	_buildings_root = get_node_or_null("Buildings") as Node3D
	if _buildings_root:
		return
	_buildings_root = Node3D.new()
	_buildings_root.name = "Buildings"
	add_child(_buildings_root)

func _ensure_objects_root() -> void:
	_objects_root = get_node_or_null("WorldObjects") as Node3D
	if _objects_root:
		return
	_objects_root = Node3D.new()
	_objects_root.name = "WorldObjects"
	add_child(_objects_root)

## Decorative forest trees are solid (nav routes around them via blocked_tiles)
## and count as "tree" for the kill matrix (a car that reaches one wrecks).
## Slice 6: they're also claimable — shapeshifting into one converts it into a
## shared "tree" world object (see Creature._register_claimed_tree).
func _build_trees() -> void:
	for pos in MemphisLayout.tree_tiles():
		var wp := GameConfig.tile_to_world(Vector2(pos))
		var obj := _spawn_world_object("tree_decor", Vector3(wp.x, 0, wp.z), trees_root)
		_scenery_trees[pos] = obj

## A scenery tree that became a shared object (someone shapeshifted into it):
## hide the original everywhere and unblock its tile.
func retire_scenery_tree(tile: Vector2i) -> void:
	GameState.blocked_tiles.erase(tile)
	var obj: WorldObject = _scenery_trees.get(tile)
	if obj and is_instance_valid(obj) and not obj.consumed:
		obj.consume()

## A scenery house that became a shared object (someone shapeshifted into it):
## hide the original everywhere and unblock its tile.
func retire_scenery_house(tile: Vector2i) -> void:
	GameState.blocked_tiles.erase(tile)
	var obj: WorldObject = _scenery_houses.get(tile)
	if obj and is_instance_valid(obj) and not obj.consumed:
		obj.consume()

## Houses are solid and lethal to vehicles that crash into them. Downtown gets
## towers instead, plus the Pyramid landmark at the north end.
## Slice 7: houses are claimable scenery (shapeshift converts one into a shared
## "house" row — see Creature._register_claimed_house).
func _build_buildings() -> void:
	for pos in MemphisLayout.house_tiles():
		var wp := GameConfig.tile_to_world(Vector2(pos))
		_scenery_houses[pos] = _spawn_world_object("house_decor", Vector3(wp.x, 0, wp.z), _buildings_root)
	for pos in MemphisLayout.tower_tiles():
		var wp := GameConfig.tile_to_world(Vector2(pos))
		var tower := _spawn_world_object("tower", Vector3(wp.x, 0, wp.z), _buildings_root)
		tower.rotation.y = MemphisLayout.city_face_yaw(pos)
	for pos in MemphisLayout.shop_tiles():
		var wp := GameConfig.tile_to_world(Vector2(pos))
		var shop := _spawn_world_object("shop_decor", Vector3(wp.x, 0, wp.z), _buildings_root)
		shop.rotation.y = MemphisLayout.city_face_yaw(pos)
	var pyr := GameConfig.tile_to_world(Vector2(MemphisLayout.PYRAMID_TILE))
	_pyramid_obj = _spawn_world_object("pyramid", Vector3(pyr.x, 0, pyr.z), _buildings_root)
	var pad := Node3D.new()
	pad.name = "DepositPad"
	pad.set_script(load("res://scripts/world/deposit_pad.gd"))
	add_child(pad)
	_build_downtown_lamps()
	_build_suburb_dressing()

# ---------------------------------------------------------------------------
# Landmarks (Slice 6): U of M, Shelby Farms, the Zoo, Airport + FedEx, Krogers,
# Tom Lee Park. Ground quads + flat labels + big-box structures.
# ---------------------------------------------------------------------------

func _build_landmarks() -> void:
	var root := Node3D.new()
	root.name = "Landmarks"
	add_child(root)
	# University of Memphis: campus lawn + brick halls.
	_add_ground_quad(MemphisLayout.UOFM_RECT, Color(0.36, 0.5, 0.3), 0.032, root, "UofM")
	_add_landmark_label("UNIVERSITY OF MEMPHIS", Vector2(59.5, 41.5), root)
	for t in MemphisLayout.UOFM_BUILDINGS:
		var wp := GameConfig.tile_to_world(Vector2(t))
		_spawn_world_object("campus_hall", Vector3(wp.x, 0, wp.z), _buildings_root)
	# Shelby Farms: park green, one lake, walking trail ring around it.
	_add_ground_quad(MemphisLayout.SHELBY_RECT, Color(0.34, 0.56, 0.3), 0.032, root, "ShelbyFarms")
	_add_landmark_label("SHELBY FARMS", Vector2(103.0, 26.6), root)
	var lakec := MemphisLayout.SHELBY_LAKE_CENTER
	var lake_wp := Vector3(lakec.x * GameConfig.TILE_SIZE, 0.04, lakec.y * GameConfig.TILE_SIZE)
	var lake := MeshInstance3D.new()
	var lake_mesh := CylinderMesh.new()
	lake_mesh.top_radius = MemphisLayout.SHELBY_LAKE_RADIUS * GameConfig.TILE_SIZE
	lake_mesh.bottom_radius = lake_mesh.top_radius
	lake_mesh.height = 0.02
	lake.mesh = lake_mesh
	lake.material_override = _water_material(3.5)
	lake.position = lake_wp
	root.add_child(lake)
	var trail := MeshInstance3D.new()
	var trail_mesh := TorusMesh.new()
	trail_mesh.inner_radius = lake_mesh.top_radius + 0.15
	trail_mesh.outer_radius = lake_mesh.top_radius + 0.5
	trail.mesh = trail_mesh
	trail.material_override = _quad_mat(Color(0.62, 0.54, 0.4))
	trail.scale = Vector3(1, 0.02, 1)
	trail.position = Vector3(lake_wp.x, 0.036, lake_wp.z)
	root.add_child(trail)
	# Memphis Zoo — Egyptian-style entrance, two open-air pens, exhibit animals.
	_build_memphis_zoo(root)
	# Memphis International Airport + FedEx hub: apron, runway, terminal, hub.
	_add_ground_quad(MemphisLayout.AIRPORT_RECT, Color(0.5, 0.5, 0.52), 0.032, root, "Airport")
	_add_ground_quad(MemphisLayout.AIRPORT_RUNWAY, Color(0.2, 0.2, 0.22), 0.04, root, "Runway")
	_add_landmark_label("MEMPHIS INTL AIRPORT", Vector2(65.5, 88.0), root)
	_add_landmark_label("FEDEX HUB", Vector2(69.0, 86.2), root)
	var term_wp := GameConfig.tile_to_world(Vector2(MemphisLayout.AIRPORT_TERMINAL))
	_spawn_world_object("terminal", Vector3(term_wp.x, 0, term_wp.z), _buildings_root)
	var fedex_wp := GameConfig.tile_to_world(Vector2(MemphisLayout.FEDEX_HUB))
	_spawn_world_object("fedex", Vector3(fedex_wp.x, 0, fedex_wp.z), _buildings_root)
	_add_fedex_drop_pad(root)
	# Runway centerline dashes.
	for i in 6:
		var dash := MeshInstance3D.new()
		var dp := PlaneMesh.new()
		dp.size = Vector2(1.2, 0.1)
		dash.mesh = dp
		dash.material_override = _quad_mat(Color(0.9, 0.9, 0.9))
		dash.position = Vector3((60.0 + i * 2.2), 0.046, 90.5)
		root.add_child(dash)
	# Tom Lee Park: riverfront green below Downtown.
	_add_ground_quad(MemphisLayout.TOM_LEE_RECT, Color(0.32, 0.55, 0.3), 0.032, root, "TomLee")
	_add_landmark_label("TOM LEE PARK", Vector2(18.5, 46.5), root)
	# Krogers: brand box + parking lot pad (parked Altimas/carts are seeded rows).
	for site in MemphisLayout.KROGER_SITES:
		var wp := GameConfig.tile_to_world(Vector2(site))
		_spawn_world_object("kroger", Vector3(wp.x, 0, wp.z), _buildings_root)
		_add_ground_quad(Rect2i(site + Vector2i(-1, 1), Vector2i(5, 2)), Color(0.42, 0.42, 0.44), 0.032, root, "KrogerLot")
		# (No painted "KROGER" on the lot any more — the store sign says it.)

func _build_memphis_zoo(parent: Node3D) -> void:
	# Dec 5 redesign: grass grounds, paved paths, two landscaped habitats with
	# water + rocks + shade trees, a central lagoon, gardens, kiosks, benches
	# and an iron perimeter fence. No painted ground text.
	var zoo := Node3D.new()
	zoo.name = "MemphisZoo"
	parent.add_child(zoo)
	_add_ground_quad(MemphisLayout.ZOO_RECT, Color(0.36, 0.55, 0.30), 0.032, zoo, "ZooLawn")
	_add_ground_quad(MemphisLayout.TIGER_ENCLOSURE, Color(0.62, 0.62, 0.34), 0.0335, zoo, "TigerHabitat")
	_add_ground_quad(MemphisLayout.BEAR_ENCLOSURE, Color(0.30, 0.48, 0.27), 0.0335, zoo, "BearHabitat")
	var path_col := Color(0.80, 0.72, 0.56)
	_add_ground_quad(MemphisLayout.ZOO_CROSS_PATH, path_col, 0.0345, zoo, "ZooPath")
	_add_ground_quad(MemphisLayout.ZOO_WALKWAY, path_col, 0.0345, zoo, "ZooWalk")
	_add_ground_quad(MemphisLayout.ZOO_PLAZA, Color(0.76, 0.68, 0.52), 0.0342, zoo, "ZooPlaza")
	_build_zoo_habitats(zoo)
	_build_zoo_lagoon(zoo)
	_build_zoo_gardens(zoo)
	_build_zoo_fences(zoo)
	_build_zoo_entrance(zoo)

func _zoo_pond(parent: Node3D, center: Vector2, rx: float, rz: float) -> void:
	var rim := MeshInstance3D.new()
	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = 1.0
	rim_mesh.bottom_radius = 1.0
	rim_mesh.height = 0.03
	rim_mesh.radial_segments = 12
	rim.mesh = rim_mesh
	rim.material_override = _mat_lit(Color(0.58, 0.55, 0.50), 0.95)
	rim.scale = Vector3(rx + 0.12, 1.0, rz + 0.12)
	rim.position = Vector3(center.x, 0.036, center.y)
	parent.add_child(rim)
	var water := MeshInstance3D.new()
	var wm := CylinderMesh.new()
	wm.top_radius = 1.0
	wm.bottom_radius = 1.0
	wm.height = 0.02
	wm.radial_segments = 12
	water.mesh = wm
	water.material_override = _water_material(1.5)
	water.scale = Vector3(rx, 1.0, rz)
	water.position = Vector3(center.x, 0.05, center.y)
	parent.add_child(water)

func _zoo_rock(parent: Node3D, pos: Vector2, size: float, yaw: float = 0.0) -> void:
	var rock := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = size
	sm.height = size * 1.3
	sm.radial_segments = 6
	sm.rings = 3
	rock.mesh = sm
	rock.material_override = _mat_lit(Color(0.56, 0.54, 0.50), 0.95)
	rock.position = Vector3(pos.x, size * 0.45, pos.y)
	rock.rotation.y = yaw
	parent.add_child(rock)

func _zoo_log(parent: Node3D, pos: Vector2, yaw: float) -> void:
	var log := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.07
	cm.bottom_radius = 0.08
	cm.height = 0.6
	cm.radial_segments = 6
	log.mesh = cm
	log.material_override = _mat_lit(Color(0.42, 0.29, 0.17), 0.9)
	log.position = Vector3(pos.x, 0.08, pos.y)
	log.rotation = Vector3(0, yaw, PI * 0.5)
	parent.add_child(log)

func _zoo_tree(parent: Node3D, pos: Vector2, scale: float = 1.0, evergreen: bool = false) -> void:
	var tree := Node3D.new()
	tree.position = Vector3(pos.x, 0, pos.y)
	tree.scale = Vector3.ONE * scale
	parent.add_child(tree)
	var trunk := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.06
	tm.bottom_radius = 0.09
	tm.height = 0.6
	tm.radial_segments = 6
	trunk.mesh = tm
	trunk.material_override = _mat_lit(Color(0.36, 0.25, 0.15), 0.9)
	trunk.position = Vector3(0, 0.3, 0)
	tree.add_child(trunk)
	var crown := MeshInstance3D.new()
	if evergreen:
		var cm := CylinderMesh.new()
		cm.top_radius = 0.02
		cm.bottom_radius = 0.36
		cm.height = 1.0
		cm.radial_segments = 7
		crown.mesh = cm
		crown.material_override = _mat_lit(Color(0.12, 0.34, 0.20), 0.85)
		crown.position = Vector3(0, 0.95, 0)
	else:
		var sm := SphereMesh.new()
		sm.radius = 0.42
		sm.height = 0.72
		sm.radial_segments = 8
		sm.rings = 4
		crown.mesh = sm
		crown.material_override = _mat_lit(Color(0.20, 0.50, 0.24), 0.85)
		crown.position = Vector3(0, 0.82, 0)
	tree.add_child(crown)

func _zoo_bush(parent: Node3D, pos: Vector2, r: float = 0.24) -> void:
	var bush := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 1.4
	sm.radial_segments = 7
	sm.rings = 3
	bush.mesh = sm
	bush.material_override = _mat_lit(Color(0.17, 0.42, 0.21), 0.9)
	bush.position = Vector3(pos.x, r * 0.55, pos.y)
	parent.add_child(bush)

func _zoo_bench(parent: Node3D, pos: Vector2, yaw: float) -> void:
	var bench := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.6, 0.07, 0.2)
	bench.mesh = bm
	bench.material_override = _mat_lit(Color(0.45, 0.30, 0.16), 0.8)
	bench.position = Vector3(pos.x, 0.2, pos.y)
	bench.rotation.y = yaw
	parent.add_child(bench)

func _zoo_lamp(parent: Node3D, pos: Vector2) -> void:
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.025
	pm.bottom_radius = 0.035
	pm.height = 0.9
	pole.mesh = pm
	pole.material_override = _mat_lit(Color(0.12, 0.22, 0.16), 0.5)
	pole.position = Vector3(pos.x, 0.45, pos.y)
	parent.add_child(pole)
	var globe := MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.07
	gm.height = 0.14
	globe.mesh = gm
	var gmat := _mat_lit(Color(1.0, 0.95, 0.8), 0.3)
	gmat.emission_enabled = true
	gmat.emission = Color(1.0, 0.9, 0.65)
	gmat.emission_energy_multiplier = 0.6
	globe.material_override = gmat
	globe.position = Vector3(pos.x, 0.95, pos.y)
	parent.add_child(globe)

func _build_zoo_habitats(parent: Node3D) -> void:
	var tiger := MemphisLayout.TIGER_ENCLOSURE
	var bear := MemphisLayout.BEAR_ENCLOSURE
	var t0 := Vector2(tiger.position)
	var b0 := Vector2(bear.position)
	# Tiger habitat: sunny savanna, rock outcrop, a plunge pool, logs, shade trees.
	_zoo_pond(parent, t0 + Vector2(1.3, 1.1), 0.75, 0.55)
	_zoo_rock(parent, t0 + Vector2(5.6, 0.8), 0.42, 0.3)
	_zoo_rock(parent, t0 + Vector2(6.2, 1.4), 0.3, 1.1)
	_zoo_rock(parent, t0 + Vector2(5.1, 1.5), 0.24, 2.0)
	_zoo_log(parent, t0 + Vector2(3.4, 2.7), 0.4)
	_zoo_tree(parent, t0 + Vector2(3.0, 0.6), 1.05)
	_zoo_tree(parent, t0 + Vector2(0.6, 2.9), 0.85)
	_zoo_bush(parent, t0 + Vector2(6.4, 3.1))
	_zoo_bush(parent, t0 + Vector2(4.4, 0.5), 0.2)
	# Bear habitat: forest floor, a big swimming pond, boulders, logs, pines.
	_zoo_pond(parent, b0 + Vector2(5.2, 1.3), 1.1, 0.75)
	_zoo_rock(parent, b0 + Vector2(1.2, 1.0), 0.45, 0.6)
	_zoo_rock(parent, b0 + Vector2(1.8, 0.6), 0.3, 1.6)
	_zoo_rock(parent, b0 + Vector2(3.9, 0.7), 0.26, 0.2)
	_zoo_log(parent, b0 + Vector2(2.8, 2.6), -0.5)
	_zoo_log(parent, b0 + Vector2(3.2, 2.9), 0.9)
	_zoo_tree(parent, b0 + Vector2(0.6, 2.8), 1.0, true)
	_zoo_tree(parent, b0 + Vector2(6.4, 3.0), 0.9, true)
	_zoo_tree(parent, b0 + Vector2(3.2, 0.5), 0.8, true)
	_zoo_bush(parent, b0 + Vector2(2.2, 3.2))

func _build_zoo_lagoon(parent: Node3D) -> void:
	var lag := MemphisLayout.ZOO_LAGOON
	var c := Vector2(lag.position) + Vector2(lag.size) * 0.5
	_zoo_pond(parent, c, float(lag.size.x) * 0.5 - 0.2, float(lag.size.y) * 0.5 - 0.15)
	# Little island with a palm-ish tree and a fountain jet.
	var island := MeshInstance3D.new()
	var im := CylinderMesh.new()
	im.top_radius = 0.38
	im.bottom_radius = 0.45
	im.height = 0.08
	im.radial_segments = 8
	island.mesh = im
	island.material_override = _mat_lit(Color(0.34, 0.52, 0.28), 0.9)
	island.position = Vector3(c.x - 0.55, 0.07, c.y - 0.2)
	parent.add_child(island)
	_zoo_tree(parent, Vector2(c.x - 0.55, c.y - 0.2), 0.7)
	var jet := MeshInstance3D.new()
	var jm := CylinderMesh.new()
	jm.top_radius = 0.03
	jm.bottom_radius = 0.09
	jm.height = 0.5
	jet.mesh = jm
	var jmat := _mat_lit(Color(0.85, 0.95, 1.0), 0.2)
	jmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	jmat.albedo_color = Color(0.85, 0.95, 1.0, 0.7)
	jet.material_override = jmat
	jet.position = Vector3(c.x + 0.7, 0.3, c.y + 0.1)
	parent.add_child(jet)

func _build_zoo_gardens(parent: Node3D) -> void:
	var z := MemphisLayout.ZOO_RECT
	var x0 := float(z.position.x)
	var x1 := float(z.end.x)
	# Kiosks (gift shop west, snack stand east): small boxes with awnings.
	var awnings := [Color(0.80, 0.22, 0.18), Color(0.16, 0.48, 0.42)]
	for i in MemphisLayout.ZOO_KIOSKS.size():
		var k: Vector2i = MemphisLayout.ZOO_KIOSKS[i]
		var kc := Vector2(k) + Vector2(0.5, 0.5)
		var body := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.9, 0.6, 0.75)
		body.mesh = bm
		body.material_override = _mat_lit(Color(0.92, 0.86, 0.72), 0.85)
		body.position = Vector3(kc.x, 0.3, kc.y)
		parent.add_child(body)
		var roof := MeshInstance3D.new()
		var rm := BoxMesh.new()
		rm.size = Vector3(1.05, 0.08, 0.9)
		roof.mesh = rm
		roof.material_override = _mat_lit(awnings[i % awnings.size()], 0.8)
		roof.position = Vector3(kc.x, 0.64, kc.y)
		parent.add_child(roof)
		var awn := MeshInstance3D.new()
		var am := BoxMesh.new()
		am.size = Vector3(0.95, 0.04, 0.3)
		awn.mesh = am
		awn.material_override = roof.material_override
		awn.position = Vector3(kc.x, 0.5, kc.y + 0.5)
		awn.rotation.x = 0.35
		parent.add_child(awn)
	# Garden trees + bushes framing the entry plaza and the perimeter.
	for p in [Vector2(41.0, 25.6), Vector2(45.3, 26.9), Vector2(54.7, 26.9), Vector2(58.6, 25.4),
			Vector2(40.6, 27.3), Vector2(59.3, 27.3)]:
		_zoo_tree(parent, p, 0.9)
	for p in [Vector2(42.2, 27.4), Vector2(44.6, 25.5), Vector2(46.2, 27.5), Vector2(53.8, 27.5),
			Vector2(55.4, 25.5), Vector2(57.6, 27.4), Vector2(47.4, 23.5), Vector2(52.6, 23.5)]:
		_zoo_bush(parent, p, 0.2)
	# Benches + lamps along the cross path.
	for bx in [43.5, 46.5, 53.5, 56.5]:
		_zoo_bench(parent, Vector2(bx, 24.85), 0.0)
	for lx in [x0 + 1.2, 48.6, 51.4, x1 - 1.2]:
		_zoo_lamp(parent, Vector2(lx, 24.9))

func _build_zoo_fences(parent: Node3D) -> void:
	# Habitats: low stone walls, open on the path side (south) so players can
	# reach the animals to Become them.
	var wall_mat := _mat_lit(Color(0.62, 0.58, 0.52), 0.95)
	for enc in [MemphisLayout.TIGER_ENCLOSURE, MemphisLayout.BEAR_ENCLOSURE]:
		_add_pen_wall(parent, enc, wall_mat)
	# Perimeter: dark-green iron fence around the grounds, gap at the gate.
	var iron := _mat_lit(Color(0.10, 0.22, 0.15), 0.5)
	var z := MemphisLayout.ZOO_RECT
	var x0 := float(z.position.x) + 0.1
	var x1 := float(z.end.x) - 0.1
	var y0 := float(z.position.y) + 0.1
	var y1 := float(z.end.y) - 0.1
	var gx := float(MemphisLayout.ZOO_GATE_TILE.x)
	_add_iron_fence(parent, Vector2(x0, y0), Vector2(x1, y0), iron)
	_add_iron_fence(parent, Vector2(x0, y0), Vector2(x0, y1), iron)
	_add_iron_fence(parent, Vector2(x1, y0), Vector2(x1, y1), iron)
	_add_iron_fence(parent, Vector2(x0, y1), Vector2(gx - 1.8, y1), iron)
	_add_iron_fence(parent, Vector2(gx + 1.8, y1), Vector2(x1, y1), iron)

func _add_pen_wall(parent: Node3D, rect: Rect2i, mat: StandardMaterial3D) -> void:
	var x0 := float(rect.position.x)
	var x1 := float(rect.end.x)
	var y0 := float(rect.position.y)
	var y1 := float(rect.end.y)
	var gap_center := (x0 + x1) * 0.5
	var gap_half := 0.6
	_add_wall_segment(parent, Vector2(x0, y0), Vector2(x1, y0), mat)
	_add_wall_segment(parent, Vector2(x0, y0), Vector2(x0, y1), mat)
	_add_wall_segment(parent, Vector2(x1, y0), Vector2(x1, y1), mat)
	_add_wall_segment(parent, Vector2(x0, y1), Vector2(gap_center - gap_half, y1), mat)
	_add_wall_segment(parent, Vector2(gap_center + gap_half, y1), Vector2(x1, y1), mat)

func _add_wall_segment(parent: Node3D, a: Vector2, b: Vector2, mat: StandardMaterial3D) -> void:
	var d := b - a
	var seg_len := d.length()
	if seg_len < 0.04:
		return
	var wall := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(seg_len + 0.12, 0.22, 0.12)
	wall.mesh = box
	wall.material_override = mat
	var mid := (a + b) * 0.5
	wall.position = Vector3(mid.x, 0.11, mid.y)
	wall.rotation.y = -atan2(d.y, d.x)
	parent.add_child(wall)

func _add_iron_fence(parent: Node3D, a: Vector2, b: Vector2, mat: StandardMaterial3D) -> void:
	var d := b - a
	var seg_len := d.length()
	if seg_len < 0.04:
		return
	for h in [0.12, 0.3]:
		var rail := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(seg_len, 0.03, 0.03)
		rail.mesh = box
		rail.material_override = mat
		var mid := (a + b) * 0.5
		rail.position = Vector3(mid.x, h, mid.y)
		rail.rotation.y = -atan2(d.y, d.x)
		parent.add_child(rail)
	var posts := maxi(1, int(seg_len / 1.0))
	for i in posts + 1:
		var p := a + d * (float(i) / float(posts))
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.05, 0.36, 0.05)
		post.mesh = pm
		post.material_override = mat
		post.position = Vector3(p.x, 0.18, p.y)
		parent.add_child(post)

func _build_zoo_entrance(parent: Node3D) -> void:
	var gate := Vector2(MemphisLayout.ZOO_GATE_TILE)
	var sand := _quad_mat(Color(0.76, 0.66, 0.46))
	var band_red := _quad_mat(Color(0.6, 0.2, 0.12))
	var band_teal := _quad_mat(Color(0.1, 0.4, 0.36))
	const PYLON_SLANT := 0.28
	const PYLON_H := 1.55
	const PYLON_W := 0.85
	const PYLON_D := 0.65
	const CAP_H := 0.32
	var pz := gate.y + 0.42
	for side in [-1.0, 1.0]:
		var px: float = gate.x + side * 1.35
		var pylon := MeshInstance3D.new()
		var body := BoxMesh.new()
		body.size = Vector3(PYLON_W, PYLON_H, PYLON_D)
		pylon.mesh = body
		pylon.material_override = sand
		pylon.position = Vector3(px, PYLON_H * 0.5, pz)
		parent.add_child(pylon)
		# Sloped cap — same outward angle on both pylons.
		var cap := MeshInstance3D.new()
		var cap_mesh := BoxMesh.new()
		cap_mesh.size = Vector3(PYLON_W + 0.06, CAP_H, PYLON_D + 0.05)
		cap.mesh = cap_mesh
		cap.material_override = sand
		cap.position = Vector3(px + side * 0.04, PYLON_H + CAP_H * 0.42, pz)
		# Both top caps lean the same way (match real entrance styling).
		cap.rotation.x = -PYLON_SLANT
		parent.add_child(cap)
		for row in 2:
			var band := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(PYLON_W + 0.02, 0.07, PYLON_D + 0.02)
			band.mesh = bm
			band.material_override = band_red if row % 2 == 0 else band_teal
			band.position = Vector3(px, 0.42 + row * 0.38, pz + 0.02)
			parent.add_child(band)
	# Lintel / crossbar between pylons (tall enough to carry the sign).
	var lintel := MeshInstance3D.new()
	var lintel_mesh := BoxMesh.new()
	const LINTEL_H := 0.40
	const LINTEL_D := 0.55
	lintel_mesh.size = Vector3(2.05, LINTEL_H, LINTEL_D)
	lintel.mesh = lintel_mesh
	lintel.material_override = sand
	var lintel_y := PYLON_H + 0.12
	lintel.position = Vector3(gate.x, lintel_y, pz)
	parent.add_child(lintel)
	# Sloped lintel caps matching pylon angle.
	for side in [-1.0, 1.0]:
		var lc := MeshInstance3D.new()
		var lcm := BoxMesh.new()
		lcm.size = Vector3(0.55, CAP_H, 0.52)
		lc.mesh = lcm
		lc.material_override = sand
		lc.position = Vector3(gate.x + side * 1.05, PYLON_H + CAP_H * 0.42, pz)
		lc.rotation.x = -PYLON_SLANT
		parent.add_child(lc)
	# Dark backing strip on the south (+Z) front face of the crossbar, slightly
	# proud so the gold letters never Z-fight or clip the beam.
	var plate := MeshInstance3D.new()
	var plate_mesh := BoxMesh.new()
	plate_mesh.size = Vector3(1.96, 0.32, 0.05)
	plate.mesh = plate_mesh
	var plate_mat := StandardMaterial3D.new()
	plate_mat.albedo_color = Color(0.06, 0.07, 0.10)
	plate_mat.roughness = 0.85
	plate.material_override = plate_mat
	var lintel_front := pz + LINTEL_D * 0.5
	plate.position = Vector3(gate.x, lintel_y, lintel_front + 0.025 + 0.02)
	parent.add_child(plate)
	# World-aligned sign (no billboard, depth-tested) facing the same way as
	# the entrance — camera-visible south face, letters fit inside the beam.
	var sign := Label3D.new()
	sign.text = "MEMPHIS ZOO"
	sign.font_size = 64
	sign.pixel_size = 0.004
	sign.modulate = Color(1.0, 0.9, 0.18)
	sign.outline_size = 16
	sign.outline_modulate = Color(0.02, 0.03, 0.06, 1)
	sign.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sign.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sign.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	sign.no_depth_test = false
	sign.double_sided = false
	sign.position = Vector3(gate.x, lintel_y, lintel_front + 0.07)
	parent.add_child(sign)

func _add_landmark_label(text: String, tile: Vector2, parent: Node3D) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = 56
	lbl.pixel_size = 0.011
	lbl.modulate = Color(1.0, 0.98, 0.9, 0.98)
	lbl.outline_size = 14
	lbl.outline_modulate = Color(0.02, 0.03, 0.05, 0.95)
	lbl.rotation_degrees = Vector3(-90, 0, 0)
	lbl.position = Vector3(tile.x * GameConfig.TILE_SIZE, 0.07, tile.y * GameConfig.TILE_SIZE)
	parent.add_child(lbl)

## Interactive/shapeshiftable objects used while offline (or before the first
## shared-table poll). Matches the live seed groups — cash, city parked cars,
## suburban driveways, ATMs, slice hazards — so a local session can reach
## Stage 2. Once the Supabase world_objects table answers a poll,
## sync_world_objects() swaps this set for the shared/persistent one.
func _build_interactive_objects() -> void:
	var used: Dictionary = {}
	for entry in GameConfig.fallback_world_objects():
		var tile: Vector2 = entry["tile"]
		var key := "%d,%d" % [int(round(tile.x)), int(round(tile.y))]
		if used.has(key):
			var nudged := _fallback_nudge_tile(tile, used)
			if nudged.x < 0.0:
				continue
			tile = nudged
			key = "%d,%d" % [int(round(tile.x)), int(round(tile.y))]
		used[key] = true
		var wp := GameConfig.tile_to_world(tile)
		var obj := _spawn_world_object(str(entry["key"]), Vector3(wp.x, 0, wp.z), _objects_root)
		_fallback_interactive.append(obj)


func _fallback_nudge_tile(tile: Vector2, used: Dictionary) -> Vector2:
	var blocked := GameState.blocked_tiles
	for rad in range(1, 4):
		for dx in range(-rad, rad + 1):
			for dy in range(-rad, rad + 1):
				if dx == 0 and dy == 0:
					continue
				var t := Vector2(round(tile.x) + dx, round(tile.y) + dy)
				var k := "%d,%d" % [int(t.x), int(t.y)]
				if used.has(k):
					continue
				var ti := Vector2i(int(t.x), int(t.y))
				if not GridNav.in_bounds(ti) or GridNav.is_blocked(ti, blocked, {}):
					continue
				return t
	return Vector2(-1, -1)


## The Landfill Dump spawn zone: a tinted ground patch + scattered trash piles.
func _build_landfill() -> void:
	var rect := GameConfig.LANDFILL_RECT
	var tint := MeshInstance3D.new()
	tint.name = "LandfillTint"
	var plane := PlaneMesh.new()
	plane.size = Vector2(rect.size.x * GameConfig.TILE_SIZE, rect.size.y * GameConfig.TILE_SIZE)
	tint.mesh = plane
	tint.position = Vector3(
		(rect.position.x + rect.size.x * 0.5) * GameConfig.TILE_SIZE,
		0.05, # above the region tint layers (0.018-0.030)
		(rect.position.y + rect.size.y * 0.5) * GameConfig.TILE_SIZE
	)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.38, 0.30, 0.18)
	mat.roughness = 0.95
	tint.material_override = mat
	add_child(tint)
	_add_landmark_label("THE DUMP", Vector2(float(rect.position.x) + float(rect.size.x) * 0.5, float(rect.position.y) + float(rect.size.y) - 0.2), self)
	_build_dump_gate_and_scrap(rect)
	for tile in GameConfig.trash_pile_tiles():
		var wp := GameConfig.tile_to_world(tile)
		_spawn_world_object("trash", Vector3(wp.x, 0, wp.z), _objects_root)
	# Starter cash is seeded on player spawn/respawn via ensure_dump_starter_cash()
	# (synced, capped, and cooldown-gated so it can't be farmed).

func _build_dump_gate_and_scrap(rect: Rect2i) -> void:
	# Decorative gate + scrap only (not pickupable world objects).
	var rust := StandardMaterial3D.new()
	rust.albedo_color = Color(0.42, 0.28, 0.16)
	rust.roughness = 0.95
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.28, 0.3, 0.32)
	steel.roughness = 0.8
	var cx := (float(rect.position.x) + float(rect.size.x) * 0.5) * GameConfig.TILE_SIZE
	var north_z := float(rect.position.y) * GameConfig.TILE_SIZE
	for side in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.16, 1.5, 0.16)
		post.mesh = box
		post.material_override = rust
		post.position = Vector3(cx + side * 1.6, 0.75, north_z)
		add_child(post)
	var beam := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(3.4, 0.14, 0.16)
	beam.mesh = bm
	beam.material_override = rust
	beam.position = Vector3(cx, 1.45, north_z)
	add_child(beam)
	var sign := Label3D.new()
	sign.text = "THE DUMP"
	sign.font_size = 42
	sign.modulate = Color(0.95, 0.85, 0.35)
	sign.outline_size = 10
	sign.outline_modulate = Color(0.12, 0.06, 0.02, 1)
	sign.position = Vector3(cx, 1.7, north_z + 0.12)
	add_child(sign)
	var rng := RandomNumberGenerator.new()
	rng.seed = 19013
	for i in 10:
		var pile := MeshInstance3D.new()
		var use_barrel := (i % 3) == 0
		if use_barrel:
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.16
			cyl.bottom_radius = 0.16
			cyl.height = 0.32
			pile.mesh = cyl
			pile.material_override = steel
		else:
			var scrap := BoxMesh.new()
			scrap.size = Vector3(rng.randf_range(0.25, 0.55), rng.randf_range(0.12, 0.28), rng.randf_range(0.2, 0.45))
			pile.mesh = scrap
			pile.material_override = rust
		var tx := (float(rect.position.x) + rng.randf() * float(rect.size.x)) * GameConfig.TILE_SIZE
		var tz := (float(rect.position.y) + rng.randf() * float(rect.size.y)) * GameConfig.TILE_SIZE
		pile.position = Vector3(tx, 0.12, tz)
		pile.rotation.y = rng.randf() * TAU
		add_child(pile)


## If The Dump yard is short on idle cash when a player (re)spawns, seed up to
## two fresh stacks in the yard. Cooldown + world cap keep this from being a farm.
func ensure_dump_starter_cash() -> void:
	var now := Time.get_ticks_msec()
	if now < _dump_cash_next_ok_msec:
		return
	var center := GameConfig.LANDFILL_CENTER
	var nearby := 0
	var world_stacks := 0
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed:
			continue
		if str(obj.type_key) != "money_stack":
			continue
		world_stacks += 1
		if not obj.has_method("is_idle_on_ground") or not obj.is_idle_on_ground():
			continue
		var tile := Vector2(GameConfig.world_to_tile(obj.position))
		if tile.distance_to(center) <= DUMP_CASH_RADIUS_TILES:
			nearby += 1
	if nearby >= DUMP_CASH_MIN:
		return
	# Always reserve DUMP_CASH_MIN stacks in the yard, even if the city-wide
	# cap is already full — a new player must never spawn into an empty Dump.
	var spots: Array[Vector2] = [Vector2(22, 99), Vector2(24, 100), Vector2(21, 102), Vector2(25, 101), Vector2(22, 102)]
	var need := DUMP_CASH_MIN - nearby
	var spawned_objs: Array[WorldObject] = []
	var spawned_tiles: Array[Vector2] = []
	for tile in spots:
		if need <= 0:
			break
		if _dump_tile_has_stack(tile):
			continue
		var obj := spawn_money_object("money_stack", GameConfig.tile_to_world(tile), "", "")
		if obj == null:
			continue
		spawned_objs.append(obj)
		spawned_tiles.append(tile)
		need -= 1
		world_stacks += 1
	if spawned_objs.is_empty():
		return
	if NetworkService.is_online():
		for i in spawned_objs.size():
			var obj := spawned_objs[i]
			var tile := spawned_tiles[i]
			var created: Dictionary = await NetworkService.create_world_object({
				"type": "money_stack", "x": tile.x, "y": tile.y, "state": "idle"})
			var new_id := str(created.get("id", ""))
			if not new_id.is_empty() and is_instance_valid(obj):
				obj.object_id = new_id
				_shared_objects[new_id] = obj
				# Hold authority so a poll in flight doesn't treat the new row as
				# missing and delete the just-seeded stack.
				note_local_authority(new_id, 8.0)
	# Only start the anti-farm cooldown once the yard actually has cash.
	# If a race ate the stacks, the next spawn/respawn can try again.
	var now_nearby := 0
	for obj2 in GameState.world_objects:
		if not is_instance_valid(obj2) or obj2.consumed:
			continue
		if str(obj2.type_key) != "money_stack":
			continue
		if obj2.has_method("is_idle_on_ground") and not obj2.is_idle_on_ground():
			continue
		var t2 := Vector2(GameConfig.world_to_tile(obj2.position))
		if t2.distance_to(center) <= DUMP_CASH_RADIUS_TILES:
			now_nearby += 1
	if now_nearby >= DUMP_CASH_MIN:
		_dump_cash_next_ok_msec = Time.get_ticks_msec() + DUMP_CASH_COOLDOWN_MSEC


func _dump_tile_has_stack(tile: Vector2) -> bool:
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed:
			continue
		if str(obj.type_key) != "money_stack":
			continue
		if not obj.has_method("is_idle_on_ground") or not obj.is_idle_on_ground():
			continue
		var ot := Vector2(GameConfig.world_to_tile(obj.position))
		if ot.distance_to(tile) < 0.6:
			return true
	return false


## Per-object configuration. `kind` drives the kill matrix; `form_key` (when set)
## makes the object shapeshiftable; `visual` picks the ObjectMesh.
func _object_cfg(key: String) -> Dictionary:
	match key:
		"tree_decor":
			# Claimable scenery: Becoming one converts it into a shared "tree" row.
			return {"kind": "tree", "form_key": FormDefs.TREE, "visual": "tree", "radius": 0.5, "display_name": "Tree"}
		"tree":
			# A formerly-scenery tree that entered the shared object world.
			return {"kind": "tree", "form_key": FormDefs.TREE, "visual": "tree", "radius": 0.5, "display_name": "Tree"}
		"building":
			return {"kind": "building", "form_key": "", "visual": "building", "radius": 0.9, "display_name": "House"}
		"campus_hall":
			return {"kind": "building", "form_key": "", "visual": "campus", "radius": 0.9, "display_name": "University Hall"}
		"house_decor":
			# Claimable scenery: Becoming one converts it into a shared "house" row.
			return {"kind": "building", "form_key": FormDefs.HOUSE, "visual": "building", "radius": 0.9, "display_name": "House"}
		"house":
			# A formerly-scenery house that entered the shared object world.
			return {"kind": "building", "form_key": FormDefs.HOUSE, "visual": "building", "radius": 0.9, "display_name": "House"}
		"tower":
			return {"kind": "building", "form_key": "", "visual": "tower", "radius": 0.85, "display_name": "Tower"}
		"shop", "shop_decor":
			return {"kind": "building", "form_key": "", "visual": "shop", "radius": 0.75, "display_name": "Shop"}
		"pyramid":
			return {"kind": "building", "form_key": FormDefs.PYRAMID, "visual": "pyramid", "radius": 2.2, "display_name": "The Pyramid"}
		"kroger":
			return {"kind": "building", "form_key": "", "visual": "kroger", "radius": 1.2, "display_name": "Kroger", "tint": Color(0.12, 0.3, 0.62)}
		"fedex":
			return {"kind": "building", "form_key": "", "visual": "fedex", "radius": 1.4, "display_name": "FedEx Hub", "tint": Color(0.3, 0.12, 0.5)}
		"terminal":
			return {"kind": "building", "form_key": "", "visual": "bigbox", "radius": 1.2, "display_name": "Airport Terminal", "tint": Color(0.35, 0.4, 0.45)}
		"altima":
			return {"kind": "prop", "form_key": FormDefs.ALTIMA, "visual": "altima", "radius": 0.55, "display_name": "Rusty Altima"}
		"charger":
			return {"kind": "prop", "form_key": FormDefs.CHARGER, "visual": "charger", "radius": 0.55, "display_name": "Dodge Charger With Temp Tags"}
		"truck":
			return {"kind": "prop", "form_key": FormDefs.TRUCK, "visual": "truck", "radius": 0.65, "display_name": "Truck"}
		"karen":
			return {"kind": "prop", "form_key": FormDefs.KAREN, "visual": "karen", "radius": 0.6, "display_name": "Karen"}
		"atm":
			# Not shapeshiftable — a loot piñata: any vehicle ramming it bursts
			# out 4 cash stacks (see try_strike_atm), then it reseeds after a delay.
			return {"kind": "prop", "form_key": "", "visual": "atm", "radius": 0.45, "display_name": "ATM"}
		"magnolia":
			return {"kind": "tree", "form_key": FormDefs.MAGNOLIA, "visual": "magnolia", "radius": 0.5, "display_name": "Small Tree"}
		"propane":
			return {"kind": "propane", "form_key": FormDefs.PROPANE, "visual": "propane", "radius": 0.45, "display_name": "Propane Tank"}
		"bbq_grill":
			return {"kind": "propane", "form_key": FormDefs.BBQ_GRILL, "visual": "bbq_grill", "radius": 0.5, "display_name": "BBQ Grill"}
		"pothole":
			return {"kind": "pothole", "form_key": FormDefs.POTHOLE, "visual": "pothole", "radius": 0.5, "display_name": "Pothole"}
		"cart":
			return {"kind": "cart", "form_key": FormDefs.SHOPPING_CART, "visual": "cart", "radius": 0.4, "display_name": "Shopping Cart"}
		"bus":
			# kind "prop", NOT "mata_bus": a PARKED bus is harmless (only a
			# player-driven bus, resolved via remote creatures, can kill).
			return {"kind": "prop", "form_key": FormDefs.MATA_BUS, "visual": "mata_bus", "radius": 0.75, "display_name": "MATA Bus"}
		"smoker":
			return {"kind": "prop", "form_key": FormDefs.BBQ_SMOKER, "visual": "smoker", "radius": 0.5, "display_name": "BBQ Smoker"}
		"money_stack":
			return {"kind": "prop", "form_key": "", "visual": "money_stack", "radius": 0.35, "display_name": "Money Stack", "tier": FormDefs.TIER_STACK}
		"money_bag":
			return {"kind": "prop", "form_key": "", "visual": "money_stack", "radius": 0.35, "display_name": "Money Stack", "tier": FormDefs.TIER_STACK}
		"vault":
			return {"kind": "prop", "form_key": "", "visual": "vault", "radius": 0.55, "display_name": "Vault", "tier": FormDefs.TIER_VAULT}
		"cargo_crate":
			return {"kind": "prop", "form_key": "", "visual": "cargo_crate", "radius": 0.45, "display_name": "Cargo Crate", "tier": FormDefs.TIER_VAULT}
		"cone":
			return {"kind": "prop", "form_key": "", "visual": "cone", "radius": 0.3, "display_name": "Road Cone"}
		_:
			return {"kind": "prop", "form_key": "", "visual": "trash", "radius": 0.4, "display_name": "Trash Pile"}

func _mat_lit(color: Color, rough := 0.7, metal := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = rough
	mat.metallic = metal
	return mat


func _water_material(uv_scale: float) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, specular_disabled;
uniform vec4 deep_color : source_color = vec4(0.03, 0.16, 0.24, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.10, 0.40, 0.46, 1.0);
uniform float scale = 8.0;
void fragment() {
	vec2 uv = UV * scale;
	float t = TIME * 0.22;
	float w = 0.5 + 0.5 * sin(uv.x * 12.0 + t) * 0.65 + 0.5 * sin(uv.y * 9.5 - t * 1.2) * 0.35;
	float shimmer = 0.5 + 0.5 * sin(uv.x * 34.0 + uv.y * 22.0 + t * 2.8);
	vec3 col = mix(deep_color.rgb, shallow_color.rgb, clamp(w, 0.0, 1.0) * 0.55);
	col += vec3(0.18, 0.32, 0.34) * shimmer * 0.16;
	ALBEDO = col;
	EMISSION = col * (0.16 + shimmer * 0.22);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("scale", uv_scale)
	return mat


func _add_fedex_drop_pad(parent: Node3D) -> void:
	var tile := MemphisLayout.FEDEX_DROP_PAD
	var wp := GameConfig.tile_to_world(Vector2(tile))
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.2
	cyl.bottom_radius = 1.2
	cyl.height = 0.05
	disc.mesh = cyl
	var disc_mat := StandardMaterial3D.new()
	disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc_mat.albedo_color = Color(0.42, 0.16, 0.7, 0.88)
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.emission_enabled = true
	disc_mat.emission = Color(0.55, 0.25, 0.9)
	disc_mat.emission_energy_multiplier = 1.2
	disc.material_override = disc_mat
	disc.position = Vector3(wp.x, 0.04, wp.z)
	parent.add_child(disc)
	var halo := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.15
	torus.outer_radius = 1.45
	halo.mesh = torus
	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.albedo_color = Color(1.0, 0.5, 0.12, 0.7)
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.emission_enabled = true
	halo_mat.emission = Color(1.0, 0.55, 0.15)
	halo_mat.emission_energy_multiplier = 1.4
	halo.material_override = halo_mat
	halo.position = Vector3(wp.x, 0.06, wp.z)
	halo.scale = Vector3(1, 0.08, 1)
	parent.add_child(halo)
	var lab := Label3D.new()
	lab.text = "CARGO DROP"
	lab.font_size = 52
	lab.modulate = Color(1.0, 0.86, 0.45)
	lab.outline_size = 14
	lab.outline_modulate = Color(0.08, 0.02, 0.12, 1.0)
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.no_depth_test = true
	lab.position = Vector3(wp.x, 1.4, wp.z)
	parent.add_child(lab)


func _add_glow_pad(tile: Vector2i, color: Color, parent: Node3D, radius: float = 1.6) -> void:
	_add_labeled_glow_pad(tile, color, parent, radius, "")


func _add_labeled_glow_pad(tile: Vector2i, color: Color, parent: Node3D, radius: float, caption: String) -> void:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 0.05
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(color.r, color.g, color.b)
	mat.emission_energy_multiplier = 1.3
	mi.material_override = mat
	var wp := GameConfig.tile_to_world(Vector2(tile))
	mi.position = Vector3(wp.x, 0.04, wp.z)
	parent.add_child(mi)
	if caption.is_empty():
		return
	var lab := Label3D.new()
	lab.text = caption
	lab.font_size = 44
	lab.modulate = Color(0.95, 0.98, 1.0)
	lab.outline_size = 12
	lab.outline_modulate = Color(0.05, 0.02, 0.1, 0.95)
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.no_depth_test = true
	lab.position = Vector3(wp.x, 1.25, wp.z)
	parent.add_child(lab)


func _spawn_world_object(key: String, world_pos: Vector3, parent: Node3D) -> WorldObject:
	var obj := WorldObject.new()
	obj.configure(_object_cfg(key))
	obj.type_key = key
	# Set the tile before enter_tree so _ready()/_build_visual() can seed
	# house styles from the real location (not Vector2.ZERO → all ranches).
	obj.set_spawn_position(world_pos)
	parent.add_child(obj)
	# Parked vehicles face a pseudo-random direction hashed from their tile —
	# stable across clients/reloads, but no more identical default rotations.
	# (Pop-out overwrites this with the player's actual parked heading.)
	if FormDefs.is_vehicle(obj.form_key):
		obj.rotation.y = _parked_yaw(world_pos)
	elif obj.form_key == FormDefs.HOUSE:
		obj.rotation.y = house_yaw(world_pos)
	return obj

func _parked_yaw(world_pos: Vector3) -> float:
	var t := GameConfig.world_to_tile(world_pos)
	return MemphisLayout.parked_vehicle_yaw(t)

## Houses snap to face SOUTH (yaw PI) or EAST (yaw -PI/2) — the two faces the
## camera can see — so the front door and Big House vault windows always show.
## Tile-hashed so every client agrees.
static func house_yaw(world_pos: Vector3) -> float:
	var t := GameConfig.world_to_tile(world_pos)
	return MemphisLayout.house_face_yaw(Vector2i(int(floor(t.x)), int(floor(t.y))))

## Nearest camera-visible facing for a given free rotation (pop-out snap).
static func snap_house_yaw(yaw: float) -> float:
	var south := absf(wrapf(yaw - PI, -PI, PI))
	var east := absf(wrapf(yaw + PI * 0.5, -PI, PI))
	return PI if south <= east else -PI * 0.5

# ---------------------------------------------------------------------------
# Shared / persistent interactive objects (Fix 3).
# ---------------------------------------------------------------------------

## Reconcile the local interactive objects with the shared Supabase state. Called
## on the same ~1.5s cadence as the creature poll. Rows carry {id, type, x, y
## (tile space), state, possessed_by}. A "possessed" object whose controller is a
## currently-present creature is hidden (that player's synced form represents it,
## so there's no duplicate); otherwise it renders idle at its last position (so it
## persists where it was dropped, and survives a controller disconnect).
func sync_world_objects(rows: Array) -> void:
	_activate_shared_objects()
	_prune_invalid_shared_objects()
	_expire_grace_maps()
	var my_uid := NetworkService.get_user_id()
	# LOCAL possession is authoritative for my own object so a just-become /
	# just-popped object doesn't flicker while the possess/release PATCH is in
	# flight (~1.5s). Overrides whatever the server row currently says about me.
	var locally_possessed_id := ""
	var locally_carried: Dictionary = {}
	var pc: Creature = GameState.player_creature
	if pc and is_instance_valid(pc) and pc.has_method("possessed_object_id"):
		locally_possessed_id = pc.possessed_object_id()
	if pc and is_instance_valid(pc) and pc.has_method("carried_object_ids"):
		for cid in pc.carried_object_ids():
			locally_carried[str(cid)] = true
	var carried_tiers_by_user: Dictionary = {}
	var carried_rows_by_user: Dictionary = {}
	var safe_houses: Dictionary = {}
	var seen: Dictionary = {}
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var id := str(row.get("id", ""))
		if id.is_empty():
			continue
		# We deleted this row locally (combine); the server DELETE may still be in
		# flight. Never resurrect it — that's how two stacks became two bags.
		if _tombstones.has(id):
			var dead := _get_shared_object(id)
			if dead:
				dead.queue_free()
			_shared_objects.erase(id)
			continue
		seen[id] = true
		# We just changed this object locally (drop/pickup) and our PATCH may not
		# have landed yet — trust local state, ignore the stale server row.
		if _local_authority.has(id):
			continue
		var type_key := str(row.get("type", "trash"))
		var tile := Vector2(float(row.get("x", 0.0)), float(row.get("y", 0.0)))
		# Smoke clouds are transient FX rows, not props: register (using the row's
		# age so late joiners see the remaining duration), and clean up stale rows
		# whose deployer never got to delete them (death/disconnect).
		if type_key == "smoke_cloud":
			if _smoke_clouds.has(id):
				continue
			var remain := GameConfig.SMOKE_CLOUD_DURATION_SEC - _row_age_sec(row)
			if remain <= 0.5:
				note_deleted(id)
				NetworkService.delete_world_object(id)
			else:
				register_smoke_cloud(id, GameConfig.tile_to_world(tile), remain)
			continue
		# Kill-feed broadcasts: transient message rows, not props. Toast once for
		# everyone except the victim (they already saw their own death message);
		# the victim deletes the row after a few seconds, and we GC stale rows
		# if the victim disconnected before cleanup.
		if type_key == "kill_event":
			if not _kill_events_seen.has(id):
				_kill_events_seen[id] = true
				if str(row.get("possessed_by", "")) != my_uid:
					var msg := _row_owner_name(row)
					if not msg.is_empty():
						GameState.show_toast(msg)
			if _row_age_sec(row) > 20.0:
				note_deleted(id)
				NetworkService.delete_world_object(id)
			continue
		# Pyramid abductions: transient FX rows. Play the beam/ship once, kill
		# our own player if they're in the beam (client-local kill rule), and
		# GC stale rows whose caster never cleaned up.
		if type_key == "abduction":
			if not _abductions_seen.has(id):
				_abductions_seen[id] = true
				_run_abduction(tile, str(row.get("possessed_by", "")) == my_uid)
			if _row_age_sec(row) > 15.0:
				note_deleted(id)
				NetworkService.delete_world_object(id)
			continue
		# Explosions: transient rows broadcast blast position + radius so every
		# client applies lethal radius to their own player and local NPCs.
		if type_key == "explosion":
			if not _explosions_seen.has(id):
				_explosions_seen[id] = true
				# The caster already ran the full blast (FX + scatter); remotes
				# only need damage + FX from the synced row.
				if str(row.get("possessed_by", "")) != my_uid:
					var rad := float(_row_owner_name(row))
					if rad <= 0.0:
						rad = Creature.EXPLOSION_RADIUS
					spawn_explosion(GameConfig.tile_to_world(tile), rad, true)
			if _row_age_sec(row) > 12.0:
				note_deleted(id)
				NetworkService.delete_world_object(id)
			continue
		# Destroyed props awaiting reseed ("reseed:<due-unix>" owner marker):
		# hidden for everyone until the due time, then ANY client moves the row
		# to a fresh home-region tile and clears the marker. The marker lives on
		# the server so the delay survives the destroyer disconnecting.
		var owner_raw := _row_owner_name(row)
		if owner_raw.begins_with("reseed:"):
			if Time.get_unix_time_from_system() >= float(owner_raw.substr(7).to_int()):
				var fresh := GameState.free_drop_tile(
					GameConfig.reseed_tile_for_type(type_key, tile))
				note_local_authority(id)
				NetworkService.update_world_object(id, {
					"x": fresh.x, "y": fresh.y, "state": "idle",
					"possessed_by": null, "owner_name": null,
				})
			var hidden := _get_shared_object(id)
			if hidden:
				hidden.consume()
			continue
		# A claimed scenery tree entered the shared world: hide the original
		# scenery tree at its home tile (encoded in owner_name) for everyone.
		if type_key == "tree" and not _tree_homes_done.has(id):
			var home := _row_owner_name(row)
			if home.begins_with("home:"):
				_tree_homes_done[id] = true
				var parts := home.substr(5).split(",")
				if parts.size() == 2:
					retire_scenery_tree(Vector2i(int(parts[0]), int(parts[1])))
		# Same for claimed scenery houses; their owner_name may also carry a
		# "safe:<NAME>" segment (a claimed personal safe house).
		if type_key == "house":
			if not _house_homes_done.has(id):
				var howner := WorldObject.parse_home_part(_row_owner_name(row))
				if howner.begins_with("home:"):
					_house_homes_done[id] = true
					var hparts := howner.substr(5).split(",")
					if hparts.size() == 2:
						retire_scenery_house(Vector2i(int(hparts[0]), int(hparts[1])))
			var safe_name := WorldObject.parse_safe_owner(_row_owner_name(row))
			if not safe_name.is_empty():
				safe_houses[safe_name] = {"id": id, "tile": tile, "raw": _row_owner_name(row)}
		var state := str(row.get("state", "idle"))
		var possessed_by := str(row.get("possessed_by", ""))
		var possessed := state == "possessed" and not possessed_by.is_empty()
		var carried := state == "carried" and not possessed_by.is_empty()
		# THEFT (Slice 7): the server says another player now hauls something we
		# still think we're carrying — it was stolen right off our back.
		if carried and possessed_by != my_uid and id in locally_carried:
			if pc and is_instance_valid(pc) and pc.has_method("on_money_stolen"):
				pc.on_money_stolen(id, display_name_for_uid(possessed_by))
			locally_carried.erase(id)
		# Decide whether to hide the standalone prop (a possessing player's synced
		# form stands in for it, or carried money floats above the carrier).
		var hide_prop := false
		if id == locally_possessed_id:
			hide_prop = true # I'm wearing it right now (local truth beats server lag)
		elif id in locally_carried:
			hide_prop = true # I'm hauling it (local carry beats server lag)
		elif carried and possessed_by == my_uid:
			# Server says I carry it but I don't (stale row after a crash/reload,
			# or a lost PATCH). Render it idle AND repair the server row, so other
			# players stop seeing it floating above my head forever.
			hide_prop = false
			note_local_authority(id)
			NetworkService.drop_money_object(id, tile.x, tile.y, _row_owner_name(row))
		elif carried and _known_user_ids.has(possessed_by):
			hide_prop = true
			var t := FormDefs.tier_for_type(type_key)
			if t > 0:
				if not carried_tiers_by_user.has(possessed_by):
					carried_tiers_by_user[possessed_by] = []
				carried_tiers_by_user[possessed_by].append(t)
				# Index the actual rows too — the Steal action needs ids/owners.
				if not carried_rows_by_user.has(possessed_by):
					carried_rows_by_user[possessed_by] = []
				carried_rows_by_user[possessed_by].append(
					{"id": id, "tier": t, "type": type_key, "owner": _row_owner_name(row)})
		# carried by an ABSENT player (disconnected mid-haul) -> render idle
		elif possessed and possessed_by == my_uid:
			# Two cases. (a) Session restore: I reloaded while shapeshifted, so I'm
			# STILL wearing this form but lost the local object link — re-adopt it
			# (otherwise I see my own worn object duplicated at its old spot).
			# (b) I've genuinely popped out and the release PATCH is lagging — show it.
			var cfg_form := str(_object_cfg(type_key).get("form_key", ""))
			if pc and is_instance_valid(pc) and locally_possessed_id.is_empty() \
					and not cfg_form.is_empty() and cfg_form == pc.form_key:
				var adopt := _get_shared_object(id)
				if adopt == null:
					adopt = _spawn_world_object(type_key, GameConfig.tile_to_world(tile), _objects_root)
					adopt.object_id = id
					_shared_objects[id] = adopt
				adopt.spawn_world_pos = GameConfig.tile_to_world(tile)
				adopt.spawn_tile = tile
				pc.adopt_possessed_object(adopt)
				locally_possessed_id = id
				continue
			hide_prop = false # popped out; server row is just lagging — show it
		elif possessed and _known_user_ids.has(possessed_by):
			hide_prop = true # a remote player we can see is wearing it
		# else: idle, or possessed by an absent controller -> render idle
		var obj := _get_shared_object(id)
		if hide_prop:
			if obj:
				obj.consume()
			continue
		# Idle (or orphaned-possessed): render at its shared position.
		var world_pos := GameConfig.tile_to_world(tile)
		if obj == null:
			obj = _spawn_world_object(type_key, world_pos, _objects_root)
			obj.object_id = id
			_shared_objects[id] = obj
		else:
			obj.object_id = id
			obj.respawn_at(world_pos)
		# Home = current shared position, so a death drop / respawn returns it to
		# where the world last agreed it was.
		obj.spawn_world_pos = world_pos
		obj.spawn_tile = tile
		if obj.has_method("apply_row"):
			obj.apply_row(row)
	# A just-claimed/unclaimed house row may be skipped by the local-authority
	# grace window; keep the locally-known entry alive until the PATCH lands.
	for owner in _safe_houses.keys():
		var entry: Dictionary = _safe_houses[owner]
		if _local_authority.has(str(entry.get("id", ""))) and not safe_houses.has(owner):
			safe_houses[owner] = entry
	_carried_rows_by_user = carried_rows_by_user
	_safe_houses = safe_houses
	# Remote players: show loot floating above them from shared carry state.
	for uid in _remote_by_user.keys():
		var remote: Creature = _remote_by_user[uid]
		if not is_instance_valid(remote):
			continue
		if uid == my_uid:
			continue
		var tiers: Array = carried_tiers_by_user.get(uid, [])
		if remote.has_method("update_carried_display"):
			remote.update_carried_display(tiers)
	# Drop local shared objects that no longer exist server-side (skip any the
	# local player is currently wearing, which are legitimately consumed).
	for id in _shared_objects.keys():
		if seen.has(id):
			continue
		var gone := _get_shared_object(id)
		if gone:
			gone.queue_free()
		_shared_objects.erase(id)

# ---------------------------------------------------------------------------
# Smoke clouds (Slice 3): synced via temporary world_objects rows.
# ---------------------------------------------------------------------------

## Register a smoke cloud (local deploy or seen via poll) and build its visual.
# ---------------------------------------------------------------------------
# Pyramid abduction (Slice 6): beam + ship FX, synced via transient rows.
# ---------------------------------------------------------------------------

const ABDUCTION_RADIUS_TILES := 6.0
const ABDUCTION_FX_SEC := 8.0

## Caster-side entry: play the FX locally right away and remember the row id so
## the next poll doesn't replay it.
func _build_downtown_lamps() -> void:
	# A handful of warm streetlamps around the Pyramid / downtown — emission
	# only, no extra OmniLights (keeps the WebGL/Forward+ budget light).
	var tiles: Array[Vector2] = [
		Vector2(25, 27), Vector2(29, 27), Vector2(24, 22), Vector2(30, 22),
		Vector2(23, 25), Vector2(32, 25), Vector2(27, 20), Vector2(20, 30),
	]
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.16, 0.16, 0.18)
	pole_mat.roughness = 0.7
	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(1.0, 0.88, 0.55)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.85, 0.45)
	bulb_mat.emission_energy_multiplier = 1.8
	for tile in tiles:
		# Two of these used to stand in Front St's lanes.
		if MemphisLayout.is_road(Vector2i(int(tile.x), int(tile.y))):
			continue
		var wp := GameConfig.tile_to_world(tile)
		var lamp := Node3D.new()
		lamp.position = Vector3(wp.x, 0, wp.z)
		var pole := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.07, 1.7, 0.07)
		pole.mesh = box
		pole.material_override = pole_mat
		pole.position = Vector3(0, 0.85, 0)
		lamp.add_child(pole)
		var bulb := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.09
		sph.height = 0.16
		bulb.mesh = sph
		bulb.material_override = bulb_mat
		bulb.position = Vector3(0, 1.78, 0)
		lamp.add_child(bulb)
		add_child(lamp)


func _on_run_reset(_row: Dictionary) -> void:
	# Mid-flight Blastoff / abduction FX must not linger into the new run.
	for fx in _live_abduction_fx:
		if fx != null and is_instance_valid(fx):
			fx.queue_free()
	_live_abduction_fx.clear()
	for fx in _live_blastoff_fx:
		if fx != null and is_instance_valid(fx):
			fx.queue_free()
	_live_blastoff_fx.clear()




func play_blastoff_fx() -> void:
	# Celebratory flare + fireworks around the Pyramid — not an abduction.
	var wpos := GameConfig.tile_to_world(Vector2(MemphisLayout.PYRAMID_TILE))
	var root := Node3D.new()
	root.name = "BlastoffFinale"
	root.position = Vector3(wpos.x, 0, wpos.z)
	add_child(root)
	_live_blastoff_fx.append(root)
	# Soaring gold/white sky-beam flare.
	var flare := MeshInstance3D.new()
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.08
	shaft.bottom_radius = 1.15
	shaft.height = 28.0
	flare.mesh = shaft
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.albedo_color = Color(1.0, 0.92, 0.55, 0.55)
	fmat.emission_enabled = true
	fmat.emission = Color(1.0, 0.9, 0.45)
	var compat := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	fmat.emission_energy_multiplier = 1.4 if compat else 3.2
	flare.material_override = fmat
	flare.position = Vector3(0, 16.0, 0)
	root.add_child(flare)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.9, 0.55)
	light.light_energy = 2.2 if compat else 5.0
	light.omni_range = 28.0
	light.shadow_enabled = false
	light.position = Vector3(0, 8.0, 0)
	root.add_child(light)
	# Burst of unshaded "fireworks" sparks in gold, cyan, and violet.
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var pal := [Color(1.0, 0.85, 0.3), Color(1.0, 0.45, 0.2), Color(0.5, 0.9, 1.0), Color(0.85, 0.5, 1.0), Color(1.0, 1.0, 0.85)]
	for i in 42:
		var spark := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = rng.randf_range(0.06, 0.14)
		sph.height = sph.radius * 2.0
		spark.mesh = sph
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.albedo_color = pal[i % pal.size()]
		sm.emission_enabled = true
		sm.emission = sm.albedo_color
		sm.emission_energy_multiplier = 1.2 if compat else 2.4
		spark.material_override = sm
		spark.position = Vector3(0, 3.2, 0)
		root.add_child(spark)
		var dir := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(0.4, 1.6), rng.randf_range(-1.0, 1.0)).normalized()
		dir *= rng.randf_range(4.0, 11.0)
		var tws := spark.create_tween()
		tws.tween_property(spark, "position", spark.position + dir, 1.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tws.parallel().tween_property(spark, "scale", Vector3.ZERO, 1.6).set_delay(0.35)
	var tw := root.create_tween()
	tw.tween_property(flare, "scale", Vector3(1.8, 1.35, 1.8), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(flare, "scale", Vector3(0.6, 1.6, 0.6), 1.8)
	tw.parallel().tween_property(fmat, "albedo_color:a", 0.0, 2.2)
	tw.tween_callback(func() -> void:
		if is_instance_valid(root):
			root.queue_free()
		_live_blastoff_fx.erase(root)
	)
	# Pull the camera back so the flare reads against the sky.
	GameState.abduction_zoom_requested.emit(4.0)


func register_abduction(id: String, tile: Vector2) -> void:
	if not id.is_empty():
		_abductions_seen[id] = true
	_run_abduction(tile, true)

## Caster calls this once the shared row id is known (FX already played).
func note_abduction_seen(id: String) -> void:
	if not id.is_empty():
		_abductions_seen[id] = true

## Play the beam/ship and resolve consequences: nearby NPC vehicles get taken,
## and OUR player (if in the beam, not the pyramid itself) gets abducted.
func _run_abduction(tile: Vector2, i_am_caster: bool) -> void:
	var wpos := GameConfig.tile_to_world(tile)
	_spawn_abduction_fx(wpos)
	# If the show is anywhere near our screen, pull the camera back so the beam
	# and saucer (high above the close-zoom frame) are actually visible.
	var me := GameState.player_creature
	if me and is_instance_valid(me):
		var d := Vector2(me.position.x, me.position.z).distance_to(Vector2(wpos.x, wpos.z))
		if d < 24.0 * GameConfig.TILE_SIZE:
			GameState.abduction_zoom_requested.emit(ABDUCTION_FX_SEC)
	var traffic := GameState.npc_traffic
	if traffic != null and is_instance_valid(traffic) and traffic.has_method("abduct_near"):
		traffic.abduct_near(wpos, ABDUCTION_RADIUS_TILES)
	if i_am_caster:
		return
	var player := GameState.player_creature
	if player == null or not is_instance_valid(player) or player.is_dead or player.is_spawning:
		return
	if player.form_key == FormDefs.PYRAMID:
		return # pyramids don't abduct pyramids
	var d := Vector2(player.position.x, player.position.z).distance_to(Vector2(wpos.x, wpos.z))
	if d <= ABDUCTION_RADIUS_TILES * GameConfig.TILE_SIZE:
		player.apply_death(FormDefs.DEATH_ABDUCTED, false)

## The beam: a glowing column from the pyramid apex; the ship: a saucer that
## drops in above it, hovers while the beam runs, then zips away.
func _spawn_abduction_fx(world_pos: Vector3, scale_mul: float = 1.0) -> void:
	var root := Node3D.new()
	root.position = Vector3(world_pos.x, 0, world_pos.z)
	root.scale = Vector3(scale_mul, scale_mul, scale_mul)
	add_child(root)
	_live_abduction_fx.append(root)
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.albedo_color = Color(0.5, 1.0, 0.7, 0.45)
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var beam := MeshInstance3D.new()
	var beam_mesh := CylinderMesh.new()
	# Tall column reaching into the sky: at default zoom anything hovering just
	# above the apex is off the top of the frame, so the beam has to be big to
	# read on screen.
	beam_mesh.top_radius = 1.4
	beam_mesh.bottom_radius = 0.5
	beam_mesh.height = 9.0
	beam.mesh = beam_mesh
	beam.material_override = beam_mat
	beam.position = Vector3(0, 2.3 + 4.5, 0)
	beam.scale = Vector3(0.05, 1.0, 0.05)
	root.add_child(beam)
	var ship := Node3D.new()
	var hull := MeshInstance3D.new()
	var hull_mesh := CylinderMesh.new()
	hull_mesh.top_radius = 0.9
	hull_mesh.bottom_radius = 1.6
	hull_mesh.height = 0.5
	hull.mesh = hull_mesh
	hull.material_override = _quad_mat(Color(0.4, 0.44, 0.5))
	ship.add_child(hull)
	var dome := MeshInstance3D.new()
	var dome_mesh := SphereMesh.new()
	dome_mesh.radius = 0.6
	dome_mesh.height = 0.8
	dome.mesh = dome_mesh
	var dome_mat := StandardMaterial3D.new()
	dome_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dome_mat.albedo_color = Color(0.55, 0.95, 0.75, 0.8)
	dome_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dome.material_override = dome_mat
	dome.position = Vector3(0, 0.35, 0)
	ship.add_child(dome)
	ship.position = Vector3(0, 14.0, 0)
	root.add_child(ship)
	var tw := root.create_tween()
	# Ship swoops in low over the apex (a big looming saucer — heights above
	# ~5.5 are out of frame at default zoom), beam blooms, hold, then leaves.
	tw.tween_property(ship, "position:y", 5.0, 0.7).set_ease(Tween.EASE_OUT)
	tw.tween_property(beam, "scale", Vector3(1, 1, 1), 0.4).set_ease(Tween.EASE_OUT)
	tw.tween_interval(ABDUCTION_FX_SEC - 2.1)
	tw.tween_property(beam, "scale", Vector3(0.05, 1.0, 0.05), 0.4).set_ease(Tween.EASE_IN)
	tw.tween_property(ship, "position:y", 30.0, 0.6).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		_live_abduction_fx.erase(root)
		if is_instance_valid(root):
			root.queue_free()
	)

func register_smoke_cloud(id: String, world_pos: Vector3, duration: float) -> void:
	var key := id if not id.is_empty() else "local_%d" % Time.get_ticks_msec()
	if _smoke_clouds.has(key):
		return
	var node := _make_smoke_node(world_pos)
	add_child(node)
	_smoke_clouds[key] = {
		"pos": world_pos,
		"until": Time.get_ticks_msec() + int(duration * 1000.0),
		"node": node,
	}

## A puffy cluster of soft gray blobs; scales in for a quick "FWOOSH" feel.
func _make_smoke_node(world_pos: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = Vector3(world_pos.x, 0.0, world_pos.z)
	var r := GameConfig.SMOKE_CLOUD_RADIUS_TILES * GameConfig.TILE_SIZE
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.62, 0.62, 0.64, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(world_pos)
	for i in 9:
		var blob := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		var br := rng.randf_range(r * 0.35, r * 0.6)
		mesh.radius = br
		mesh.height = br * 1.6
		blob.mesh = mesh
		blob.material_override = mat
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.0, r * 0.62)
		blob.position = Vector3(cos(a) * d, rng.randf_range(0.3, 1.1), sin(a) * d)
		root.add_child(blob)
	root.scale = Vector3.ONE * 0.15
	var tween := create_tween()
	tween.tween_property(root, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_BACK)
	return root

func _in_smoke(world_pos: Vector3) -> bool:
	var r := GameConfig.SMOKE_CLOUD_RADIUS_TILES * GameConfig.TILE_SIZE
	var p := Vector2(world_pos.x, world_pos.z)
	for key in _smoke_clouds:
		var cp: Vector3 = _smoke_clouds[key]["pos"]
		if p.distance_to(Vector2(cp.x, cp.z)) <= r:
			return true
	return false

func _process(delta: float) -> void:
	_update_occlusion_fades(delta)
	_update_smoke_clouds()
	_update_pyramid_visibility()

## While ANY creature is shapeshifted into the Pyramid, the scenery pyramid
## hides (the creature's synced form stands in for it — no duplicate).
func _update_pyramid_visibility() -> void:
	if _pyramid_obj == null or not is_instance_valid(_pyramid_obj) or _pyramid_obj.consumed:
		return
	var claimed := false
	for c in GameState.creatures.values():
		if c != null and is_instance_valid(c) and not c.is_dead and c.form_key == FormDefs.PYRAMID:
			claimed = true
			break
	_pyramid_obj.visible = not claimed

## Fade any tall solid (building/tower/tree/pyramid) that sits between the
## camera and the local player so the player is never hidden behind it.
## Cheap segment test in XZ + a height check, throttled to 10Hz.
var _occ_accum := 0.0

func _update_occlusion_fades(delta: float) -> void:
	_occ_accum += delta
	if _occ_accum < 0.1:
		return
	_occ_accum = 0.0
	var player := GameState.player_creature
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var have_ray: bool = player != null and is_instance_valid(player) and cam != null
	var a := Vector2.ZERO
	var ab := Vector2.ZERO
	var ab_len2 := 0.0
	var cam_y := 0.0
	var player_y := 0.0
	if have_ray:
		a = Vector2(cam.global_position.x, cam.global_position.z)
		var b := Vector2(player.position.x, player.position.z)
		ab = b - a
		ab_len2 = ab.length_squared()
		cam_y = cam.global_position.y
		player_y = player.position.y + 0.4
	for obj in GameState.world_objects:
		if not is_instance_valid(obj):
			continue
		if obj.kind != "building" and obj.kind != "tree":
			continue
		var fade := false
		if have_ray and ab_len2 > 0.01:
			var o := Vector2(obj.position.x, obj.position.z)
			var t := clampf((o - a).dot(ab) / ab_len2, 0.0, 1.0)
			# Ignore hits basically at the player/camera; only true in-betweens.
			if t > 0.05 and t < 0.97:
				var closest := a + ab * t
				if closest.distance_to(o) < obj.radius + 0.45:
					var ray_h := lerpf(cam_y, player_y, t)
					fade = ray_h < obj.occlusion_height()
		obj.set_occlusion_faded(fade)

## Expire finished clouds and apply concealment: remote players and loose money
## inside any cloud are invisible (the local player always sees themself).
func _update_smoke_clouds() -> void:
	if _smoke_clouds.is_empty():
		return
	var now := Time.get_ticks_msec()
	for key in _smoke_clouds.keys():
		if now > int(_smoke_clouds[key]["until"]):
			var node: Node3D = _smoke_clouds[key]["node"]
			if is_instance_valid(node):
				var tween := create_tween()
				tween.tween_property(node, "scale", Vector3.ONE * 0.05, 0.5)
				tween.tween_callback(node.queue_free)
			_smoke_clouds.erase(key)
	var any_active := not _smoke_clouds.is_empty()
	for uid in _remote_by_user:
		var remote: Creature = _remote_by_user[uid]
		if is_instance_valid(remote):
			remote.visible = not (any_active and _in_smoke(remote.position))
	for obj in GameState.world_objects:
		if is_instance_valid(obj) and obj.is_money() and not obj.consumed:
			obj.visible = not (any_active and _in_smoke(obj.position))
	# All clouds just ended -> one final pass above already restored visibility.

## Seconds since a row's updated_at stamp ("YYYY-MM-DDTHH:MM:SSZ", UTC).
func _row_age_sec(row: Dictionary) -> float:
	var stamp := str(row.get("updated_at", ""))
	if stamp.length() < 19:
		return 0.0
	var then := Time.get_unix_time_from_datetime_string(stamp.substr(0, 19))
	if then <= 0:
		return 0.0
	return maxf(0.0, Time.get_unix_time_from_system() - float(then))

## owner_name straight from a row can be JSON null; str(null) would give "<null>".
func _row_owner_name(row: Dictionary) -> String:
	var v: Variant = row.get("owner_name")
	return v if typeof(v) == TYPE_STRING else ""

## Spawn a freshly-combined money object into the world for immediate feedback.
## If `object_id` is set (an online create returned a row id), it's tracked in the
## shared set so the next poll matches it by id instead of duplicating it.
func spawn_money_object(type_key: String, world_pos: Vector3, owner_name: String, object_id: String = "") -> WorldObject:
	_ensure_objects_root()
	# Don't double-spawn if a poll already materialized this id.
	if not object_id.is_empty() and _shared_objects.has(object_id):
		var existing: WorldObject = _shared_objects[object_id]
		if is_instance_valid(existing):
			existing.set_money_owner(owner_name)
			return existing
	var obj := _spawn_world_object(type_key, world_pos, _objects_root)
	obj.object_id = object_id
	obj.set_money_owner(owner_name)
	if not object_id.is_empty():
		_shared_objects[object_id] = obj
	return obj

## A claimed NPC vehicle becomes a real world object (possessed by the claimer).
## Spawned consumed-side-up by the caller; tracked once the create returns an id.
func materialize_claimed_vehicle(type_key: String, world_pos: Vector3) -> WorldObject:
	_ensure_objects_root()
	return _spawn_world_object(type_key, world_pos, _objects_root)

## Track a locally-created object under its server row id so the next poll
## matches it instead of spawning a duplicate.
func track_shared_object(obj: WorldObject) -> void:
	if obj == null or not is_instance_valid(obj) or obj.object_id.is_empty():
		return
	_shared_objects[obj.object_id] = obj

# ---------------------------------------------------------------------------
# Slice 7 helpers: stealing + safe houses.
# ---------------------------------------------------------------------------

## Player name for a user_id from the remote roster ("Someone" if unknown).
func display_name_for_uid(uid: String) -> String:
	var remote: Creature = _remote_by_user.get(uid)
	if remote and is_instance_valid(remote) and not remote.creature_name.is_empty():
		return remote.creature_name
	return "Someone"

## Money rows a given player is hauling, per the latest poll:
## [{id, tier, type, owner}].
func carried_rows_for(uid: String) -> Array:
	return _carried_rows_by_user.get(uid, [])

## Nearest visible remote player within `radius` (world units of `pos`) who is
## hauling money: {"uid", "name", "rows"} or {}.
func nearest_carrier(pos: Vector2, radius: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d := radius
	for uid in _carried_rows_by_user.keys():
		var rows: Array = _carried_rows_by_user[uid]
		if rows.is_empty():
			continue
		var remote: Creature = _remote_by_user.get(uid)
		if remote == null or not is_instance_valid(remote) or remote.is_dead or not remote.visible:
			continue
		var d := pos.distance_to(Vector2(remote.position.x, remote.position.z))
		if d <= best_d:
			best_d = d
			best = {"uid": uid, "name": remote.creature_name, "rows": rows}
	return best

## Hand the local player a WorldObject instance for a money row they just stole
## (the prop was hidden while the victim carried it, so it may not exist yet).
func claim_carried_object(id: String, type_key: String, world_pos: Vector3) -> WorldObject:
	var obj: WorldObject = _shared_objects.get(id)
	if obj == null or not is_instance_valid(obj):
		_ensure_objects_root()
		obj = _spawn_world_object(type_key, world_pos, _objects_root)
		obj.object_id = id
		_shared_objects[id] = obj
	obj.consume()
	return obj

## {"id": row id, "tile": Vector2} of a player's claimed safe house, or {}.
func safe_house_for(player_name: String) -> Dictionary:
	return _safe_houses.get(player_name, {})

## Record a claim/unclaim locally (instant respawn-choice availability while
## the owner_name PATCH is still in flight).
func note_safe_house(player_name: String, id: String, tile: Vector2, raw: String = "") -> void:
	if id.is_empty():
		_safe_houses.erase(player_name)
	else:
		_safe_houses[player_name] = {"id": id, "tile": tile, "raw": raw}

## Swap the client-config fallback objects for the shared set exactly once, the
## first time a world_objects poll succeeds. Keeps any fallback object the player
## is currently wearing (consumed) so an in-progress shapeshift isn't yanked away.
func _activate_shared_objects() -> void:
	if _shared_active:
		return
	_shared_active = true
	for obj in _fallback_interactive:
		if is_instance_valid(obj) and not obj.consumed:
			obj.queue_free()
	_fallback_interactive.clear()

## Spawn a big, bright, clearly-visible explosion FX and apply its lethal radius
## to the local player and client-local NPCs. Nearby propane tanks / BBQ grills
## (and players wearing those forms) chain-detonate into further blasts.
## `from_sync` is true when another client's broadcast row triggered this —
## skip re-broadcast but still scatter money and propagate the chain locally.
func spawn_explosion(world_pos: Vector3, radius: float, from_sync: bool = false) -> void:
	if _explosion_chain_depth == 0:
		_explosion_chain_guard.clear()
		_explosion_chain_count = 0
	_explosion_chain_depth += 1
	_explosion_chain_count += 1
	if _explosion_chain_count > EXPLOSION_CHAIN_MAX:
		_explosion_chain_depth -= 1
		return
	GameSfx.play("explosion")
	_play_explosion_fx(world_pos, radius)
	_apply_explosion_hits(world_pos, radius)
	_scatter_money(world_pos, maxf(radius * 1.6, 3.0))
	if not from_sync:
		_broadcast_explosion(world_pos, radius)
	_propagate_explosion_chain(world_pos, radius)
	_explosion_chain_depth -= 1
	if _explosion_chain_depth == 0:
		_explosion_chain_guard.clear()

func _play_explosion_fx(world_pos: Vector3, radius: float) -> void:
	var origin := world_pos + Vector3(0, 0.5, 0)
	var peak := maxf(radius, 1.5)

	# Fireball core (unshaded + emissive so it stays bright regardless of lighting).
	var core := MeshInstance3D.new()
	var core_mesh := SphereMesh.new()
	core_mesh.radius = 0.35
	core_mesh.height = 0.7
	core.mesh = core_mesh
	var core_mat := StandardMaterial3D.new()
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_mat.albedo_color = Color(1.0, 0.62, 0.15, 0.95)
	core_mat.emission_enabled = true
	core_mat.emission = Color(1.0, 0.45, 0.1)
	core_mat.emission_energy_multiplier = 6.0
	core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	core.material_override = core_mat
	core.position = origin
	add_child(core)

	# Bright white flash shell that pops fast and fades.
	var flash := MeshInstance3D.new()
	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.35
	flash_mesh.height = 0.7
	flash.mesh = flash_mesh
	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.albedo_color = Color(1.0, 0.95, 0.8, 0.9)
	flash_mat.emission_enabled = true
	flash_mat.emission = Color(1.0, 0.9, 0.7)
	flash_mat.emission_energy_multiplier = 8.0
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash.material_override = flash_mat
	flash.position = origin
	add_child(flash)

	# A real light burst for extra punch (single one-shot omni light is cheap).
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.6, 0.25)
	light.light_energy = 6.0
	light.omni_range = peak * 4.0
	light.position = origin
	add_child(light)

	var tween := create_tween()
	tween.set_parallel(true)
	# Core swells slowly and fades over ~0.85s.
	tween.tween_property(core, "scale", Vector3.ONE * peak * 2.6, 0.85)
	tween.tween_property(core_mat, "albedo_color:a", 0.0, 0.85)
	# Flash snaps out bigger and vanishes fast.
	tween.tween_property(flash, "scale", Vector3.ONE * peak * 3.2, 0.25)
	tween.tween_property(flash_mat, "albedo_color:a", 0.0, 0.3)
	tween.tween_property(light, "light_energy", 0.0, 0.5)
	tween.chain().tween_callback(func() -> void:
		core.queue_free()
		flash.queue_free()
		light.queue_free())

func _apply_explosion_hits(world_pos: Vector3, radius: float) -> void:
	var player := GameState.player_creature
	if player and is_instance_valid(player) and player.has_method("apply_explosion"):
		player.apply_explosion(world_pos, radius)
	var hum := GameState.npc_humans
	if hum != null and is_instance_valid(hum) and hum.has_method("explosion_hit"):
		hum.explosion_hit(world_pos, radius)
	var zoo := GameState.zoo_animals
	if zoo != null and is_instance_valid(zoo) and zoo.has_method("explosion_hit"):
		zoo.explosion_hit(world_pos, radius)
	var traffic := GameState.npc_traffic
	if traffic != null and is_instance_valid(traffic) and traffic.has_method("explosion_hit"):
		traffic.explosion_hit(world_pos, radius)

## Detonate idle propane / BBQ props and shapeshifted players inside `radius`.
func _propagate_explosion_chain(center: Vector3, radius: float) -> void:
	var origin := Vector2(center.x, center.z)
	var pending: Array = []
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed:
			continue
		if not FormDefs.is_explosive_kind(obj.kind):
			continue
		var key := _explosion_chain_key_for_object(obj)
		if _explosion_chain_guard.has(key):
			continue
		var opos := Vector2(obj.position.x, obj.position.z)
		if origin.distance_to(opos) > radius + obj.radius:
			continue
		pending.append({"kind": "world", "key": key, "pos": obj.position, "obj": obj})
	for cid in GameState.creatures:
		var c: Creature = GameState.creatures[cid]
		if c == null or not is_instance_valid(c) or c.is_dead or c.is_spawning:
			continue
		if not FormDefs.is_explosive_kind(FormDefs.kind(c.form_key)):
			continue
		var ckey := _explosion_chain_key_for_creature(cid)
		if _explosion_chain_guard.has(ckey):
			continue
		var cpos := Vector2(c.position.x, c.position.z)
		if origin.distance_to(cpos) > radius + FormDefs.radius(c.form_key):
			continue
		pending.append({"kind": "creature", "key": ckey, "pos": c.position, "creature": c})
	for entry in pending:
		_explosion_chain_guard[entry["key"]] = true
		if str(entry["kind"]) == "world":
			_consume_explosive_object(entry["obj"])
		else:
			_detonate_explosive_creature(entry["creature"])
		spawn_explosion(entry["pos"], Creature.EXPLOSION_RADIUS, true)

func _explosion_chain_key_for_object(obj: WorldObject) -> String:
	if not obj.object_id.is_empty():
		return "obj:%s" % obj.object_id
	var t := Vector2i(int(floor(obj.position.x)), int(floor(obj.position.z)))
	return "obj:local:%d,%d" % [t.x, t.y]

func _explosion_chain_key_for_creature(creature_id: String) -> String:
	return "creature:%s" % creature_id

func _consume_explosive_object(obj: WorldObject) -> void:
	if obj == null or not is_instance_valid(obj) or obj.consumed:
		return
	reseed_destroyed_prop(obj)

func _detonate_explosive_creature(c: Creature) -> void:
	if c == null or not is_instance_valid(c) or c.is_dead:
		return
	if c.is_player and c.has_method("apply_death"):
		c.apply_death(FormDefs.DEATH_PROPANE, true)

## A prop was destroyed (exploded propane/grill, busted ATM): hide it now and
## bring it back later at a random open tile in its home region(s) — never
## instantly on the same spot. Shared rows get a "reseed:<due>" owner marker
## (any client finishes the reseed, so it survives disconnects); client-local
## fallback objects use a plain timer.
func reseed_destroyed_prop(obj: WorldObject) -> void:
	if obj == null or not is_instance_valid(obj):
		return
	var type_key := obj.type_key
	var tile := Vector2(GameConfig.world_to_tile(obj.position))
	obj.consume()
	var delay := GameConfig.reseed_delay_for_type(type_key)
	if not obj.object_id.is_empty() and NetworkService.is_online():
		var due := int(Time.get_unix_time_from_system() + delay)
		note_local_authority(obj.object_id)
		NetworkService.update_world_object(obj.object_id, {
			"state": "idle", "possessed_by": null,
			"owner_name": "reseed:%d" % due,
		})
		return
	var timer := get_tree().create_timer(delay)
	timer.timeout.connect(func() -> void:
		if not is_instance_valid(obj):
			return
		var fresh := GameState.free_drop_tile(GameConfig.reseed_tile_for_type(type_key, tile))
		var wp := GameConfig.tile_to_world(fresh)
		obj.respawn_at(wp)
		obj.spawn_world_pos = wp
		obj.spawn_tile = fresh)

# ---------------------------------------------------------------------------
# ATMs (July 6): ram one with any moving vehicle and it bursts into 3 unowned
# money bags, then reseeds in its region the NEXT day (reseed marker flow).
# ---------------------------------------------------------------------------

const ATM_BURST_BAGS := 4  # unused; RunDefs.ATM_BURST_STACKS is source of truth

## Live ATM cache, refreshed once per frame — NPC traffic probes every vehicle
## every frame, so scanning the full world-object list each call is too hot.
var _atm_cache: Array = []
var _atm_cache_frame := -1

func _live_atms() -> Array:
	var f := Engine.get_process_frames()
	if int(f) != _atm_cache_frame:
		_atm_cache_frame = int(f)
		_atm_cache = []
		for o in GameState.world_objects:
			var obj := o as WorldObject
			if obj != null and is_instance_valid(obj) and not obj.consumed and obj.type_key == "atm":
				_atm_cache.append(obj)
	return _atm_cache

## Called by the local player's vehicle contacts and by local NPC traffic.
## Returns true when an ATM within reach of `center` (world XZ) burst.
func try_strike_atm(center: Vector2, radius: float) -> bool:
	for o in _live_atms():
		var obj := o as WorldObject
		if obj == null or not is_instance_valid(obj) or obj.consumed:
			continue
		if center.distance_to(Vector2(obj.position.x, obj.position.z)) > radius + obj.radius:
			continue
		_burst_atm(obj)
		return true
	return false

func _burst_atm(obj: WorldObject) -> void:
	var tile := Vector2(GameConfig.world_to_tile(obj.position))
	GameState.show_toast(MemphisLines.atm_burst())
	GameSfx.play("atm")
	spawn_money_combine_fx(obj.position)
	reseed_destroyed_prop(obj)
	for i in RunDefs.ATM_BURST_STACKS:
		var cash_tile := GameState.free_drop_tile(
			tile + Vector2(randf_range(-1.5, 1.5), randf_range(-1.5, 1.5)))
		_spawn_atm_stack(cash_tile)

func _spawn_atm_stack(tile: Vector2) -> void:
	var wp := GameConfig.tile_to_world(tile)
	if not NetworkService.is_online():
		spawn_money_object("money_stack", wp, "")
		return
	var created: Dictionary = await NetworkService.create_world_object(
		{"type": "money_stack", "x": tile.x, "y": tile.y, "state": "idle"})
	var id := str(created.get("id", ""))
	spawn_money_object("money_stack", wp, "", id)
	if not id.is_empty():
		note_local_authority(id)

func _broadcast_explosion(world_pos: Vector3, radius: float) -> void:
	if not NetworkService.is_online():
		return
	var tile := Vector2(GameConfig.world_to_tile(world_pos))
	var created: Dictionary = await NetworkService.create_world_object({
		"type": "explosion",
		"x": tile.x,
		"y": tile.y,
		"state": "idle",
		"owner_name": str(radius),
		"possessed_by": NetworkService.get_user_id(),
	})
	var id := str(created.get("id", ""))
	if id.is_empty():
		return
	await get_tree().create_timer(12.0).timeout
	note_deleted(id)
	NetworkService.delete_world_object(id)

## Blasts near money: loose stacks get flung to nearby open tiles, and COMBINED
## money breaks DOWN a tier (vault -> two bags, bag -> two stacks). Explosions
## never destroy money (design rule) — they just undo the bundling.
func _scatter_money(world_pos: Vector3, scatter_radius: float) -> void:
	var origin := Vector2(world_pos.x, world_pos.z)
	var hit: Array[WorldObject] = []
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed or not obj.is_money():
			continue
		if origin.distance_to(Vector2(obj.position.x, obj.position.z)) <= scatter_radius:
			hit.append(obj)
	for obj in hit:
		# Combining is gone, so blasts only fling loot — they never demote it.
		_fling_money(obj, origin)

## Fling one money object away from the blast to a nearby open tile, and persist
## the new position so every client agrees where it landed.
func _fling_money(obj: WorldObject, origin: Vector2) -> void:
	var away := (Vector2(obj.position.x, obj.position.z) - origin).normalized()
	if away.length_squared() < 0.01:
		away = Vector2.RIGHT.rotated(randf() * TAU)
	var dist := randf_range(1.5, 3.0)
	var cur_tile := Vector2(GameConfig.world_to_tile(obj.position))
	var new_tile := cur_tile + away * dist + Vector2(randf_range(-0.6, 0.6), randf_range(-0.6, 0.6))
	new_tile = GameState.free_drop_tile(new_tile) # never into the river or inside a prop
	var new_pos := GameConfig.tile_to_world(new_tile)
	obj.respawn_at(new_pos)
	obj.spawn_world_pos = new_pos
	obj.spawn_tile = new_tile
	if not obj.object_id.is_empty():
		note_local_authority(obj.object_id)
		NetworkService.drop_money_object(obj.object_id, new_tile.x, new_tile.y, obj.owner_name)

## Split a bag/vault caught in a blast into TWO objects of the tier below, thrown
## to different sides. Bags keep the owner label; stacks are unowned as always.
## Only the client that spawned the explosion runs this (no PATCH race).
func _demote_money(obj: WorldObject, origin: Vector2) -> void:
	var child_tier: int = obj.tier - 1
	var type_key := "money_bag" if child_tier >= FormDefs.TIER_BAG else "money_stack"
	var owner: String = obj.owner_name if child_tier >= FormDefs.TIER_BAG else ""
	var base := Vector2(GameConfig.world_to_tile(obj.position))
	var away := (Vector2(obj.position.x, obj.position.z) - origin).normalized()
	if away.length_squared() < 0.01:
		away = Vector2.RIGHT.rotated(randf() * TAU)
	GameState.show_toast(MemphisLines.blast_broke(FormDefs.tier_display(obj.tier)))
	# Remove the source (tombstoned so a stale poll can't resurrect it).
	obj.consume()
	if not obj.object_id.is_empty():
		note_deleted(obj.object_id)
		NetworkService.delete_world_object(obj.object_id)
	obj.queue_free()
	for k in 2:
		var side := away.rotated(deg_to_rad(-45.0 + 90.0 * float(k)) + randf_range(-0.3, 0.3))
		var tile := GameState.free_drop_tile(base + side * randf_range(1.5, 2.8))
		_spawn_demoted_money(type_key, tile, owner)

func _spawn_demoted_money(type_key: String, tile: Vector2, owner: String) -> void:
	var new_id := ""
	if NetworkService.is_online():
		var fields := {"type": type_key, "x": tile.x, "y": tile.y, "state": "idle"}
		if not owner.is_empty():
			fields["owner_name"] = owner
		var created: Dictionary = await NetworkService.create_world_object(fields)
		new_id = str(created.get("id", ""))
	spawn_money_object(type_key, GameConfig.tile_to_world(tile), owner, new_id)

## A squished alien leaves a blood splat: one main puddle + a few random droplet
## blobs, all flat against the ground, fading away over several seconds.
func spawn_blood_splat(world_pos: Vector3) -> void:
	var splat := Node3D.new()
	splat.position = Vector3(world_pos.x, 0.0, world_pos.z)
	add_child(splat)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.55, 0.04, 0.04, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Main puddle.
	var puddle := CylinderMesh.new()
	puddle.top_radius = 0.3
	puddle.bottom_radius = 0.3
	puddle.height = 0.02
	splat.add_child(_flat_blob(puddle, mat, Vector3(0, 0.062, 0)))
	# Scattered droplets around it.
	for i in 5:
		var drop := CylinderMesh.new()
		var r := randf_range(0.05, 0.12)
		drop.top_radius = r
		drop.bottom_radius = r
		drop.height = 0.02
		var ang := randf() * TAU
		var d := randf_range(0.25, 0.55)
		splat.add_child(_flat_blob(drop, mat, Vector3(cos(ang) * d, 0.058, sin(ang) * d)))
	var tween := create_tween()
	tween.tween_interval(4.0)                                # stay vivid for a beat
	tween.tween_property(mat, "albedo_color:a", 0.0, 4.0)   # then fade out
	tween.tween_callback(splat.queue_free)

## A vehicle wreck: body chunks + wheels scatter from the impact and fade away.
func spawn_vehicle_wreck(world_pos: Vector3, form_key: String) -> void:
	var root := Node3D.new()
	root.position = Vector3(world_pos.x, 0.0, world_pos.z)
	add_child(root)
	var is_bus := form_key == FormDefs.MATA_BUS
	var body_col := Color(0.15, 0.28, 0.55)
	if is_bus or form_key == FormDefs.KAREN:
		body_col = Color(0.93, 0.94, 0.95)
	elif form_key == FormDefs.CHARGER:
		body_col = Color(0.08, 0.08, 0.1)
	elif form_key == FormDefs.TRUCK:
		body_col = Color(0.55, 0.35, 0.12)
	var part_mat := StandardMaterial3D.new()
	part_mat.albedo_color = body_col
	part_mat.roughness = 0.55
	var wheel_mat := StandardMaterial3D.new()
	wheel_mat.albedo_color = Color(0.05, 0.05, 0.06)
	wheel_mat.roughness = 0.9
	for i in 4:
		var chunk := BoxMesh.new()
		chunk.size = Vector3(
			randf_range(0.25, 0.55) if not is_bus else randf_range(0.35, 0.75),
			randf_range(0.12, 0.32),
			randf_range(0.25, 0.65) if not is_bus else randf_range(0.4, 0.9),
		)
		var mi := MeshInstance3D.new()
		mi.mesh = chunk
		mi.material_override = part_mat
		root.add_child(mi)
		var ang := randf() * TAU
		var dist := randf_range(0.8, 2.0)
		var end := Vector3(cos(ang) * dist, 0.06, sin(ang) * dist)
		mi.position = Vector3(0, 0.18, 0)
		var tw := root.create_tween()
		tw.set_parallel(true)
		tw.tween_property(mi, "position", end, 0.48).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(mi, "rotation", Vector3(randf(), randf(), randf()) * TAU, 0.48)
	var wheel_count := 4 if not is_bus else 6
	for i in wheel_count:
		var wheel := CylinderMesh.new()
		wheel.top_radius = 0.14 if not is_bus else 0.17
		wheel.bottom_radius = wheel.top_radius
		wheel.height = 0.1
		var wi := MeshInstance3D.new()
		wi.mesh = wheel
		wi.material_override = wheel_mat
		wi.rotation_degrees = Vector3(0, 0, 90)
		root.add_child(wi)
		var ang := randf() * TAU
		var dist := randf_range(1.0, 2.4)
		var end := Vector3(cos(ang) * dist, 0.08, sin(ang) * dist)
		wi.position = Vector3(0, 0.12, 0)
		var tw := root.create_tween()
		tw.set_parallel(true)
		tw.tween_property(wi, "position", end, 0.52).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(wi, "rotation:x", wi.rotation.x + randf_range(5.0, 10.0), 0.52)
	var fade := create_tween()
	fade.tween_interval(1.1)
	fade.tween_method(func(a: float) -> void:
		part_mat.albedo_color.a = a
		wheel_mat.albedo_color.a = a
		var fade_on := a < 0.99
		part_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if fade_on else BaseMaterial3D.TRANSPARENCY_DISABLED
		wheel_mat.transparency = part_mat.transparency,
		1.0, 0.0, 1.3)
	fade.tween_callback(root.queue_free)

func _flat_blob(mesh: Mesh, mat: StandardMaterial3D, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	return mi

## Quick green sparkle when two money piles combine into the next tier.
func spawn_loot_pickup_fx(world_pos: Vector3, type_key: String = "") -> void:
	var origin := world_pos + Vector3(0, 0.7, 0)
	var pop := Label3D.new()
	var pretty := "PICKED UP"
	match type_key:
		"cargo_crate":
			pretty = "+CARGO"
		"money_bag":
			pretty = "+BAG"
		"vault":
			pretty = "+VAULT"
		"money_stack":
			pretty = "+STACK"
	pop.text = pretty
	pop.font_size = 48
	pop.modulate = Color(1.0, 0.95, 0.55)
	pop.outline_size = 10
	pop.outline_modulate = Color(0.05, 0.04, 0.0, 1.0)
	pop.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	pop.no_depth_test = true
	pop.position = origin
	add_child(pop)
	var flash := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.18
	sph.height = 0.36
	flash.mesh = sph
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.3, 0.8)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.8, 0.25)
	mat.emission_energy_multiplier = 3.0
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash.material_override = mat
	flash.position = origin
	add_child(flash)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(pop, "position:y", origin.y + 1.1, 0.55)
	tw.tween_property(pop, "modulate:a", 0.0, 0.55)
	tw.tween_property(flash, "scale", Vector3.ONE * 2.0, 0.35)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.4)
	tw.chain().tween_callback(func():
		pop.queue_free()
		flash.queue_free()
	)


func spawn_money_combine_fx(world_pos: Vector3) -> void:
	var origin := world_pos + Vector3(0, 0.55, 0)
	var burst := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.25
	mesh.height = 0.5
	burst.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.35, 1.0, 0.45, 0.85)
	mat.emission_enabled = true
	mat.emission = Color(0.2, 0.85, 0.35)
	mat.emission_energy_multiplier = 4.0
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	burst.material_override = mat
	burst.position = origin
	add_child(burst)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(burst, "scale", Vector3.ONE * 2.2, 0.35)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.4)
	tween.chain().tween_callback(burst.queue_free)

func get_player_creature() -> Creature:
	return GameState.player_creature

func sync_remote_creatures(rows: Array) -> void:
	var player_uid := NetworkService.get_user_id()
	var seen: Dictionary = {}
	var known: Dictionary = {}
	var remote_count := 0
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var uid := str(row.get("user_id", ""))
		if not uid.is_empty():
			known[uid] = true
		if uid.is_empty() or uid == player_uid:
			continue
		remote_count += 1
		seen[uid] = true
		if _remote_by_user.has(uid):
			var existing: Creature = _remote_by_user[uid]
			if is_instance_valid(existing):
				existing.apply_remote_state(row)
			continue
		var data := NetworkService.db_row_to_player_data(row, false)
		var remote: Creature = CREATURE_SCENE.instantiate() as Creature
		creatures_root.add_child(remote)
		remote.setup(data)
		_remote_by_user[uid] = remote
	for uid in _remote_by_user.keys():
		if seen.has(uid):
			continue
		var creature: Creature = _remote_by_user[uid]
		if is_instance_valid(creature):
			creature.queue_free()
		_remote_by_user.erase(uid)
	_known_user_ids = known
	var current_log := Vector2i(remote_count, _remote_by_user.size())
	if current_log != _last_remote_log:
		_last_remote_log = current_log
		GameState.add_admin_log("Remote sync: %d other profiles, %d visible" % [remote_count, _remote_by_user.size()])

func show_click_marker(world_pos: Vector3) -> void:
	click_marker.visible = true
	click_marker.position = world_pos + Vector3(0, 0.09, 0)
	var tween := create_tween()
	tween.tween_property(click_marker, "scale", Vector3(1.2, 1.2, 1.2), 0.25)
	tween.tween_callback(func(): click_marker.visible = false)


func restore_retired_scenery() -> void:
	_house_homes_done.clear()
	_tree_homes_done.clear()
	for tile in _scenery_houses.keys():
		var obj: WorldObject = _scenery_houses[tile]
		if obj == null or not is_instance_valid(obj):
			var wp := GameConfig.tile_to_world(Vector2(tile))
			obj = _spawn_world_object("house_decor", Vector3(wp.x, 0, wp.z), _buildings_root)
			_scenery_houses[tile] = obj
		elif obj.consumed:
			obj.respawn_at(obj.spawn_world_pos)
		GameState.blocked_tiles[tile] = true
	for tile in _scenery_trees.keys():
		var obj: WorldObject = _scenery_trees[tile]
		if obj == null or not is_instance_valid(obj):
			var wp := GameConfig.tile_to_world(Vector2(tile))
			obj = _spawn_world_object("tree_decor", Vector3(wp.x, 0, wp.z), trees_root)
			_scenery_trees[tile] = obj
		elif obj.consumed:
			obj.respawn_at(obj.spawn_world_pos)
		GameState.blocked_tiles[tile] = true


func apply_stage_fx(stage: int, blastoff: bool = false) -> void:
	_refresh_money_tints(stage)
	_update_pyramid_beam(stage, blastoff)


func _refresh_money_tints(stage: int) -> void:
	for obj in GameState.world_objects:
		if obj and is_instance_valid(obj) and obj.has_method("apply_stage_tint") and obj.is_money() and obj.is_idle_on_ground():
			obj.apply_stage_tint(stage)


func _update_pyramid_beam(stage: int, blastoff: bool = false) -> void:
	var beam := get_node_or_null("PyramidStageBeam") as MeshInstance3D
	if beam == null:
		beam = MeshInstance3D.new()
		beam.name = "PyramidStageBeam"
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.12
		cyl.bottom_radius = 0.55
		cyl.height = 18.0
		beam.mesh = cyl
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, 0.85, 0.35, 0.0)
		beam.material_override = mat
		add_child(beam)
	if _pyramid_obj and is_instance_valid(_pyramid_obj):
		beam.position = _pyramid_obj.position + Vector3(0, 10.0, 0)
	else:
		var wp := GameConfig.tile_to_world(Vector2(MemphisLayout.PYRAMID_TILE))
		beam.position = Vector3(wp.x, 10.0, wp.z)
	var mat := beam.material_override as StandardMaterial3D
	var tint := RunDefs.money_tint(stage)
	if blastoff or stage >= 8:
		tint = Color(1.0, 0.88, 0.4)
	var alpha := 0.06 + 0.04 * float(clampi(stage, 1, 8))
	if blastoff:
		alpha = 0.42
	mat.albedo_color = Color(tint.r, tint.g, tint.b, alpha)
	# Lightweight rings only in the finale so compat mobile stays smooth.
	var rings := get_node_or_null("PyramidStageRings") as Node3D
	if stage >= 8 or blastoff:
		if rings == null:
			rings = Node3D.new()
			rings.name = "PyramidStageRings"
			add_child(rings)
			for i in 3:
				var ring := MeshInstance3D.new()
				var torus := TorusMesh.new()
				torus.inner_radius = 1.2 + float(i) * 0.55
				torus.outer_radius = torus.inner_radius + 0.08
				ring.mesh = torus
				var rm := StandardMaterial3D.new()
				rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				rm.albedo_color = Color(1.0, 0.85, 0.4, 0.28)
				ring.material_override = rm
				ring.rotation_degrees = Vector3(90, 0, 0)
				ring.position = beam.position - Vector3(0, 8.2, 0)
				rings.add_child(ring)
		rings.visible = true
		rings.position = Vector3.ZERO
	elif rings:
		rings.visible = false


func _build_suburb_dressing() -> void:
	var root := get_node_or_null("SuburbDressing") as Node3D
	if root:
		root.queue_free()
	root = Node3D.new()
	root.name = "SuburbDressing"
	add_child(root)
	for item in MemphisLayout.suburb_dressing_plan():
		var node: Node3D = null
		match str(item["kind"]):
			"driveway":
				node = ObjectMesh.build_driveway(float(MemphisLayout.LOT_SETBACK) - 0.85)
			"mailbox":
				node = ObjectMesh.build_mailbox()
			"hedge":
				node = ObjectMesh.build_hedge()
			"fence":
				node = ObjectMesh.build_fence_panel(bool(item.get("alt", false)))
			"picnic":
				node = ObjectMesh.build_picnic()
			"bbq":
				node = ObjectMesh.build_bbq_prop()
			"yard_lamp":
				node = ObjectMesh.build_yard_lamp()
		_add_prop(root, node, item["pos"], float(item["yaw"]), float(item["radius"]))
	print("[world] suburb dressing: %d props skipped (would touch a road/solid tile)" % dressing_rejects)
	_build_density_dressing()


func _build_density_dressing() -> void:
	# Lightweight MultiMesh scenery so empty green stretches read as a lived-in
	# city without adding world_objects rows. Decorative only — not blocked
	# and not shapeshiftable (real trees stay on MemphisLayout.tree_tiles()).
	var root := get_node_or_null("DensityDressing") as Node3D
	if root:
		root.queue_free()
	root = Node3D.new()
	root.name = "DensityDressing"
	add_child(root)
	var house_at: Dictionary = {}
	for h in MemphisLayout.house_tiles():
		house_at[h] = true
	var tree_at: Dictionary = {}
	for tr in MemphisLayout.tree_tiles():
		tree_at[tr] = true
	var dec_xf: Array = []
	var evg_xf: Array = []
	var mag_xf: Array = []
	var bush_xf: Array = []
	var light_xf: Array = []
	var hydrant_xf: Array = []
	var bench_xf: Array = []
	var used: Dictionary = {}
	# Roadside tree lines, streetlights, and hydrants along every street.
	for road in MemphisLayout.ROADS:
		if str(road.get("kind", "")) == "bridge":
			continue
		var rect: Rect2i = road["rect"]
		var horizontal := rect.size.x >= rect.size.y
		var is_interstate := str(road.get("kind", "")) == "interstate"
		if horizontal:
			var y0 := rect.position.y
			var y1 := rect.position.y + rect.size.y - 1
			for x in range(rect.position.x, rect.position.x + rect.size.x):
				for side_y in [y0 - 1, y1 + 1]:
					var t := Vector2i(x, side_y)
					if not _density_tile_ok(t, house_at, tree_at, used):
						continue
					var hsh := absi(x * 131 + side_y * 17 + 9)
					if (not is_interstate) and (x % 18 == 2):
						var wp := GameConfig.tile_to_world(Vector2(t))
						light_xf.append(Transform3D(Basis.IDENTITY, Vector3(wp.x, 0, wp.z)))
						used[t] = true
					elif (not is_interstate) and (x % 16 == 4) and hsh % 3 == 0:
						var wp2 := GameConfig.tile_to_world(Vector2(t))
						hydrant_xf.append(Transform3D(Basis.IDENTITY, Vector3(wp2.x, 0, wp2.z)))
						used[t] = true
					elif x % 9 == (0 if side_y < y0 else 4) and hsh % 5 != 0:
						_queue_density_tree(t, hsh, dec_xf, evg_xf, mag_xf, used)
		else:
			var x0 := rect.position.x
			var x1 := rect.position.x + rect.size.x - 1
			for y in range(rect.position.y, rect.position.y + rect.size.y):
				for side_x in [x0 - 1, x1 + 1]:
					var t := Vector2i(side_x, y)
					if not _density_tile_ok(t, house_at, tree_at, used):
						continue
					var hsh := absi(side_x * 59 + y * 97 + 21)
					if (not is_interstate) and (y % 18 == 2):
						var wp := GameConfig.tile_to_world(Vector2(t))
						light_xf.append(Transform3D(Basis.IDENTITY, Vector3(wp.x, 0, wp.z)))
						used[t] = true
					elif (not is_interstate) and (y % 16 == 4) and hsh % 3 == 0:
						var wp2 := GameConfig.tile_to_world(Vector2(t))
						hydrant_xf.append(Transform3D(Basis.IDENTITY, Vector3(wp2.x, 0, wp2.z)))
						used[t] = true
					elif y % 9 == (0 if side_x < x0 else 4) and hsh % 5 != 0:
						_queue_density_tree(t, hsh, dec_xf, evg_xf, mag_xf, used)
	# Fill empty grass interiors on a coarse deterministic grid.
	for y in range(2, GameConfig.MAP_H - 2, 5):
		for x in range(16, GameConfig.MAP_W - 2, 5):
			var t := Vector2i(x, y)
			var hsh := absi(x * 73856093 + y * 19349663)
			if hsh % 5 != 0:
				continue
			if not _density_tile_ok(t, house_at, tree_at, used):
				continue
			# Keep a slightly looser fill so parks don't become a forest wall.
			if hsh % 7 == 0:
				bush_xf.append(Transform3D(Basis(Vector3.UP, float(hsh % 12) * 0.5), GameConfig.tile_to_world(Vector2(t))))
				used[t] = true
			else:
				_queue_density_tree(t, hsh, dec_xf, evg_xf, mag_xf, used)
	# Yard bushes next to some street-snapped houses (not every lot).
	for h in MemphisLayout.house_tiles():
		if not MemphisLayout.is_house_snap_region(MemphisLayout.region_name(Vector2(h))):
			continue
		if absi(h.x * 7 + h.y * 3) % 3 != 0:
			continue
		var side := Vector2i(-MemphisLayout.house_face_dir(h).y, MemphisLayout.house_face_dir(h).x)
		var t := h + side * 2
		if not _density_tile_ok(t, house_at, tree_at, used):
			continue
		var wp := GameConfig.tile_to_world(Vector2(t))
		bush_xf.append(Transform3D(Basis.IDENTITY, Vector3(wp.x, 0, wp.z)))
		used[t] = true
	# Park benches — these footprints are landmark-clear so skip that check.
	for park in [MemphisLayout.TOM_LEE_RECT, MemphisLayout.SHELBY_RECT, MemphisLayout.OVERTON_RECT]:
		for i in 4:
			var t := Vector2i(
				park.position.x + 1 + (i * 3 + 1) % maxi(1, park.size.x - 2),
				park.position.y + 1 + (i * 2 + 1) % maxi(1, park.size.y - 2)
			)
			if t.x < 1 or t.y < 1 or used.has(t) or house_at.has(t) or tree_at.has(t):
				continue
			if MemphisLayout.is_water(t) or MemphisLayout.is_road(t):
				continue
			var wp := GameConfig.tile_to_world(Vector2(t))
			bench_xf.append(Transform3D(Basis(Vector3.UP, float(i) * 0.7), Vector3(wp.x, 0, wp.z)))
			used[t] = true
	# A couple of neighborhood signs at suburb entries.
	for sign_tile in [Vector2i(102, 36), Vector2i(74, 6), Vector2i(102, 72), Vector2i(72, 44)]:
		if _density_tile_ok(sign_tile, house_at, tree_at, used):
			_add_prop(root, ObjectMesh.build_neighborhood_sign(), GameConfig.tile_to_world(Vector2(sign_tile)), 0.0)
			used[sign_tile] = true
	# Flush MultiMesh batches.
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.07
	trunk_mesh.bottom_radius = 0.1
	trunk_mesh.height = 0.7
	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 0.48
	crown_mesh.height = 0.85
	var evg_mesh := CylinderMesh.new()
	evg_mesh.top_radius = 0.02
	evg_mesh.bottom_radius = 0.38
	evg_mesh.height = 1.15
	var mag_mesh := SphereMesh.new()
	mag_mesh.radius = 0.5
	mag_mesh.height = 0.8
	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.28
	bush_mesh.height = 0.4
	var trunk_mat := _mat_lit(Color(0.36, 0.25, 0.15), 0.9)
	var dec_mat := _mat_lit(Color(0.18, 0.48, 0.22), 0.85)
	var evg_mat := _mat_lit(Color(0.10, 0.32, 0.18), 0.85)
	var mag_mat := _mat_lit(Color(0.82, 0.52, 0.70), 0.8)
	var bush_mat := _mat_lit(Color(0.16, 0.40, 0.20), 0.9)
	# Tree batches: trunk under deciduous + magnolia crowns.
	var trunk_xf: Array = []
	trunk_xf.append_array(dec_xf)
	trunk_xf.append_array(mag_xf)
	# Lift crowns.
	var dec_crown: Array = []
	for xf in dec_xf:
		var c: Transform3D = xf
		c.origin.y += 0.85
		dec_crown.append(c)
	var mag_crown: Array = []
	for xf in mag_xf:
		var c: Transform3D = xf
		c.origin.y += 0.8
		mag_crown.append(c)
	var evg_lift: Array = []
	for xf in evg_xf:
		var c: Transform3D = xf
		c.origin.y += 0.55
		evg_lift.append(c)
	root.add_child(_make_static_multimesh("DensityTrunks", trunk_mesh, trunk_mat, trunk_xf))
	root.add_child(_make_static_multimesh("DensityDeciduous", crown_mesh, dec_mat, dec_crown))
	root.add_child(_make_static_multimesh("DensityEvergreen", evg_mesh, evg_mat, evg_lift))
	root.add_child(_make_static_multimesh("DensityMagnolia", mag_mesh, mag_mat, mag_crown))
	root.add_child(_make_static_multimesh("DensityBushes", bush_mesh, bush_mat, bush_xf))
	# Streetlights / hydrants / benches stay as instanced meshes but in batches of simple boxes.
	var pole := CylinderMesh.new()
	pole.top_radius = 0.03
	pole.bottom_radius = 0.04
	pole.height = 1.5
	var pole_mat := _mat_lit(Color(0.18, 0.18, 0.2), 0.55)
	var pole_xf: Array = []
	for xf in light_xf:
		var p2: Transform3D = xf
		p2.origin.y += 0.75
		pole_xf.append(p2)
	root.add_child(_make_static_multimesh("DensityLights", pole, pole_mat, pole_xf))
	var lamp := BoxMesh.new()
	lamp.size = Vector3(0.14, 0.06, 0.16)
	var lamp_mat := _mat_lit(Color(0.95, 0.9, 0.7), 0.3)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1.0, 0.92, 0.7)
	lamp_mat.emission_energy_multiplier = 0.55
	var lamp_xf: Array = []
	for xf in light_xf:
		var p2: Transform3D = xf
		p2.origin.y += 1.48
		lamp_xf.append(p2)
	root.add_child(_make_static_multimesh("DensityLamps", lamp, lamp_mat, lamp_xf))
	var hyd := CylinderMesh.new()
	hyd.top_radius = 0.07
	hyd.bottom_radius = 0.08
	hyd.height = 0.28
	var hyd_xf: Array = []
	for xf in hydrant_xf:
		var p2: Transform3D = xf
		p2.origin.y += 0.16
		hyd_xf.append(p2)
	root.add_child(_make_static_multimesh("DensityHydrants", hyd, _mat_lit(Color(0.75, 0.12, 0.1), 0.55), hyd_xf))
	var bench := BoxMesh.new()
	bench.size = Vector3(0.85, 0.08, 0.28)
	var bench_lift: Array = []
	for xf in bench_xf:
		var p2: Transform3D = xf
		p2.origin.y += 0.28
		bench_lift.append(p2)
	root.add_child(_make_static_multimesh("DensityBenches", bench, _mat_lit(Color(0.42, 0.28, 0.14), 0.8), bench_lift))
	print("[world] density dressing trees=%d evg=%d mag=%d bushes=%d lights=%d hydrants=%d benches=%d" % [
		dec_xf.size(), evg_xf.size(), mag_xf.size(), bush_xf.size(), light_xf.size(), hydrant_xf.size(), bench_xf.size()
	])


func _queue_density_tree(t: Vector2i, hsh: int, dec_xf: Array, evg_xf: Array, mag_xf: Array, used: Dictionary) -> void:
	var wp := GameConfig.tile_to_world(Vector2(t))
	var xf := Transform3D(Basis.IDENTITY, Vector3(wp.x, 0, wp.z))
	var kind := hsh % 10
	if kind <= 5:
		dec_xf.append(xf)
	elif kind <= 8:
		evg_xf.append(xf)
	else:
		mag_xf.append(xf)
	used[t] = true


func _density_tile_ok(t: Vector2i, house_at: Dictionary, tree_at: Dictionary, used: Dictionary) -> bool:
	if t.x < 16 or t.y < 1 or t.x > GameConfig.MAP_W - 2 or t.y > GameConfig.MAP_H - 2:
		return false
	if used.has(t) or house_at.has(t) or tree_at.has(t):
		return false
	if MemphisLayout.is_water(t) or MemphisLayout.is_road(t):
		return false
	if GameConfig.LANDFILL_RECT.has_point(t) or MemphisLayout.OLD_WORLD_RECT.has_point(t):
		return false
	if MemphisLayout.blocked_tiles().has(t):
		return false
	for r in MemphisLayout.landmark_clear_rects():
		if (r as Rect2i).has_point(t):
			return false
	return true


func _make_static_multimesh(node_name: String, mesh: Mesh, mat: Material, xforms: Array) -> MultiMeshInstance3D:
	var inst := MultiMeshInstance3D.new()
	inst.name = node_name
	if xforms.is_empty():
		inst.multimesh = MultiMesh.new()
		return inst
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	inst.multimesh = mm
	inst.material_override = mat
	return inst


## Every decorative prop goes through here. Street hygiene (Dec 5): a prop
## whose footprint (`radius`, world units) would touch a road, the river, the
## Pyramid plaza or a solid tile is dropped instead of planted in the street.
var dressing_rejects := 0

func _add_prop(parent: Node3D, node: Node3D, world_pos: Vector3, yaw: float, radius: float = 0.25) -> void:
	if node == null:
		return
	if not MemphisLayout.prop_spot_ok(Vector2(world_pos.x, world_pos.z), radius):
		dressing_rejects += 1
		node.free()
		return
	node.position = Vector3(world_pos.x, 0, world_pos.z)
	node.rotation.y = yaw
	parent.add_child(node)


func _log_scene_stats() -> void:
	var acc := {"nodes": 0, "meshes": 0}
	_tally_node(self, acc)
	print("[world] scene stats nodes=%d mesh_instances=%d houses=%d towers=%d shops=%d" % [
		int(acc["nodes"]),
		int(acc["meshes"]),
		MemphisLayout.house_tiles().size(),
		MemphisLayout.tower_tiles().size(),
		MemphisLayout.shop_tiles().size(),
	])


func _tally_node(n: Node, acc: Dictionary) -> void:
	acc["nodes"] = int(acc["nodes"]) + 1
	if n is MeshInstance3D:
		acc["meshes"] = int(acc["meshes"]) + 1
	for c in n.get_children():
		_tally_node(c, acc)
