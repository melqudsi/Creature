extends Node3D

var world_map: Node3D
var rts_camera: Camera3D
var canvas_layer: CanvasLayer
var hud: Control
var pain_test: Node

const ONBOARDING_SCENE := preload("res://scenes/ui/creature_create.tscn")
## Auto-logout after this many seconds without player input (40 minutes).
const IDLE_LOGOUT_SEC := 2400.0

var _onboarding: Control
var _world_started := false
var _idle_sec := 0.0
var _world_env: WorldEnvironment
var _sky_mat: ProceduralSkyMaterial
var _base_horizon := Color(0.78, 0.84, 0.90)
var _base_fog := Color(0.72, 0.80, 0.88)
var _compat_lighting := false

func _ready() -> void:
	GameState.last_player_input_ms = Time.get_ticks_msec()
	_resolve_scene_nodes()
	_setup_environment()
	await NetworkService.boot()
	_resolve_scene_nodes()
	if GameState.player_data.is_empty():
		_show_onboarding()
		return
	_begin_world()

func _process(delta: float) -> void:
	if not _world_started or (_onboarding and is_instance_valid(_onboarding)):
		return
	_idle_sec += delta
	if _idle_sec >= IDLE_LOGOUT_SEC:
		_logout_to_onboarding("Logged out after 40 minutes idle")
		return
	# Any recent input resets the idle clock.
	var since_ms := Time.get_ticks_msec() - GameState.last_player_input_ms
	if since_ms < 2000:
		_idle_sec = 0.0

func _setup_environment() -> void:
	var world_env := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env == null:
		world_env = WorldEnvironment.new()
		world_env.name = "WorldEnvironment"
		add_child(world_env)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.22, 0.42, 0.72)
	sky_mat.sky_horizon_color = Color(0.78, 0.84, 0.90)
	sky_mat.ground_horizon_color = Color(0.62, 0.66, 0.62)
	sky_mat.ground_bottom_color = Color(0.18, 0.20, 0.16)
	sky_mat.sun_angle_max = 22.0
	sky_mat.sun_curve = 0.08
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_intensity = 0.35
	env.glow_bloom = 0.08
	env.fog_enabled = true
	env.fog_light_color = Color(0.72, 0.80, 0.88)
	env.fog_aerial_perspective = 0.4
	# gl_compatibility (mobile WebGL2 / --rendering-method gl_compatibility)
	# stacks ProceduralSky ambient + sun energy + filmic exposure + glow much
	# hotter than desktop Forward+. Recalibrate so the two look matched.
	var compat := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	if compat:
		env.ambient_light_energy = 0.32
		env.ambient_light_sky_contribution = 0.40
		env.tonemap_exposure = 0.78
		env.background_energy_multiplier = 0.75
		env.glow_enabled = false
		env.fog_density = 0.0012
		sky_mat.sky_energy_multiplier = 0.85
	else:
		env.ambient_light_energy = 0.62
		env.tonemap_exposure = 1.08
		env.glow_enabled = true
		env.fog_density = 0.0018
	world_env.environment = env
	_world_env = world_env
	_sky_mat = sky_mat
	_compat_lighting = compat
	_base_horizon = sky_mat.sky_horizon_color
	_base_fog = env.fog_light_color
	var sun := get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if sun:
		sun.light_color = Color(1.0, 0.95, 0.88)
		sun.light_energy = 0.82 if compat else 1.45
		sun.shadow_enabled = true
		sun.directional_shadow_max_distance = 80.0
	print("[env] renderer=%s compat_lighting=%s sun=%.2f exposure=%.2f ambient=%.2f" % [
		RenderingServer.get_current_rendering_method(),
		str(compat),
		sun.light_energy if sun else -1.0,
		env.tonemap_exposure,
		env.ambient_light_energy,
	])
	if RunManager and not RunManager.stage_changed.is_connected(_on_stage_atmosphere):
		RunManager.stage_changed.connect(_on_stage_atmosphere)
	if RunManager and RunManager.has_signal("run_reset") and not RunManager.run_reset.is_connected(_on_run_atmosphere_reset):
		RunManager.run_reset.connect(_on_run_atmosphere_reset)
	_apply_stage_atmosphere(RunManager.stage if RunManager.is_available() else 1, RunManager.is_blastoff() if RunManager.has_method("is_blastoff") else false)



