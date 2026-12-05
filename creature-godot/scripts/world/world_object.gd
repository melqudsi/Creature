class_name WorldObject
extends Node3D

var kind := "prop"
var form_key := ""
var visual := "trash"
var radius := 0.4
var display_name := "Object"
var consumed := false
var spawn_world_pos := Vector3.ZERO

var object_id := ""
var type_key := ""
var spawn_tile := Vector2.ZERO

## Money (Slice 2): tier 1/2/3, owner label, carrier user id when state=carried.
var tier := 0
var owner_name := ""
var carried_by := ""
## Safe house (Slice 7): player name parsed from an owner_name "safe:<NAME>"
## segment. A claimed safe house is rooted and only its owner may wear it.
var safe_owner := ""
## Big House (Slice 10): "big" flag, "vaults:N" stored count, and
## "robbed:<unix>:<NAME>" cooldown segments (all inside owner_name).
var is_big := false
var stored_vaults := 0
var robbed_unix := 0
var robbed_by := ""
var _house_state_seen := false

var _tint := Color(0.6, 0.6, 0.6)
var _owner_label: Label3D
## After a manual Drop, auto-pickup ignores this object until the time
## elapses AND the player has stepped outside pickup range.
var pickup_blocked_until_msec := 0
var pickup_needs_leave := false

func configure(cfg: Dictionary) -> void:
	kind = cfg.get("kind", "prop")
	form_key = cfg.get("form_key", "")
	visual = cfg.get("visual", "trash")
	radius = cfg.get("radius", 0.4)
	display_name = cfg.get("display_name", "Object")
	tier = int(cfg.get("tier", 0))
	_tint = cfg.get("tint", _tint)

func apply_row(row: Dictionary) -> void:
	if row.has("owner_name"):
		var v: Variant = row.get("owner_name")
		# JSON null must clear the label; str(null) would be "<null>".
		if kind == "building":
			# Keep the raw string (home:x,y|safe:NAME) so claim/unclaim patches
			# can preserve the home segment; the label shows only the safe owner.
			owner_name = str(v).strip_edges() if typeof(v) == TYPE_STRING else ""
			set_safe_owner(parse_safe_owner(owner_name))
			apply_house_state()
		else:
			set_money_owner(v if typeof(v) == TYPE_STRING else "")
	carried_by = str(row.get("possessed_by", "")) if str(row.get("state", "")) == "carried" else ""
	if type_key == "atm":
		_apply_atm_screen()
	if kind == "building":
		_set_claim_accent(not safe_owner.is_empty())

## owner_name for houses is "home:x,y", "safe:NAME", or "home:x,y|safe:NAME".
static func parse_safe_owner(owner_string: String) -> String:
	for seg in owner_string.split("|"):
		if seg.begins_with("safe:"):
			return seg.substr(5)
	return ""

static func parse_home_part(owner_string: String) -> String:
	for seg in owner_string.split("|"):
		if seg.begins_with("home:"):
			return seg
	return ""

# ---------------------------------------------------------------------------
# Big House segments. owner_name examples:
#   "home:12,40|safe:MOE|big|vaults:2"
#   "home:12,40|big|vaults:0|robbed:1720000000:JUNE"   (unclaimed Big House)
# ---------------------------------------------------------------------------

static func parse_big_house(owner_string: String) -> bool:
	for seg in owner_string.split("|"):
		if seg == "big":
			return true
	return false

static func parse_stored_vaults(owner_string: String) -> int:
	for seg in owner_string.split("|"):
		if seg.begins_with("vaults:"):
			return clampi(int(seg.substr(7)), 0, 6)
	return 0

## {"unix": int, "by": String} from a "robbed:<unix>:<NAME>" segment.
static func parse_robbed(owner_string: String) -> Dictionary:
	for seg in owner_string.split("|"):
		if seg.begins_with("robbed:"):
			var bits := seg.split(":")
			return {
				"unix": int(bits[1]) if bits.size() > 1 else 0,
				"by": str(bits[2]) if bits.size() > 2 else "",
			}
	return {"unix": 0, "by": ""}

