class_name NpcTraffic
extends Node3D

## Ambient NPC traffic: Altimas, Chargers, and MATA buses driving lanes of
## every road, u-turning at road ends. CLIENT-LOCAL — like kills, traffic is
## not synced between players (each client sees its own cars; only whether OUR
## player gets run over matters, matching the kill-matrix networking rule).
##
## A moving NPC vehicle kills exactly what a moving player-driven one would
## (FormDefs.resolve_player_death) — crossing the street is now a hazard.
##
## Vehicles BRAKE early for a player in/near their lane (look-ahead scales
## with speed so they stop before the bumper reaches you). A stopped or
## decelerating car is a harmless bump — only a car genuinely moving at speed
## into a player can kill, and the lethal hitbox is smaller than the model so
## grazes don't count. While yielded, the car holds, flashes hazards, and
## invites a hijack ("Become this car!"). It stays stopped while you are in
## the danger zone, plus a short grace after you leave, then eases away.

const TARGET_ALTIMAS := 26
const TARGET_BUSES := 5
const TARGET_CHARGERS := 6
const TARGET_TRUCKS := 4
const ALTIMA_SPEED := 3.2
const CHARGER_SPEED := 4.1
const TRUCK_SPEED := 3.5
const BUS_SPEED := 2.0
## Fresh spawns get a short collision grace so a replacement dropped into
## traffic doesn't instantly wreck on whoever it appeared next to.
const SPAWN_GRACE_SEC := 2.0
## Lanes sit half a tile either side of the divider on a 2-tile road.
const LANE_OFFSET := 0.5

## Minimum look-ahead (tiles) for a player in the lane. Actual look-ahead is
## max(this, stopping distance at current/cruise speed + a bumper buffer).
const STOP_LOOKAHEAD_MIN := 3.2
## Extra tiles added on top of v^2/(2a) so the bumper stops short of the player.
const STOP_BUFFER := 2.15
## Lateral distance from the lane line that still counts as "in the way".
const STOP_LATERAL := 1.05
## Wider lateral window used to KEEP an already-yielding car stopped (walking
## up from the side to hijack should not let it roll).
const HOLD_LATERAL := 1.35
## How long after the player leaves the danger zone before the car eases away.
const RESUME_GRACE_SEC := 3.0
## NPC-vs-NPC only: how long a vehicle waits on another car before it goes.
const NPC_PATIENCE_SEC := 6.0
## How long after a crash (pothole / propane ram) before a replacement spawns.
const CRASH_RESPAWN_SEC := 12.0
const ACCEL := 1.8         # tiles/s^2 pulling away (gentle ramp)
const BRAKE := 9.5         # tiles/s^2 stopping (must out-brake look-ahead)
const BRAKE_CLOSE := 14.0  # harder stop when the player is inside stopping distance
## Below this speed a vehicle is harmless and claimable (matches the
## "parked vehicles are safe" rule).
const SAFE_SPEED := 0.35
## Contact below this speed is never lethal, even if the car is not yet stopped.
const LETHAL_SPEED := 1.25
## Lethal hitbox is this fraction of the visual radius (grazes / side-brushes
## against the model don't kill).
const LETHAL_RADIUS_SCALE := 0.62
## An alien must be this close to a stopped vehicle to Become it.
const CLAIM_RADIUS := 2.15
## Keep the Become prompt / claim target live this long after the player
## steps out of CLAIM_RADIUS so a walk-past still has a usable hijack window.
const CLAIM_LINGER_SEC := 1.5

var _vehicles: Array[Dictionary] = []
var _roads: Array[Dictionary] = []
var _claim_linger_v: Dictionary = {}
var _claim_linger_until_msec := 0

