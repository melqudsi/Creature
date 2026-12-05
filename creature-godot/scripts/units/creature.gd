class_name Creature
extends Node3D

@onready var body_root: Node3D = $Body
@onready var selection_ring: MeshInstance3D = $SelectionRing
@onready var health_bar: Node3D = $HealthBar
@onready var health_fill: MeshInstance3D = $HealthBar/Fill
@onready var sleep_fx: Node3D = $SleepFX
@onready var spawn_fx: Node3D = $SpawnFX

const SEGMENT_ROT := Vector3(90, 0, 0)

# Capsules laid horizontally along +Z (head at front). Overlap hides gaps.
const SEGMENT_SPECS: Array[Dictionary] = [
	{"z": 0.38, "radius": 0.1, "length": 0.3, "shade": 1.06},
	{"z": 0.16, "radius": 0.13, "length": 0.34, "shade": 1.0},
	{"z": -0.08, "radius": 0.14, "length": 0.36, "shade": 0.97},
	{"z": -0.32, "radius": 0.12, "length": 0.32, "shade": 0.92},
	{"z": -0.5, "radius": 0.07, "length": 0.22, "shade": 0.86},
]

## Shapeshift interaction tuning.
const INTERACT_RADIUS := 1.15   # how close to a world object to offer "Become"
const PYRAMID_FACING_Y := 0.0   # creature-root yaw; mesh child adds PI/4
const MAX_TURN_LAG := 0.55      # rad the body may trail the travel direction (~31°)
const SHAPESHIFT_TIME := 1.0    # seconds to hold near an object to transform
const OBJECT_RESPAWN_DELAY := 3.0 # object reappears this long after you die as it
const EXPLOSION_RADIUS := 2.2
const ALTIMA_BURST_MULT := 2.2
const ALTIMA_BURST_TIME := 2.0
const ALTIMA_BURST_COOLDOWN := 6.0
## Vehicles drive noticeably faster on asphalt than cutting across grass.
const ROAD_SPEED_MULT := FormDefs.ROAD_SPEED_MULT
## Movement easing: seconds-ish to reach full speed from a stop, and the
## distance (tiles) over which we brake into the final destination.
const MOVE_ACCEL_RATE := 3.0
const MOVE_DECEL_DIST := 0.28
## Remote position jumps larger than this (tiles) are treated as a teleport
## (death/respawn) and SNAP instead of interpolating, so other players don't see
## a dead player smoothly "walk" back to the dump.
const REMOTE_SNAP_TILES := 3.0
## Death flow: hold on the corpse for a beat, then a 3-2-1 countdown before the
## respawn teleport, so the player can actually see what killed them.
const RESPAWN_DEATH_PAUSE := 0.9
const RESPAWN_COUNTDOWN := 3
## How long a kill-feed broadcast row lives before the victim's client deletes it.
const KILL_FEED_TTL_SEC := 6.0
## Slice 7: how close (world units) to a carrying player to offer "Steal", and
## how long the respawn-choice buttons wait before defaulting to The Dump.
const STEAL_RADIUS := 1.3
const RESPAWN_CHOICE_TIMEOUT := 12.0

var creature_id: String = ""
var creature_name: String = "Creature"
var creature_color: Color = GameConfig.DEFAULT_CREATURE_COLOR
var appearance: String = "worm"
## Current shapeshift form (FormDefs key). "alien" is the default worm.
var form_key: String = FormDefs.ALIEN
var grid_pos := Vector2(8, 6)
var size_level := 1
var is_asleep := false
var is_player := false
var is_remote := false
var is_moving := false
var is_spawning := false
var is_dead := false

# Shapeshift state (player only).
var _active_object: WorldObject = null       # object currently "worn" as a form
var _nearby_object: WorldObject = null       # closest shapeshiftable object in range
var _shapeshift_candidate: WorldObject = null # object we're mid-transform into
var _nearby_npc: Dictionary = {}             # closest claimable (stopped) NPC vehicle
var _shapeshift_npc: Dictionary = {}         # NPC vehicle we're mid-transform into
var _nearby_zoo_animal: Dictionary = {}      # closest claimable zoo exhibit animal
var _shapeshift_zoo: Dictionary = {}         # zoo animal we're mid-transform into
var _claimed_zoo_form := ""                  # form key to respawn on pop-out
var _claimed_zoo_enc: Rect2i = Rect2i()
var _nearby_human: Dictionary = {}           # closest claimable NPC human (Slice 9)
var _shapeshift_human: Dictionary = {}       # NPC human we're mid-transform into
var _human_look: Dictionary = {}             # outfit params worn while in human form
var _name_tag: Label3D = null                # remote player's overhead name (alien only)
var _form_mesh_root: Node3D = null           # quadruped/biped mesh for leg animation
var _bear_perched := false
var _bear_perch_pos := Vector3.ZERO
var _respawn_at_zoo := false
var _shapeshifting := false
var _shapeshift_t := 0.0
var _last_prompt_can := false
var _last_prompt_name := ""
# Altima speed-burst special.
var _burst_t := 0.0
var _burst_cd := 0.0
# Pyramid abduction cooldown (Slice 6).
var _abduct_cd := 0.0
# Slice 7: respawn destination picked by the death-choice buttons ("" = waiting).
var _respawn_choice := ""
var _death_tile := Vector2.ZERO
var _protect_left := 0.0
var _pickup_grace_left := 0.0
# BBQ Smoker (Slice 3): smoke-cloud cooldown + parked money-generation timer.
var _smoke_cd := 0.0
var _smoker_gen_t := 0.0
var _smoker_hint_shown := false
var _smoker_puff_t := 0.0

## Slice 2 money carrying (player-driven). Each entry is
## {"obj": WorldObject, "id": String, "tier": int}. Carried money is hidden as a
## ground prop and rendered as loot attached to this creature (`_carried_root`).
var _carried: Array[Dictionary] = []
var _carried_root: Node3D = null
## How close (world units) money must be to pick up / to auto-combine on drop.
const MONEY_PICKUP_RADIUS := 1.35
const MONEY_COMBINE_RADIUS := 1.5
const DROP_PICKUP_COOLDOWN_SEC := 2.75
const PICKUP_GRACE_SEC := 2.0
## Minimum on-foot/vehicle speed (tiles/s) to wreck on a tree, house, or car.
## Below this (or a glancing hit) we slide off; the admin "Car crashes" toggle
## can disable wrecks entirely while objects stay solid.
const MIN_CRASH_SPEED := 1.8
## Buildings/trees need a committed ram: faster than a normal cruise-clip
## and almost head-on. Autopilot contact is never lethal (see impact check).
const MIN_BUILDING_CRASH_SPEED := 3.5
const BUILDING_HEAD_ON_DOT := 0.72
const HIJACK_LINGER_SEC := 1.5
const UNSTUCK_COOLDOWN_SEC := 12.0
var _unstuck_ready_msec := 0
## True while Pyramid Autopilot (or a resumed Autopilot path) is steering.
var _autopilot_active := false
var _hijack_paused_id := ""

var _move_dir := Vector2.ZERO
var _move_target: Vector2 = Vector2(-1, -1)
var _path: Array[Vector2] = []
## 0..1 ease factor: ramps up from a standstill and brakes near the destination.
var _speed_ease := 0.0
var _walk_phase := 0.0
var _spawn_t := 0.0
var _breath_phase := 0.0
var _idle_phase := 0.0
var _phase_offset := 0.0
var _remote_facing := 0.0
var _body_scale := 1.0
var _remote_target := Vector2.ZERO
var _segments: Array[MeshInstance3D] = []
var _eyes: Array[MeshInstance3D] = []

func _ready() -> void:
	_resolve_child_refs()
	_style_selection_ring()
	if sleep_fx:
		sleep_fx.visible = false
	if spawn_fx:
		spawn_fx.visible = false
	if health_bar:
		health_bar.visible = false

func _resolve_child_refs() -> void:
	body_root = get_node_or_null("Body") as Node3D
	selection_ring = get_node_or_null("SelectionRing") as MeshInstance3D
	health_bar = get_node_or_null("HealthBar") as Node3D
	health_fill = get_node_or_null("HealthBar/Fill") as MeshInstance3D
	sleep_fx = get_node_or_null("SleepFX") as Node3D
	spawn_fx = get_node_or_null("SpawnFX") as Node3D

func setup(data: Dictionary) -> void:
	_resolve_child_refs()
	creature_id = data.get("id", str(get_instance_id()))
	set_meta("creature_id", creature_id)
	creature_name = str(data.get("name", GameConfig.DEFAULT_CREATURE_NAME)).substr(0, GameConfig.NAME_MAX_LEN)
	creature_color = data.get("color", GameConfig.DEFAULT_CREATURE_COLOR)
	appearance = "worm"
	var incoming_form := str(data.get("form", FormDefs.ALIEN))
	form_key = incoming_form if FormDefs.is_valid(incoming_form) else FormDefs.ALIEN
	grid_pos = Vector2(data.get("x", 8.0), data.get("y", 6.0))
	size_level = int(data.get("size_level", 1))
	is_player = data.get("is_player", false)
	is_remote = data.get("is_remote", false)
	is_asleep = data.get("is_asleep", false)
	# Desync idle animations so multiple creatures don't breathe/sway in lockstep.
	_phase_offset = randf() * TAU
	apply_form(form_key)
	_update_transform(true, 0.0)
	if health_bar:
		health_bar.visible = false
	if selection_ring:
		selection_ring.visible = is_player
	if is_player:
		is_spawning = true
		if spawn_fx:
			spawn_fx.visible = true
		_spawn_t = 0.0
		scale = Vector3(0.01, 0.01, 0.01)
		GameSfx.play("spawn")
		_maybe_seed_dump_cash()
	elif is_remote:
		_remote_target = grid_pos
		scale = Vector3.ONE * _body_scale
		# Stable, per-creature randomized facing so idle remotes don't all
		# point the same way (kept fixed unless they actually walk).
		_remote_facing = _random_facing_for(str(data.get("user_id", creature_id)))
		rotation.y = _remote_facing
	if creature_id != "preview" and creature_id != "portrait":
		GameState.register_creature(self, data, is_player)

func _style_selection_ring() -> void:
	if not selection_ring:
		return
	selection_ring.visible = false
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.15, 0.95, 0.45, 0.55)
	rmat.emission_enabled = true
	rmat.emission = Color(0.1, 0.75, 0.35)
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	selection_ring.material_override = rmat

## Rebuild the visible body for the current form. Alien draws the procedural
## worm; every other form uses a shared ObjectMesh so it matches its world-object
## source. Safe to call at setup and whenever the form/color/size changes.
func apply_form(key: String) -> void:
	if not FormDefs.is_valid(key):
		key = FormDefs.ALIEN
	var prev_form := form_key
	form_key = key
	if is_player and prev_form != key and not is_dead and not is_spawning:
		GameSfx.play("shapeshift")
	if not body_root:
		_resolve_child_refs()
	if not body_root:
		return
	_clear_body_children()
	_segments.clear()
	_eyes.clear()
	_body_scale = 0.92 + (size_level - 1) * 0.08
	body_root.rotation_degrees = Vector3.ZERO
	body_root.position = Vector3.ZERO
	body_root.scale = Vector3.ONE * _form_body_scale()
	if form_key == FormDefs.PYRAMID:
		rotation.y = PYRAMID_FACING_Y
	if FormDefs.is_alien(form_key):
		for spec in SEGMENT_SPECS:
			_segments.append(_add_segment(spec))
		_add_alien_eyes()
	else:
		_form_mesh_root = null
		var mesh: Node3D
		if form_key == FormDefs.HUMAN:
			# Wear the claimed NPC's exact outfit (falls back to a random one
			# for remote players, whose look isn't synced).
			if _human_look.is_empty():
				_human_look = ObjectMesh.random_human_params()
			mesh = ObjectMesh.build_human(_human_look)
		else:
			_human_look = {}
			mesh = ObjectMesh.build(FormDefs.visual(form_key), creature_color)
		body_root.add_child(mesh)
		if FormDefs.is_zoo_animal(form_key) or form_key == FormDefs.HUMAN:
			_form_mesh_root = mesh
	_reset_body_pose()
	_update_name_tag()
	if is_player and creature_id != "preview" and creature_id != "portrait":
		GameState.form_changed.emit(form_key)
		if not creature_id.is_empty():
			NetworkService.save_creature_form(creature_id, form_key)
		GameState.player_data["form"] = form_key

func is_alien_form() -> bool:
	return FormDefs.is_alien(form_key)

## Overhead name for OTHER players — shown only while they're in alien form.
## Any disguise (vehicle, object, zoo animal, human) hides who's piloting it.
func _update_name_tag() -> void:
	var show := is_remote and is_alien_form() \
		and creature_id != "preview" and creature_id != "portrait"
	if not show:
		if _name_tag and is_instance_valid(_name_tag):
			_name_tag.visible = false
		return
	if _name_tag == null or not is_instance_valid(_name_tag):
		_name_tag = Label3D.new()
		_name_tag.name = "NameTag"
		_name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_name_tag.font_size = 30
		_name_tag.outline_size = 8
		_name_tag.modulate = Color(0.95, 0.98, 1.0)
		_name_tag.outline_modulate = Color(0.05, 0.08, 0.12, 0.85)
		_name_tag.position = Vector3(0, 0.85, 0)
		add_child(_name_tag)
	_name_tag.text = creature_name
	_name_tag.visible = true

## Server id of the shared object this player is currently wearing ("" if none).
## Used by the world-object sync as the LOCAL authority so a just-possessed /
## just-popped object doesn't flicker during the ~1.5s server round-trip.
func possessed_object_id() -> String:
	if _active_object and is_instance_valid(_active_object):
		return _active_object.object_id
	return ""

## Scale applied to body_root for the current form.
##
## The creature ROOT node is itself scaled by `_body_scale` (spawn anim / remote
## setup), so a mesh under body_root ends up at root*body scale. The alien worm
## was tuned for that doubled factor, but object forms share the SAME ObjectMesh
## as their world-object source (which renders at scale 1.0). To make a
## shapeshifted object match its Rusty Altima / tree / propane prop 1:1, we
## cancel the root scale on body_root for non-alien forms.
func _form_body_scale() -> float:
	if FormDefs.is_alien(form_key):
		return _body_scale
	return 1.0 / maxf(_body_scale, 0.01)

func _clear_body_children() -> void:
	for ch in body_root.get_children():
		body_root.remove_child(ch)
		ch.queue_free()

func _segment_rest_position(spec: Dictionary) -> Vector3:
	return Vector3(0.0, spec.radius * 0.92, spec.z)

func _add_segment(spec: Dictionary) -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = spec.radius
	capsule.height = maxf(spec.length, spec.radius * 2.4)
	mesh_inst.mesh = capsule
	mesh_inst.rotation_degrees = SEGMENT_ROT
	mesh_inst.position = _segment_rest_position(spec)
	var shade: float = spec.shade
	var mat := StandardMaterial3D.new()
	var base := creature_color
	mat.albedo_color = Color(
		base.r * shade,
		base.g * shade,
		base.b * shade,
		1.0
	)
	mat.roughness = 0.82
	mat.metallic = 0.02
	mat.rim_enabled = true
	mat.rim = 0.25
	mat.rim_tint = 0.35
	body_root.add_child(mesh_inst)
	mesh_inst.material_override = mat
	return mesh_inst

func _add_alien_eyes() -> void:
	if _segments.is_empty():
		return
	var head_spec: Dictionary = SEGMENT_SPECS[0]
	var head_z: float = head_spec.z
	var head_y: float = head_spec.radius * 0.92
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.04
		sphere.height = 0.08
		eye.mesh = sphere
		eye.position = Vector3(side * 0.075, head_y + 0.05, head_z + 0.14)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.12, 0.85, 0.78)
		mat.emission_enabled = true
		mat.emission = Color(0.08, 0.55, 0.5)
		mat.emission_energy_multiplier = 1.8
		eye.material_override = mat
		body_root.add_child(eye)
		_eyes.append(eye)

func _reset_body_pose() -> void:
	if not body_root:
		return
	body_root.rotation_degrees = Vector3.ZERO
	body_root.position = Vector3.ZERO
	body_root.scale = Vector3.ONE * _form_body_scale()
	for i in _segments.size():
		var seg := _segments[i]
		var spec: Dictionary = SEGMENT_SPECS[i]
		seg.position = _segment_rest_position(spec)
		seg.rotation_degrees = SEGMENT_ROT
	for eye in _eyes:
		eye.scale = Vector3.ONE
	rotation.x = 0.0