## Replace (or remove, when `segment` is empty) the part starting with
## `prefix`, preserving every other segment. Used to build owner_name PATCHes.
static func set_owner_segment(owner_string: String, prefix: String, segment: String) -> String:
	var parts: Array[String] = []
	for seg in owner_string.split("|"):
		if seg.is_empty() or seg.begins_with(prefix):
			continue
		parts.append(seg)
	if not segment.is_empty():
		parts.append(segment)
	return "|".join(parts)

## Re-parse the Big House segments after owner_name changed. Swaps the visual
## when a house upgrades, refreshes window glow, and toasts the owner when a
## robbery lands while they're watching. Public: local actors (upgrade/deposit/
## rob) call it right after patching owner_name for instant feedback.
func apply_house_state() -> void:
	var was_big := is_big
	var prev_robbed := robbed_unix
	var seen := _house_state_seen
	_house_state_seen = true
	is_big = parse_big_house(owner_name)
	stored_vaults = parse_stored_vaults(owner_name)
	var rob := parse_robbed(owner_name)
	robbed_unix = int(rob.get("unix", 0))
	robbed_by = str(rob.get("by", ""))
	if is_big != was_big:
		visual = "big_house" if is_big else "building"
		_build_visual()
	if is_big:
		_apply_window_glow()
	_set_claim_accent(not safe_owner.is_empty())
	if seen and robbed_unix > prev_robbed and not robbed_by.is_empty():
		var pc: Node = GameState.player_creature
		var me: String = pc.creature_name if pc != null and is_instance_valid(pc) else ""
		if not me.is_empty() and safe_owner == me and robbed_by != me:
			GameState.show_toast(MemphisLines.robbed_house(robbed_by, true))

## Light up one window (plus its golden beam) per stored vault so everyone can
## see how loaded the house is.
func _apply_window_glow() -> void:
	for ch in get_children():
		if not ch.has_meta("bh_windows"):
			continue
		var windows: Array = ch.get_meta("bh_windows")
		for i in windows.size():
			var w: Node = windows[i]
			if w == null or not is_instance_valid(w):
				continue
			var lit: bool = i < stored_vaults
			var pane := w.get_node_or_null("Pane") as MeshInstance3D
			if pane:
				pane.material_override = ObjectMesh.big_house_window_material(lit)
			var beam := w.get_node_or_null("Beam") as Node3D
			if beam:
				beam.visible = lit

func set_safe_owner(name: String) -> void:
	safe_owner = name.strip_edges()
	_refresh_owner_label()
	_set_claim_accent(not safe_owner.is_empty())

func _ready() -> void:
	_build_visual()
	GameState.register_world_object(self)
	GameState.refresh_object_nav(self)

func _exit_tree() -> void:
	GameState.clear_object_nav(self)
	GameState.unregister_world_object(self)

func _build_visual() -> void:
	for ch in get_children():
		ch.queue_free()
	# The label was among the freed children (queue_free is deferred, so the
	# reference still looks valid) — drop it so the refresh builds a new one.
	_owner_label = null
	var seed := int(floor(spawn_tile.x)) * 73856093 + int(floor(spawn_tile.y)) * 19349663
	if is_money() and RunManager.is_available():
		_tint = RunDefs.vault_tint(RunManager.stage) if type_key == "vault" else RunDefs.money_tint(RunManager.stage)
	add_child(ObjectMesh.build(visual, _tint, seed))
	_refresh_owner_label()
	if type_key == "atm":
		_apply_atm_screen()