func _ready() -> void:
	# Traffic drives every road, including the bridge deck, but never the
	# Pyramid plaza (Madison/Union are already split around it).
	for r in MemphisLayout.ROADS:
		var rect: Rect2i = r["rect"]
		if _rect_hits_plaza(rect):
			continue
		var horizontal: bool = rect.size.x >= rect.size.y
		_roads.append({
			"rect": rect,
			"name": str(r.get("name", "")),
			"horizontal": horizontal,
			"length": rect.size.x if horizontal else rect.size.y,
		})
	for i in TARGET_ALTIMAS:
		_spawn_vehicle("altima")
	for i in TARGET_BUSES:
		_spawn_vehicle("bus")
	for i in TARGET_CHARGERS:
		_spawn_vehicle("charger")
	for i in TARGET_TRUCKS:
		_spawn_vehicle("truck")

func _spawn_vehicle(type_key: String) -> void:
	# Weight road choice by length so long roads get proportional traffic.
	var road_pool := _roads_for_vehicle(type_key)
	var total := 0
	for r in road_pool:
		total += int(r["length"])
	var road: Dictionary = road_pool[0]
	var along := 1.0
	# Retry until the spawn spot satisfies region rules (no Altimas/Chargers in
	# Germantown/Collierville; trucks only in Bartlett/East Memphis).
	for _attempt in 24:
		var pick := randi_range(0, total - 1)
		road = road_pool[0]
		for r in road_pool:
			pick -= int(r["length"])
			if pick < 0:
				road = r
				break
		along = randf_range(1.0, float(road["length"]) - 1.0)
		if _spawn_pos_ok(type_key, road, along) and not _along_in_plaza(road, along):
			break
	var dir := 1 if randf() < 0.5 else -1
	var is_bus := type_key == "bus"
	var v := {
		"node": _make_node(type_key),
		"road": road,
		"dir": dir,
		"type_key": type_key,
		"is_bus": is_bus,
		"speed": _traffic_speed(type_key),
		"cur_speed": 0.0,
		"wait": 0.0,
		"grace": SPAWN_GRACE_SEC,
		"along": along,
	}
	_vehicles.append(v)
	_place(v, true)

func _roads_for_vehicle(type_key: String) -> Array[Dictionary]:
	var wanted: Array = []
	match type_key:
		"charger":
			wanted = ["385", "Winchester Rd"]
		"truck":
			# Roads crossing Bartlett / East Memphis (spawn filter narrows the
			# actual drop point to those regions).
			wanted = ["Stage Rd", "Summer Ave", "Walnut Grove Rd", "Poplar Ave"]
		_:
			return _roads
	var out: Array[Dictionary] = []
	for r in _roads:
		if wanted.has(str(r.get("name", ""))):
			out.append(r)
	return out if not out.is_empty() else _roads

func _rect_hits_plaza(rect: Rect2i) -> bool:
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		for x in range(rect.position.x, rect.position.x + rect.size.x):
			if MemphisLayout.is_pyramid_plaza(Vector2i(x, y)):
				return true
	return false


func _along_in_plaza(road: Dictionary, along: float) -> bool:
	var rect: Rect2i = road["rect"]
	var tile: Vector2i
	if road["horizontal"]:
		tile = Vector2i(int(floor(float(rect.position.x) + along)), rect.position.y)
	else:
		tile = Vector2i(rect.position.x, int(floor(float(rect.position.y) + along)))
	return MemphisLayout.is_pyramid_plaza(tile) or MemphisLayout.is_pyramid_plaza(tile + Vector2i(0, 1)) or MemphisLayout.is_pyramid_plaza(tile + Vector2i(1, 0))


## Region rules for where each vehicle type may APPEAR (they can still drive
## through anywhere — u-turns happen at road ends, not region borders).
func _spawn_pos_ok(type_key: String, road: Dictionary, along: float) -> bool:
	var rect: Rect2i = road["rect"]
	var tile: Vector2
	if road["horizontal"]:
		tile = Vector2(float(rect.position.x) + along, float(rect.position.y) + 1.0)
	else:
		tile = Vector2(float(rect.position.x) + 1.0, float(rect.position.y) + along)
	match type_key:
		"altima", "charger":
			return not GameConfig.is_in_burbs(tile)
		"truck":
			var reg := MemphisLayout.region_name(tile)
			return reg == "Bartlett" or reg == "East Memphis"
		_:
			return true