func _apply_slither(_delta: float) -> void:
	if not is_alien_form() or _segments.is_empty():
		return
	var wave := sin(_walk_phase * 5.5)
	for i in _segments.size():
		var seg := _segments[i]
		var spec: Dictionary = SEGMENT_SPECS[i]
		var phase := _walk_phase * 5.5 + float(i) * 0.85
		var wiggle := sin(phase)
		var ripple := cos(phase * 0.7)
		var rest := _segment_rest_position(spec)
		seg.position = Vector3(
			ripple * 0.02,
			rest.y + abs(wiggle) * 0.012,
			rest.z + wiggle * 0.035
		)
		seg.rotation_degrees = SEGMENT_ROT + Vector3(wiggle * 7.0, ripple * 5.0, 0)
	body_root.position.y = abs(sin(_walk_phase * 6.0)) * 0.01
	rotation.x = wave * 0.04

## Local/player idle: a gentle vertical "breathing" undulation. Slower and much
## lower amplitude than _apply_slither; never translates the creature itself.
func _apply_idle_local(delta: float) -> void:
	if not is_alien_form() or _segments.is_empty():
		return
	_idle_phase += delta
	var t := _idle_phase * 1.8 + _phase_offset
	for i in _segments.size():
		var seg := _segments[i]
		var spec: Dictionary = SEGMENT_SPECS[i]
		var phase := t + float(i) * 0.45
		var breath := sin(phase)
		var rest := _segment_rest_position(spec)
		seg.position = Vector3(rest.x, rest.y + breath * 0.006, rest.z)
		seg.rotation_degrees = SEGMENT_ROT + Vector3(breath * 2.0, 0.0, 0.0)
	body_root.position.y = (sin(t) * 0.5 + 0.5) * 0.008
	rotation.x = 0.0

## Remote/offline idle: a distinctly different lateral "sway" (side-to-side
## traveling wave + yaw) at a slower rhythm and larger amplitude than the local
## idle, so resting remote players read differently. Never touches rotation.y so
## the randomized facing from setup() is preserved.
func _apply_idle_remote(delta: float) -> void:
	if not is_alien_form() or _segments.is_empty():
		return
	_idle_phase += delta
	var t := _idle_phase * 1.1 + _phase_offset
	for i in _segments.size():
		var seg := _segments[i]
		var spec: Dictionary = SEGMENT_SPECS[i]
		var phase := t + float(i) * 0.9
		var sway := sin(phase)
		var rest := _segment_rest_position(spec)
		seg.position = Vector3(sway * 0.02, rest.y, rest.z)
		seg.rotation_degrees = SEGMENT_ROT + Vector3(0.0, sway * 6.0, 0.0)
	body_root.position.y = 0.0
	rotation.x = 0.0

## Deterministic facing derived from a per-creature key (user id) so it stays
## stable across frames/syncs while still varying between creatures.
func _random_facing_for(key: String) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	return rng.randf() * TAU

func _process(delta: float) -> void:
	if is_remote:
		_process_remote(delta)
		return

	# Dead players linger as a corpse through the respawn countdown — no input,
	# no movement, no interactions until _respawn_at* sets is_spawning.
	if is_dead:
		_stop_movement()
		return

	if _protect_left > 0.0:
		_protect_left = maxf(0.0, _protect_left - delta)
	if _pickup_grace_left > 0.0:
		_pickup_grace_left = maxf(0.0, _pickup_grace_left - delta)
	if is_spawning:
		_spawn_t += delta
		var p := clampf(_spawn_t / 1.0, 0.0, 1.0)
		var emerge := clampf((p - 0.35) / 0.65, 0.0, 1.0)
		scale = Vector3.ONE * maxf(0.01, _body_scale * emerge)
		position.y = emerge * 0.1
		if body_root:
			body_root.position.y = sin(_spawn_t * 8.0) * 0.01 * emerge
		if p >= 1.0:
			is_spawning = false
			spawn_fx.visible = false
			position.y = 0.0
			_reset_body_pose()
			if _move_target.x >= 0:
				_replan_path()
		else:
			return

	if is_asleep:
		_breath_phase += delta
		var breath := sin(_breath_phase * 2.2) * 0.03
		scale = Vector3.ONE * _body_scale * (1.0 + breath)
		if body_root:
			body_root.rotation_degrees = Vector3(0, sin(_breath_phase * 1.4) * 3.0, 0)
		sleep_fx.visible = true
	else:
		sleep_fx.visible = false
		rotation.x = 0.0

	if _burst_t > 0.0:
		_burst_t = maxf(0.0, _burst_t - delta)
	if _burst_cd > 0.0:
		_burst_cd = maxf(0.0, _burst_cd - delta)
	if _smoke_cd > 0.0:
		_smoke_cd = maxf(0.0, _smoke_cd - delta)
	if _abduct_cd > 0.0:
		_abduct_cd = maxf(0.0, _abduct_cd - delta)

	if is_moving:
		_advance_along_path(delta)
	else:
		_move_dir = Vector2.ZERO
		if not is_asleep:
			_apply_idle_local(delta)
	_apply_quadruped_animation(delta, is_moving)

	_update_transform(false, delta)

	if is_player and not is_asleep:
		_update_player_interactions(delta)

func _apply_quadruped_animation(delta: float, moving: bool) -> void:
	if _form_mesh_root == null or not is_instance_valid(_form_mesh_root):
		return
	if not moving:
		_walk_phase += delta * 2.0
	if form_key == FormDefs.HUMAN:
		ObjectMesh.animate_biped(_form_mesh_root, _walk_phase, 1.0 if moving else 0.08)
	else:
		ObjectMesh.animate_quadruped(_form_mesh_root, _walk_phase, 1.0 if moving else 0.12)

func _update_transform(snap: bool, delta: float) -> void:
	if creature_id == "preview":
		return
	if _bear_perched:
		position = _bear_perch_pos
		return
	var wp := GameConfig.tile_to_world(grid_pos)
	position.x = wp.x
	position.z = wp.z
	if snap:
		position.y = 0.0
	if not is_asleep and is_moving and _move_dir.length_squared() > 0.0001:
		if FormDefs.speed_mult(form_key) > 0.0:
			var target_rot := atan2(_move_dir.x, _move_dir.y)
			# Quadrupeds and the human biped model -Z as "forward".
			if FormDefs.is_zoo_animal(form_key) or form_key == FormDefs.HUMAN:
				target_rot += PI
			if snap:
				rotation.y = lerp_angle(rotation.y, target_rot, 0.18)
			else:
				# Loose steering: the body lazily eases toward the travel
				# direction — that slop is intentional. Two guards keep it from
				# getting aggressive: the blend weight is capped so a long
				# (hitched) frame can never overshoot the target and visibly
				# bounce back, and once the body trails the travel direction by
				# more than MAX_TURN_LAG (sharp 90°+ turns) an extra pull eases
				# the excess out so it never reads as "driving sideways".
				var diff := wrapf(target_rot - rotation.y, -PI, PI)
				var step := diff * clampf(delta * 11.0, 0.0, 0.4)
				var lag := absf(diff) - absf(step)
				if lag > MAX_TURN_LAG:
					step += signf(diff) * (lag - MAX_TURN_LAG) * clampf(delta * 8.0, 0.0, 0.35)
				rotation.y += step
	elif form_key == FormDefs.PYRAMID:
		rotation.y = PYRAMID_FACING_Y

func set_move_target(target: Vector2, autopilot: bool = false) -> void:
	if is_dead or is_spawning:
		return
	if is_asleep:
		return
	# The Pyramid does not move.
	if FormDefs.speed_mult(form_key) <= 0.0:
		if is_player:
			GameState.show_toast("The Pyramid does not move")
		return
	# A claimed safe house is rooted in place until its owner unclaims it.
	if form_key == FormDefs.HOUSE and _active_object and is_instance_valid(_active_object) \
			and not _active_object.safe_owner.is_empty():
		if is_player:
			GameState.show_toast("Safe house is rooted — unclaim it to move")
		return
	if _bear_perched:
		_descend_bear_perch()
	_move_target = target
	_path.clear()
	_autopilot_active = autopilot
	if is_moving:
		_speed_ease = maxf(_speed_ease, 0.92)
	if is_player:
		GameState.note_player_input()
		_update_local_player_data()
	_replan_path()

## Admin test mode: snap the local player to a ground tile (no pathfinding).
func admin_teleport_to(tile: Vector2) -> void:
	if not is_player or is_dead or is_spawning:
		return
	grid_pos = Vector2(
		clampf(tile.x, 0.0, GameConfig.MAP_W - 1.0),
		clampf(tile.y, 0.0, GameConfig.MAP_H - 1.0))
	_stop_movement()
	_move_target = Vector2(-1, -1)
	_update_transform(true, 0.0)
	_sync_player_position(true)

func _vehicle_path_clearance() -> float:
	if not FormDefs.is_vehicle(form_key):
		return 0.0
	# House radius is 0.9, Altima 0.55 — keep a tile of air so the path
	# doesn't clip a corner. Soft A* cost (not a hard inflate) so 2-tile
	# streets with buildings on both sides stay usable.
	return FormDefs.radius(form_key) + 0.95


## Autopilot vehicle paths treat potholes as solid (inflated by radius).
## Manual tap-to-drive still uses the raw blocked map so hole-traps work.
func _path_blocked_tiles() -> Dictionary:
	if not _autopilot_active or not FormDefs.is_vehicle(form_key):
		return GameState.blocked_tiles
	var blocked: Dictionary = GameState.blocked_tiles.duplicate()
	var pad := maxi(1, int(ceilf(FormDefs.radius(form_key) + 0.35)))
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed:
			continue
		if obj.kind != "pothole" and obj.form_key != FormDefs.POTHOLE:
			continue
		var t := GameState.object_nav_tile(obj)
		for dx in range(-pad, pad + 1):
			for dy in range(-pad, pad + 1):
				if dx * dx + dy * dy <= pad * pad + 1:
					blocked[t + Vector2i(dx, dy)] = true
	return blocked


func _replan_path() -> void:
	if _move_target.x < 0:
		return
	# Vehicles ignore other units so they can ram aliens. Manual driving can
	# still be aimed at tree / pothole traps (kills resolve via proximity).
	# Autopilot treats potholes as blocked (inflated by the vehicle radius)
	# so a Dump-to-Pyramid route will go around holes instead of dying in one.
	# Buildings/trees already use clearance-aware routing.
	var units: Dictionary = {} if FormDefs.ignores_units(form_key) else GameState.get_unit_tiles(creature_id)
	var clearance := _vehicle_path_clearance()
	var blocked := _path_blocked_tiles()
	var start := grid_pos
	if clearance > 0.0:
		var start_i := Vector2i(int(round(start.x)), int(round(start.y)))
		if GridNav.tile_clearance(start_i, blocked) + 0.001 < clearance:
			var roomy := GridNav.nearest_with_clearance(start_i, blocked, units, clearance)
			if roomy.x >= 0 and roomy != start_i:
				# Back out (or pull forward) to a roomy tile first, ignoring
				# clearance so a tight Dump / driveway slot is escapable.
				var back_out := GridNav.find_path(start, Vector2(roomy), blocked, units, 0.0)
				var rest := GridNav.find_path(Vector2(roomy), _move_target, blocked, units, clearance)
				_path = back_out
				if not rest.is_empty():
					if not _path.is_empty() and _path[_path.size() - 1].distance_to(rest[0]) < 0.15:
						rest = rest.slice(1)
					_path.append_array(rest)
			else:
				_path = GridNav.find_path(start, _move_target, blocked, units, clearance)
		else:
			_path = GridNav.find_path(start, _move_target, blocked, units, clearance)
	else:
		_path = GridNav.find_path(start, _move_target, blocked, units, 0.0)
	if _path.is_empty():
		if _has_reached_target():
			_move_target = Vector2(-1, -1)
		is_moving = false
		return
	is_moving = true

func _advance_along_path(delta: float) -> void:
	if is_player:
		_maybe_pause_for_hijack()
		if _path.is_empty():
			return
	if _path.is_empty():
		_finish_path()
		return

	var waypoint := _path[0]
	var to_waypoint := waypoint - grid_pos
	var dist := to_waypoint.length()
	var step := delta * _current_speed() * _move_ease(delta)

	if dist <= 0.001:
		_path.remove_at(0)
		if _path.is_empty():
			_finish_path()
		return

	if step >= dist:
		grid_pos = waypoint
		_path.remove_at(0)
		_move_dir = to_waypoint / dist
		_walk_phase += delta * 12.0
		_apply_slither(delta)
		_update_local_player_data()
		if _path.is_empty():
			_finish_path()
		return

	_move_dir = to_waypoint / dist
	grid_pos += _move_dir * step
	_walk_phase += delta * 12.0
	_apply_slither(delta)
	_update_local_player_data()

func _update_local_player_data() -> void:
	if not is_player:
		return
	GameState.player_data["x"] = grid_pos.x
	GameState.player_data["y"] = grid_pos.y

func _sync_player_position(flush_now: bool) -> void:
	if not is_player or creature_id.is_empty():
		return
	_update_local_player_data()
	if flush_now:
		NetworkService.save_creature_position(creature_id, grid_pos.x, grid_pos.y, true)

func _finish_path() -> void:
	is_moving = false
	_reset_body_pose()
	_sync_player_position(true)
	if _has_reached_target():
		_move_target = Vector2(-1, -1)
	elif _move_target.x >= 0:
		_replan_path()

func _stop_movement() -> void:
	is_moving = false
	_path.clear()
	_speed_ease = 0.0
	_reset_body_pose()

## Tiny accel from a stop + decel into the final destination — pure feel, keeps
## taps from reading as instant velocity snaps.
func _move_ease(delta: float) -> float:
	_speed_ease = minf(1.0, _speed_ease + delta * MOVE_ACCEL_RATE)
	var ease_out := 1.0
	if not _path.is_empty():
		var remaining := grid_pos.distance_to(_path[_path.size() - 1])
		# Scale braking distance with speed so Stage 8 on-foot still settles
		# cleanly on a tapped tile instead of overshooting.
		var decel := maxf(MOVE_DECEL_DIST, _current_speed() * 0.12)
		if remaining < decel:
			ease_out = maxf(0.82, remaining / decel)
	return minf(_speed_ease, ease_out)

func _has_reached_target() -> bool:
	if _move_target.x < 0:
		return true
	return grid_pos.distance_to(_move_target) <= 0.35

func fall_asleep() -> void:
	if is_asleep:
		return
	is_asleep = true
	_stop_movement()
	_move_target = Vector2(-1, -1)

func wake_up() -> void:
	if not is_asleep:
		return
	is_asleep = false

func apply_network_patch(patch: Dictionary) -> void:
	if patch.has("x") and patch.has("y"):
		grid_pos = Vector2(float(patch.x), float(patch.y))
		_update_transform(true, 0.0)
	if patch.has("size_level"):
		size_level = int(patch.size_level)
		apply_form(form_key)

func apply_remote_state(row: Dictionary) -> void:
	var target := Vector2(float(row.get("x", grid_pos.x)), float(row.get("y", grid_pos.y)))
	# A big jump means this player teleported (respawned at the dump), not walked.
	# Snap immediately instead of lerping so remotes don't glide across the map.
	# Fast forms (Altima) legitimately cover more tiles per poll, so the snap
	# threshold scales with the form's speed — otherwise a driving Altima would
	# "teleport" every poll and never actually run anyone over.
	var snap_tiles := maxf(REMOTE_SNAP_TILES, FormDefs.speed_mult(form_key) * GameConfig.POLL_OTHERS_SEC * 1.6)
	if grid_pos.distance_to(target) > snap_tiles:
		grid_pos = target
		_remote_target = target
		is_moving = false
		_move_dir = Vector2.ZERO
		_update_transform(true, 0.0)
	_remote_target = target
	var new_name := str(row.get("name", creature_name)).substr(0, GameConfig.NAME_MAX_LEN)
	if new_name != creature_name:
		creature_name = new_name
		_update_name_tag()
	var needs_rebuild := false
	var new_level := int(row.get("size_level", size_level))
	if new_level != size_level:
		size_level = new_level
		needs_rebuild = true
	var new_color := GameConfig.color_from_hex(str(row.get("color", "")))
	if new_color != creature_color:
		creature_color = new_color
		needs_rebuild = true
	# Render the remote player in their current synced form (defaults to alien if
	# the "form" column doesn't exist yet — see NetworkService form handling).
	var new_form := str(row.get("form", FormDefs.ALIEN))
	if not FormDefs.is_valid(new_form):
		new_form = FormDefs.ALIEN
	if new_form != form_key:
		form_key = new_form
		needs_rebuild = true
	if needs_rebuild:
		apply_form(form_key)

func _process_remote(delta: float) -> void:
	var to_target := _remote_target - grid_pos
	var dist := to_target.length()
	if dist > 0.02:
		# Interpolate at least as fast as the remote's form actually moves, or a
		# fast Altima permanently lags its server position and can't hit anyone.
		var catch_up := maxf(1.5, FormDefs.speed_mult(form_key) * 1.6)
		var step := minf(dist, delta * GameConfig.MOVE_TILES_PER_SEC * catch_up)
		grid_pos += to_target / dist * step
		is_moving = true
		_move_dir = to_target / dist
		_walk_phase += delta * 10.0
		_apply_slither(delta)
	else:
		grid_pos = _remote_target
		is_moving = false
		_move_dir = Vector2.ZERO
		_apply_idle_remote(delta)
	_update_transform(false, delta)

