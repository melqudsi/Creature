extends Node3D
## Glowing walkable drop-off plaza south of the Pyramid, plus a charge-scaled
## beacon beam on the Pyramid itself.

var _ring: MeshInstance3D
var _halo: MeshInstance3D
var _beam: MeshInstance3D
var _label: Label3D
var _arrow: MeshInstance3D
var _beacon: MeshInstance3D
var _beacon_light: OmniLight3D
var _pulse := 0.0
var _pyramid_origin := Vector3.ZERO
var _shockwaves: Array[MeshInstance3D] = []
var _hold: Node3D
var _apex_y := 2.35


func _ready() -> void:
	# Sit at the Pyramid itself — the gold bottom rim on all four sides is the pad.
	_pyramid_origin = GameConfig.tile_to_world(Vector2(MemphisLayout.PYRAMID_TILE))
	position = _pyramid_origin
	position.y = 0.0
	_build_pad()
	_build_beacon()
	RunManager.run_updated.connect(_on_run_updated)
	RunManager.charge_changed.connect(_on_charge_changed)
	if RunManager.has_signal("run_reset"):
		RunManager.run_reset.connect(_on_run_reset)
	_apply_charge(RunManager.charge if RunManager.is_available() else 0)
	GameState.deposit_burst_requested.connect(_on_deposit_burst)


func _process(delta: float) -> void:
	_pulse += delta * 2.2
	var s := 1.0 + 0.12 * sin(_pulse)
	if _halo:
		_halo.scale = Vector3(s, 1.0, s)
		var mat := _halo.material_override as StandardMaterial3D
		if mat:
			var a := 0.28 + 0.18 * (0.5 + 0.5 * sin(_pulse))
			mat.albedo_color.a = a
	if _arrow:
		_arrow.position.y = 1.15 + 0.18 * sin(_pulse * 1.4)
	if _label:
		_label.position.y = 1.9 + 0.08 * sin(_pulse * 1.1)
	if _beacon:
		var energy := _beacon_energy()
		var widen := _beacon_width()
		var tall := _beacon_height()
		var wobble := 1.0 + 0.12 * sin(_pulse * 0.7)
		_beacon.scale = Vector3(widen * wobble, tall, widen * wobble)
		# Keep the shaft planted on the Pyramid apex as height changes.
		_beacon.position.y = _apex_y + 5.0 * tall
		var bmat := _beacon.material_override as StandardMaterial3D
		if bmat:
			var col := _beacon_color()
			var compat := RenderingServer.get_current_rendering_method() == "gl_compatibility"
			bmat.albedo_color = Color(col.r, col.g, col.b, 0.16 + 0.4 * energy)
			bmat.emission = col
			# Compatibility washes out if emission is cranked like Forward+.
			bmat.emission_energy_multiplier = (0.45 + 1.35 * energy) if compat else (0.7 + 3.0 * energy)
	if _beacon_light:
		var compat_l := RenderingServer.get_current_rendering_method() == "gl_compatibility"
		var e := _beacon_energy()
		_beacon_light.light_color = _beacon_color()
		_beacon_light.light_energy = (0.28 + 1.6 * e) if compat_l else (0.5 + 4.0 * e)
		_beacon_light.omni_range = 10.0 + 8.0 * e
	_pulse_stage_rings()
	_pulse_shockwaves()


func _build_pad() -> void:
	# Glowing gold rim around the Pyramid plinth (all four sides). The solid
	# 5.7-wide gold trim already lives on the pyramid mesh; this overlay pulses
	# so the drop-off band is obvious from any approach.
	var half := MemphisLayout.PYRAMID_RIM_HALF
	var thickness := 0.22
	var len := half * 2.0 + 0.08
	var gold := Color(0.95, 0.78, 0.22, 0.92)
	for i in 4:
		var bar := MeshInstance3D.new()
		var box := BoxMesh.new()
		if i < 2:
			box.size = Vector3(len, 0.07, thickness)
		else:
			box.size = Vector3(thickness, 0.07, len)
		bar.mesh = box
		bar.material_override = _unshaded(gold)
		var along := half + 0.02
		match i:
			0:
				bar.position = Vector3(0, 0.20, along)
			1:
				bar.position = Vector3(0, 0.20, -along)
			2:
				bar.position = Vector3(along, 0.20, 0)
			3:
				bar.position = Vector3(-along, 0.20, 0)
		add_child(bar)
	# Soft pulsing halo just outside the rim.
	_halo = MeshInstance3D.new()
	var halo := TorusMesh.new()
	halo.inner_radius = half - 0.05
	halo.outer_radius = half + 0.28
	_halo.mesh = halo
	_halo.material_override = _unshaded(Color(1.0, 0.85, 0.3, 0.4))
	_halo.position = Vector3(0, 0.18, 0)
	_halo.scale = Vector3(1, 0.08, 1)
	add_child(_halo)
	_ring = _halo
	# Soft column over the apex so the drop-off still reads from a distance.
	_beam = MeshInstance3D.new()
	var col := CylinderMesh.new()
	col.top_radius = 0.18
	col.bottom_radius = 0.55
	col.height = 3.2
	_beam.mesh = col
	var bmat := _unshaded(Color(1.0, 0.85, 0.35, 0.22))
	bmat.emission_enabled = true
	bmat.emission = Color(1.0, 0.82, 0.3)
	bmat.emission_energy_multiplier = 1.4
	_beam.material_override = bmat
	_beam.position = Vector3(0, 1.65, 0)
	add_child(_beam)
	_label = Label3D.new()
	# Dec 5: no standing caption — the glowing rim reads on its own. The label
	# only appears for BLASTOFF.
	_label.text = ""
	_label.visible = false
	_label.font_size = 68
	_label.modulate = Color(0.85, 0.98, 1.0)
	_label.outline_modulate = Color(0.02, 0.04, 0.08, 1.0)
	_label.outline_size = 16
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.position = Vector3(0, 1.9, 0)
	add_child(_label)
	_arrow = MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(0.45, 0.35, 0.12)
	_arrow.mesh = prism
	_arrow.material_override = _unshaded(Color(1.0, 0.9, 0.25, 0.95))
	_arrow.rotation_degrees = Vector3(0, 0, 180)
	_arrow.position = Vector3(0, 1.15, 0)
	add_child(_arrow)