func _traffic_speed(type_key: String) -> float:
	match type_key:
		"bus":
			return BUS_SPEED
		"charger":
			return CHARGER_SPEED
		"truck":
			return TRUCK_SPEED
		_:
			return ALTIMA_SPEED

func _make_node(type_key: String) -> Node3D:
	var node := Node3D.new()
	var visual := "mata_bus" if type_key == "bus" else type_key
	node.add_child(ObjectMesh.build(visual))
	_attach_vehicle_lights(node, type_key)
	add_child(node)
	return node

## Axis math: `along` is the distance (tiles) from the road rect's origin along
## its long axis. Right-hand traffic: the lane offset flips with direction.
func _place(v: Dictionary, snap: bool) -> void:
	var road: Dictionary = v["road"]
	var rect: Rect2i = road["rect"]
	var horizontal: bool = road["horizontal"]
	var dir: int = v["dir"]
	var node: Node3D = v["node"]
	var lane := LANE_OFFSET * float(dir)
	var wx: float
	var wz: float
	var yaw: float
	if horizontal:
		wx = (rect.position.x + float(v["along"])) * GameConfig.TILE_SIZE
		wz = (rect.position.y + rect.size.y * 0.5 + lane) * GameConfig.TILE_SIZE
		yaw = atan2(float(dir), 0.0)
	else:
		wx = (rect.position.x + rect.size.x * 0.5 - lane) * GameConfig.TILE_SIZE
		wz = (rect.position.y + float(v["along"])) * GameConfig.TILE_SIZE
		yaw = atan2(0.0, float(dir))
	var target := Vector3(wx, 0.0, wz)
	if snap:
		node.position = target
		node.rotation.y = yaw
	else:
		# Smooth toward the lane target so u-turns arc instead of teleporting
		# sideways into the opposite lane.
		node.position = node.position.lerp(target, 0.14)
		# Steer toward the target yaw — but a U-turn (≈180°) must always sweep
		# COUNTER-clockwise (a left turn across the road: right-hand traffic).
		var diff := wrapf(yaw - node.rotation.y, -PI, PI)
		if diff < -2.6:
			diff += TAU
		node.rotation.y += diff * 0.12

func _process(delta: float) -> void:
	var player := GameState.player_creature
	var player_ok: bool = player != null and is_instance_valid(player) \
		and not player.is_dead and not player.is_spawning
	for v in _vehicles:
		var road: Dictionary = v["road"]
		var length := float(road["length"])
		v["grace"] = maxf(0.0, float(v.get("grace", 0.0)) - delta)
		# Brake for a live player in/near the lane, or another vehicle ahead.
		# Never drive through a player — hold while they are in the danger
		# zone, plus RESUME_GRACE_SEC after they leave, then ease away.
		var player_block := player_ok and _player_in_path(v, player)
		var player_hold := player_ok and _player_in_hold_zone(v, player)
		var npc_block := _npc_in_path(v)
		var target_speed: float = float(v["speed"])
		var yielding := false
		if player_block or player_hold:
			v["wait"] = float(v.get("wait", 0.0)) + delta
			v["resume_hold"] = RESUME_GRACE_SEC
			yielding = true
			target_speed = 0.0
		elif float(v.get("resume_hold", 0.0)) > 0.0:
			v["resume_hold"] = float(v["resume_hold"]) - delta
			v["wait"] = 0.0
			yielding = true
			target_speed = 0.0
		elif npc_block:
			v["wait"] = float(v.get("wait", 0.0)) + delta
			if float(v["wait"]) < NPC_PATIENCE_SEC:
				yielding = true
				target_speed = 0.0
		else:
			v["wait"] = 0.0
		var cur := float(v["cur_speed"])
		var brake_a := BRAKE
		if yielding and player_ok:
			var ahead := _player_ahead_dist(v, player)
			var need := stopping_distance(cur, BRAKE) + 0.8
			if ahead >= 0.0 and ahead < need:
				brake_a = BRAKE_CLOSE
		if cur < target_speed:
			cur = minf(cur + ACCEL * delta, target_speed)
		else:
			cur = maxf(cur - brake_a * delta, target_speed)
		v["cur_speed"] = cur
		v["yielding"] = yielding
		_update_vehicle_lights(v, yielding or cur < SAFE_SPEED * 2.0, cur <= SAFE_SPEED)
		v["along"] = float(v["along"]) + cur * float(v["dir"]) * delta
		# Never enter the Pyramid plaza, even if a road rect were stale.
		if _along_in_plaza(road, float(v["along"])):
			v["along"] = float(v["along"]) - cur * float(v["dir"]) * delta
			v["dir"] = -int(v["dir"])
		# U-turn at either end of the road (into the opposite lane).
		if float(v["along"]) >= length - 0.6:
			v["along"] = length - 0.6
			v["dir"] = -1
		elif float(v["along"]) <= 0.6:
			v["along"] = 0.6
			v["dir"] = 1
		_place(v, false)
		# ATM rams still need a moving vehicle; kills use the stricter lethal test.
		if cur > SAFE_SPEED:
			_check_atm_strike(v)
		if player_ok:
			_check_kill(v, player)
	_resolve_npc_collisions()