# ---------------------------------------------------------------------------
# Forms: movement speed, collisions, shapeshifting, death (player-local).
# ---------------------------------------------------------------------------

func _current_speed() -> float:
	var stage := RunManager.stage if RunManager.is_available() else 1
	var on_road := FormDefs.is_vehicle(form_key) \
			and MemphisLayout.is_road(Vector2i(int(floor(grid_pos.x)), int(floor(grid_pos.y))))
	var hustle := RunManager.is_available() and RunManager.has_buff("memphis_hustle", self)
	var burst := ALTIMA_BURST_MULT if _burst_t > 0.0 else 1.0
	return GameConfig.MOVE_TILES_PER_SEC * RunDefs.effective_move_mult(stage, form_key, on_road, hustle, burst)

## Drop stale carried entries whose world object was freed (e.g. another client
## combined/deleted the shared row). Without this the phantom weight slows the
## player forever and the Drop button can't clear it.
func _prune_carried() -> void:
	var pruned := false
	for i in range(_carried.size() - 1, -1, -1):
		var obj: WorldObject = _carried[i].get("obj")
		if obj == null or not is_instance_valid(obj):
			_carried.remove_at(i)
			pruned = true
	if pruned:
		update_carried_display(carried_tiers())

func _world_xz() -> Vector2:
	return Vector2(position.x, position.z)

func _pyramid_claimed() -> bool:
	for c in GameState.creatures.values():
		if c != null and is_instance_valid(c) and not c.is_dead and c.form_key == FormDefs.PYRAMID:
			return true
	return false

## Per-frame player scan: find the nearest shapeshift target (for the "Become"
## prompt), advance an in-progress shapeshift, and resolve client-local kills.
func is_protected() -> bool:
	return is_spawning or _protect_left > 0.0


## If the player is walking toward / through a stopped NPC car's front
## zone, pause once so they can actually press Become. A later tap lets
## them walk past the same car without being grabbed again.
func _maybe_pause_for_hijack() -> void:
	if not is_player or not is_alien_form() or is_dead or is_spawning:
		return
	var traffic := GameState.npc_traffic
	if traffic == null or not is_instance_valid(traffic) or not traffic.has_method("yielding_vehicle_in_hold_zone"):
		return
	var v: Dictionary = traffic.yielding_vehicle_in_hold_zone(self)
	if v.is_empty():
		_hijack_paused_id = ""
		return
	var node: Node3D = v.get("node")
	if node == null or not is_instance_valid(node):
		return
	var nid := str(node.get_instance_id())
	if _hijack_paused_id == nid:
		return
	# Only pause when the current path is taking us past / through the car
	# (a walk that is already heading away should not be grabbed).
	if _move_target.x >= 0:
		var my := _world_xz()
		var car := Vector2(node.position.x, node.position.z)
		var dest := GameConfig.tile_to_world(_move_target)
		var dest_xz := Vector2(dest.x, dest.z)
		if dest_xz.distance_to(my) > 0.05 and (dest_xz - my).dot(car - my) < 0.0:
			return
	_hijack_paused_id = nid
	_stop_movement()
	_move_target = Vector2(-1, -1)
	_sync_player_position(false)


func _update_player_interactions(delta: float) -> void:
	if is_spawning or is_dead:
		return
	_scan_shapeshift_target()
	_update_shapeshift_progress(delta)
	if not is_protected():
		_resolve_contacts()
	_update_smoker_economy(delta)
	_update_auto_pickup()
	_update_auto_deposit()

func _scan_shapeshift_target() -> void:
	_nearby_object = null
	_nearby_npc = {}
	_nearby_zoo_animal = {}
	_nearby_human = {}
	# Can only Become while an alien (pop out first to change form).
	if is_alien_form():
		var my := _world_xz()
		var best_d := INF
		for obj in GameState.world_objects:
			if not is_instance_valid(obj) or obj.consumed or not obj.is_shapeshiftable():
				continue
			# Only one Pyramid pilot at a time.
			if obj.form_key == FormDefs.PYRAMID and _pyramid_claimed():
				continue
			# A claimed safe house belongs to its owner alone.
			if not obj.safe_owner.is_empty() and obj.safe_owner != creature_name:
				continue
			var reach := maxf(INTERACT_RADIUS, obj.radius + 0.5)
			var d := my.distance_to(Vector2(obj.position.x, obj.position.z))
			if d <= reach and d < best_d:
				best_d = d
				_nearby_object = obj
		# Stopped NPC vehicles (braking for us) and parked cars are the fun
		# hijack targets — prefer them over a nearby cone / pothole / tree.
		var traffic := GameState.npc_traffic
		if traffic != null and is_instance_valid(traffic):
			_nearby_npc = traffic.claimable_vehicle(my)
		if not _nearby_npc.is_empty():
			_nearby_object = null
		elif _nearby_object != null and not FormDefs.is_vehicle(_nearby_object.form_key):
			# Keep the scenery/prop target.
			pass
		if _nearby_object == null and _nearby_npc.is_empty():
			var zoo := GameState.zoo_animals
			if zoo != null and is_instance_valid(zoo) and zoo.has_method("claimable_animal"):
				_nearby_zoo_animal = zoo.claimable_animal(my)
		if _nearby_object == null and _nearby_npc.is_empty() and _nearby_zoo_animal.is_empty():
			var hum := GameState.npc_humans
			if hum != null and is_instance_valid(hum) and hum.has_method("claimable_human"):
				_nearby_human = hum.claimable_human(my)
	var can := _nearby_object != null or not _nearby_npc.is_empty() \
		or not _nearby_zoo_animal.is_empty() or not _nearby_human.is_empty()
	var display := ""
	if _nearby_object != null:
		display = FormDefs.display(_nearby_object.form_key)
	elif not _nearby_npc.is_empty():
		display = GameState.npc_traffic.vehicle_display(_nearby_npc)
	elif not _nearby_zoo_animal.is_empty():
		display = GameState.zoo_animals.animal_display(_nearby_zoo_animal)
	elif not _nearby_human.is_empty():
		display = GameState.npc_humans.human_display(_nearby_human)
	if can != _last_prompt_can or display != _last_prompt_name:
		_last_prompt_can = can
		_last_prompt_name = display
		GameState.interaction_changed.emit(can, display)

func _update_shapeshift_progress(delta: float) -> void:
	if not _shapeshifting:
		return
	if not _shapeshift_zoo.is_empty():
		var zoo := GameState.zoo_animals
		if zoo == null or not is_instance_valid(zoo) \
				or _nearby_zoo_animal != _shapeshift_zoo \
				or not zoo.is_animal_claimable(_shapeshift_zoo):
			_shapeshifting = false
			_shapeshift_t = 0.0
			_shapeshift_zoo = {}
			return
	elif not _shapeshift_human.is_empty():
		var hum := GameState.npc_humans
		if hum == null or not is_instance_valid(hum) \
				or _nearby_human != _shapeshift_human \
				or not hum.is_human_claimable(_shapeshift_human):
			_shapeshifting = false
			_shapeshift_t = 0.0
			_shapeshift_human = {}
			return
	elif not _shapeshift_npc.is_empty():
		if _nearby_npc != _shapeshift_npc or not GameState.npc_traffic.is_vehicle_claimable(_shapeshift_npc):
			_shapeshifting = false
			_shapeshift_t = 0.0
			_shapeshift_npc = {}
			return
	elif not is_instance_valid(_shapeshift_candidate) or _shapeshift_candidate.consumed or _nearby_object != _shapeshift_candidate:
		_shapeshifting = false
		_shapeshift_t = 0.0
		return
	_shapeshift_t += delta
	if _shapeshift_t >= SHAPESHIFT_TIME:
		if not _shapeshift_zoo.is_empty():
			_complete_zoo_shapeshift()
		elif not _shapeshift_human.is_empty():
			_complete_human_shapeshift()
		elif not _shapeshift_npc.is_empty():
			_complete_npc_shapeshift()
		else:
			_complete_shapeshift()

## Called by the HUD "Become" button. Begins the ~1s hold-to-transform timer.
func begin_shapeshift() -> void:
	if not is_player or is_dead or not is_alien_form():
		return
	if _nearby_object != null and is_instance_valid(_nearby_object):
		_shapeshift_candidate = _nearby_object
		_shapeshift_npc = {}
		_shapeshift_zoo = {}
		_shapeshift_human = {}
	elif not _nearby_npc.is_empty():
		_shapeshift_candidate = null
		_shapeshift_npc = _nearby_npc
		_shapeshift_zoo = {}
		_shapeshift_human = {}
	elif not _nearby_zoo_animal.is_empty():
		_shapeshift_candidate = null
		_shapeshift_npc = {}
		_shapeshift_zoo = _nearby_zoo_animal
		_shapeshift_human = {}
	elif not _nearby_human.is_empty():
		_shapeshift_candidate = null
		_shapeshift_npc = {}
		_shapeshift_zoo = {}
		_shapeshift_human = _nearby_human
	else:
		return
	var pending := _pending_shapeshift_form()
	if not pending.is_empty() and not RunManager.is_form_unlocked(pending):
		GameState.show_toast(RunDefs.form_lock_toast(pending))
		GameSfx.play("error")
		return
	_shapeshifting = true
	_shapeshift_t = 0.0

func _complete_shapeshift() -> void:
	var obj := _shapeshift_candidate
	_shapeshifting = false
	_shapeshift_t = 0.0
	_shapeshift_candidate = null
	if obj == null or not is_instance_valid(obj) or obj.consumed:
		return
	_stop_movement()
	_move_target = Vector2(-1, -1)
	_active_object = obj
	obj.consume() # world object disappears while we wear its form
	# Mark the shared object as possessed by us so every client hides its
	# standalone prop (our synced form + position now represents it — no
	# duplicate). No-op for client-local fallback objects (empty object_id).
	if not obj.object_id.is_empty():
		NetworkService.possess_world_object(obj.object_id, NetworkService.get_user_id())
	elif obj.type_key == "tree_decor":
		# Scenery tree claim: it enters the shared object world (possessed by
		# us), and every client hides + unblocks the original scenery tree.
		_register_claimed_tree(obj)
	elif obj.type_key == "house_decor":
		# Scenery house claim: same pattern as trees (Slice 7).
		_register_claimed_house(obj)
	if obj.form_key == FormDefs.PYRAMID:
		# You ARE the Pyramid now. Stand exactly where it stands, fixed facing.
		position = obj.spawn_world_pos
		grid_pos = Vector2(GameConfig.world_to_tile(position))
		rotation.y = PYRAMID_FACING_Y
	else:
		# Take on the object's parked heading (how its last driver left it).
		rotation.y = obj.rotation.y
	apply_form(obj.form_key)
	# Whatever the new form can't legally hold falls to the ground here.
	_revalidate_carried_for_form()
	if form_key == FormDefs.PYRAMID:
		GameState.show_toast(MemphisLines.became(FormDefs.PYRAMID))
	else:
		GameState.show_toast(MemphisLines.became(form_key))

## A claimed scenery tree becomes a shared "tree" row (possessed by us) whose
## owner_name carries the home tile — other clients use it to hide + unblock
## the original scenery tree. From then on the tree lives as a normal shared
## object (walk it somewhere and pop out: it stays there for everyone).
func _register_claimed_tree(obj: WorldObject) -> void:
	var home := Vector2i(obj.spawn_tile)
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("retire_scenery_tree"):
		wm.retire_scenery_tree(home)
	obj.type_key = "tree"
	if not NetworkService.is_online():
		return
	var created: Dictionary = await NetworkService.create_world_object({
		"type": "tree", "x": obj.spawn_tile.x, "y": obj.spawn_tile.y,
		"state": "possessed", "possessed_by": NetworkService.get_user_id(),
		"owner_name": "home:%d,%d" % [home.x, home.y],
	})
	var new_id := str(created.get("id", ""))
	if new_id.is_empty() or not is_instance_valid(obj):
		return
	obj.object_id = new_id
	if wm and is_instance_valid(wm) and wm.has_method("track_shared_object"):
		wm.track_shared_object(obj)
	# Popped out (or died) before the create landed? Release the row now.
	if _active_object != obj:
		var t := Vector2(GameConfig.world_to_tile(obj.position))
		NetworkService.release_world_object(new_id, t.x, t.y)

## A claimed scenery house becomes a shared "house" row (possessed by us) whose
## owner_name carries the home tile — other clients use it to hide + unblock
## the original scenery house. Walk it somewhere, pop out, and it stays there
## for everyone (see also the safe-house claim in _toggle_house_claim).
func _register_claimed_house(obj: WorldObject) -> void:
	var home := Vector2i(obj.spawn_tile)
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("retire_scenery_house"):
		wm.retire_scenery_house(home)
	obj.type_key = "house"
	if not NetworkService.is_online():
		return
	var created: Dictionary = await NetworkService.create_world_object({
		"type": "house", "x": obj.spawn_tile.x, "y": obj.spawn_tile.y,
		"state": "possessed", "possessed_by": NetworkService.get_user_id(),
		"owner_name": "home:%d,%d" % [home.x, home.y],
	})
	var new_id := str(created.get("id", ""))
	if new_id.is_empty() or not is_instance_valid(obj):
		return
	obj.object_id = new_id
	obj.owner_name = "home:%d,%d" % [home.x, home.y]
	if wm and is_instance_valid(wm) and wm.has_method("track_shared_object"):
		wm.track_shared_object(obj)
	# Claiming a house takes it out of the world's housing stock — reseed a
	# fresh shared house at a random open tile somewhere so the supply holds.
	var reseed_tile := GameState.free_drop_tile(GameConfig.random_open_tile())
	NetworkService.create_world_object({
		"type": "house", "x": reseed_tile.x, "y": reseed_tile.y, "state": "idle",
	})
	# Popped out (or died) before the create landed? Release the row now.
	if _active_object != obj:
		var t := Vector2(GameConfig.world_to_tile(obj.position))
		NetworkService.release_world_object(new_id, t.x, t.y)

## Claiming a stopped NPC vehicle: the local NPC despawns and a SHARED world
## object is born in its place, already possessed by us — so it persists (and
## is visible parked) for everyone once we pop out.
func _complete_npc_shapeshift() -> void:
	var v := _shapeshift_npc
	_shapeshifting = false
	_shapeshift_t = 0.0
	_shapeshift_npc = {}
	_shapeshift_candidate = null
	var traffic := GameState.npc_traffic
	if traffic == null or not is_instance_valid(traffic) or not traffic.is_vehicle_claimable(v):
		return
	_stop_movement()
	_move_target = Vector2(-1, -1)
	var is_bus: bool = v.get("is_bus", false)
	var vpos: Vector3 = traffic.vehicle_world_pos(v)
	var tile := Vector2(GameConfig.world_to_tile(vpos))
	# Capture the NPC's heading before it despawns so the claimed vehicle (and
	# our worn form) keeps facing the way it was parked.
	var vyaw := 0.0
	var vnode: Node3D = v.get("node")
	if vnode != null and is_instance_valid(vnode):
		vyaw = vnode.rotation.y
	traffic.claim_vehicle(v)
	var type_key := str(v.get("type_key", "bus" if is_bus else "altima"))
	var wm := GameState.world_map
	var obj: WorldObject = null
	if wm and is_instance_valid(wm) and wm.has_method("materialize_claimed_vehicle"):
		obj = wm.materialize_claimed_vehicle(type_key, GameConfig.tile_to_world(tile))
	if obj == null:
		return
	obj.consume()
	obj.rotation.y = vyaw
	_active_object = obj
	apply_form(obj.form_key)
	rotation.y = vyaw
	_revalidate_carried_for_form()
	GameState.show_toast(MemphisLines.became(form_key))
	# Register the new shared row in the background (snappy transform first).
	_register_claimed_vehicle(obj, type_key, tile)

func _register_claimed_vehicle(obj: WorldObject, type_key: String, tile: Vector2) -> void:
	if not NetworkService.is_online():
		return
	var created: Dictionary = await NetworkService.create_world_object({
		"type": type_key, "x": tile.x, "y": tile.y,
		"state": "possessed", "possessed_by": NetworkService.get_user_id(),
	})
	var new_id := str(created.get("id", ""))
	if new_id.is_empty() or not is_instance_valid(obj):
		return
	obj.object_id = new_id
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("track_shared_object"):
		wm.track_shared_object(obj)
	# Popped out (or died) before the create landed? Release the row right away
	# so the server doesn't hold a phantom possession.
	if _active_object != obj:
		var t := Vector2(GameConfig.world_to_tile(obj.position))
		NetworkService.release_world_object(new_id, t.x, t.y)