func _on_stage_atmosphere(stage: int, _previous: int) -> void:
	_apply_stage_atmosphere(stage, RunManager.is_blastoff())


func _on_run_atmosphere_reset(_row: Dictionary) -> void:
	_apply_stage_atmosphere(1, false)


func _apply_stage_atmosphere(stage: int, blastoff: bool = false) -> void:
	# Color-only accents — never bump energy/exposure (that washes out WebGL2).
	if _world_env == null or _world_env.environment == null:
		return
	var env := _world_env.environment
	var horizon := _base_horizon
	var fog := _base_fog
	if blastoff:
		horizon = Color(0.90, 0.82, 0.70)
		fog = Color(0.82, 0.78, 0.68)
	else:
		match clampi(stage, 1, 8):
			1:
				horizon = _base_horizon
				fog = _base_fog
			2:
				horizon = Color(0.84, 0.80, 0.78)
				fog = Color(0.78, 0.74, 0.70)
			3:
				horizon = Color(0.72, 0.84, 0.90)
				fog = Color(0.70, 0.82, 0.88)
			4:
				horizon = Color(0.78, 0.74, 0.90)
				fog = Color(0.72, 0.70, 0.84)
			5:
				horizon = Color(0.55, 0.82, 0.90)
				fog = Color(0.50, 0.78, 0.86)
			6:
				horizon = Color(0.62, 0.70, 0.92)
				fog = Color(0.58, 0.66, 0.88)
			7:
				horizon = Color(0.78, 0.62, 0.92)
				fog = Color(0.70, 0.58, 0.86)
			8:
				horizon = Color(0.90, 0.82, 0.68)
				fog = Color(0.82, 0.76, 0.64)
	if _sky_mat:
		_sky_mat.sky_horizon_color = horizon
	env.fog_light_color = fog
	var wm := world_map
	if wm == null:
		wm = get_node_or_null("WorldMap")
	if wm and is_instance_valid(wm) and wm.has_method("apply_stage_fx"):
		wm.apply_stage_fx(stage, blastoff)
	if GameState.has_signal("money_popup_requested") and not GameState.money_popup_requested.is_connected(_on_money_popup):
		GameState.money_popup_requested.connect(_on_money_popup)


func _on_money_popup(world_pos: Vector3, text: String, color: Color) -> void:
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	if cam == null:
		return
	var lab := Label.new()
	lab.text = text
	lab.modulate = color
	lab.add_theme_font_size_override("font_size", 18)
	lab.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.07, 0.95))
	lab.add_theme_constant_override("outline_size", 5)
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var layer := canvas_layer if canvas_layer else (get_node_or_null("CanvasLayer") as CanvasLayer)
	if layer:
		layer.add_child(lab)
	else:
		add_child(lab)
	var sp := cam.unproject_position(world_pos + Vector3(0, 1.1, 0))
	lab.position = sp + Vector2(-40, -20)
	var tw := create_tween()
	tw.tween_property(lab, "position", lab.position + Vector2(0, -46), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lab, "modulate:a", 0.0, 0.7)
	tw.tween_callback(lab.queue_free)


func _resolve_scene_nodes() -> void:
	# Resolve relative to this Main node (the script owner). get_tree().current_scene
	# can be null/incorrect at startup or right after scene changes, which previously
	# left hud unresolved and the HUD hidden after onboarding.
	var root: Node = self
	world_map = root.get_node_or_null("WorldMap") as Node3D
	rts_camera = root.get_node_or_null("RTSCamera") as Camera3D
	canvas_layer = root.get_node_or_null("CanvasLayer") as CanvasLayer
	hud = root.get_node_or_null("CanvasLayer/SC2Hud") as Control
	pain_test = root.get_node_or_null("PainTest")