## Stopping distance in tiles at `speed` tiles/s with deceleration `brake`.
static func stopping_distance(speed: float, brake: float = BRAKE) -> float:
	var a := maxf(brake, 0.001)
	return (speed * speed) / (2.0 * a)


## Look-ahead (tiles) that scales with the faster of current and cruise speed.
static func look_ahead_tiles(cur_speed: float, cruise_speed: float, vehicle_radius: float) -> float:
	var spd := maxf(cur_speed, cruise_speed)
	return maxf(STOP_LOOKAHEAD_MIN, stopping_distance(spd, BRAKE) + STOP_BUFFER + vehicle_radius)


## True when a kill should register: the car is genuinely moving at speed into
## the player (not stopped, not decelerating/yielding), the contact is inside
## the shrunk lethal radius, and the car is closing.
static func is_lethal_hit(cur_speed: float, yielding: bool, dist: float, lethal_radius: float, closing: bool) -> bool:
	if yielding:
		return false
	if cur_speed < LETHAL_SPEED:
		return false
	if not closing:
		return false
	return dist <= lethal_radius


func _lane_metrics(v: Dictionary, other_pos: Vector3) -> Vector2:
	var node: Node3D = v["node"]
	if not is_instance_valid(node):
		return Vector2(999.0, 999.0)
	var road: Dictionary = v["road"]
	var dir := float(v["dir"])
	var ahead: float
	var lateral: float
	if road["horizontal"]:
		ahead = (other_pos.x - node.position.x) * dir
		lateral = absf(other_pos.z - node.position.z)
	else:
		ahead = (other_pos.z - node.position.z) * dir
		lateral = absf(other_pos.x - node.position.x)
	return Vector2(ahead, lateral)


## True when the player stands within the vehicle's forward stopping zone.
## Drivers never brake for a pothole — nobody sees a hole in the road until
## it's too late (a player-pothole in the lane wrecks them in _check_kill).
func _player_in_path(v: Dictionary, player: Creature) -> bool:
	if FormDefs.kind(player.form_key) == "pothole":
		return false
	var m := _lane_metrics(v, player.position)
	var front := _vehicle_radius(v)
	var look := look_ahead_tiles(float(v.get("cur_speed", 0.0)), float(v.get("speed", ALTIMA_SPEED)), front) * GameConfig.TILE_SIZE
	return m.x > front * 0.25 and m.x < look and m.y < STOP_LATERAL * GameConfig.TILE_SIZE


## Stay stopped if the player is still in front or beside the bumper (hijack).
func _player_in_hold_zone(v: Dictionary, player: Creature) -> bool:
	if FormDefs.kind(player.form_key) == "pothole":
		return false
	var m := _lane_metrics(v, player.position)
	var front := _vehicle_radius(v)
	var hold_ahead := maxf(2.4, look_ahead_tiles(float(v.get("cur_speed", 0.0)), float(v.get("speed", ALTIMA_SPEED)), front) * 0.6) * GameConfig.TILE_SIZE
	return m.x > -front * 0.4 and m.x < hold_ahead and m.y < HOLD_LATERAL * GameConfig.TILE_SIZE