func _complete_zoo_shapeshift() -> void:
	var a := _shapeshift_zoo
	_shapeshifting = false
	_shapeshift_t = 0.0
	_shapeshift_zoo = {}
	_shapeshift_candidate = null
	var zoo := GameState.zoo_animals
	if zoo == null or not is_instance_valid(zoo) or not zoo.is_animal_claimable(a):
		return
	_stop_movement()
	_move_target = Vector2(-1, -1)
	var form_key_claimed: String = str(a.get("form_key", ""))
	var enc: Rect2i = a.get("enc", Rect2i())
	var apos: Vector3 = zoo.animal_world_pos(a)
	position = apos
	grid_pos = Vector2(GameConfig.world_to_tile(apos))
	_claimed_zoo_form = form_key_claimed
	_claimed_zoo_enc = enc
	zoo.claim_animal(a)
	_active_object = null
	apply_form(form_key_claimed)
	_revalidate_carried_for_form()
	GameState.show_toast(MemphisLines.became(form_key_claimed))

## Claiming an NPC human (Slice 9): the pedestrian vanishes (a replacement
## spawns elsewhere) and we wear their exact look. Client-local like zoo
## animals — no shared world object is created.
func _complete_human_shapeshift() -> void:
	var h := _shapeshift_human
	_shapeshifting = false
	_shapeshift_t = 0.0
	_shapeshift_human = {}
	_shapeshift_candidate = null
	var hum := GameState.npc_humans
	if hum == null or not is_instance_valid(hum) or not hum.is_human_claimable(h):
		return
	_stop_movement()
	_move_target = Vector2(-1, -1)
	var hpos: Vector3 = hum.human_world_pos(h)
	position = hpos
	grid_pos = Vector2(GameConfig.world_to_tile(hpos))
	_human_look = hum.human_params(h)
	hum.claim_human(h)
	_active_object = null
	apply_form(FormDefs.HUMAN)
	_revalidate_carried_for_form()
	GameState.show_toast(MemphisLines.became(FormDefs.HUMAN))

## HUD "Eat Human" support: only an alien standing next to an NPC human.
func can_eat_human_now() -> bool:
	return is_player and not is_dead and is_alien_form() and not _nearby_human.is_empty()

func eat_nearest_human() -> void:
	if not can_eat_human_now():
		return
	var hum := GameState.npc_humans
	if hum == null or not is_instance_valid(hum) or not hum.has_method("eat_human"):
		return
	if hum.eat_human(_nearby_human):
		_nearby_human = {}
		GameState.show_toast(MemphisLines.ate_human())
		RunManager.request_stunt("human_eaten")

## Re-link a shared object we already possess on the server (session restore:
## the player reloaded while shapeshifted, so the local _active_object reference
## was lost but the server row still says we're wearing it). Without this the
## player sees their own worn object duplicated at its old spot.
func adopt_possessed_object(obj: WorldObject) -> void:
	if not is_player or obj == null or not is_instance_valid(obj):
		return
	_active_object = obj
	obj.consume()

## Called by the HUD "Pop Out" button. Returns to alien; the worn object
## stays put and the alien steps off beside it.
func pop_out() -> void:
	if not is_player or is_dead or is_alien_form():
		return
	_stop_movement()
	var was_pyramid := form_key == FormDefs.PYRAMID
	# A claimed safe house is rooted: like the Pyramid, it stays exactly where
	# it stands and the alien steps off beside it.
	var was_rooted := was_pyramid or (form_key == FormDefs.HOUSE \
		and _active_object and is_instance_valid(_active_object) \
		and not _active_object.safe_owner.is_empty())
	var step := Vector2(1.2, 0.6) if was_rooted else Vector2(0.9, 0.0)
	var out_tile := GameState.free_drop_tile(grid_pos + step)
	if _active_object and is_instance_valid(_active_object):
		if was_rooted:
			_active_object.respawn_at(_active_object.spawn_world_pos)
			if not was_pyramid and not _active_object.object_id.is_empty():
				_note_local_authority(_active_object.object_id)
				NetworkService.release_world_object(_active_object.object_id,
					_active_object.spawn_tile.x, _active_object.spawn_tile.y)
		else:
			# Object stays where we parked it; only the alien relocates.
			# Street hygiene: popping out on asphalt pulls the object to the
			# curb (vehicles parallel-park along the road) instead of leaving
			# it in a lane.
			var here := grid_pos
			var type_key := str(_active_object.type_key)
			var curbed := false
			if not MemphisLayout.object_tile_ok(type_key, here) \
					and MemphisLayout.is_road(Vector2i(int(floor(here.x)), int(floor(here.y)))):
				here = MemphisLayout.tidy_object_tile(type_key, here)
				curbed = true
			var here_world := GameConfig.tile_to_world(here)
			_active_object.respawn_at(here_world)
			# Keep the parked heading too — popping out must not snap the
			# vehicle/grill/etc back to its default rotation. Houses are the
			# exception: their door/windows must face the camera (south/east).
			if form_key == FormDefs.HOUSE:
				_active_object.rotation.y = WorldMap.snap_house_yaw(rotation.y)
			elif curbed and MemphisLayout.PARKED_VEHICLE_TYPES.has(type_key):
				_active_object.rotation.y = MemphisLayout.parked_vehicle_yaw(here)
			else:
				_active_object.rotation.y = rotation.y
			if curbed:
				# The alien steps out where the car stopped, clear of the curbed car.
				out_tile = GameState.free_drop_tile(grid_pos)
			_active_object.spawn_world_pos = here_world
			_active_object.spawn_tile = here
			if not _active_object.object_id.is_empty():
				_note_local_authority(_active_object.object_id)
				NetworkService.release_world_object(_active_object.object_id, here.x, here.y)
	_active_object = null
	if not _claimed_zoo_form.is_empty():
		var zoo := GameState.zoo_animals
		if zoo != null and is_instance_valid(zoo) and zoo.has_method("release_animal"):
			zoo.release_animal(_claimed_zoo_form, _claimed_zoo_enc)
		_claimed_zoo_form = ""
		_claimed_zoo_enc = Rect2i()
	_bear_perched = false
	grid_pos = out_tile
	position = GameConfig.tile_to_world(out_tile)
	_update_transform(true, 0.0)
	# Carried loot stays with the vehicle we popped out of — the alien walks
	# away empty-handed (a cart's stacks stay AT the cart, not on the alien).
	if not _carried.is_empty():
		_drop_carried_entries(_carried.duplicate(), out_tile)
		_carried.clear()
		update_carried_display([])
	apply_form(FormDefs.ALIEN)
	_sync_player_position(true)
	GameState.show_toast(MemphisLines.popped_out())

## Form specials: Altima speed burst; BBQ Smoker smoke cloud; explosive detonate.
func use_special() -> void:
	if not is_player or is_dead:
		return
	if form_key == FormDefs.ALTIMA and _burst_cd <= 0.0:
		_burst_t = ALTIMA_BURST_TIME
		_burst_cd = ALTIMA_BURST_COOLDOWN
		GameState.show_toast("Speed burst!")
	elif form_key == FormDefs.BBQ_SMOKER:
		if _smoke_cd > 0.0:
			GameState.show_toast("Smoker recharging (%ds)" % int(ceil(_smoke_cd)))
		else:
			_deploy_smoke_cloud()
	elif form_key == FormDefs.PROPANE or form_key == FormDefs.BBQ_GRILL:
		_detonate_propane()
	elif form_key == FormDefs.PYRAMID:
		if _abduct_cd > 0.0:
			GameState.show_toast("The Pyramid recharges (%ds)" % int(ceil(_abduct_cd)))
		else:
			_trigger_abduction()
	elif form_key == FormDefs.HOUSE:
		GameState.show_toast("It's just a walking house. No claim, no vault.")
	elif form_key == FormDefs.MEMPHIS_BEAR:
		_toggle_bear_perch()

const ABDUCTION_COOLDOWN_SEC := 45.0

## The Pyramid's alien-glyph special: beam to the sky, ship swoops in, and
## everything near the Pyramid (NPCs and players) gets abducted. Synced to all
## clients via a transient "abduction" world_objects row (smoke-cloud pattern).
func _trigger_abduction() -> void:
	_abduct_cd = RunManager.abduction_cooldown()
	var tile := grid_pos
	var wm := GameState.world_map
	# Play the FX locally FIRST (instant feedback) — the shared row only exists
	# so other clients replay it, so it can trail behind.
	if wm and is_instance_valid(wm) and wm.has_method("register_abduction"):
		wm.register_abduction("", tile)
	if _anyone_in_abduction_range(tile):
		RunManager.request_stunt("abduction")
	if not NetworkService.is_online():
		return
	var created: Dictionary = await NetworkService.create_world_object({
		"type": "abduction", "x": tile.x, "y": tile.y,
		"state": "possessed", "possessed_by": NetworkService.get_user_id(),
	})
	var id := str(created.get("id", ""))
	if id.is_empty():
		return
	# We already played it — never replay our own row off the poll.
	if wm and is_instance_valid(wm) and wm.has_method("note_abduction_seen"):
		wm.note_abduction_seen(id)
	await get_tree().create_timer(10.0).timeout
	_note_deleted(id)
	NetworkService.delete_world_object(id)

# ---------------------------------------------------------------------------
# Safe houses (Slice 7).
# ---------------------------------------------------------------------------

## HUD label for the house special button (state-dependent claim toggle).
func house_special_label() -> String:
	if _active_object and is_instance_valid(_active_object) \
			and _active_object.safe_owner == creature_name:
		return "Unclaim Safe House"
	return "Claim Safe House"

## Toggle the worn house between free-roaming and claimed-personal-safe-house.
## Claimed = rooted in place, only the owner may wear it, and it becomes a
## respawn option on death. One safe house per player: claiming a new one
## releases the previous claim.
func _toggle_house_claim() -> void:
	var obj := _active_object
	if obj == null or not is_instance_valid(obj):
		return
	if obj.object_id.is_empty():
		GameState.show_toast("House still syncing — try again in a second")
		return
	var wm := GameState.world_map
	if obj.safe_owner == creature_name:
		# A loaded Big House can't be walked away from — empty it first.
		if obj.is_big and obj.stored_vaults > 0:
			GameState.show_toast("Empty the vaults before unclaiming your Big House")
			return
		# Unclaim: strip only the safe segment — home (and any Big House
		# upgrade segments) stay so another player can claim it as-is.
		obj.owner_name = WorldObject.set_owner_segment(obj.owner_name, "safe:", "")
		obj.set_safe_owner("")
		_note_local_authority(obj.object_id)
		NetworkService.update_world_object(obj.object_id,
			{"owner_name": obj.owner_name if not obj.owner_name.is_empty() else null})
		if wm and is_instance_valid(wm) and wm.has_method("note_safe_house"):
			wm.note_safe_house(creature_name, "", Vector2.ZERO)
		GameState.show_toast(MemphisLines.house_unclaimed())
		return
	if not obj.safe_owner.is_empty():
		GameState.show_toast("This is %s's safe house" % obj.safe_owner)
		return
	# Release any previous safe house (one per player).
	if wm and is_instance_valid(wm) and wm.has_method("safe_house_for"):
		var prev: Dictionary = wm.safe_house_for(creature_name)
		var prev_id := str(prev.get("id", ""))
		if not prev_id.is_empty() and prev_id != obj.object_id:
			var prev_home := WorldObject.parse_home_part(str(prev.get("raw", "")))
			NetworkService.update_world_object(prev_id,
				{"owner_name": prev_home if not prev_home.is_empty() else null})
	# Add the safe segment, preserving home + Big House segments (claiming an
	# abandoned Big House keeps its upgrade and stored-vault state).
	obj.owner_name = WorldObject.set_owner_segment(obj.owner_name, "safe:",
		"safe:%s" % creature_name)
	obj.set_safe_owner(creature_name)
	_stop_movement()
	_move_target = Vector2(-1, -1)
	_note_local_authority(obj.object_id)
	# Root the row at our CURRENT tile so respawns and other clients see the
	# claimed spot, not the stale pre-walk position.
	var here := Vector2(GameConfig.world_to_tile(position))
	obj.spawn_world_pos = GameConfig.tile_to_world(here)
	obj.spawn_tile = here
	NetworkService.update_world_object(obj.object_id,
		{"owner_name": obj.owner_name, "x": here.x, "y": here.y})
	if wm and is_instance_valid(wm) and wm.has_method("note_safe_house"):
		wm.note_safe_house(creature_name, obj.object_id, here, obj.owner_name)
	GameState.show_toast(MemphisLines.house_claimed())

# ---------------------------------------------------------------------------
# Big House (Slice 10): 2-vault upgrade, vault storage with glowing windows,
# withdrawals, and once-a-day robbery.
# ---------------------------------------------------------------------------

const HOUSE_ACTION_RADIUS := 2.5   # how close to a house for its action button
const HOUSE_VAULT_RADIUS := 2.2    # "near the house" for funds and deposits
const HOUSE_UPGRADE_COST := 2      # vaults
const BIG_HOUSE_CAPACITY := 4
const ROB_COOLDOWN_SEC := 86400.0  # each Big House can be robbed once per day

var _deposit_check_t := 0.0

## Nearest synced house within action range (claimed or not).
func _nearest_action_house() -> WorldObject:
	var my := _world_xz()
	var best: WorldObject = null
	var best_d := HOUSE_ACTION_RADIUS
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed:
			continue
		if obj.form_key != FormDefs.HOUSE or obj.object_id.is_empty():
			continue
		var d := my.distance_to(Vector2(obj.position.x, obj.position.z))
		if d <= best_d:
			best_d = d
			best = obj
	return best

## Context action for the house we're standing near, or {} when there is none.
## Drives the HUD house button: Upgrade House / Take Vault / Rob.
func house_action() -> Dictionary:
	# Safe houses / upgrades / robbery were removed in the $1,000,000 retune.
	return {}
	if not is_player or is_dead or is_spawning or is_asleep:
		return {}
	var obj := _nearest_action_house()
	if obj == null:
		return {}
	if obj.safe_owner == creature_name:
		if not obj.is_big:
			# Always offered near your own safe house — pressing it with
			# insufficient funds explains the price.
			return {"label": "Upgrade House", "action": "upgrade", "obj": obj}
		if obj.stored_vaults > 0 \
				and _carry_check(carried_tiers(), FormDefs.TIER_VAULT).ok:
			return {"label": "Take Vault", "action": "take", "obj": obj}
		return {}
	if obj.is_big and not obj.safe_owner.is_empty() and obj.stored_vaults > 0:
		var rob := WorldObject.parse_robbed(obj.owner_name)
		if Time.get_unix_time_from_system() - float(int(rob.get("unix", 0))) >= ROB_COOLDOWN_SEC:
			return {"label": "Rob", "action": "rob", "obj": obj}
	return {}

func do_house_action() -> void:
	var act := house_action()
	if act.is_empty():
		return
	var obj: WorldObject = act.get("obj")
	if obj == null or not is_instance_valid(obj):
		return
	match str(act.get("action", "")):
		"upgrade":
			if RunManager.is_available() and RunManager.stage < 3:
				GameState.show_toast("Upgrade House unlocks at Stage 3 — Heavy Haul")
				return
			_upgrade_house(obj)
		"take":
			_take_house_vault(obj)
		"rob":
			_rob_big_house(obj)

## Idle (dropped) vaults sitting near the house that we're allowed to spend:
## ours or unlabeled.
func _spendable_vaults_near(obj: WorldObject) -> Array:
	var at := Vector2(obj.position.x, obj.position.z)
	var out: Array = []
	for m in GameState.world_objects:
		if not is_instance_valid(m) or m.consumed or not m.is_money():
			continue
		if m.tier != FormDefs.TIER_VAULT or not m.carried_by.is_empty():
			continue
		if not m.owner_name.is_empty() and m.owner_name != creature_name:
			continue
		if at.distance_to(Vector2(m.position.x, m.position.z)) <= HOUSE_VAULT_RADIUS:
			out.append(m)
	return out

## Upgrade: costs two vaults brought to (carried) or dropped near the house.
## The old house vanishes in a puff and the Big House stands in its place.
func _upgrade_house(obj: WorldObject) -> void:
	var ground := _spendable_vaults_near(obj)
	var carried_vaults: Array = []
	for entry in _carried:
		if int(entry.get("tier", 0)) == FormDefs.TIER_VAULT:
			carried_vaults.append(entry)
	if ground.size() + carried_vaults.size() < HOUSE_UPGRADE_COST:
		GameState.show_toast(MemphisLines.need_vaults(HOUSE_UPGRADE_COST))
		GameSfx.play("error")
		return
	# Spend dropped vaults first, then carried ones.
	var need := HOUSE_UPGRADE_COST
	for m in ground:
		if need <= 0:
			break
		var mo: WorldObject = m
		mo.consume()
		if not mo.object_id.is_empty():
			_note_deleted(mo.object_id)
			NetworkService.delete_world_object(mo.object_id)
		need -= 1
	while need > 0 and not carried_vaults.is_empty():
		var entry: Dictionary = carried_vaults.pop_back()
		_carried.erase(entry)
		var mo: WorldObject = entry.get("obj")
		if mo and is_instance_valid(mo) and not mo.object_id.is_empty():
			_note_deleted(mo.object_id)
			NetworkService.delete_world_object(mo.object_id)
		need -= 1
	update_carried_display(carried_tiers())
	# Puff of smoke, then the Big House appears (marker syncs to everyone).
	_puff_at(Vector2(GameConfig.world_to_tile(obj.position)))
	var owner := WorldObject.set_owner_segment(obj.owner_name, "big", "big")
	owner = WorldObject.set_owner_segment(owner, "vaults:", "vaults:0")
	obj.owner_name = owner
	obj.apply_house_state()
	_note_local_authority(obj.object_id)
	NetworkService.update_world_object(obj.object_id, {"owner_name": owner})
	GameState.show_toast(MemphisLines.big_house_upgraded())