func set_spawn_position(pos: Vector3) -> void:
	position = pos
	spawn_world_pos = pos
	var tile := Vector2(GameConfig.world_to_tile(pos))
	var changed := spawn_tile != tile
	spawn_tile = tile
	if is_inside_tree():
		GameState.refresh_object_nav(self)
	# Rebuild after the tile is known so suburban house styles (seeded from
	# the tile) are not all stuck on the default ranch (seed 0).
	if changed and is_inside_tree() and not visual.is_empty():
		_build_visual()

func is_shapeshiftable() -> bool:
	return not form_key.is_empty() and tier == 0

## Ground-idle money/crates: not hidden and not currently carried.
## WorldObject has no `state` field — the shared row's state is mirrored here
## via `consumed` + `carried_by` (see apply_row / Creature.pick_up_nearest).
func is_idle_on_ground() -> bool:
	return not consumed and carried_by.is_empty()


func is_money() -> bool:
	return tier > 0

func set_money_owner(name: String) -> void:
	owner_name = name.strip_edges()
	_refresh_owner_label()

func _is_system_owner_tag(name: String) -> bool:
	var n := name.strip_edges()
	if n.is_empty():
		return true
	# System tags (never show as a player name on a 3D label).
	for prefix in ["cargo:", "reseed:", "safe:", "home:", "vaults:", "robbed:"]:
		if n.begins_with(prefix) or n.contains("|" + prefix) or n.contains(prefix):
			# cargo:/reseed: are always system. safe:/home: etc. appear in house
			# owner strings and are parsed separately.
			if prefix in ["cargo:", "reseed:"]:
				return true
	if n == "big":
		return true
	return false


func _player_owner_display(name: String) -> String:
	# Never leak pipe-delimited metadata into a label.
	if _is_system_owner_tag(name):
		return ""
	if "|" in name or ":" in name:
		return ""
	return name.strip_edges()


func _refresh_owner_label() -> void:
	var is_safe_house := not safe_owner.is_empty()
	var is_crate := type_key == "cargo_crate" or type_key == RunDefs.TYPE_CARGO_CRATE
	var player_owner := _player_owner_display(owner_name)
	var is_owned_money := (not is_crate) and tier >= FormDefs.TIER_BAG and not player_owner.is_empty()
	if not is_safe_house and not is_owned_money and not is_crate:
		if _owner_label and is_instance_valid(_owner_label):
			_owner_label.visible = false
		_set_claim_accent(false)
		return
	if _owner_label == null or not is_instance_valid(_owner_label):
		_owner_label = Label3D.new()
		_owner_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_owner_label.no_depth_test = true
		_owner_label.font_size = 36
		_owner_label.outline_size = 12
		_owner_label.outline_modulate = Color(0.03, 0.03, 0.05, 0.95)
		_owner_label.position = Vector3(0, 0.95, 0)
		_owner_label.modulate = Color(0.95, 0.98, 1.0)
		add_child(_owner_label)
	if is_crate:
		_owner_label.text = "Cargo Crate (+5)"
		_owner_label.position = Vector3(0, 0.95, 0)
		_owner_label.modulate = Color(1.0, 0.86, 0.4)
		_owner_label.visible = not consumed
		return
	if is_safe_house:
		_owner_label.text = "%s's Big House" % safe_owner if is_big else "%s's Safe House" % safe_owner
		_owner_label.position = Vector3(0, 2.6 if is_big else 1.9, 0)
		_owner_label.modulate = Color(0.7, 1.0, 0.82)
		_set_claim_accent(true)
	else:
		var thing := "Money Bag" if tier == FormDefs.TIER_BAG else "Vault"
		_owner_label.text = "%s's %s" % [player_owner, thing]
		_owner_label.modulate = Color(0.95, 0.98, 1.0)
		_set_claim_accent(false)
	_owner_label.visible = not consumed


func _set_claim_accent(on: bool) -> void:
	var lamp := find_child("ClaimLamp", true, false)
	if lamp:
		lamp.visible = on


func is_atm_cooling() -> bool:
	return atm_cooldown_left() > 0