func _player_ahead_dist(v: Dictionary, player: Creature) -> float:
	return _lane_metrics(v, player.position).x


## True when another NPC vehicle sits in our forward stopping zone (same lane,
## or crossing traffic directly ahead). The lateral window is tighter than the
## player check so oncoming traffic in the opposite lane (1 tile away) never
## reads as blocking.
func _npc_in_path(v: Dictionary) -> bool:
	var node: Node3D = v["node"]
	if not is_instance_valid(node):
		return false
	var road: Dictionary = v["road"]
	var dir := float(v["dir"])
	var front := _vehicle_radius(v)
	for other in _vehicles:
		if other == v:
			continue
		var onode: Node3D = other["node"]
		if not is_instance_valid(onode):
			continue
		var ahead: float
		var lateral: float
		if road["horizontal"]:
			ahead = (onode.position.x - node.position.x) * dir
			lateral = absf(onode.position.z - node.position.z)
		else:
			ahead = (onode.position.z - node.position.z) * dir
			lateral = absf(onode.position.x - node.position.x)
		if ahead > front * 0.5 and ahead < look_ahead_tiles(float(v.get("cur_speed", 0.0)), float(v.get("speed", ALTIMA_SPEED)), front) * GameConfig.TILE_SIZE \
				and lateral < 0.6 * GameConfig.TILE_SIZE:
			return true
	return false

## NPC-vs-NPC wrecks: braking usually prevents these, but an impatient driver
## (patience expired) or crossing traffic that actually slams into another
## vehicle wrecks BOTH. Forward-arc test so opposing-lane traffic passing one
## tile away never counts as a collision.
func _resolve_npc_collisions() -> void:
	var pairs: Array = []
	for v in _vehicles:
		if float(v["cur_speed"]) <= SAFE_SPEED or float(v.get("grace", 0.0)) > 0.0:
			continue
		var node: Node3D = v["node"]
		if not is_instance_valid(node):
			continue
		var road: Dictionary = v["road"]
		var dir := float(v["dir"])
		for other in _vehicles:
			if other == v or float(other.get("grace", 0.0)) > 0.0:
				continue
			var onode: Node3D = other["node"]
			if not is_instance_valid(onode):
				continue
			var ahead: float
			var lateral: float
			if road["horizontal"]:
				ahead = (onode.position.x - node.position.x) * dir
				lateral = absf(onode.position.z - node.position.z)
			else:
				ahead = (onode.position.z - node.position.z) * dir
				lateral = absf(onode.position.x - node.position.x)
			var reach := (_vehicle_radius(v) + _vehicle_radius(other)) * 0.85
			if ahead > 0.0 and ahead < reach and lateral < 0.55 * GameConfig.TILE_SIZE:
				pairs.append([v, other])
	for p in pairs:
		# Crash ranking: bus > truck > cars. The heavier vehicle survives; equal
		# weight wrecks both. _crash_vehicle is a no-op for already-removed
		# entries, so overlapping pairs are safe.
		var ra := _crash_rank(p[0])
		var rb := _crash_rank(p[1])
		if ra < rb or ra == rb:
			_crash_vehicle(p[0], false)
		if rb < ra or ra == rb:
			_crash_vehicle(p[1], false)

func _crash_rank(v: Dictionary) -> int:
	if v.get("is_bus", false):
		return 2
	if str(v.get("type_key", "")) == "truck":
		return 1
	return 0

## Any moving NPC vehicle that rams an ATM busts it open (world_map handles
## the money-bag burst + the once-per-day reseed).
func _check_atm_strike(v: Dictionary) -> void:
	var node: Node3D = v["node"]
	if not is_instance_valid(node):
		return
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("try_strike_atm"):
		wm.try_strike_atm(Vector2(node.position.x, node.position.z), _vehicle_radius(v))