## Short synced smoke puff (same transient row the BBQ smoker uses).
func _puff_at(tile: Vector2) -> void:
	var wpos := GameConfig.tile_to_world(tile)
	var wm := GameState.world_map
	var id := ""
	if NetworkService.is_online():
		var created: Dictionary = await NetworkService.create_world_object(
			{"type": "smoke_cloud", "x": tile.x, "y": tile.y, "state": "idle"})
		id = str(created.get("id", ""))
	if wm and is_instance_valid(wm) and wm.has_method("register_smoke_cloud"):
		wm.register_smoke_cloud(id, wpos, 3.0)
	if not id.is_empty():
		await get_tree().create_timer(3.0).timeout
		_note_deleted(id)
		NetworkService.delete_world_object(id)

## Owner-only: vaults dropped near your Big House auto-deposit (one per tick,
## up to 4); a window lights up for each one. Runs on a slow timer.
func _update_big_house_deposit(delta: float) -> void:
	_deposit_check_t -= delta
	if _deposit_check_t > 0.0:
		return
	_deposit_check_t = 1.0
	var obj := _nearest_action_house()
	if obj == null or not obj.is_big or obj.safe_owner != creature_name:
		return
	if obj.stored_vaults >= _house_vault_capacity():
		return # full house: dropped vaults just sit there
	var ground := _spendable_vaults_near(obj)
	if ground.is_empty():
		return
	var m: WorldObject = ground[0]
	m.consume()
	if not m.object_id.is_empty():
		_note_deleted(m.object_id)
		NetworkService.delete_world_object(m.object_id)
	var n := obj.stored_vaults + 1
	obj.owner_name = WorldObject.set_owner_segment(obj.owner_name, "vaults:", "vaults:%d" % n)
	obj.apply_house_state()
	_note_local_authority(obj.object_id)
	NetworkService.update_world_object(obj.object_id, {"owner_name": obj.owner_name})
	GameState.show_toast("Vault deposited (%d/%d)" % [n, BIG_HOUSE_CAPACITY])

## Withdraw one vault — only offered when the current form can haul it.
func _take_house_vault(obj: WorldObject) -> void:
	if obj.stored_vaults <= 0:
		return
	var check: Dictionary = _carry_check(carried_tiers(), FormDefs.TIER_VAULT)
	if not check.ok:
		GameState.show_toast(str(check.reason))
		return
	var n := obj.stored_vaults - 1
	obj.owner_name = WorldObject.set_owner_segment(obj.owner_name, "vaults:", "vaults:%d" % n)
	obj.apply_house_state()
	_note_local_authority(obj.object_id)
	NetworkService.update_world_object(obj.object_id, {"owner_name": obj.owner_name})
	GameState.show_toast("Took a vault out (%d left)" % n)
	_materialize_carried_vault()

## Create a carried vault row + hidden local prop and add it to our load.
func _materialize_carried_vault() -> void:
	var wm := GameState.world_map
	var wp := GameConfig.tile_to_world(grid_pos)
	var id := ""
	if NetworkService.is_online():
		var created: Dictionary = await NetworkService.create_world_object({
			"type": "vault", "x": grid_pos.x, "y": grid_pos.y,
			"state": "carried", "possessed_by": NetworkService.get_user_id(),
			"owner_name": creature_name,
		})
		id = str(created.get("id", ""))
	if wm == null or not is_instance_valid(wm):
		return
	var m: WorldObject = wm.spawn_money_object("vault", wp, creature_name, id)
	if not id.is_empty():
		_note_local_authority(id)
	if m and is_instance_valid(m):
		m.carried_by = NetworkService.get_user_id()
		m.consume()
		_carried.append({"obj": m, "id": m.object_id, "tier": m.tier, "type_key": m.type_key})
	update_carried_display(carried_tiers())

## Rob someone's Big House: one vault gone, four loose stacks scatter outside.
func _rob_big_house(obj: WorldObject) -> void:
	if obj.stored_vaults <= 0 or obj.safe_owner.is_empty() or obj.safe_owner == creature_name:
		return
	var rob := WorldObject.parse_robbed(obj.owner_name)
	if Time.get_unix_time_from_system() - float(int(rob.get("unix", 0))) < ROB_COOLDOWN_SEC:
		GameState.show_toast("This Big House was already robbed today")
		return
	var owner := WorldObject.set_owner_segment(obj.owner_name, "vaults:",
		"vaults:%d" % (obj.stored_vaults - 1))
	owner = WorldObject.set_owner_segment(owner, "robbed:",
		"robbed:%d:%s" % [int(Time.get_unix_time_from_system()), creature_name])
	obj.owner_name = owner
	obj.apply_house_state()
	_note_local_authority(obj.object_id)
	NetworkService.update_world_object(obj.object_id, {"owner_name": owner})
	# The stolen vault bursts into 4 stacks scattered around the outside.
	var htile := Vector2(GameConfig.world_to_tile(obj.position))
	for i in 4:
		var off := Vector2.RIGHT.rotated(TAU * float(i) / 4.0 + randf() * 0.7) \
			* randf_range(1.4, 2.4)
		_spawn_rob_stack(GameState.free_drop_tile(htile + off))
	GameState.show_toast(MemphisLines.robbed_house(obj.safe_owner, false))
	_broadcast_toast_event("%s robbed %s's Big House!" % [creature_name, obj.safe_owner])
	RunManager.request_stunt("house_robbed")

func _spawn_rob_stack(tile: Vector2) -> void:
	var wm := GameState.world_map
	var wp := GameConfig.tile_to_world(tile)
	if not NetworkService.is_online():
		if wm and is_instance_valid(wm):
			wm.spawn_money_object("money_stack", wp, "")
		return
	var created: Dictionary = await NetworkService.create_world_object(
		{"type": "money_stack", "x": tile.x, "y": tile.y, "state": "idle"})
	var id := str(created.get("id", ""))
	if wm and is_instance_valid(wm):
		wm.spawn_money_object("money_stack", wp, "", id)
	if not id.is_empty():
		_note_local_authority(id)

## Manual propane detonation: the blast scatters/demotes nearby money and, per
## the design rule, the tank's pilot goes with it. The worn tank returns to its
## home spot via the normal death release.
func _detonate_propane() -> void:
	# Die FIRST (with the funnier self-detonation message), THEN blast: the death
	# drops any carried money at the spot and the blast then scatters it.
	apply_death(FormDefs.DEATH_SELF_DETONATE, true)
	GameState.explosion_requested.emit(position, EXPLOSION_RADIUS)

# ---------------------------------------------------------------------------
# BBQ Smoker (Slice 3): smoke cover + parked money generation.
# ---------------------------------------------------------------------------

## Drop a synced smoke cloud at our tile. Everyone sees it via a temporary
## world_objects row; we delete the row when the cloud ends (stale rows from a
## deployer who vanished get cleaned up by any client on poll).
func _deploy_smoke_cloud() -> void:
	_smoke_cd = GameConfig.SMOKE_CLOUD_COOLDOWN_SEC
	var tile := grid_pos
	var wpos := GameConfig.tile_to_world(tile)
	GameState.show_toast(MemphisLines.smoke_cloud())
	var wm := GameState.world_map
	var id := ""
	if NetworkService.is_online():
		var created: Dictionary = await NetworkService.create_world_object(
			{"type": "smoke_cloud", "x": tile.x, "y": tile.y, "state": "idle"})
		id = str(created.get("id", ""))
	if wm and is_instance_valid(wm) and wm.has_method("register_smoke_cloud"):
		wm.register_smoke_cloud(id, wpos, GameConfig.SMOKE_CLOUD_DURATION_SEC)
	if not id.is_empty():
		await get_tree().create_timer(GameConfig.SMOKE_CLOUD_DURATION_SEC).timeout
		_note_deleted(id)
		NetworkService.delete_world_object(id)

## The smoker only earns while PARKED NEAR HOUSES — an active, defendable spot
## (BBQ Corner is built for it), not a passive money faucet.
func _update_smoker_economy(delta: float) -> void:
	if form_key != FormDefs.BBQ_SMOKER:
		_smoker_gen_t = 0.0
		_smoker_hint_shown = false
		_smoker_puff_t = 0.0
		_set_smoker_cooking(false)
		return
	if is_moving or is_asleep:
		_smoker_gen_t = 0.0
		_set_smoker_cooking(false)
		return
	if not GameConfig.is_near_building(grid_pos, GameConfig.SMOKER_NEAR_HOUSE_TILES):
		_smoker_gen_t = 0.0
		_set_smoker_cooking(false)
		if not _smoker_hint_shown:
			_smoker_hint_shown = true
			GameState.show_toast(MemphisLines.park_to_cook())
		return
	_set_smoker_cooking(true)
	_smoker_puff_t += delta
	if _smoker_puff_t >= 0.55:
		_smoker_puff_t = 0.0
		_spawn_smoker_puff()
	_smoker_gen_t += delta
	if _smoker_gen_t < RunManager.effective_smoker_interval(self):
		return
	_smoker_gen_t = 0.0
	_generate_money_stack()


func _set_smoker_cooking(cooking: bool) -> void:
	ObjectMesh.set_smoker_cooking(self, cooking)


func _spawn_smoker_puff() -> void:
	var puff := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.08
	sph.height = 0.14
	puff.mesh = sph
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.7, 0.7, 0.72, 0.55)
	puff.material_override = mat
	puff.position = Vector3(0, 1.05, 0.2)
	add_child(puff)
	var tw := puff.create_tween()
	tw.tween_property(puff, "position:y", 2.1, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(puff, "scale", Vector3(1.6, 1.6, 1.6), 0.85)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.85)
	tw.tween_callback(puff.queue_free)

## Spawn a fresh stack on a tile right beside the smoker (synced when online).
func _generate_money_stack() -> void:
	var offs: Array[Vector2] = [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1), Vector2(1, 1), Vector2(-1, 1)]
	var tile: Vector2 = GameState.free_drop_tile(grid_pos + offs[randi() % offs.size()])
	GameState.show_toast(MemphisLines.bbq_sold())
	var new_id := ""
	if NetworkService.is_online():
		var created := await NetworkService.create_world_object(
			{"type": "money_stack", "x": tile.x, "y": tile.y, "state": "idle"})
		new_id = str(created.get("id", ""))
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("spawn_money_object"):
		wm.spawn_money_object("money_stack", GameConfig.tile_to_world(tile), "", new_id)

# ---------------------------------------------------------------------------
# Money: pick up / carry / drop / combine / ownership (Slice 2, player-local).
# ---------------------------------------------------------------------------

## Tell the world map our local change to this object is authoritative for a few
## seconds (ignore stale poll rows while the PATCH is in flight — anti-flicker).
func _note_local_authority(object_id: String) -> void:
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("note_local_authority"):
		wm.note_local_authority(object_id)

func _note_deleted(object_id: String) -> void:
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("note_deleted"):
		wm.note_deleted(object_id)

## Ids of the money objects this player is currently carrying (world-object sync
## uses this as the LOCAL authority so carried props don't flicker on the poll).
func carried_object_ids() -> Array:
	var ids: Array = []
	for entry in _carried:
		var id := str(entry.get("id", ""))
		if not id.is_empty():
			ids.append(id)
	return ids

func carried_tiers() -> Array:
	var tiers: Array = []
	for entry in _carried:
		tiers.append(int(entry.get("tier", 0)))
	return tiers

func is_carrying() -> bool:
	return not _carried.is_empty()


func carried_count() -> int:
	return _carried.size()

## True if there is an eligible money object nearby we're allowed to pick up right
## now (drives the HUD "Pick Up" button visibility). A truck at capacity still
## shows the button next to money — pressing it explains why the bed is full.
func can_pick_up_now() -> bool:
	if _nearest_pickup() != null:
		return true
	return form_key == FormDefs.TRUCK and _nearest_money_any() != null

## HUD Pick Up button label — names what's about to be grabbed ("Pick Up Money Bag").
func pickup_label() -> String:
	var obj := _nearest_pickup()
	if obj == null and form_key == FormDefs.TRUCK:
		obj = _nearest_money_any()
	if obj == null:
		return "Pick Up"
	return "Pick Up %s" % FormDefs.type_display(obj.type_key, obj.tier)

## HUD Drop button label — says "Combine" when the drop is going to merge with a
## same-tier money object (either one on the ground nearby, or a second one we're
## carrying), so the player knows what's about to happen.
func drop_label() -> String:
	var n := _carried.size()
	if n <= 1:
		return "Drop"
	return "Drop %d" % n

func _nearest_pickup() -> WorldObject:
	if not is_player or is_dead or is_spawning:
		return null
	var my := _world_xz()
	var best: WorldObject = null
	var best_d := MONEY_PICKUP_RADIUS * (RunManager.magnet_mult(self) if RunManager.is_available() else 1.0)
	var tiers := carried_tiers()
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed or not obj.is_money():
			continue
		if obj.has_method("is_pickup_blocked") and obj.is_pickup_blocked(my, MONEY_PICKUP_RADIUS):
			continue
		if not _carry_check(tiers, obj.tier, obj.type_key).ok:
			continue
		var d := my.distance_to(Vector2(obj.position.x, obj.position.z))
		if d <= best_d:
			best_d = d
			best = obj
	return best

## Nearest money object of ANY tier within reach (used to explain why a pickup was
## refused, e.g. "Alien can't carry a vault").
func _nearest_money_any() -> WorldObject:
	var my := _world_xz()
	var best: WorldObject = null
	var best_d := MONEY_PICKUP_RADIUS
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed or not obj.is_money():
			continue
		var d := my.distance_to(Vector2(obj.position.x, obj.position.z))
		if d <= best_d:
			best_d = d
			best = obj
	return best

## HUD "Pick Up" button: grab the nearest eligible money object.
func _update_auto_pickup() -> void:
	if not is_player or is_dead or is_spawning or is_asleep:
		return
	if _pickup_grace_left > 0.0:
		return
	# Keep drop-cooldown leave-radius flags in sync even when we do not pick up.
	var my := _world_xz()
	for obj in GameState.world_objects:
		if is_instance_valid(obj) and obj.has_method("is_pickup_blocked"):
			obj.is_pickup_blocked(my, MONEY_PICKUP_RADIUS)
	if _nearest_pickup() != null:
		pick_up_nearest(true)


func bag_status() -> Dictionary:
	var cash_n := 0
	var heavy_n := 0
	for t in carried_tiers():
		if int(t) == FormDefs.TIER_VAULT:
			heavy_n += 1
		elif int(t) >= FormDefs.TIER_STACK:
			cash_n += 1
	var cash_cap := RunManager.cash_carry_cap(self) if RunManager.is_available() else 3
	var vault_cap := RunManager.vault_carry_cap(self, form_key) if RunManager.is_available() else 0
	var using_heavy := heavy_n > 0
	var cap := vault_cap if using_heavy else cash_cap
	var have := heavy_n if using_heavy else cash_n
	return {
		"have": have, "cap": cap, "heavy": using_heavy,
		"full": cap > 0 and have >= cap,
		"label": ("Vaults %d/%d" % [have, cap]) if using_heavy else ("Bag %d/%d" % [have, cap]),
	}