func _build_beacon() -> void:
	# Parented in world space at the Pyramid apex (we are at the pad).
	var hold := Node3D.new()
	hold.name = "PyramidBeacon"
	# Offset from pad back to the pyramid apex.
	var delta := _pyramid_origin - position
	hold.position = Vector3(delta.x, 0, delta.z)
	add_child(hold)
	_beacon = MeshInstance3D.new()
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.12
	shaft.bottom_radius = 0.55
	shaft.height = 10.0
	_beacon.mesh = shaft
	var mat := _unshaded(Color(0.55, 0.95, 1.0, 0.2))
	mat.emission_enabled = true
	mat.emission = Color(0.45, 0.9, 1.0)
	mat.emission_energy_multiplier = 0.8
	_beacon.material_override = mat
	_beacon.position = Vector3(0, 7.2, 0) # apex is ~2.35, beam rises from there
	hold.add_child(_beacon)
	_beacon_light = OmniLight3D.new()
	_beacon_light.light_color = Color(0.7, 0.95, 1.0)
	_beacon_light.light_energy = 0.6
	_beacon_light.omni_range = 14.0
	_beacon_light.position = Vector3(0, 3.2, 0)
	_beacon_light.shadow_enabled = false
	hold.add_child(_beacon_light)
	_hold = hold
	_build_stage_rings(hold)
	_build_shockwaves(hold)


func _on_run_updated(_row: Dictionary) -> void:
	_apply_charge(RunManager.charge)


func _on_charge_changed(charge: int, _prev: int) -> void:
	_apply_charge(charge)


func _on_run_reset(_row: Dictionary) -> void:
	_pulse = 0.0
	for ring in _shockwaves:
		if ring:
			ring.visible = false
			ring.scale = Vector3.ONE
	_apply_charge(RunManager.charge)


func _apply_charge(_charge: int = 0) -> void:
	if _label == null:
		return
	# Must always assign the text: after Start New Run, charge is 0 and
	# is_blastoff() is false, so a "elif charge > 0" guard used to leave
	# the leftover "BLASTOFF" label up until the game was restarted.
	if RunManager.is_blastoff():
		_label.text = "BLASTOFF"
		_label.visible = true
	else:
		_label.text = ""
		_label.visible = false


var _stage_rings: Array[MeshInstance3D] = []


func _build_stage_rings(hold: Node3D) -> void:
	_stage_rings.clear()
	for i in 3:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.55 + float(i) * 0.28
		torus.outer_radius = 0.72 + float(i) * 0.28
		ring.mesh = torus
		ring.material_override = _unshaded(Color(0.55, 0.95, 1.0, 0.0))
		ring.position = Vector3(0, 3.1 + float(i) * 1.4, 0)
		ring.visible = false
		hold.add_child(ring)
		_stage_rings.append(ring)


func _pulse_stage_rings() -> void:
	var st := 1
	if RunManager.is_available():
		st = 6 if RunManager.is_blastoff() else RunManager.stage
	var energy := _beacon_energy()
	var col := _beacon_color()
	var compat := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	for i in _stage_rings.size():
		var ring := _stage_rings[i]
		# Rings come online from Stage 2 and thicken through Blastoff.
		var show := st >= (2 + i) or st >= 6
		ring.visible = show
		if not show:
			continue
		var mat := ring.material_override as StandardMaterial3D
		if mat:
			var a := 0.16 + 0.20 * energy + 0.08 * sin(_pulse * (1.1 + float(i) * 0.3))
			mat.albedo_color = Color(col.r, col.g, col.b, a)
			mat.emission = col
			mat.emission_energy_multiplier = (0.4 + 0.9 * energy) if compat else (0.6 + 1.8 * energy)
		var spin := 0.4 + float(i) * 0.15
		if st >= 5:
			spin *= 2.2
		ring.rotation.y = _pulse * spin


