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


func _ready() -> void:
	var pad := Vector2(MemphisLayout.DEPOSIT_PAD_TILE)
	position = GameConfig.tile_to_world(pad)
	position.y = 0.0
	_pyramid_origin = GameConfig.tile_to_world(Vector2(MemphisLayout.PYRAMID_TILE))
	_build_pad()
	_build_beacon()
	RunManager.run_updated.connect(_on_run_updated)
	RunManager.charge_changed.connect(_on_charge_changed)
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
		_beacon.scale = Vector3(1.0 + 0.15 * sin(_pulse * 0.7), 1.0, 1.0 + 0.15 * sin(_pulse * 0.7))
		var bmat := _beacon.material_override as StandardMaterial3D
		if bmat:
			bmat.albedo_color.a = 0.18 + 0.35 * energy
			bmat.emission_energy_multiplier = 0.6 + 2.4 * energy
	if _beacon_light:
		_beacon_light.light_energy = 0.4 + 3.6 * _beacon_energy()


func _build_pad() -> void:
	# Solid gold disc the player can stand on (walkable — we do not block this tile).
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.15
	cyl.bottom_radius = 1.15
	cyl.height = 0.05
	disc.mesh = cyl
	disc.material_override = _unshaded(Color(0.95, 0.78, 0.22, 0.92))
	disc.position = Vector3(0, 0.03, 0)
	add_child(disc)
	_ring = disc
	# Outer pulsing halo.
	_halo = MeshInstance3D.new()
	var halo := TorusMesh.new()
	halo.inner_radius = 1.15
	halo.outer_radius = 1.45
	_halo.mesh = halo
	_halo.material_override = _unshaded(Color(0.35, 0.95, 1.0, 0.4))
	_halo.position = Vector3(0, 0.05, 0)
	_halo.scale = Vector3(1, 0.08, 1)
	add_child(_halo)
	# Soft column over the pad so it reads from a distance.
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
	# Floating prompt.
	_label = Label3D.new()
	_label.text = "DEPOSIT CASH"
	_label.font_size = 64
	_label.modulate = Color(1.0, 0.92, 0.35)
	_label.outline_modulate = Color(0.15, 0.08, 0.0)
	_label.outline_size = 8
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.position = Vector3(0, 1.9, 0)
	add_child(_label)
	# Down-pointing chevron.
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


func _on_run_updated(_row: Dictionary) -> void:
	_apply_charge(RunManager.charge)


func _on_charge_changed(charge: int, _prev: int) -> void:
	_apply_charge(charge)


func _apply_charge(charge: int) -> void:
	if _label == null:
		return
	if RunManager.is_blastoff():
		_label.text = "BLASTOFF"
	elif charge > 0:
		_label.text = "DEPOSIT CASH"
	_beacon_energy()


func _beacon_energy() -> float:
	if not RunManager.is_available():
		return 0.12
	if RunManager.is_blastoff():
		return 1.0
	return clampf(float(RunManager.charge) / float(RunDefs.CHARGE_CAP), 0.08, 1.0)


func _on_deposit_burst(world_pos: Vector3, amount: int) -> void:
	var fx := Node3D.new()
	fx.position = Vector3(0, 0.4, 0)
	# If the burst is at the pad (usual), use local origin; else world-space sibling.
	var here := GameConfig.tile_to_world(Vector2(MemphisLayout.DEPOSIT_PAD_TILE))
	if Vector2(world_pos.x, world_pos.z).distance_to(Vector2(here.x, here.z)) > 3.0:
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
	_play_chime()
	tw.tween_callback(fx.queue_free)


func _play_chime() -> void:
	var player := AudioStreamPlayer.new()
	player.volume_db = -4.0
	add_child(player)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	wav.stereo = false
	var data := PackedByteArray()
	data.resize(22050 * 2) # ~0.5s mono 16-bit
	var n := int(data.size() / 2)
	for i in n:
		var t := float(i) / 22050.0
		var freq := 880.0 if t < 0.12 else 1320.0
		var env := 1.0
		if t < 0.02:
			env = t / 0.02
		elif t > 0.12 and t < 0.14:
			env = (0.14 - t) / 0.02
		elif t >= 0.14:
			env = maxf(0.0, 1.0 - (t - 0.14) / 0.28)
		var s := int(clampf(sin(t * TAU * freq) * env * 0.35, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, s)
	wav.data = data
	player.stream = wav
	player.finished.connect(player.queue_free)
	player.play()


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