func pick_up_nearest(silent: bool = false) -> void:
	if not is_player or is_dead or is_spawning or is_asleep:
		return
	var obj := _nearest_pickup()
	if obj == null:
		if silent:
			return
		var near := _nearest_money_any()
		if near and is_instance_valid(near):
			GameState.show_toast(_carry_fail_toast(near))
			GameSfx.play("error")
		else:
			GameState.show_toast("No money in reach")
		return
	# Slice 7: grabbing another player's labeled bag/vault re-brands it to the
	# taker on the spot — and everyone hears about it.
	var prev_owner := obj.owner_name
	var switched := obj.tier >= FormDefs.TIER_BAG and not prev_owner.is_empty() \
		and prev_owner != creature_name and not creature_name.is_empty()
	if switched:
		obj.set_money_owner(creature_name)
	var golden := false
	if RunManager.is_available() and RunManager.has_buff("golden_touch", self) and randf() < RunDefs.GOLDEN_CHANCE:
		golden = true
	_carried.append({"obj": obj, "id": obj.object_id, "tier": obj.tier, "type_key": obj.type_key, "golden": golden})
	obj.carried_by = NetworkService.get_user_id()
	obj.consume() # hidden as a ground prop; now drawn as attached loot
	if not obj.object_id.is_empty():
		_note_local_authority(obj.object_id)
		NetworkService.carry_world_object(obj.object_id, NetworkService.get_user_id(),
			creature_name if switched else "")
	update_carried_display(carried_tiers())
	GameState.loot_picked_requested.emit(position, str(obj.type_key))
	var value := RunDefs.charge_for_type(obj.type_key, RunManager.stage if RunManager.is_available() else 1)
	if golden:
		value *= 2
	var pop_col := RunDefs.money_tint(RunManager.stage if RunManager.is_available() else 1, golden)
	GameState.money_popup_requested.emit(obj.position if is_instance_valid(obj) else position, "+%s%s" % [RunDefs.format_dollars(value), " GOLD" if golden else ""], pop_col)
	if switched:
		GameState.show_toast(MemphisLines.stole(creature_name, FormDefs.type_display(obj.type_key, obj.tier), prev_owner, false))
		_broadcast_toast_event("%s snatched %s's %s!" % [creature_name, prev_owner, FormDefs.tier_display(obj.tier)])
	elif not silent:
		GameState.show_toast(MemphisLines.picked_up(obj.tier, obj.type_key))
	GameSfx.play("pickup")
	var bag := bag_status()
	if bool(bag.get("full", false)):
		GameState.show_toast("Bag full!")

# ---------------------------------------------------------------------------
# Stealing from carrying players (Slice 7).
# ---------------------------------------------------------------------------

## Nearest remote player in reach hauling something this form can take:
## {"uid", "name", "rows"} or {}.
func _steal_target() -> Dictionary:
	if not is_player or is_dead or is_spawning:
		return {}
	var wm := GameState.world_map
	if wm == null or not is_instance_valid(wm) or not wm.has_method("nearest_carrier"):
		return {}
	return wm.nearest_carrier(_world_xz(), STEAL_RADIUS)

## Highest-tier row of theirs that our form's carry rules allow right now.
func _stealable_row(rows: Array) -> Dictionary:
	var best: Dictionary = {}
	for r in rows:
		var t := int(r.get("tier", 0))
		if not _carry_check(carried_tiers(), t).ok:
			continue
		if best.is_empty() or t > int(best.get("tier", 0)):
			best = r
	return best

func can_steal_now() -> bool:
	var target := _steal_target()
	return not target.is_empty() and not _stealable_row(target.get("rows", [])).is_empty()

func steal_label() -> String:
	var target := _steal_target()
	if target.is_empty():
		return "Steal"
	var row := _stealable_row(target.get("rows", []))
	if row.is_empty():
		return "Steal"
	return "Steal %s" % FormDefs.tier_display(int(row.get("tier", 0)))

## HUD "Steal" button: yank the best carriable money row off the nearest
## carrying player. Ownership switches to us; everyone gets the toast.
func steal_from_nearest() -> void:
	if not is_player or is_dead or is_spawning or is_asleep:
		return
	var target := _steal_target()
	if target.is_empty():
		return
	var row := _stealable_row(target.get("rows", []))
	if row.is_empty():
		GameState.show_toast("Can't carry anything they're holding")
		return
	var id := str(row.get("id", ""))
	var tier := int(row.get("tier", 0))
	var victim := str(target.get("name", "Someone"))
	var wm := GameState.world_map
	var obj: WorldObject = wm.claim_carried_object(id, str(row.get("type", "money_stack")), position)
	obj.carried_by = NetworkService.get_user_id()
	var switched := tier >= FormDefs.TIER_BAG
	if switched:
		obj.set_money_owner(creature_name)
	_carried.append({"obj": obj, "id": id, "tier": tier, "type_key": obj.type_key if obj else _money_type_key(tier)})
	_note_local_authority(id)
	NetworkService.carry_world_object(id, NetworkService.get_user_id(),
		creature_name if switched else "")
	update_carried_display(carried_tiers())
	GameState.show_toast(MemphisLines.stole(creature_name, FormDefs.tier_display(tier), victim, false))
	GameSfx.play("pickup")
	_broadcast_toast_event("%s stole %s's %s!" % [creature_name, victim, FormDefs.tier_display(tier)])

## The world sync detected that another player's carry PATCH took one of OUR
## carried rows (they stole it): let go locally and break the news.
func on_money_stolen(object_id: String, thief_name: String) -> void:
	for i in _carried.size():
		if str(_carried[i].get("id", "")) != object_id:
			continue
		var tier := int(_carried[i].get("tier", 0))
		_carried.remove_at(i)
		update_carried_display(carried_tiers())
		GameState.show_toast(MemphisLines.stole(thief_name, FormDefs.tier_display(tier), creature_name, true))
		return

## HUD "Drop" button: set every carried money object down at our current tile,
## claim ownership if we hauled someone's bag/vault into a claim zone, then try to
## combine matching tiers that land close together.
func drop_all() -> void:
	await _drop_all_impl()

func _drop_all_impl() -> void:
	if _carried.is_empty():
		return
	var base_tile := grid_pos
	var in_claim_zone := GameConfig.is_in_landfill(base_tile)
	var dropped: Array[WorldObject] = []
	var i := 0
	for entry in _carried:
		var obj: WorldObject = entry.get("obj")
		if obj == null or not is_instance_valid(obj):
			i += 1
			continue
		var drop_tile := GameState.free_drop_tile(base_tile + _drop_offset(i))
		i += 1
		var wp := GameConfig.tile_to_world(drop_tile)
		# Claim: hauling a bag/vault you don't own into the landfill steals it.
		var new_owner := ""
		if obj.tier >= FormDefs.TIER_BAG and in_claim_zone and obj.owner_name != creature_name and not creature_name.is_empty():
			new_owner = creature_name
			GameState.show_toast(MemphisLines.claimed_loot(FormDefs.tier_display(obj.tier)))
		obj.carried_by = ""
		if not new_owner.is_empty():
			obj.set_money_owner(new_owner)
		obj.respawn_at(wp)
		obj.spawn_world_pos = wp
		obj.spawn_tile = drop_tile
		if not obj.object_id.is_empty():
			_note_local_authority(obj.object_id)
			# Preserve the existing owner label when we aren't claiming.
			await NetworkService.drop_money_object(obj.object_id, drop_tile.x, drop_tile.y, obj.owner_name)
		if obj.has_method("arm_drop_pickup_block"):
			obj.arm_drop_pickup_block(DROP_PICKUP_COOLDOWN_SEC)
		dropped.append(obj)
	_carried.clear()
	update_carried_display([])
	# Combining was removed — dropped cash and vaults stay as they are.
	var n := dropped.size()
	if n == 1:
		GameState.show_toast("Dropped 1 cash stack")
	elif n > 1:
		GameState.show_toast("Dropped %d cash stacks" % n)

## Small fan-out so multiple dropped items don't stack on the exact same spot.
func _drop_offset(index: int) -> Vector2:
	var ring := [Vector2(0, 0), Vector2(0.7, 0), Vector2(-0.7, 0), Vector2(0, 0.7), Vector2(0, -0.7)]
	return ring[index % ring.size()]

## Place a list of carried entries on the ground around `base_tile` as idle world
## objects (owner labels preserved; no claim, no combine). Shared helper for
## pop-out / form-change overflow drops.
func _drop_carried_entries(entries: Array, base_tile: Vector2) -> void:
	var i := 0
	for entry in entries:
		var obj: WorldObject = entry.get("obj")
		if obj == null or not is_instance_valid(obj):
			i += 1
			continue
		var drop_tile := GameState.free_drop_tile(base_tile + _drop_offset(i))
		i += 1
		var wp := GameConfig.tile_to_world(drop_tile)
		obj.carried_by = ""
		obj.respawn_at(wp)
		obj.spawn_world_pos = wp
		obj.spawn_tile = drop_tile
		if not obj.object_id.is_empty():
			_note_local_authority(obj.object_id)
			NetworkService.drop_money_object(obj.object_id, drop_tile.x, drop_tile.y, obj.owner_name)

## After a form change, re-check every carried item against the new form's carry
## rules (incrementally); anything that no longer fits drops at our feet.
func _revalidate_carried_for_form() -> void:
	if _carried.is_empty():
		return
	var kept: Array[Dictionary] = []
	var kept_tiers: Array = []
	var overflow: Array = []
	for entry in _carried:
		var t := int(entry.get("tier", 0))
		if _carry_check(kept_tiers, t, str(entry.get("type_key", ""))).ok:
			kept.append(entry)
			kept_tiers.append(t)
		else:
			overflow.append(entry)
	if overflow.is_empty():
		return
	_drop_carried_entries(overflow, grid_pos)
	_carried = kept
	update_carried_display(carried_tiers())
	GameState.show_toast("Dropped loot this form can't carry")

## After a drop, repeatedly merge any two same-tier idle money objects that ended
## up close together (Stack+Stack=Bag, Bag+Bag=Vault). Client-local authority.
func _run_combines(_dropped: Array) -> void:
	return
	var guard := 0
	while guard < 12:
		guard += 1
		var pair := _find_combine_pair()
		if pair.is_empty():
			return
		await _combine_pair(pair[0], pair[1])

## Find two combinable idle money objects (same tier < Vault) within range of each
## other. Returns [a, b] or [].
func _find_combine_pair() -> Array:
	var money: Array = []
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed or not obj.is_money():
			continue
		if str(obj.type_key) == RunDefs.TYPE_CARGO_CRATE:
			continue
		if obj.tier < FormDefs.TIER_STACK or obj.tier >= FormDefs.TIER_VAULT:
			continue
		money.append(obj)
	for a in money.size():
		for b in range(a + 1, money.size()):
			var oa: WorldObject = money[a]
			var ob: WorldObject = money[b]
			if oa.tier != ob.tier:
				continue
			if oa.position.distance_to(ob.position) <= MONEY_COMBINE_RADIUS:
				return [oa, ob]
	return []

## Merge two money objects into one of the next tier at their midpoint, stamped
## with this player's ownership. The two sources are removed and the higher-tier
## object is created (synced when online, local otherwise).
func _combine_pair(a: WorldObject, b: WorldObject) -> void:
	if a == null or b == null or not is_instance_valid(a) or not is_instance_valid(b):
		return
	var new_tier: int = a.tier + 1
	var mid_world: Vector3 = (a.position + b.position) * 0.5
	var mid_tile := GameState.free_drop_tile(Vector2(GameConfig.world_to_tile(mid_world)))
	mid_world = GameConfig.tile_to_world(mid_tile)
	var type_key := _money_type_key(new_tier)
	# Combiner always owns the result (design rule). Stolen bags should already
	# carry our name from pickup/steal, but never inherit the victim's label.
	var owner := creature_name
	_remove_money_object(a)
	_remove_money_object(b)
	GameState.money_combined.emit(mid_world)
	GameState.show_toast(MemphisLines.combined(new_tier))
	var new_id := ""
	if NetworkService.is_online():
		var fields := {"type": type_key, "x": mid_tile.x, "y": mid_tile.y, "state": "idle"}
		if new_tier >= FormDefs.TIER_BAG and not owner.is_empty():
			fields["owner_name"] = owner
		var created := await NetworkService.create_world_object(fields)
		new_id = str(created.get("id", ""))
		if not new_id.is_empty() and new_tier >= FormDefs.TIER_BAG and not owner.is_empty():
			var row_owner := str(created.get("owner_name", "")).strip_edges()
			if row_owner != owner:
				await NetworkService.update_world_object(new_id, {"owner_name": owner})
	# Spawn locally right away for snappy feedback (matched by id on the next poll).
	if GameState.world_map and is_instance_valid(GameState.world_map) and GameState.world_map.has_method("spawn_money_object"):
		GameState.world_map.spawn_money_object(type_key, mid_world, owner, new_id)
	if not new_id.is_empty():
		_note_local_authority(new_id)

func _money_type_key(tier: int) -> String:
	match tier:
		FormDefs.TIER_BAG: return "money_bag"
		FormDefs.TIER_VAULT: return "vault"
		_: return "money_stack"

func _money_visual_for_tier(tier: int) -> String:
	match tier:
		FormDefs.TIER_BAG: return "money_bag"
		FormDefs.TIER_VAULT: return "vault"
		_: return "money_stack"

## Remove a money object from the world (delete its shared row + free the node).
func _remove_money_object(obj: WorldObject) -> void:
	if obj == null or not is_instance_valid(obj):
		return
	# Mark consumed immediately so it's excluded from any further combine scan
	# during the async create round-trip (queue_free only frees next idle frame).
	obj.consume()
	if not obj.object_id.is_empty():
		# Tombstone BEFORE the async DELETE: a poll arriving mid-flight must not
		# resurrect the row (that's how one combine yielded two bags).
		_note_deleted(obj.object_id)
		NetworkService.delete_world_object(obj.object_id)
	obj.queue_free()

## Rebuild the stack of loot floating above this creature from a list of tiers.
## Used by the local player (own carry) and by world_map for visible remotes.
func update_carried_display(tiers: Array) -> void:
	if _carried_root and is_instance_valid(_carried_root):
		_carried_root.queue_free()
		_carried_root = null
	if tiers.is_empty():
		return
	_carried_root = Node3D.new()
	_carried_root.name = "CarriedLoot"
	add_child(_carried_root)
	# Vehicles with real cargo space show loot IN place: the truck's open bed
	# (vaults sit inside it, not on the roof) and the bus roof (vaults side by
	# side in a row, never stacked). Everything else floats the loot overhead.
	if form_key == FormDefs.TRUCK:
		# Cancel the creature-root scale (like body_root does for object forms)
		# so the loot lines up with the bed/roof mesh exactly.
		_carried_root.scale = Vector3.ONE * _form_body_scale()
		_layout_carried(tiers, _truck_bed_slots(tiers.size()))
		return
	if form_key == FormDefs.MATA_BUS and tiers.has(FormDefs.TIER_VAULT):
		_carried_root.scale = Vector3.ONE * _form_body_scale()
		_layout_carried(tiers, _bus_roof_slots(tiers.size()))
		return
	# Carried loot renders at full world size (it used to shrink to half size,
	# which made a hauled vault look like pocket change).
	var y := 0.9
	for tier in tiers:
		var node := ObjectMesh.build(_money_visual_for_tier(int(tier)))
		node.position = Vector3(0, y, 0)
		_carried_root.add_child(node)
		y += 0.7

func _layout_carried(tiers: Array, slots: Array) -> void:
	for i in tiers.size():
		var node := ObjectMesh.build(_money_visual_for_tier(int(tiers[i])))
		node.position = slots[i % slots.size()]
		_carried_root.add_child(node)

## Truck bed slots (bed floor y=0.36, interior z -0.85..0.22 — see
## ObjectMesh._build_truck). Two vaults sit nose-to-tail inside the bed.
func _truck_bed_slots(count: int) -> Array:
	if count <= 1:
		return [Vector3(0, 0.39, -0.48)]
	if count == 2:
		return [Vector3(0, 0.39, -0.2), Vector3(0, 0.39, -0.78)]
	# 3-4 smaller items (bags/stacks): two side-by-side rows.
	return [
		Vector3(-0.17, 0.39, -0.16), Vector3(0.17, 0.39, -0.16),
		Vector3(-0.17, 0.39, -0.62), Vector3(0.17, 0.39, -0.62),
	]

## Bus roof: up to 4 vaults in a row along the roof length (never stacked).
func _bus_roof_slots(count: int) -> Array:
	var out: Array = []
	var spacing := 0.56
	var start := -spacing * 0.5 * float(count - 1)
	for i in count:
		out.append(Vector3(0, 0.78, start + spacing * float(i)))
	return out

## Drop every carried money object at the death location as idle world objects
## (ownership preserved — killers/others can then grab it). No combine on death.
func _drop_carried_on_death() -> void:
	if _carried.is_empty():
		update_carried_display([])
		return
	var i := 0
	for entry in _carried:
		var obj: WorldObject = entry.get("obj")
		if obj == null or not is_instance_valid(obj):
			i += 1
			continue
		var drop_tile := GameState.free_drop_tile(grid_pos + _drop_offset(i))
		i += 1
		var wp := GameConfig.tile_to_world(drop_tile)
		obj.carried_by = ""
		obj.respawn_at(wp)
		obj.spawn_world_pos = wp
		obj.spawn_tile = drop_tile
		if not obj.object_id.is_empty():
			_note_local_authority(obj.object_id)
			# Keep the previous owner label — dying doesn't launder stolen money.
			NetworkService.drop_money_object(obj.object_id, drop_tile.x, drop_tile.y, obj.owner_name)
	_carried.clear()
	update_carried_display([])