func _check_kill(v: Dictionary, player: Creature) -> void:
	var node: Node3D = v["node"]
	if not is_instance_valid(node):
		return
	var ppos := Vector2(player.position.x, player.position.z)
	var npos := Vector2(node.position.x, node.position.z)
	var d := npos.distance_to(ppos)
	var vehicle_r := _vehicle_radius(v)
	var cur := float(v.get("cur_speed", 0.0))
	var yielding := bool(v.get("yielding", false)) or cur <= SAFE_SPEED
	# Walking into a stopped / braking car is a bump, never a kill.
	if yielding:
		return
	# Shrunk lethal hitbox vs the visual model; grazes don't count.
	var lethal_r := vehicle_r * LETHAL_RADIUS_SCALE + FormDefs.radius(player.form_key) * 0.7
	var m := _lane_metrics(v, player.position)
	var closing := m.x > 0.0 and cur >= LETHAL_SPEED
	if not is_lethal_hit(cur, yielding, d, lethal_r, closing):
		return
	# Driving over a player-pothole wrecks the VEHICLE, not the pothole.
	if FormDefs.kind(player.form_key) == "pothole":
		GameState.show_toast(MemphisLines.pothole_hit(vehicle_display(v)))
		RunManager.request_stunt("pothole_win")
		_crash_vehicle(v, false)
		return
	var npc_type := str(v.get("type_key", "altima"))
	var other_kind := "vehicle"
	if v["is_bus"]:
		other_kind = "mata_bus"
	elif npc_type == "truck":
		other_kind = "truck"
	# A player-driven TRUCK plows through NPC cars — only the bus beats it
	# (and two trucks wreck each other, resolved below).
	if FormDefs.kind(player.form_key) == "truck" and not v["is_bus"] and npc_type != "truck":
		GameState.show_toast(MemphisLines.truck_wrecked(vehicle_display(v)))
		_crash_vehicle(v, false)
		return
	var res := FormDefs.resolve_player_death(player.form_key, other_kind)
	if res.die:
		if res.explode:
			GameState.explosion_requested.emit(player.position, Creature.EXPLOSION_RADIUS)
		player.apply_death(res.reason, res.explode)
		# Ramming a player-propane/BBQ-grill takes the vehicle with it (the
		# explosion FX just played, so no extra wreck prop). Truck-vs-truck
		# crashes total BOTH trucks.
		if res.explode:
			_crash_vehicle(v, true)
		elif FormDefs.kind(player.form_key) == "truck" and npc_type == "truck":
			_crash_vehicle(v, false)

## A moving NPC vehicle hit something fatal (player pothole / propane / grill):
## play the wreck FX (unless an explosion already covered it), remove it, and
## respawn a replacement elsewhere after a pause so traffic density holds.
func _crash_vehicle(v: Dictionary, exploded: bool) -> void:
	var idx := _vehicles.find(v)
	if idx < 0:
		return
	_vehicles.remove_at(idx)
	var node: Node3D = v["node"]
	var type_key := str(v.get("type_key", "altima"))
	if is_instance_valid(node):
		if not exploded:
			GameState.vehicle_wreck_requested.emit(node.position, _form_key_for_type(type_key))
		node.queue_free()
	var timer := get_tree().create_timer(CRASH_RESPAWN_SEC)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(self):
			_spawn_vehicle(type_key))

func _form_key_for_type(type_key: String) -> String:
	match type_key:
		"bus":
			return FormDefs.MATA_BUS
		"charger":
			return FormDefs.CHARGER
		"truck":
			return FormDefs.TRUCK
		_:
			return FormDefs.ALTIMA

func explosion_hit(world_pos: Vector3, radius: float) -> void:
	var center := Vector2(world_pos.x, world_pos.z)
	for v in _vehicles.duplicate():
		var node: Node3D = v["node"]
		if not is_instance_valid(node):
			continue
		if center.distance_to(Vector2(node.position.x, node.position.z)) <= radius:
			_crash_vehicle(v, true)

# ---------------------------------------------------------------------------
# Claiming (shapeshift into a stopped NPC vehicle)
# ---------------------------------------------------------------------------