func atm_cooldown_left() -> int:
	if not owner_name.begins_with("reseed:"):
		return 0
	var rest := owner_name.substr(7)
	var due := int(rest.get_slice(":", 0)) if rest.contains(":") else int(rest)
	return maxi(0, due - int(Time.get_unix_time_from_system()))


func _apply_atm_screen() -> void:
	var screen := find_child("AtmScreen", true, false) as MeshInstance3D
	if screen == null:
		return
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.25
	if is_atm_cooling() or consumed:
		mat.albedo_color = Color(0.55, 0.35, 0.08)
		mat.emission_enabled = true
		mat.emission = Color(0.7, 0.4, 0.08)
		mat.emission_energy_multiplier = 0.35
	else:
		mat.albedo_color = Color(0.15, 0.9, 0.45)
		mat.emission_enabled = true
		mat.emission = Color(0.15, 1.0, 0.45)
		mat.emission_energy_multiplier = 1.4
	screen.material_override = mat


func apply_stage_tint(stage: int = 1, golden: bool = false) -> void:
	if not is_money():
		return
	_tint = RunDefs.vault_tint(stage, golden) if type_key == "vault" else RunDefs.money_tint(stage, golden)
	_build_visual()


func consume() -> void:
	consumed = true
	visible = false
	if _owner_label and is_instance_valid(_owner_label):
		_owner_label.visible = false
	GameState.clear_object_nav(self)

func respawn_at(pos: Vector3) -> void:
	position = pos
	consumed = false
	visible = true
	carried_by = ""
	_refresh_owner_label()
	GameState.refresh_object_nav(self)

func arm_drop_pickup_block(sec: float = 2.75) -> void:
	pickup_blocked_until_msec = Time.get_ticks_msec() + int(sec * 1000.0)
	pickup_needs_leave = true

func is_pickup_blocked(player_xz: Vector2, pickup_radius: float) -> bool:
	var d := player_xz.distance_to(Vector2(position.x, position.z))
	if pickup_needs_leave and d > pickup_radius + 0.2:
		pickup_needs_leave = false
	if Time.get_ticks_msec() < pickup_blocked_until_msec:
		return true
	return pickup_needs_leave

# ---------------------------------------------------------------------------
# Occlusion fade: when this object sits between the camera and the player, the
# world fades it to ~30% alpha so the player stays visible behind buildings.
# ---------------------------------------------------------------------------

var _occlusion_faded := false

## Approximate visual height, used to test whether the camera->player sight
## line actually passes through this object (tall towers occlude from far away,
## small props never do).
func occlusion_height() -> float:
	match visual:
		"tower":
			return 3.6
		"pyramid":
			return 4.5
		"building":
			return 1.4
		"big_house":
			return 2.3
		"tree", "magnolia":
			return 2.0
		_:
			return 0.9

func set_occlusion_faded(faded: bool) -> void:
	if faded == _occlusion_faded:
		return
	_occlusion_faded = faded
	_apply_fade(self, faded)

func _apply_fade(node: Node, faded: bool) -> void:
	for ch in node.get_children():
		if ch.has_meta("no_fade"):
			# Window panes / light beams manage their own materials (glow +
			# transparency); stomping them here would break the effect.
			continue
		if ch is MeshInstance3D:
			var mi := ch as MeshInstance3D
			var mat := mi.material_override as StandardMaterial3D
			if mat and faded and not mi.has_meta("own_fade_mat"):
				# Scenery meshes share cached materials: fading the shared one
				# turned every tree on the map see-through (Dec 5). Give this
				# mesh its own copy the first time it fades.
				mat = mat.duplicate() as StandardMaterial3D
				mi.material_override = mat
				mi.set_meta("own_fade_mat", true)
			if mat:
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if faded else BaseMaterial3D.TRANSPARENCY_DISABLED
				mat.albedo_color.a = 0.3 if faded else 1.0
			# Drop the shadow too, or the see-through spot stays dark.
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if faded \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_apply_fade(ch, faded)