## Resolve client-local kills against world objects and remote creatures. We
## only ever decide whether OUR OWN player dies (see NETWORKING notes): remote
## players resolve their own deaths on their own client.
func _resolve_contacts() -> void:
	var my := _world_xz()
	var my_r := FormDefs.radius(form_key)
	# ATMs: any moving vehicle ramming one bursts it open (3 money bags).
	if is_moving and FormDefs.is_vehicle(form_key):
		var wm_atm := GameState.world_map
		if wm_atm and is_instance_valid(wm_atm) and wm_atm.has_method("try_strike_atm"):
			if wm_atm.try_strike_atm(my, my_r):
				RunManager.request_stunt("first_atm")
	# World objects (trees, potholes, propane, buildings...).
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed:
			continue
		var d := my.distance_to(Vector2(obj.position.x, obj.position.z))
		if d > my_r + obj.radius:
			continue
		# You never crash into a house you own — the driveway is safe.
		if obj.kind == "building" and not obj.safe_owner.is_empty() \
				and obj.safe_owner == creature_name:
			continue
		var res := FormDefs.resolve_player_death(form_key, obj.kind)
		# Propane / BBQ grills detonate only when rammed by a moving vehicle or
		# bus — not when an alien (or other form) walks into them.
		if res.explode and obj.kind == "propane":
			if not FormDefs.is_vehicle(form_key) or not is_moving:
				continue
		if res.die and FormDefs.is_vehicle(form_key) and not res.explode:
			# Tree / house / car / pothole wrecks: optional, and never on a
			# slow or glancing hit. Objects stay solid either way.
			if not _vehicle_impact_is_lethal(Vector2(obj.position.x, obj.position.z), obj.radius, obj.kind):
				_vehicle_slide_off(Vector2(obj.position.x, obj.position.z), obj.radius)
				return
		if res.die:
			if res.explode:
				GameState.explosion_requested.emit(obj.position, EXPLOSION_RADIUS)
				# The exploded tank/grill reseeds later at a random home-region
				# tile — never right back on the same spot.
				var wm := GameState.world_map
				if wm and is_instance_valid(wm) and wm.has_method("reseed_destroyed_prop"):
					wm.reseed_destroyed_prop(obj)
				else:
					obj.consume()
			apply_death(res.reason, res.explode)
			return
	# Remote creatures (their form is synced; a remote Altima can squish us).
	for id in GameState.creatures:
		var c: Creature = GameState.creatures[id]
		if c == self or not is_instance_valid(c):
			continue
		var d := my.distance_to(Vector2(c.position.x, c.position.z))
		if d > my_r + FormDefs.radius(c.form_key):
			continue
		var other_kind := FormDefs.kind(c.form_key)
		# A stopped vehicle is harmless: walking up to a parked Altima/bus is
		# safe; you only die if it actually runs you over (it's moving).
		if (other_kind == "vehicle" or other_kind == "mata_bus" or other_kind == "truck") \
				and not c.is_moving:
			continue
		# Zoo predators only eat you when they're actually moving.
		if (other_kind == "zoo_tiger" or other_kind == "zoo_bear") and not c.is_moving:
			continue
		_maybe_credit_kill_stunt(c)
		var res := FormDefs.resolve_player_death(form_key, other_kind)
		if res.die:
			if res.explode:
				GameState.explosion_requested.emit(position, EXPLOSION_RADIUS)
			# A remote player did this — credit them in the kill feed.
			apply_death(res.reason, res.explode, c.creature_name)
			return
	# Player wearing a zoo predator form can eat exhibit animals, humans, and
	# other players (victims resolve their own deaths on their client when a
	# moving remote predator contacts them — see resolve_player_death above).
	if FormDefs.is_zoo_animal(form_key) and _predator_is_hunting():
		var zoo := GameState.zoo_animals
		if zoo != null and is_instance_valid(zoo) and zoo.has_method("predator_hit"):
			if zoo.predator_hit(form_key, _world_xz()):
				return
		var hum := GameState.npc_humans
		if hum != null and is_instance_valid(hum) and hum.has_method("predator_hit"):
			if hum.predator_hit(form_key, _world_xz()):
				GameState.show_toast(MemphisLines.ate_human())
				RunManager.request_stunt("zoo_lunch")
				return
	# Moving vehicles and MATA buses squish NPC humans (player victims resolve
	# through the remote-creature loop above).
	if is_moving and FormDefs.is_vehicle(form_key):
		var hum := GameState.npc_humans
		if hum != null and is_instance_valid(hum) and hum.has_method("squish_hit"):
			if hum.squish_hit(form_key, _world_xz()):
				if form_key == FormDefs.MATA_BUS:
					RunManager.request_stunt("bus_squash")
				return

func _predator_is_hunting() -> bool:
	return is_moving

func _nearest_tree_center() -> Vector2:
	var best := Vector2(-1, -1)
	var best_d := 1.65
	for t in MemphisLayout.tree_tiles():
		var center := Vector2(t) + Vector2(0.5, 0.5)
		var d := grid_pos.distance_to(center)
		if d < best_d:
			best_d = d
			best = center
	return best

func _toggle_bear_perch() -> void:
	if _bear_perched:
		_descend_bear_perch()
		return
	var tree := _nearest_tree_center()
	if tree.x < 0:
		GameState.show_toast("No tree close enough to climb")
		return
	_stop_movement()
	_move_target = Vector2(-1, -1)
	_bear_perched = true
	_bear_perch_pos = Vector3(tree.x, 0.88, tree.y)
	position = _bear_perch_pos
	GameState.show_toast("Perched on a tree")

func _descend_bear_perch() -> void:
	if not _bear_perched:
		return
	_bear_perched = false
	grid_pos = Vector2(_bear_perch_pos.x, _bear_perch_pos.z)
	position.y = 0.0
	_bear_perch_pos = Vector3.ZERO

func _vehicle_impact_is_lethal(other_pos: Vector2, other_radius: float, other_kind: String) -> bool:
	if not GameState.car_crashes_enabled:
		return false
	var is_scenery := other_kind == "building" or other_kind == "tree"
	# Autopilot-driven building/tree contact is always a bump — the path may
	# still graze a corner in a tight lot, and dying for that is not fun.
	if is_scenery and _autopilot_active:
		return false
	var spd := _current_speed() if is_moving else 0.0
	var min_speed := MIN_BUILDING_CRASH_SPEED if is_scenery else MIN_CRASH_SPEED
	if spd < min_speed:
		return false
	var my := _world_xz()
	var delta := my - other_pos
	if delta.length_squared() < 0.0001:
		return true
	var normal := delta.normalized()
	# Glancing / side-swipe / house-corner clip: movement is mostly along the
	# obstacle, not into it. Buildings need a clearly committed head-on ram.
	if _move_dir.length_squared() > 0.0001:
		var toward := -normal
		var need := BUILDING_HEAD_ON_DOT if is_scenery else 0.45
		if absf(_move_dir.normalized().dot(toward)) < need:
			return false
	return true


func _vehicle_slide_off(other_pos: Vector2, other_radius: float) -> void:
	var my := _world_xz()
	var my_r := FormDefs.radius(form_key)
	var delta := my - other_pos
	if delta.length_squared() < 0.0001:
		delta = -_move_dir if _move_dir.length_squared() > 0.0001 else Vector2(0, 1)
	var n := delta.normalized()
	var need := my_r + other_radius + 0.12
	var new_world := other_pos + n * need
	grid_pos = Vector2(
		new_world.x / GameConfig.TILE_SIZE - 0.5,
		new_world.y / GameConfig.TILE_SIZE - 0.5)
	var resume_auto := _autopilot_active
	var dest := _move_target
	_stop_movement()
	_update_transform(true, 0.0)
	_sync_player_position(true)
	# Keep Autopilot going: re-route from the slid position to the same goal
	# so a bumped corner does not cancel the haul.
	if resume_auto and dest.x >= 0:
		set_move_target(dest, true)
	else:
		_move_target = Vector2(-1, -1)
		_autopilot_active = false


## Teleport to the nearest roomy off-road tile. Keeps carried cash and most
## forms; pops out of rooted ones (Pyramid, claimed house). Short cooldown.
func request_unstuck() -> void:
	if not is_player or is_dead or is_spawning:
		GameState.show_toast("Can't Unstuck right now.")
		return
	var now := Time.get_ticks_msec()
	if now < _unstuck_ready_msec:
		var left := int(ceili(float(_unstuck_ready_msec - now) / 1000.0))
		GameState.show_toast("Unstuck ready in %ds." % maxi(1, left))
		return
	if _bear_perched:
		_descend_bear_perch()
	# Rooted forms can't be dragged out of their tile — pop back to alien.
	var rooted := form_key == FormDefs.PYRAMID
	if form_key == FormDefs.HOUSE and _active_object and is_instance_valid(_active_object) 			and not _active_object.safe_owner.is_empty():
		rooted = true
	if rooted:
		pop_out()
	var blocked: Dictionary = GameState.blocked_tiles if GameState else {}
	var tile := MemphisLayout.nearest_respawn_tile(grid_pos, blocked)
	admin_teleport_to(tile)
	_protect_left = maxf(_protect_left, 2.0)
	_pickup_grace_left = maxf(_pickup_grace_left, 1.5)
	_unstuck_ready_msec = now + int(UNSTUCK_COOLDOWN_SEC * 1000.0)
	GameState.show_toast("Unstuck — you're clear.")


## Called by the world when an explosion goes off. Applies its lethal radius to
## THIS player only (client-local); aliens and vehicles nearby die.
func apply_explosion(world_pos: Vector3, radius: float) -> void:
	if not is_player or is_dead or is_protected():
		return
	if not FormDefs.explosion_kills(form_key):
		return
	var d := _world_xz().distance_to(Vector2(world_pos.x, world_pos.z))
	if d <= radius:
		apply_death(FormDefs.DEATH_PROPANE, true)

## Death + respawn as alien on a nearby safe, roomy tile. Kills are non-punishing.
## The corpse lingers at the death spot through a short pause + 3-2-1 countdown
## (with the camera zoomed in) so the player actually sees what happened.
## `killer_name` (when known, i.e. a remote player did it) feeds the kill feed.
func apply_death(reason: String, exploded: bool = false, killer_name: String = "") -> void:
	if is_dead:
		return
	if is_player:
		RunManager.record_death()
		if reason == FormDefs.DEATH_SELF_DETONATE:
			RunManager.request_stunt("self_detonate")
	var died_form := form_key
	var died_as_vehicle := FormDefs.is_vehicle(died_form)
	var zoo_exhibit_form := ""
	var zoo_exhibit_enc := Rect2i()
	if FormDefs.is_zoo_animal(died_form):
		zoo_exhibit_form = died_form
		zoo_exhibit_enc = _claimed_zoo_enc
		if zoo_exhibit_enc == Rect2i():
			zoo_exhibit_enc = MemphisLayout.enclosure_for_form(died_form)
	is_dead = true
	_death_tile = grid_pos
	_respawn_at_zoo = FormDefs.is_zoo_animal(died_form)
	_claimed_zoo_form = ""
	_claimed_zoo_enc = Rect2i()
	_bear_perched = false
	# Leave a blood splat for non-explosion deaths (squish, wreck, abduction, etc.).
	if not exploded:
		GameState.blood_splat_requested.emit(position)
	# Drop any carried money at the death location as idle world objects (synced),
	# so killers/other players can grab it — central to the revenge/steal loop.
	_drop_carried_on_death()
	if not reason.is_empty() and is_player:
		GameState.show_toast(MemphisLines.death_for_player(reason))
		GameSfx.play("death")
	GameState.add_admin_log("Player died: %s (form %s)" % [reason, form_key])
	_broadcast_kill_feed(reason, killer_name)

	# If we died while shapeshifted, the worn object returns to its home spot.
	# Shared objects release on the server (visible to everyone); client-local
	# fallback objects use the old delayed local respawn. Exception: a worn
	# propane tank / BBQ grill that EXPLODED is destroyed — it reseeds later at
	# a random home-region tile instead of reappearing here.
	if _active_object and is_instance_valid(_active_object):
		var wm := GameState.world_map
		if exploded and _active_object.kind == "propane" \
				and wm and is_instance_valid(wm) and wm.has_method("reseed_destroyed_prop"):
			wm.reseed_destroyed_prop(_active_object)
		elif not _active_object.object_id.is_empty():
			NetworkService.release_world_object(
				_active_object.object_id, _active_object.spawn_tile.x, _active_object.spawn_tile.y)
			_active_object.respawn_at(_active_object.spawn_world_pos)
		else:
			_schedule_object_respawn(_active_object, _active_object.spawn_world_pos)
	_active_object = null
	if not zoo_exhibit_form.is_empty():
		var zoo := GameState.zoo_animals
		if zoo != null and is_instance_valid(zoo) and zoo.has_method("release_animal"):
			zoo.release_animal(zoo_exhibit_form, zoo_exhibit_enc)
	_shapeshifting = false
	_shapeshift_candidate = null
	_burst_t = 0.0

	# Pop back to alien immediately (wreck/corpse reads as the alien form).
	apply_form(FormDefs.ALIEN)
	_stop_movement()
	_move_target = Vector2(-1, -1)
	if died_as_vehicle and not exploded:
		GameState.vehicle_wreck_requested.emit(position, died_form)
	GameState.death_zoom_requested.emit(position)
	_run_respawn_countdown()

## Fire-and-forget coroutine: hold on the corpse, count down, then respawn.
## Safe-house owners get a destination choice (buttons in the HUD); everyone
## else goes straight back to The Dump.
func _run_respawn_countdown() -> void:
	var mult := RunManager.respawn_timer_mult(self) if RunManager.is_available() else 1.0
	await get_tree().create_timer(RESPAWN_DEATH_PAUSE * mult).timeout
	var ticks := RESPAWN_COUNTDOWN
	if mult < 0.99:
		ticks = maxi(2, int(round(float(RESPAWN_COUNTDOWN) * mult)))
	for i in ticks:
		GameState.show_toast("Respawning in %d…" % (ticks - i))
		await get_tree().create_timer(1.0 * mult).timeout
	_respawn_at_zoo = false
	var blocked: Dictionary = GameState.blocked_tiles if GameState else {}
	var tile := _death_tile
	if tile == Vector2.ZERO:
		tile = grid_pos
	tile = MemphisLayout.nearest_respawn_tile(tile, blocked)
	_respawn_at(tile)

## Called by the HUD respawn-choice buttons ("safe" or "dump").
func choose_respawn(choice: String) -> void:
	_respawn_choice = choice

func _my_safe_house() -> Dictionary:
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("safe_house_for"):
		return wm.safe_house_for(creature_name)
	return {}

## Broadcast this death to everyone's kill feed via a short-lived world_objects
## row (the smoke-cloud trick — no new table, rides the existing poll). Other
## clients toast the message once; we delete the row a few seconds later, and
## any client garbage-collects stale rows whose owner never got to delete them.
func _broadcast_kill_feed(reason: String, killer_name: String) -> void:
	if not is_player or creature_name.is_empty() or not NetworkService.is_online():
		return
	var msg := MemphisLines.death_for_feed(reason, creature_name, killer_name)
	_broadcast_toast_event(msg)

## Toast `msg` on every other player's screen via a short-lived kill_event row
## (author excluded — they get their own local toast). Fire-and-forget.
func _broadcast_toast_event(msg: String) -> void:
	if not NetworkService.is_online() or msg.is_empty():
		return
	var created: Dictionary = await NetworkService.create_world_object({
		"type": "kill_event",
		"x": grid_pos.x, "y": grid_pos.y,
		"state": "possessed",
		"possessed_by": NetworkService.get_user_id(),
		"owner_name": msg,
	})
	var id := str(created.get("id", ""))
	if id.is_empty():
		return
	await get_tree().create_timer(KILL_FEED_TTL_SEC).timeout
	_note_deleted(id)
	NetworkService.delete_world_object(id)

## Relocate to the landfill and play the emerge animation (which also grants a
## brief invulnerability window since interactions skip while spawning).
func _respawn_at_landfill() -> void:
	_respawn_at(GameConfig.landfill_spawn_tile())

func _respawn_at(tile: Vector2) -> void:
	grid_pos = tile
	_stop_movement()
	_move_target = Vector2(-1, -1)
	_update_transform(true, 0.0)
	is_spawning = true
	_spawn_t = 0.0
	_protect_left = RunManager.spawn_protect_sec(self) if RunManager.is_available() else RunDefs.SPAWN_PROTECT_SEC
	_pickup_grace_left = PICKUP_GRACE_SEC
	if spawn_fx:
		spawn_fx.visible = true
	scale = Vector3(0.01, 0.01, 0.01)
	_sync_player_position(true)
	is_dead = false
	if is_player:
		GameSfx.play("spawn")
		_maybe_seed_dump_cash()

func _schedule_object_respawn(obj: WorldObject, pos: Vector3) -> void:
	if obj == null or not is_instance_valid(obj):
		return
	var timer := get_tree().create_timer(OBJECT_RESPAWN_DELAY)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(obj):
			obj.respawn_at(pos))