## The nearest fully-stopped vehicle within CLAIM_RADIUS of `pos` (world XZ),
## or {} if none. The dict is a live internal entry — pass it to claim_vehicle.
func claimable_vehicle(pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := CLAIM_RADIUS * GameConfig.TILE_SIZE
	for v in _vehicles:
		# Claimable while stopped or still easing to a stop (yielding).
		if float(v["cur_speed"]) > SAFE_SPEED and not bool(v.get("yielding", false)):
			continue
		if float(v["cur_speed"]) > SAFE_SPEED * 1.1:
			continue
		var node: Node3D = v["node"]
		if node == null or not is_instance_valid(node):
			continue
		var d := pos.distance_to(Vector2(node.position.x, node.position.z))
		if d < best_d:
			best_d = d
			best = v
	if not best.is_empty():
		_claim_linger_v = best
		_claim_linger_until_msec = Time.get_ticks_msec() + int(CLAIM_LINGER_SEC * 1000.0)
		return best
	if not _claim_linger_v.is_empty() and Time.get_ticks_msec() <= _claim_linger_until_msec:
		if is_vehicle_claimable(_claim_linger_v):
			return _claim_linger_v
	_claim_linger_v = {}
	return {}


## Stopped / yielding car whose front hold-zone currently contains the player.
func yielding_vehicle_in_hold_zone(player: Creature) -> Dictionary:
	if player == null or not is_instance_valid(player):
		return {}
	for v in _vehicles:
		var cur := float(v.get("cur_speed", 0.0))
		var yielding := bool(v.get("yielding", false)) or cur <= SAFE_SPEED
		if not yielding:
			continue
		if _player_in_hold_zone(v, player):
			return v
	return {}

func vehicle_display(v: Dictionary) -> String:
	match str(v.get("type_key", "altima")):
		"bus":
			return "MATA Bus"
		"charger":
			return "Dodge Charger With Temp Tags"
		"truck":
			return "Truck"
		_:
			return "Altima"

func vehicle_world_pos(v: Dictionary) -> Vector3:
	var node: Node3D = v["node"]
	return node.position

func is_vehicle_claimable(v: Dictionary) -> bool:
	if v.is_empty() or not _vehicles.has(v):
		return false
	var cur := float(v.get("cur_speed", 0.0))
	return cur <= SAFE_SPEED or (bool(v.get("yielding", false)) and cur <= SAFE_SPEED * 1.1)

## Remove the NPC from local traffic (the claimer converts it into a shared
## world object) and respawn a fresh one elsewhere so traffic density holds.
func claim_vehicle(v: Dictionary) -> void:
	var idx := _vehicles.find(v)
	if idx < 0:
		return
	_vehicles.remove_at(idx)
	var node: Node3D = v["node"]
	if is_instance_valid(node):
		node.queue_free()
	_spawn_vehicle(str(v.get("type_key", "bus" if bool(v.get("is_bus", false)) else "altima")))

## Pyramid abduction: vehicles near the beam get taken. Each rises into the sky
## (tween) and a replacement spawns elsewhere so traffic density holds.
func abduct_near(world_pos: Vector3, radius_tiles: float) -> void:
	var center := Vector2(world_pos.x, world_pos.z)
	var r := radius_tiles * GameConfig.TILE_SIZE
	for v in _vehicles.duplicate():
		var node: Node3D = v["node"]
		if not is_instance_valid(node):
			continue
		if center.distance_to(Vector2(node.position.x, node.position.z)) > r:
			continue
		var idx := _vehicles.find(v)
		if idx >= 0:
			_vehicles.remove_at(idx)
		var tw := node.create_tween()
		tw.set_parallel(true)
		tw.tween_property(node, "position:y", 9.0, 2.2).set_ease(Tween.EASE_IN)
		tw.tween_property(node, "rotation:y", node.rotation.y + TAU * 1.5, 2.2)
		tw.tween_property(node, "scale", Vector3(0.1, 0.1, 0.1), 2.2).set_ease(Tween.EASE_IN)
		tw.chain().tween_callback(node.queue_free)
		_spawn_vehicle(str(v.get("type_key", "bus" if bool(v.get("is_bus", false)) else "altima")))

## True when any NPC vehicle moving fast enough would hit `world_pos`.
func hits_position_at_speed(world_pos: Vector3, radius: float) -> bool:
	var center := Vector2(world_pos.x, world_pos.z)
	for v in _vehicles:
		if float(v["cur_speed"]) <= SAFE_SPEED:
			continue
		var node: Node3D = v["node"]
		if not is_instance_valid(node):
			continue
		var vehicle_r := _vehicle_radius(v)
		if center.distance_to(Vector2(node.position.x, node.position.z)) <= vehicle_r + radius:
			return true
	return false

func _vehicle_radius(v: Dictionary) -> float:
	if v.get("is_bus", false):
		return 0.75
	if str(v.get("type_key", "")) == "truck":
		return 0.65
	return 0.55

func _attach_vehicle_lights(node: Node3D, type_key: String) -> void:
	# Vehicle meshes and movement all treat local +Z as the nose (ObjectMesh
	# headlights / windshield / grille sit at +Z; Creature and NpcTraffic aim
	# +Z along the travel direction). Brake and hazard lamps belong at -Z.
	# Z values match ObjectMesh._add_vehicle_lights rear_z for each body.
	var rear_z := -0.54
	match type_key:
		"bus", "mata_bus":
			rear_z = -1.12
		"truck":
			rear_z = -0.90
		"charger":
			rear_z = -0.63
		"karen":
			rear_z = -0.68
		_:
			rear_z = -0.54
	var lights := Node3D.new()
	lights.name = "YieldLights"
	node.add_child(lights)
	for side in [-1.0, 1.0]:
		var lamp := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.12, 0.07, 0.06)
		lamp.mesh = box
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.25, 0.04, 0.04, 1.0)
		mat.emission_enabled = true
		mat.emission = Color(0.9, 0.08, 0.05)
		mat.emission_energy_multiplier = 0.0
		lamp.material_override = mat
		lamp.position = Vector3(0.22 * side, 0.28, rear_z)
		lights.add_child(lamp)
	var prompt := Label3D.new()
	prompt.name = "HijackPrompt"
	prompt.text = "Become this car!"
	prompt.font_size = 52
	prompt.modulate = Color(1.0, 0.9, 0.25, 1.0)
	prompt.outline_modulate = Color(0.05, 0.04, 0.02, 1.0)
	prompt.outline_size = 12
	prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	prompt.no_depth_test = true
	prompt.position = Vector3(0, 1.55, 0)
	prompt.visible = false
	node.add_child(prompt)