func _show_onboarding() -> void:
	if hud:
		hud.visible = false
	_onboarding = ONBOARDING_SCENE.instantiate() as Control
	if canvas_layer:
		canvas_layer.add_child(_onboarding)
	else:
		add_child(_onboarding)
	if _onboarding.has_signal("profile_ready"):
		_onboarding.profile_ready.connect(_on_profile_ready)

func _on_profile_ready() -> void:
	_dismiss_onboarding()
	_begin_world()

func _dismiss_onboarding() -> void:
	if _onboarding and is_instance_valid(_onboarding):
		# Hide immediately (the overlay has an opaque BG) then free at frame end.
		_onboarding.visible = false
		_onboarding.queue_free()
	_onboarding = null

# NOTE: This method must NOT be named `_enter_world` — that name collides with
# Godot's Node3D engine virtual, which the engine auto-invokes when this node
# enters the 3D world (before boot/onboarding). That premature call previously
# spawned a default (gray) creature and left the HUD hidden after onboarding.
func _begin_world() -> void:
	if _world_started:
		return
	_resolve_scene_nodes()
	_dismiss_onboarding()
	# Reveal the HUD before the world-setup guard so it is never left hidden.
	if hud:
		hud.visible = true
	if not world_map or not rts_camera:
		push_error("Main scene missing WorldMap or RTSCamera; cannot enter world.")
		return
	_world_started = true
	if world_map.has_method("spawn_player"):
		world_map.spawn_player()
	if NetworkService.is_online():
		NetworkService.start_creature_poll(world_map)
	var player: Creature = null
	if world_map.has_method("get_player_creature"):
		player = world_map.get_player_creature()
	if rts_camera.has_method("bind_world_map"):
		rts_camera.bind_world_map(world_map)
	if player:
		rts_camera.set_follow(player)
	if hud and hud.has_method("bind_pain_test"):
		hud.bind_pain_test(pain_test)
	if hud and hud.has_method("bind_main"):
		hud.bind_main(self)

func logout_to_onboarding(reason: String = "") -> void:
	_logout_to_onboarding(reason)

func _logout_to_onboarding(reason: String = "") -> void:
	if not reason.is_empty():
		GameState.show_toast(reason)
	NetworkService.exit_to_onboarding()
	_world_started = false
	get_tree().reload_current_scene()

func _unhandled_input(event: InputEvent) -> void:
	_forward_pointer_input(event)

func _input(event: InputEvent) -> void:
	# Web mobile often delivers taps as emulated mouse before unhandled routing.
	if event is InputEventMouseButton or event is InputEventScreenTouch \
			or event is InputEventScreenDrag or event is InputEventMagnifyGesture:
		_forward_pointer_input(event)

func _forward_pointer_input(event: InputEvent) -> void:
	if _world_started:
		if event is InputEventScreenTouch or event is InputEventScreenDrag \
				or event is InputEventMouseButton or event is InputEventMagnifyGesture:
			GameState.note_player_input()
	if _is_ui_pointer_event(event):
		return
	if not rts_camera.has_method("process_pointer_input"):
		return
	if rts_camera.process_pointer_input(event):
		get_viewport().set_input_as_handled()

func _is_ui_pointer_event(event: InputEvent) -> bool:
	var screen_pos := Vector2.ZERO
	if event is InputEventScreenTouch:
		screen_pos = event.position
	elif event is InputEventMouseButton:
		screen_pos = event.position
	else:
		return false
	if _onboarding and is_instance_valid(_onboarding) and _onboarding.visible:
		return true
	if hud and hud.has_method("consumes_pointer_at") and hud.consumes_pointer_at(screen_pos):
		return true
	return false