func _carry_check(carried: Array, new_tier: int, type_key: String = "") -> Dictionary:
	var stage := RunManager.stage if RunManager.is_available() else 1
	return FormDefs.stage_carry_check(
		carried, new_tier,
		RunManager.cash_carry_cap(self) if RunManager.is_available() else 3,
		RunManager.vault_carry_cap(self, form_key) if RunManager.is_available() else 0,
		RunDefs.vaults_unlocked(stage),
		RunDefs.crates_unlocked(stage),
		type_key
	)


func clear_carried_local() -> void:
	_carried.clear()
	update_carried_display([])


func _house_vault_capacity() -> int:
	if RunManager.is_available():
		return RunManager.vault_slot_cap(self)
	return BIG_HOUSE_CAPACITY


func _pending_shapeshift_form() -> String:
	if _nearby_object != null and is_instance_valid(_nearby_object):
		return str(_nearby_object.form_key)
	if not _nearby_zoo_animal.is_empty():
		return str(_nearby_zoo_animal.get("form_key", ""))
	if not _nearby_human.is_empty():
		return FormDefs.HUMAN
	if not _nearby_npc.is_empty():
		var tk := str(_nearby_npc.get("type_key", "bus" if _nearby_npc.get("is_bus", false) else "altima"))
		match tk:
			"bus":
				return FormDefs.MATA_BUS
			"charger":
				return FormDefs.CHARGER
			"truck":
				return FormDefs.TRUCK
			"karen":
				return FormDefs.KAREN
			_:
				return FormDefs.ALTIMA
	return ""


func pop_if_form_locked() -> void:
	if not is_player or is_dead or is_alien_form():
		return
	if RunManager.is_form_unlocked(form_key):
		return
	if has_method("pop_out"):
		pop_out()
	GameState.show_toast(MemphisLines.new_run())


var _auto_deposit_armed := true
var _deposit_busy := false


func _update_auto_deposit() -> void:
	if _deposit_busy or not can_deposit_now():
		if not can_deposit_now():
			_auto_deposit_armed = true
		return
	# Auto-deposit once when you actually step onto the glowing pad.
	if not _standing_on_deposit_pad():
		return
	if not _auto_deposit_armed:
		return
	_auto_deposit_armed = false
	deposit_carried()


func _standing_on_deposit_pad() -> bool:
	return MemphisLayout.is_on_deposit_rim(grid_pos + Vector2(0.5, 0.5), 1.15)


func go_to_deposit_pad() -> void:
	if not is_player or is_dead:
		return
	var tile := MemphisLayout.nearest_deposit_tile(grid_pos + Vector2(0.5, 0.5))
	set_move_target(GameState.free_drop_tile(tile) if GameState.has_method("free_drop_tile") else tile, true)


func pyramid_haul_tiles() -> int:
	if _deposit_charge() <= 0:
		return -1
	var rim := MemphisLayout.nearest_rim_point(grid_pos + Vector2(0.5, 0.5))
	return int(round((grid_pos + Vector2(0.5, 0.5)).distance_to(rim)))


func can_deposit_now() -> bool:
	if not is_player or is_dead or is_spawning:
		return false
	if not RunManager.is_available() or RunManager.is_blastoff():
		return false
	if _deposit_charge() <= 0:
		return false
	var reach := RunManager.deposit_reach_tiles(self) if RunManager.is_available() else RunDefs.DEPOSIT_REACH_TILES
	var pos := grid_pos + Vector2(0.5, 0.5)
	if MemphisLayout.is_on_deposit_rim(pos, maxf(1.15, reach * 0.45)):
		return true
	return pos.distance_to(MemphisLayout.nearest_rim_point(pos)) <= reach


func deposit_label() -> String:
	var n := _deposit_charge()
	if n <= 0:
		return "Deposit"
	var shown := int(round(float(n) * float(RunManager.deposit_multiplier()) * RunManager.deposit_bonus_mult(self)))
	return "Deposit (%s)" % RunDefs.format_dollars(shown)


func deposit_carried() -> void:
	if _deposit_busy:
		return
	if not can_deposit_now():
		return
	_deposit_busy = true
	var amount := _deposit_charge()
	if amount <= 0:
		_deposit_busy = false
		return
	var snapshot: Array = []
	var ids: Array = []
	var deposited_vault := false
	for entry in _carried.duplicate():
		var tk := _carried_type_key(entry)
		var stage := RunManager.stage if RunManager.is_available() else 1
		if RunDefs.charge_for_type(tk, stage) <= 0:
			continue
		if tk == "vault":
			deposited_vault = true
		snapshot.append({"type_key": tk, "tier": int(entry.get("tier", 0))})
		var id := str(entry.get("id", ""))
		var mo: WorldObject = entry.get("obj")
		_carried.erase(entry)
		if mo and is_instance_valid(mo):
			mo.consume()
		if not id.is_empty():
			ids.append(id)
			_note_deleted(id)
			NetworkService.delete_world_object(id)
	update_carried_display(carried_tiers())
	var res: Dictionary = await RunManager.request_deposit(amount, ids)
	if bool(res.get("ok", false)):
		var applied := int(res.get("applied", amount))
		GameState.show_toast("Deposited %s" % RunDefs.format_dollars(applied))
		GameState.deposit_burst_requested.emit(position, applied)
		GameState.money_popup_requested.emit(position, "-%s" % RunDefs.format_dollars(applied), Color(1.0, 0.85, 0.3))
		if RunManager.has_method("note_hot_streak"):
			RunManager.note_hot_streak()
		if deposited_vault:
			RunManager.request_stunt("vault_heist")
		_auto_deposit_armed = false
		_deposit_busy = false
		return
	for item in snapshot:
		var tile := GameState.free_drop_tile(grid_pos)
		var type_key := str(item.get("type_key", "money_stack"))
		var new_id := ""
		if NetworkService.is_online():
			var created := await NetworkService.create_world_object({
				"type": type_key, "x": tile.x, "y": tile.y, "state": "idle",
				"owner_name": creature_name,
			})
			new_id = str(created.get("id", ""))
		var wm := GameState.world_map
		if wm and is_instance_valid(wm) and wm.has_method("spawn_money_object"):
			wm.spawn_money_object(type_key, GameConfig.tile_to_world(tile), creature_name, new_id)
	GameState.show_toast("Deposit failed — loot dropped beside you.")
	_deposit_busy = false


func _deposit_charge() -> int:
	var total := 0
	var stage := RunManager.stage if RunManager.is_available() else 1
	for entry in _carried:
		var v := RunDefs.charge_for_type(_carried_type_key(entry), stage)
		if bool(entry.get("golden", false)):
			v *= 2
		total += v
	if total > 0 and RunManager.is_available():
		total = int(round(float(total) * RunManager.deposit_bonus_mult(self)))
	return total


func _carried_type_key(entry: Dictionary) -> String:
	var tk := str(entry.get("type_key", ""))
	if not tk.is_empty():
		return tk
	var mo: WorldObject = entry.get("obj")
	if mo and is_instance_valid(mo):
		return str(mo.type_key)
	return _money_type_key(int(entry.get("tier", 0)))


func can_overdrive_now() -> bool:
	return is_player and not is_dead and form_key == FormDefs.PYRAMID and RunManager.can_start_overdrive()


func start_overdrive() -> void:
	if not can_overdrive_now():
		return
	var res: Dictionary = await RunManager.request_overdrive()
	if bool(res.get("ok", false)):
		GameState.show_toast(MemphisLines.overdrive())
	else:
		GameState.show_toast("Overdrive isn't ready.")


func personal_upgrade_actions() -> Array:
	# Safe-house upgrades were removed; stage-up buffs replaced them.
	return []


func smoker_upgrade_action() -> Dictionary:
	# Smoker tiers are no longer purchased with vaults; use the Pitmaster buff.
	return {}


func do_run_upgrade(_kind: String) -> void:
	# House / smoker vault-spend upgrades are retired.
	return


func _claimed_house() -> WorldObject:
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed:
			continue
		if str(obj.form_key) == FormDefs.HOUSE and obj.safe_owner == creature_name:
			return obj
	return null


func _count_spendable_vaults_at(at: Vector2) -> int:
	var n := 0
	for m in GameState.world_objects:
		if not is_instance_valid(m) or m.consumed or not m.is_money():
			continue
		if m.tier != FormDefs.TIER_VAULT or not m.carried_by.is_empty():
			continue
		if not m.owner_name.is_empty() and m.owner_name != creature_name:
			continue
		if at.distance_to(Vector2(m.position.x, m.position.z)) <= HOUSE_VAULT_RADIUS:
			n += 1
	for entry in _carried:
		if int(entry.get("tier", 0)) == FormDefs.TIER_VAULT:
			n += 1
	return n


func _consume_vaults_at(at: Vector2, need: int) -> void:
	for m in GameState.world_objects:
		if need <= 0:
			break
		if not is_instance_valid(m) or m.consumed or not m.is_money():
			continue
		if m.tier != FormDefs.TIER_VAULT or not m.carried_by.is_empty():
			continue
		if not m.owner_name.is_empty() and m.owner_name != creature_name:
			continue
		if at.distance_to(Vector2(m.position.x, m.position.z)) > HOUSE_VAULT_RADIUS:
			continue
		m.consume()
		if not m.object_id.is_empty():
			_note_deleted(m.object_id)
			NetworkService.delete_world_object(m.object_id)
		need -= 1
	var carried_vaults: Array = []
	for entry in _carried:
		if int(entry.get("tier", 0)) == FormDefs.TIER_VAULT:
			carried_vaults.append(entry)
	while need > 0 and not carried_vaults.is_empty():
		var entry: Dictionary = carried_vaults.pop_back()
		_carried.erase(entry)
		var mo: WorldObject = entry.get("obj")
		if mo and is_instance_valid(mo) and not mo.object_id.is_empty():
			_note_deleted(mo.object_id)
			NetworkService.delete_world_object(mo.object_id)
		need -= 1
	update_carried_display(carried_tiers())


func _anyone_in_abduction_range(tile: Vector2) -> bool:
	var wpos := GameConfig.tile_to_world(tile)
	var reach := 6.0 * GameConfig.TILE_SIZE
	var origin := Vector2(wpos.x, wpos.z)
	for id in GameState.creatures:
		var c: Creature = GameState.creatures[id]
		if c == self or not is_instance_valid(c) or c.is_dead:
			continue
		if c.form_key == FormDefs.PYRAMID:
			continue
		if Vector2(c.position.x, c.position.z).distance_to(origin) <= reach:
			return true
	var traffic := GameState.npc_traffic
	if traffic != null and is_instance_valid(traffic) and "_vehicles" in traffic:
		for v in traffic._vehicles:
			if typeof(v) != TYPE_DICTIONARY:
				continue
			if traffic.has_method("vehicle_world_pos"):
				var vp: Vector3 = traffic.vehicle_world_pos(v)
				if Vector2(vp.x, vp.z).distance_to(origin) <= reach:
					return true
	var hum := GameState.npc_humans
	if hum != null and is_instance_valid(hum) and "_humans" in hum:
		for h in hum._humans:
			if typeof(h) != TYPE_DICTIONARY:
				continue
			var node: Node3D = h.get("node")
			if node != null and is_instance_valid(node) and Vector2(node.position.x, node.position.z).distance_to(origin) <= reach:
				return true
	return false


func _maybe_credit_kill_stunt(other: Creature) -> void:
	if not is_player or other == null or not is_instance_valid(other):
		return
	var their := FormDefs.resolve_player_death(other.form_key, FormDefs.kind(form_key))
	if not bool(their.get("die", false)):
		return
	match str(their.get("reason", "")):
		FormDefs.DEATH_BUS:
			if form_key == FormDefs.MATA_BUS and is_moving:
				RunManager.request_stunt("bus_squash")
		FormDefs.DEATH_POTHOLE:
			if form_key == FormDefs.POTHOLE:
				RunManager.request_stunt("pothole_win")
		FormDefs.DEATH_TIGER, FormDefs.DEATH_BEAR, FormDefs.DEATH_HUMAN_EATEN:
			if FormDefs.is_zoo_animal(form_key) and is_moving:
				RunManager.request_stunt("zoo_lunch")



func _maybe_seed_dump_cash() -> void:
	if not is_player or not GameConfig.is_in_landfill(grid_pos):
		return
	var wm := GameState.world_map
	if wm and is_instance_valid(wm) and wm.has_method("ensure_dump_starter_cash"):
		wm.ensure_dump_starter_cash()


func _carry_fail_toast(obj: WorldObject) -> String:
	var check := _carry_check(carried_tiers(), obj.tier)
	var reason := str(check.get("reason", "Can't carry that"))
	if obj.tier == FormDefs.TIER_VAULT and form_key != FormDefs.TRUCK and form_key != FormDefs.MATA_BUS:
		return "Vault too heavy — Become a Truck or MATA Bus"
	if not reason.is_empty():
		var extra := _carry_more_hint()
		if not extra.is_empty():
			return "%s. %s" % [reason, extra]
		return reason
	return "Can't carry that"


func _carry_more_hint() -> String:
	match form_key:
		FormDefs.ALIEN:
			return "A Cart, Altima, or Truck can haul more"
		FormDefs.SHOPPING_CART:
			return "A Truck hauls more stacks, and a Bus hauls vaults"
		FormDefs.ALTIMA, FormDefs.CHARGER, FormDefs.BBQ_SMOKER:
			return "A Truck or Cart can haul more stacks"
		FormDefs.KAREN:
			return "A Karen hauls an extra stack, and vaults from Stage 4"
		FormDefs.TRUCK:
			return "A MATA Bus can roof-rack up to 4 vaults"
		_:
			return ""


## Contextual proximity hint for the HUD (vault weight, ATM cooldown, locks, etc.).
func context_hint() -> String:
	if not is_player or is_dead or is_spawning:
		return ""
	var my := _world_xz()
	# Vault too heavy / carry cap on nearest loot.
	var near_loot := _nearest_money_any()
	if near_loot and is_instance_valid(near_loot):
		var check := _carry_check(carried_tiers(), near_loot.tier)
		if not bool(check.get("ok", false)):
			if near_loot.tier == FormDefs.TIER_VAULT and form_key != FormDefs.TRUCK and form_key != FormDefs.MATA_BUS:
				return "Too heavy — need a Truck or Bus"
			var reason := str(check.get("reason", ""))
			var extra := _carry_more_hint()
			if not extra.is_empty():
				return ("%s. %s" % [reason, extra]) if not reason.is_empty() else extra
			if not reason.is_empty():
				return reason
	# Cooling ATM.
	var atm := _nearest_atm(2.4)
	if atm and atm.is_atm_cooling():
		var left := atm.atm_cooldown_left()
		var m := int(left / 60)
		var s := int(left % 60)
		if m > 0:
			return "ATM cooling down (%dm %ds)" % [m, s]
		return "ATM cooling down (%ds)" % s
	# Locked form you're standing next to.
	var pending := ""
	if _nearby_object and is_instance_valid(_nearby_object):
		pending = str(_nearby_object.form_key)
	elif not _nearby_zoo_animal.is_empty():
		pending = str(_nearby_zoo_animal.get("form_key", ""))
	if not pending.is_empty() and not RunManager.is_form_unlocked(pending):
		var need := RunDefs.form_unlock_stage(pending)
		return "Unlocks at Stage %d" % need
	# Own claimed house, not yet Big, missing vaults.
	var house := _nearest_action_house()
	if house and house.safe_owner == creature_name and not house.is_big:
		var have := 0
		for tier in carried_tiers():
			if int(tier) == FormDefs.TIER_VAULT:
				have += 1
		have = maxi(have, _spendable_vaults_near(house).size())
		if have < HOUSE_UPGRADE_COST:
			return "Big House needs %d Vaults" % HOUSE_UPGRADE_COST
	# Smoker parked away from houses.
	if form_key == FormDefs.BBQ_SMOKER and not is_moving:
		if not GameConfig.is_near_building(grid_pos, GameConfig.SMOKER_NEAR_HOUSE_TILES):
			return "Park near a house to cook cash"
	return ""


func _nearest_atm(radius_tiles: float) -> WorldObject:
	var best: WorldObject = null
	var best_d := radius_tiles * GameConfig.TILE_SIZE
	var my := _world_xz()
	for obj in GameState.world_objects:
		if not is_instance_valid(obj) or obj.consumed:
			continue
		if str(obj.type_key) != "atm":
			continue
		var d := my.distance_to(Vector2(obj.position.x, obj.position.z))
		if d <= best_d:
			best_d = d
			best = obj
	return best


func _exit_tree() -> void:
	if is_player and not creature_id.is_empty():
		NetworkService.save_creature_position(creature_id, grid_pos.x, grid_pos.y, true)
	if GameState.creatures.has(creature_id):
		GameState.unregister_creature(creature_id)