func _update_vehicle_lights(v: Dictionary, braking: bool, stopped: bool) -> void:
	var node: Node3D = v.get("node")
	if node == null or not is_instance_valid(node):
		return
	var lights := node.get_node_or_null("YieldLights")
	if lights:
		var pulse := 1.0
		if stopped:
			pulse = 0.35 + 0.65 * (0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012))
		elif braking:
			pulse = 1.0
		else:
			pulse = 0.0
		for lamp in lights.get_children():
			if lamp is MeshInstance3D:
				var mat := (lamp as MeshInstance3D).material_override as StandardMaterial3D
				if mat:
					mat.emission_energy_multiplier = 2.4 * pulse
					mat.albedo_color = Color(0.95, 0.1, 0.06, 1.0) if pulse > 0.05 else Color(0.25, 0.04, 0.04, 1.0)
	var prompt := node.get_node_or_null("HijackPrompt")
	if prompt:
		var show := stopped
		var player := GameState.player_creature
		if show and player != null and is_instance_valid(player) and player.is_alien_form() and not player.is_dead:
			var d := Vector2(node.position.x, node.position.z).distance_to(Vector2(player.position.x, player.position.z))
			var lingering := v == _claim_linger_v and Time.get_ticks_msec() <= _claim_linger_until_msec and is_vehicle_claimable(v)
			show = d <= CLAIM_RADIUS * GameConfig.TILE_SIZE or lingering
		else:
			show = false
		prompt.visible = show
		if show:
			(prompt as Label3D).text = "Become this %s!" % vehicle_display(v)