func _build_shockwaves(hold: Node3D) -> void:
	_shockwaves.clear()
	for i in 3:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 1.1
		torus.outer_radius = 1.35
		ring.mesh = torus
		var mat := _unshaded(Color(1.0, 0.85, 0.35, 0.0))
		ring.material_override = mat
		ring.position = Vector3(0, 0.08, 0)
		ring.scale = Vector3(0.6, 0.15, 0.6)
		ring.visible = false
		hold.add_child(ring)
		_shockwaves.append(ring)


func _pulse_shockwaves() -> void:
	var hype := RunManager.is_available() and (RunManager.stage >= 5 or RunManager.is_blastoff() or RunManager.is_overdrive_active())
	for i in _shockwaves.size():
		var ring := _shockwaves[i]
		ring.visible = hype
		if not hype:
			continue
		var phase := fmod(_pulse * 0.55 + float(i) * 0.33, 1.0)
		var rad := 0.7 + 2.8 * phase
		ring.scale = Vector3(rad, 0.12, rad)
		var mat := ring.material_override as StandardMaterial3D
		if mat:
			var a := (1.0 - phase) * (0.28 if RunManager.is_blastoff() else 0.18)
			var col := _beacon_color()
			mat.albedo_color = Color(col.r, col.g, col.b, a)
			mat.emission = col
			var compat_s := RenderingServer.get_current_rendering_method() == "gl_compatibility"
			mat.emission_energy_multiplier = (0.25 + 0.4 * (1.0 - phase)) if compat_s else (0.4 + 0.8 * (1.0 - phase))


func _beacon_color() -> Color:
	if not RunManager.is_available():
		return Color(0.95, 0.78, 0.4)
	if RunManager.is_blastoff():
		return Color(1.0, 0.95, 0.7)
	match RunManager.stage:
		1:
			return Color(0.95, 0.78, 0.38) # faint warm pulse
		2:
			return Color(1.0, 0.62, 0.22) # amber
		3:
			return Color(0.45, 0.92, 1.0) # cyan/gold mix (beam gold-tinted in energy)
		4:
			return Color(0.72, 0.45, 1.0) # electric violet, gold rings share energy
		_:
			return Color(1.0, 0.88, 0.45) # stage 5 / overdrive gold


func _beacon_width() -> float:
	if RunManager.is_blastoff():
		return 1.7
	if not RunManager.is_available():
		return 0.7
	return 0.62 + 0.20 * float(RunManager.stage)


func _beacon_height() -> float:
	if RunManager.is_blastoff():
		return 2.15
	if not RunManager.is_available():
		return 0.7
	match RunManager.stage:
		1:
			return 0.62
		2:
			return 0.85
		3:
			return 1.12
		4:
			return 1.42
		_:
			return 1.75


func _beacon_energy() -> float:
	if not RunManager.is_available():
		return 0.12
	if RunManager.is_blastoff():
		return 1.0
	var st := float(maxi(RunManager.stage, 1))
	var cap := float(RunDefs.CHARGE_CAP)
	var frac := clampf(float(RunManager.charge) / cap, 0.0, 1.0)
	return clampf(0.10 + 0.12 * st + 0.22 * frac, 0.12, 0.95)


func _on_deposit_burst(world_pos: Vector3, amount: int) -> void:
	var fx := Node3D.new()
	fx.position = Vector3(0, 0.4, 0)
	# If the burst is at the pad (usual), use local origin; else world-space sibling.
	# Burst at the actual deposit point (any side of the gold rim).
	fx.position = to_local(Vector3(world_pos.x, 0.4, world_pos.z))
	add_child(fx)
	var pop := Label3D.new()
	pop.text = "+%d  CHARGE!" % amount
	pop.font_size = 72
	pop.modulate = Color(1.0, 0.95, 0.35)
	pop.outline_size = 10
	pop.outline_modulate = Color(0.1, 0.05, 0)
	pop.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	pop.no_depth_test = true
	pop.position = Vector3(0, 1.2, 0)
	fx.add_child(pop)
	# Cheap spark burst (a handful of unshaded spheres).
	for i in 10:
		var spark := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.07
		sph.height = 0.14
		spark.mesh = sph
		spark.material_override = _unshaded(Color(1.0, 0.85, 0.3, 1.0))
		spark.position = Vector3(0, 0.6, 0)
		fx.add_child(spark)
		var dir := Vector3(randf_range(-1.2, 1.2), randf_range(0.8, 2.2), randf_range(-1.2, 1.2))
		var tws := spark.create_tween()
		tws.tween_property(spark, "position", spark.position + dir, 0.55) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tws.parallel().tween_property(spark, "scale", Vector3.ZERO, 0.55)
	var tw := fx.create_tween()
	tw.tween_property(pop, "position:y", 3.2, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(pop, "modulate:a", 0.0, 0.9)
	GameSfx.play("deposit")
	tw.tween_callback(fx.queue_free)


func _play_chime() -> void:
	GameSfx.play("deposit")


func _unshaded(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(color.r, color.g, color.b)
	mat.emission_energy_multiplier = 1.2
	return mat
