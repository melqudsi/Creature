class_name ObjectMesh
extends RefCounted

## Procedural, mobile-cheap meshes for shapeshift forms and world objects.
## One factory so a form's mesh and its world-object source look identical
## (e.g. the "altima" you Become looks like the Rusty Altima on the ground).
##
## `build()` returns a Node3D subtree meant to be parented under a Creature's
## Body node or a WorldObject. `tint` is used where a form should reflect the
## player's chosen color (currently only the alien, drawn elsewhere).

static func house_style_from_seed(seed: int) -> int:
	return 0 if seed == 0 else absi(seed) % 4


static func build(visual: String, tint: Color = Color(0.6, 0.6, 0.6), seed: int = 0) -> Node3D:
	match visual:
		"altima":
			return _build_altima()
		"magnolia":
			return _build_tree(Color(0.36, 0.25, 0.15), Color(0.85, 0.55, 0.72))
		"tree":
			return _build_tree(Color(0.36, 0.25, 0.15), Color(0.18, 0.48, 0.22))
		"pothole":
			return _build_pothole()
		"propane":
			return _build_propane()
		"bbq_grill":
			return _build_bbq_grill()
		"cart":
			return _build_cart()
		"mata_bus":
			return _build_mata_bus()
		"smoker":
			return _build_smoker()
		"charger":
			return _build_charger()
		"truck":
			return _build_truck()
		"karen":
			return _build_karen()
		"atm":
			return _build_atm()
		"money_stack":
			return _build_money_stack(tint)
		"money_bag":
			return _build_money_stack(tint)
		"cargo_crate":
			return _build_cargo_crate()
		"vault":
			return _build_vault(tint)
		"cone":
			return _build_cone()
		"building":
			return _build_suburban_house(house_style_from_seed(seed))
		"big_house":
			return _build_big_house()
		"campus":
			return _build_campus_hall()
		"tower":
			return _build_tower(house_style_from_seed(seed), seed)
		"shop":
			return _build_shop(absi(seed) % 3, seed)
		"pyramid":
			return _build_pyramid()
		"bigbox":
			return _build_bigbox(tint)
		"fedex":
			return _build_fedex_hub()
		"kroger":
			return _build_kroger()
		"tiger":
			return _build_tiger()
		"bear":
			return _build_bear()
		"human":
			return build_human(random_human_params())
		_:
			return _build_trash()

static var _mat_cache: Dictionary = {}
static var _emit_cache: Dictionary = {}


static func _mat(color: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	# Shared materials (do not mutate the returned instance).
	var key := "%d,%d,%d,%d|%.2f|%.2f" % [
		int(round(color.r * 255.0)), int(round(color.g * 255.0)),
		int(round(color.b * 255.0)), int(round(color.a * 255.0)),
		rough, metal,
	]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := _scratch_mat(color, rough, metal)
	_mat_cache[key] = m
	return m


static func _scratch_mat(color: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


static func _emit_mat(color: Color, emit: Color, energy: float, rough := 0.35, metal := 0.0) -> StandardMaterial3D:
	var key := "%d,%d,%d|%d,%d,%d|%.2f|%.2f|%.2f" % [
		int(round(color.r * 255.0)), int(round(color.g * 255.0)), int(round(color.b * 255.0)),
		int(round(emit.r * 255.0)), int(round(emit.g * 255.0)), int(round(emit.b * 255.0)),
		energy, rough, metal,
	]
	if _emit_cache.has(key):
		return _emit_cache[key]
	var m := _scratch_mat(color, rough, metal)
	m.emission_enabled = true
	m.emission = emit
	m.emission_energy_multiplier = energy
	_emit_cache[key] = m
	return m

static func _mesh_node(mesh: Mesh, mat: StandardMaterial3D, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	return mi

static func _add_vehicle_lights(root: Node3D, front_z: float, rear_z: float, y: float, spread_x: float) -> void:
	var head := _scratch_mat(Color(1.0, 0.95, 0.7), 0.2)
	head.emission_enabled = true
	head.emission = Color(1.0, 0.95, 0.75)
	head.emission_energy_multiplier = 1.3
	var tail := _scratch_mat(Color(0.85, 0.08, 0.08), 0.3)
	tail.emission_enabled = true
	tail.emission = Color(0.95, 0.1, 0.08)
	tail.emission_energy_multiplier = 1.1
	for x in [-spread_x, spread_x]:
		var h := BoxMesh.new()
		h.size = Vector3(0.1, 0.06, 0.04)
		root.add_child(_mesh_node(h, head, Vector3(x, y, front_z)))
		var r := BoxMesh.new()
		r.size = Vector3(0.1, 0.05, 0.04)
		root.add_child(_mesh_node(r, tail, Vector3(x, y, rear_z)))


static func _build_altima() -> Node3D:
	var root := Node3D.new()
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(0.6, 0.28, 1.05)
	root.add_child(_mesh_node(body_mesh, _mat(Color(0.15, 0.28, 0.55), 0.35, 0.45), Vector3(0, 0.26, 0)))
	var cabin_mesh := BoxMesh.new()
	cabin_mesh.size = Vector3(0.5, 0.24, 0.55)
	root.add_child(_mesh_node(cabin_mesh, _mat(Color(0.1, 0.18, 0.38), 0.3, 0.5), Vector3(0, 0.48, -0.02)))
	# Rusty patch so the "Rusty Altima" reads as junk before you steal it.
	var rust_mesh := BoxMesh.new()
	rust_mesh.size = Vector3(0.62, 0.14, 0.3)
	root.add_child(_mesh_node(rust_mesh, _mat(Color(0.45, 0.28, 0.15), 0.95), Vector3(0, 0.22, 0.38)))
	var wheel_mat := _mat(Color(0.05, 0.05, 0.06), 0.9)
	for wx in [-0.3, 0.3]:
		for wz in [-0.34, 0.34]:
			var wheel := CylinderMesh.new()
			wheel.top_radius = 0.13
			wheel.bottom_radius = 0.13
			wheel.height = 0.1
			var w := _mesh_node(wheel, wheel_mat, Vector3(wx, 0.13, wz))
			w.rotation_degrees = Vector3(0, 0, 90)
			root.add_child(w)
	_add_vehicle_lights(root, 0.54, -0.54, 0.22, 0.22)
	var glass := _mat(Color(0.08, 0.16, 0.22, 0.85), 0.15, 0.4)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var windshield := BoxMesh.new()
	windshield.size = Vector3(0.48, 0.16, 0.05)
	var ws := _mesh_node(windshield, glass, Vector3(0, 0.5, 0.22))
	ws.rotation.x = 0.4
	root.add_child(ws)
	var bumper := BoxMesh.new()
	bumper.size = Vector3(0.62, 0.08, 0.08)
	root.add_child(_mesh_node(bumper, _mat(Color(0.2, 0.2, 0.22), 0.5, 0.3), Vector3(0, 0.16, 0.54)))
	return root

static func _build_tree(trunk_col: Color, leaf_col: Color) -> Node3D:
	var root := Node3D.new()
	var trunk_mesh := BoxMesh.new()
	trunk_mesh.size = Vector3(0.25, 0.6, 0.25)
	root.add_child(_mesh_node(trunk_mesh, _mat(trunk_col), Vector3(0, 0.3, 0)))
	var foliage_mesh := BoxMesh.new()
	foliage_mesh.size = Vector3(0.9, 0.55, 0.9)
	root.add_child(_mesh_node(foliage_mesh, _mat(leaf_col), Vector3(0, 0.75, 0)))
	return root

static func _build_pothole() -> Node3D:
	var root := Node3D.new()
	# A flat dark patch of broken asphalt, barely above the ground.
	var ring_mesh := CylinderMesh.new()
	ring_mesh.top_radius = 0.5
	ring_mesh.bottom_radius = 0.5
	ring_mesh.height = 0.06
	root.add_child(_mesh_node(ring_mesh, _mat(Color(0.12, 0.12, 0.13), 0.98), Vector3(0, 0.03, 0)))
	var hole_mesh := CylinderMesh.new()
	hole_mesh.top_radius = 0.34
	hole_mesh.bottom_radius = 0.34
	hole_mesh.height = 0.02
	root.add_child(_mesh_node(hole_mesh, _mat(Color(0.02, 0.02, 0.02), 1.0), Vector3(0, 0.07, 0)))
	return root

static func _build_propane(tank_color: Color = Color(0.82, 0.06, 0.04)) -> Node3D:
	var root := Node3D.new()
	var tank_mat := _mat(tank_color, 0.5, 0.2)
	var tank_mesh := CylinderMesh.new()
	tank_mesh.top_radius = 0.22
	tank_mesh.bottom_radius = 0.22
	tank_mesh.height = 0.5
	root.add_child(_mesh_node(tank_mesh, tank_mat, Vector3(0, 0.28, 0)))
	var dome := SphereMesh.new()
	dome.radius = 0.22
	dome.height = 0.3
	root.add_child(_mesh_node(dome, tank_mat, Vector3(0, 0.53, 0)))
	var valve := CylinderMesh.new()
	valve.top_radius = 0.06
	valve.bottom_radius = 0.06
	valve.height = 0.12
	root.add_child(_mesh_node(valve, _mat(Color(0.5, 0.1, 0.08), 0.6, 0.3), Vector3(0, 0.66, 0)))
	return root

static func _build_bbq_grill() -> Node3D:
	var root := Node3D.new()
	var steel := _mat(Color(0.06, 0.06, 0.065), 0.55, 0.25)
	var hot := _mat(Color(0.78, 0.18, 0.06), 0.7)
	var bowl := BoxMesh.new()
	bowl.size = Vector3(0.75, 0.28, 0.48)
	root.add_child(_mesh_node(bowl, steel, Vector3(0, 0.42, 0)))
	var lid := BoxMesh.new()
	lid.size = Vector3(0.7, 0.16, 0.43)
	root.add_child(_mesh_node(lid, steel, Vector3(0, 0.64, -0.03)))
	var handle := BoxMesh.new()
	handle.size = Vector3(0.38, 0.05, 0.05)
	root.add_child(_mesh_node(handle, hot, Vector3(0, 0.76, -0.16)))
	for x in [-0.24, 0.0, 0.24]:
		var grate := BoxMesh.new()
		grate.size = Vector3(0.04, 0.03, 0.44)
		root.add_child(_mesh_node(grate, _mat(Color(0.78, 0.78, 0.75), 0.35, 0.35), Vector3(x, 0.58, 0)))
	for x in [-0.3, 0.3]:
		for z in [-0.18, 0.18]:
			var leg := CylinderMesh.new()
			leg.top_radius = 0.025
			leg.bottom_radius = 0.025
			leg.height = 0.42
			root.add_child(_mesh_node(leg, steel, Vector3(x, 0.21, z)))
	var tank := _build_propane()
	tank.name = "AttachedPropaneTank"
	tank.scale = Vector3(0.52, 0.52, 0.52)
	tank.position = Vector3(0.52, 0.04, 0.02)
	root.add_child(tank)
	var shelf := BoxMesh.new()
	shelf.size = Vector3(0.22, 0.04, 0.38)
	root.add_child(_mesh_node(shelf, _mat(Color(0.18, 0.18, 0.17), 0.7), Vector3(-0.52, 0.48, 0)))
	return root

static func _build_cart() -> Node3D:
	var root := Node3D.new()
	var basket := BoxMesh.new()
	basket.size = Vector3(0.42, 0.3, 0.55)
	root.add_child(_mesh_node(basket, _mat(Color(0.75, 0.75, 0.8), 0.4, 0.6), Vector3(0, 0.35, 0)))
	var handle := BoxMesh.new()
	handle.size = Vector3(0.42, 0.28, 0.05)
	root.add_child(_mesh_node(handle, _mat(Color(0.7, 0.2, 0.2), 0.5), Vector3(0, 0.42, -0.3)))
	return root

static func _build_cone() -> Node3D:
	var root := Node3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.02
	cone.bottom_radius = 0.2
	cone.height = 0.42
	root.add_child(_mesh_node(cone, _mat(Color(0.95, 0.4, 0.05), 0.7), Vector3(0, 0.21, 0)))
	var base := BoxMesh.new()
	base.size = Vector3(0.34, 0.05, 0.34)
	root.add_child(_mesh_node(base, _mat(Color(0.9, 0.35, 0.05), 0.7), Vector3(0, 0.03, 0)))
	return root

static func _build_building() -> Node3D:
	return _build_suburban_house(0)


static func _house_pane_mat() -> StandardMaterial3D:
	return _emit_mat(Color(1.0, 0.88, 0.45), Color(1.0, 0.82, 0.35), 0.55, 0.35)


static func _add_window(root: Node3D, pos: Vector3, w: float, h: float, pane_mat: StandardMaterial3D, trim: Color) -> void:
	var frame := BoxMesh.new()
	frame.size = Vector3(w, h, 0.03)
	root.add_child(_mesh_node(frame, _mat(trim, 0.8), pos))
	var pane := BoxMesh.new()
	pane.size = Vector3(w - 0.06, h - 0.06, 0.025)
	root.add_child(_mesh_node(pane, pane_mat, pos + Vector3(0, 0, -0.012)))


static func _build_suburban_house(style: int) -> Node3D:
	match clampi(style, 0, 3):
		1:
			return _build_house_colonial()
		2:
			return _build_house_craftsman()
		3:
			return _build_house_modern()
		_:
			return _build_house_ranch()


static func _add_gable_roof(root: Node3D, center: Vector3, width: float, depth: float, peak: float, color: Color) -> void:
	# Two sloped slabs that meet at a ridge running along +X. Unmistakable
	# from the isometric camera, unlike a flat roof box.
	var mat := _mat(color, 0.7)
	var half := depth * 0.5
	var hyp := sqrt(peak * peak + half * half) + 0.05
	var slant := atan2(peak, half)
	var slab := BoxMesh.new()
	slab.size = Vector3(width, 0.09, hyp)
	# Rotate so the shared ridge stays high and each eave drops: +X is
	# right-handed, so the front slab (-Z) needs a negative pitch and the
	# back slab (+Z) a positive one — the opposite signs make a V / butterfly.
	var front := _mesh_node(slab, mat, center + Vector3(0, peak * 0.5 + 0.02, -half * 0.5))
	front.rotation.x = -slant
	root.add_child(front)
	var back := _mesh_node(slab, mat, center + Vector3(0, peak * 0.5 + 0.02, half * 0.5))
	back.rotation.x = slant
	root.add_child(back)


## 1. Brick Ranch — low and wide, warm red/terracotta brick, charcoal hipped/gabled roof, porch, white trim.
static func _build_house_ranch() -> Node3D:
	var root := Node3D.new()
	var brick := _mat(Color(0.74, 0.28, 0.16), 0.9)
	var trim := Color(0.95, 0.93, 0.88)
	var pane := _house_pane_mat()
	var body := BoxMesh.new()
	body.size = Vector3(1.95, 0.62, 1.15)
	root.add_child(_mesh_node(body, brick, Vector3(0, 0.31, 0)))
	_add_gable_roof(root, Vector3(0, 0.62, 0), 2.2, 1.45, 0.42, Color(0.16, 0.16, 0.18))
	var eave := BoxMesh.new()
	eave.size = Vector3(2.15, 0.04, 1.42)
	root.add_child(_mesh_node(eave, _mat(trim, 0.8), Vector3(0, 0.64, 0)))
	var porch := BoxMesh.new()
	porch.size = Vector3(1.0, 0.07, 0.38)
	root.add_child(_mesh_node(porch, _mat(Color(0.42, 0.32, 0.22), 0.85), Vector3(0, 0.04, -0.76)))
	var post := BoxMesh.new()
	post.size = Vector3(0.07, 0.38, 0.07)
	root.add_child(_mesh_node(post, _mat(trim, 0.8), Vector3(-0.42, 0.26, -0.90)))
	root.add_child(_mesh_node(post, _mat(trim, 0.8), Vector3(0.42, 0.26, -0.90)))
	var rooflet := BoxMesh.new()
	rooflet.size = Vector3(1.1, 0.04, 0.42)
	root.add_child(_mesh_node(rooflet, _mat(Color(0.16, 0.16, 0.18), 0.7), Vector3(0, 0.48, -0.82)))
	var door := BoxMesh.new()
	door.size = Vector3(0.28, 0.40, 0.04)
	root.add_child(_mesh_node(door, _mat(Color(0.22, 0.12, 0.08)), Vector3(0, 0.26, -0.59)))
	_add_window(root, Vector3(-0.62, 0.38, -0.58), 0.36, 0.26, pane, trim)
	_add_window(root, Vector3(0.62, 0.38, -0.58), 0.36, 0.26, pane, trim)
	var chim := BoxMesh.new()
	chim.size = Vector3(0.18, 0.42, 0.18)
	root.add_child(_mesh_node(chim, brick, Vector3(0.7, 1.12, 0.1)))
	return root


## 2. Two-Story Colonial — tall cream/pale-blue siding, attached garage, shutters, steep gable.
static func _build_house_colonial() -> Node3D:
	var root := Node3D.new()
	var siding := _mat(Color(0.76, 0.85, 0.94), 0.86)
	var trim := Color(0.97, 0.97, 0.95)
	var pane := _house_pane_mat()
	var body := BoxMesh.new()
	body.size = Vector3(1.25, 1.55, 1.15)
	root.add_child(_mesh_node(body, siding, Vector3(-0.28, 0.775, 0)))
	_add_gable_roof(root, Vector3(-0.28, 1.55, 0), 1.5, 1.4, 0.7, Color(0.42, 0.16, 0.12))
	var garage := BoxMesh.new()
	garage.size = Vector3(0.85, 0.72, 1.05)
	root.add_child(_mesh_node(garage, siding, Vector3(0.78, 0.36, 0.05)))
	_add_gable_roof(root, Vector3(0.78, 0.72, 0.05), 1.0, 1.2, 0.32, Color(0.42, 0.16, 0.12))
	var gdoor := BoxMesh.new()
	gdoor.size = Vector3(0.62, 0.52, 0.05)
	root.add_child(_mesh_node(gdoor, _mat(Color(0.22, 0.24, 0.28), 0.7), Vector3(0.78, 0.32, -0.49)))
	# Garage door slats.
	var slat := BoxMesh.new()
	slat.size = Vector3(0.58, 0.025, 0.02)
	for i in 4:
		root.add_child(_mesh_node(slat, _mat(Color(0.32, 0.34, 0.38), 0.7), Vector3(0.78, 0.16 + i * 0.11, -0.52)))
	var door := BoxMesh.new()
	door.size = Vector3(0.24, 0.50, 0.04)
	root.add_child(_mesh_node(door, _mat(Color(0.45, 0.12, 0.12)), Vector3(-0.28, 0.30, -0.59)))
	# Two stories of shuttered windows.
	for y in [0.50, 1.15]:
		for x in [-0.68, 0.12]:
			_add_window(root, Vector3(x, y, -0.59), 0.28, 0.30, pane, trim)
			var shut := BoxMesh.new()
			shut.size = Vector3(0.07, 0.30, 0.025)
			root.add_child(_mesh_node(shut, _mat(Color(0.14, 0.24, 0.48), 0.8), Vector3(x - 0.19, y, -0.59)))
			root.add_child(_mesh_node(shut, _mat(Color(0.14, 0.24, 0.48), 0.8), Vector3(x + 0.19, y, -0.59)))
	return root


## 3. Craftsman Bungalow — sage green / warm tan, stone porch pillars, dormer, wide overhang.
static func _build_house_craftsman() -> Node3D:
	var root := Node3D.new()
	var siding := _mat(Color(0.40, 0.55, 0.34), 0.88)
	var stone := _mat(Color(0.62, 0.54, 0.40), 0.95)
	var tan := _mat(Color(0.72, 0.60, 0.40), 0.88)
	var trim := Color(0.93, 0.88, 0.72)
	var pane := _house_pane_mat()
	var body := BoxMesh.new()
	body.size = Vector3(1.60, 0.88, 1.20)
	root.add_child(_mesh_node(body, siding, Vector3(0, 0.44, 0)))
	# Wide-eave gable, lower pitch than the colonial.
	_add_gable_roof(root, Vector3(0, 0.88, 0.05), 2.15, 1.85, 0.50, Color(0.40, 0.24, 0.12))
	# Front dormer with its own little gable.
	var dormer := BoxMesh.new()
	dormer.size = Vector3(0.62, 0.32, 0.50)
	root.add_child(_mesh_node(dormer, tan, Vector3(0, 1.18, -0.42)))
	_add_gable_roof(root, Vector3(0, 1.34, -0.42), 0.75, 0.62, 0.22, Color(0.40, 0.24, 0.12))
	_add_window(root, Vector3(0, 1.20, -0.68), 0.32, 0.20, pane, trim)
	var porch := BoxMesh.new()
	porch.size = Vector3(1.35, 0.08, 0.45)
	root.add_child(_mesh_node(porch, _mat(Color(0.40, 0.30, 0.18), 0.85), Vector3(0, 0.04, -0.82)))
	var pillar := BoxMesh.new()
	pillar.size = Vector3(0.18, 0.58, 0.18)
	root.add_child(_mesh_node(pillar, stone, Vector3(-0.52, 0.37, -0.98)))
	root.add_child(_mesh_node(pillar, stone, Vector3(0.52, 0.37, -0.98)))
	var beam := BoxMesh.new()
	beam.size = Vector3(1.35, 0.08, 0.10)
	root.add_child(_mesh_node(beam, tan, Vector3(0, 0.68, -0.98)))
	var door := BoxMesh.new()
	door.size = Vector3(0.28, 0.48, 0.04)
	root.add_child(_mesh_node(door, _mat(Color(0.32, 0.18, 0.08)), Vector3(0, 0.32, -0.62)))
	_add_window(root, Vector3(-0.50, 0.52, -0.62), 0.36, 0.30, pane, trim)
	_add_window(root, Vector3(0.50, 0.52, -0.62), 0.36, 0.30, pane, trim)
	return root


## 4. Modern Suburban — crisp white/gray stucco, warm wood accent, slanted shed roof, big glass.
static func _build_house_modern() -> Node3D:
	var root := Node3D.new()
	var stucco := _mat(Color(0.93, 0.93, 0.91), 0.82)
	var gray := _mat(Color(0.62, 0.64, 0.66), 0.82)
	var wood := _mat(Color(0.66, 0.38, 0.16), 0.78)
	var trim := Color(0.18, 0.18, 0.18)
	var pane := _house_pane_mat()
	# Split-level: lower wide wing + taller glass wing.
	var low := BoxMesh.new()
	low.size = Vector3(1.15, 0.85, 1.15)
	root.add_child(_mesh_node(low, stucco, Vector3(-0.45, 0.425, 0)))
	var tall := BoxMesh.new()
	tall.size = Vector3(0.95, 1.25, 1.15)
	root.add_child(_mesh_node(tall, gray, Vector3(0.70, 0.625, 0)))
	var accent := BoxMesh.new()
	accent.size = Vector3(0.18, 1.25, 1.17)
	root.add_child(_mesh_node(accent, wood, Vector3(0.22, 0.625, 0)))
	# Single slanted shed roof, higher at the back, over both wings.
	var roof := BoxMesh.new()
	roof.size = Vector3(2.35, 0.07, 1.70)
	var roof_n := _mesh_node(roof, _mat(Color(0.22, 0.22, 0.24), 0.45, 0.15), Vector3(0.12, 1.28, -0.02))
	roof_n.rotation.x = 0.28
	root.add_child(roof_n)
	var door := BoxMesh.new()
	door.size = Vector3(0.22, 0.52, 0.04)
	root.add_child(_mesh_node(door, wood, Vector3(-0.25, 0.32, -0.59)))
	# Big modern windows.
	_add_window(root, Vector3(0.70, 0.70, -0.59), 0.70, 0.70, pane, trim)
	_add_window(root, Vector3(-0.70, 0.50, -0.59), 0.42, 0.32, pane, trim)
	return root


static func build_mailbox() -> Node3D:
	var root := Node3D.new()
	var post := BoxMesh.new()
	post.size = Vector3(0.05, 0.42, 0.05)
	root.add_child(_mesh_node(post, _mat(Color(0.3, 0.25, 0.18)), Vector3(0, 0.21, 0)))
	var box := BoxMesh.new()
	box.size = Vector3(0.16, 0.1, 0.28)
	root.add_child(_mesh_node(box, _mat(Color(0.15, 0.22, 0.45)), Vector3(0, 0.46, 0)))
	return root


static func build_hedge() -> Node3D:
	var root := Node3D.new()
	var bush := BoxMesh.new()
	bush.size = Vector3(0.7, 0.38, 0.22)
	root.add_child(_mesh_node(bush, _mat(Color(0.22, 0.42, 0.2), 0.95), Vector3(0, 0.19, 0)))
	return root


static func build_fence_panel(white: bool = true) -> Node3D:
	var root := Node3D.new()
	var col := Color(0.92, 0.92, 0.9) if white else Color(0.45, 0.32, 0.18)
	var rail := BoxMesh.new()
	rail.size = Vector3(0.9, 0.05, 0.04)
	root.add_child(_mesh_node(rail, _mat(col), Vector3(0, 0.18, 0)))
	root.add_child(_mesh_node(rail, _mat(col), Vector3(0, 0.38, 0)))
	var post := BoxMesh.new()
	post.size = Vector3(0.06, 0.48, 0.06)
	root.add_child(_mesh_node(post, _mat(col), Vector3(-0.42, 0.24, 0)))
	root.add_child(_mesh_node(post, _mat(col), Vector3(0.42, 0.24, 0)))
	return root


static func build_picnic() -> Node3D:
	var root := Node3D.new()
	var wood := _mat(Color(0.5, 0.34, 0.18), 0.85)
	var top := BoxMesh.new()
	top.size = Vector3(0.7, 0.05, 0.35)
	root.add_child(_mesh_node(top, wood, Vector3(0, 0.28, 0)))
	var bench := BoxMesh.new()
	bench.size = Vector3(0.7, 0.04, 0.12)
	root.add_child(_mesh_node(bench, wood, Vector3(0, 0.16, -0.28)))
	root.add_child(_mesh_node(bench, wood, Vector3(0, 0.16, 0.28)))
	return root


static func build_driveway(length: float = 1.85) -> Node3D:
	var root := Node3D.new()
	var slab := BoxMesh.new()
	slab.size = Vector3(0.95, 0.03, length)
	root.add_child(_mesh_node(slab, _mat(Color(0.40, 0.40, 0.38), 0.95), Vector3(0, 0.015, 0)))
	return root

## Tall cobra-head streetlight for roadside MultiMesh dressing.
static func build_streetlight() -> Node3D:
	var root := Node3D.new()
	var pole := CylinderMesh.new()
	pole.top_radius = 0.035
	pole.bottom_radius = 0.045
	pole.height = 1.55
	root.add_child(_mesh_node(pole, _mat(Color(0.18, 0.18, 0.2), 0.55, 0.3), Vector3(0, 0.775, 0)))
	var arm := BoxMesh.new()
	arm.size = Vector3(0.05, 0.04, 0.35)
	root.add_child(_mesh_node(arm, _mat(Color(0.18, 0.18, 0.2), 0.55, 0.3), Vector3(0, 1.52, 0.12)))
	var lamp := BoxMesh.new()
	lamp.size = Vector3(0.14, 0.06, 0.18)
	var lamp_mat := _scratch_mat(Color(0.95, 0.9, 0.7), 0.25)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1.0, 0.92, 0.7)
	lamp_mat.emission_energy_multiplier = 0.7
	root.add_child(_mesh_node(lamp, lamp_mat, Vector3(0, 1.48, 0.28)))
	return root

static func build_hydrant() -> Node3D:
	var root := Node3D.new()
	var red := _mat(Color(0.75, 0.12, 0.1), 0.55, 0.15)
	var body := CylinderMesh.new()
	body.top_radius = 0.07
	body.bottom_radius = 0.08
	body.height = 0.28
	root.add_child(_mesh_node(body, red, Vector3(0, 0.16, 0)))
	var cap := CylinderMesh.new()
	cap.top_radius = 0.05
	cap.bottom_radius = 0.06
	cap.height = 0.07
	root.add_child(_mesh_node(cap, red, Vector3(0, 0.33, 0)))
	var nozzle := BoxMesh.new()
	nozzle.size = Vector3(0.16, 0.05, 0.05)
	root.add_child(_mesh_node(nozzle, _mat(Color(0.75, 0.7, 0.2), 0.4, 0.4), Vector3(0, 0.22, 0)))
	return root

static func build_bench() -> Node3D:
	var root := Node3D.new()
	var wood := _mat(Color(0.42, 0.28, 0.14), 0.8)
	var seat := BoxMesh.new()
	seat.size = Vector3(0.85, 0.05, 0.28)
	root.add_child(_mesh_node(seat, wood, Vector3(0, 0.28, 0)))
	var back := BoxMesh.new()
	back.size = Vector3(0.85, 0.28, 0.05)
	root.add_child(_mesh_node(back, wood, Vector3(0, 0.42, -0.12)))
	var iron := _mat(Color(0.15, 0.15, 0.16), 0.6, 0.2)
	for x in [-0.34, 0.34]:
		var leg := BoxMesh.new()
		leg.size = Vector3(0.05, 0.26, 0.26)
		root.add_child(_mesh_node(leg, iron, Vector3(x, 0.13, 0)))
	return root

static func build_neighborhood_sign() -> Node3D:
	var root := Node3D.new()
	var post := BoxMesh.new()
	post.size = Vector3(0.07, 0.7, 0.07)
	root.add_child(_mesh_node(post, _mat(Color(0.28, 0.2, 0.12), 0.8), Vector3(0, 0.35, 0)))
	var board := BoxMesh.new()
	board.size = Vector3(0.7, 0.32, 0.05)
	root.add_child(_mesh_node(board, _mat(Color(0.15, 0.28, 0.18), 0.7), Vector3(0, 0.72, 0)))
	return root


static func parked_car_palette() -> Array[Color]:
	return [
		Color(0.22, 0.28, 0.40),  # navy
		Color(0.86, 0.86, 0.88),  # white
		Color(0.55, 0.57, 0.58),  # silver
		Color(0.10, 0.10, 0.12),  # black
		Color(0.62, 0.12, 0.12),  # red
		Color(0.42, 0.14, 0.16),  # burgundy
		Color(0.62, 0.52, 0.34),  # tan
		Color(0.20, 0.32, 0.22),  # forest
		Color(0.28, 0.42, 0.55),  # steel blue
		Color(0.72, 0.58, 0.22),  # gold
		Color(0.30, 0.32, 0.28),  # olive
		Color(0.78, 0.78, 0.74),  # pearl
	]


static func parked_car_color(seed: int) -> Color:
	var palette: Array[Color] = parked_car_palette()
	return palette[absi(seed) % palette.size()]


static func parked_car_style(seed: int) -> int:
	# 0 sedan, 1 compact, 2 SUV, 3 pickup — weighted a bit toward sedans.
	var roll := absi(seed * 7 + 3) % 10
	if roll <= 3:
		return 0
	if roll <= 5:
		return 1
	if roll <= 7:
		return 2
	return 3


static func parked_car_body_size(style: int) -> Vector3:
	match style:
		1:
			return Vector3(0.50, 0.20, 0.95)   # compact
		2:
			return Vector3(0.62, 0.30, 1.15)   # SUV
		3:
			return Vector3(0.62, 0.24, 1.45)   # pickup
		_:
			return Vector3(0.55, 0.22, 1.15)   # sedan


static func parked_car_cabin_size(style: int) -> Vector3:
	match style:
		1:
			return Vector3(0.46, 0.15, 0.48)
		2:
			return Vector3(0.56, 0.22, 0.62)
		3:
			return Vector3(0.56, 0.20, 0.42)
		_:
			return Vector3(0.50, 0.16, 0.55)


static func parked_car_body_offset(style: int) -> Vector3:
	match style:
		2:
			return Vector3(0, 0.24, 0)
		3:
			return Vector3(0, 0.22, 0)
		_:
			return Vector3(0, 0.20, 0)


static func parked_car_cabin_offset(style: int) -> Vector3:
	match style:
		1:
			return Vector3(0, 0.34, -0.04)
		2:
			return Vector3(0, 0.46, -0.06)
		3:
			return Vector3(0, 0.42, 0.32)  # cab at the +Z end of the pickup
		_:
			return Vector3(0, 0.36, -0.05)


static func build_parked_sedan() -> Node3D:
	return build_parked_car(0, parked_car_color(1))


static func build_parked_car(style: int = 0, color: Color = Color(0.25, 0.32, 0.45)) -> Node3D:
	# Lightweight 2-box car for one-off props. Bulk suburb parking uses MultiMesh.
	var root := Node3D.new()
	var body := BoxMesh.new()
	body.size = parked_car_body_size(style)
	root.add_child(_mesh_node(body, _mat(color, 0.55, 0.2), parked_car_body_offset(style)))
	var cabin := BoxMesh.new()
	cabin.size = parked_car_cabin_size(style)
	var glass := Color(color.r * 0.35 + 0.15, color.g * 0.35 + 0.22, color.b * 0.35 + 0.28)
	root.add_child(_mesh_node(cabin, _mat(glass, 0.3), parked_car_cabin_offset(style)))
	return root


static func build_yard_lamp() -> Node3D:
	var root := Node3D.new()
	var post := BoxMesh.new()
	post.size = Vector3(0.06, 0.85, 0.06)
	root.add_child(_mesh_node(post, _mat(Color(0.2, 0.2, 0.22)), Vector3(0, 0.42, 0)))
	var bulb := SphereMesh.new()
	bulb.radius = 0.07
	bulb.height = 0.14
	var bm := _scratch_mat(Color(1.0, 0.88, 0.5), 0.3)
	bm.emission_enabled = true
	bm.emission = Color(1.0, 0.85, 0.4)
	bm.emission_energy_multiplier = 1.1
	root.add_child(_mesh_node(bulb, bm, Vector3(0, 0.88, 0)))
	return root


static func build_bbq_prop() -> Node3D:
	var root := Node3D.new()
	var kettle := SphereMesh.new()
	kettle.radius = 0.14
	kettle.height = 0.2
	root.add_child(_mesh_node(kettle, _mat(Color(0.12, 0.12, 0.12), 0.5), Vector3(0, 0.22, 0)))
	var lid := SphereMesh.new()
	lid.radius = 0.12
	lid.height = 0.1
	root.add_child(_mesh_node(lid, _mat(Color(0.15, 0.15, 0.15), 0.5), Vector3(0, 0.34, 0)))
	return root


## Upgraded safe house: two stories, an American gable roof, a front door, and
## FOUR dark windows on the front face. Windows glow gold (with light beams)
## per stored vault — see WorldObject._apply_window_glow().
static func _build_big_house() -> Node3D:
	var root := Node3D.new()
	var wall := _mat(Color.from_hsv(randf_range(0.07, 0.13), 0.2, 0.86), 0.88)
	var trim := _mat(Color(0.95, 0.94, 0.9), 0.85)
	var body := BoxMesh.new()
	body.size = Vector3(1.55, 1.6, 1.3)
	root.add_child(_mesh_node(body, wall, Vector3(0, 0.8, 0)))
	# Gable roof: triangular prism, ridge running along X so the slants face
	# the camera-visible south side.
	var roof := PrismMesh.new()
	roof.size = Vector3(1.5, 0.72, 1.8)
	var roof_mi := _mesh_node(roof, _mat(Color(0.38, 0.11, 0.08), 0.75), Vector3(0, 1.96, 0))
	roof_mi.rotation.y = PI * 0.5
	root.add_child(roof_mi)
	# Eave board under the roof line.
	var eave := BoxMesh.new()
	eave.size = Vector3(1.7, 0.08, 1.45)
	root.add_child(_mesh_node(eave, trim, Vector3(0, 1.62, 0)))
	var chimney := BoxMesh.new()
	chimney.size = Vector3(0.2, 0.6, 0.2)
	root.add_child(_mesh_node(chimney, _mat(Color(0.22, 0.12, 0.1)), Vector3(0.5, 2.1, 0.3)))
	# Front door (front face is -Z; the spawner rotates it toward the camera).
	var door := BoxMesh.new()
	door.size = Vector3(0.3, 0.52, 0.05)
	root.add_child(_mesh_node(door, _mat(Color(0.24, 0.13, 0.07)), Vector3(0, 0.26, -0.66)))
	var knob := SphereMesh.new()
	knob.radius = 0.025
	knob.height = 0.05
	root.add_child(_mesh_node(knob, _mat(Color(0.85, 0.7, 0.3), 0.3, 0.8), Vector3(0.1, 0.28, -0.69)))
	# Four vault-indicator windows: 2 per story, flanking the door column.
	var windows: Array = []
	var slots := [
		Vector2(-0.45, 0.62), Vector2(0.45, 0.62),
		Vector2(-0.45, 1.22), Vector2(0.45, 1.22),
	]
	for i in slots.size():
		var s: Vector2 = slots[i]
		var win := Node3D.new()
		win.name = "Window%d" % i
		win.position = Vector3(s.x, s.y, -0.66)
		var frame := BoxMesh.new()
		frame.size = Vector3(0.36, 0.42, 0.03)
		win.add_child(_mesh_node(frame, trim, Vector3(0, 0, 0.005)))
		var pane_mesh := BoxMesh.new()
		pane_mesh.size = Vector3(0.3, 0.36, 0.04)
		var pane := _mesh_node(pane_mesh, big_house_window_material(false), Vector3.ZERO)
		pane.name = "Pane"
		pane.set_meta("no_fade", true)
		win.add_child(pane)
		# Golden light beam shining out of a lit window (hidden until a vault
		# is stored). Angled slightly downward like light spilling out.
		var beam_mesh := BoxMesh.new()
		beam_mesh.size = Vector3(0.3, 0.34, 1.2)
		var beam := _mesh_node(beam_mesh, _beam_material(), Vector3(0, -0.12, -0.62))
		beam.name = "Beam"
		beam.rotation.x = -0.22
		beam.visible = false
		beam.set_meta("no_fade", true)
		win.add_child(beam)
		root.add_child(win)
		windows.append(win)
	root.set_meta("bh_windows", windows)
		# Hidden until the house is claimed — a warm yard lamp so safe houses pop.
	var lamp := Node3D.new()
	lamp.name = "ClaimLamp"
	lamp.visible = false
	var post := BoxMesh.new()
	post.size = Vector3(0.06, 0.7, 0.06)
	lamp.add_child(_mesh_node(post, _mat(Color(0.25, 0.2, 0.15)), Vector3(0.7, 0.35, -0.55)))
	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.07
	bulb_mesh.height = 0.14
	var bulb_mat := _scratch_mat(Color(1.0, 0.85, 0.4), 0.3)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.8, 0.35)
	bulb_mat.emission_energy_multiplier = 1.6
	lamp.add_child(_mesh_node(bulb_mesh, bulb_mat, Vector3(0.7, 0.75, -0.55)))
	root.add_child(lamp)
	return root

static func big_house_window_material(lit: bool) -> StandardMaterial3D:
	if lit:
		var m := _scratch_mat(Color(1.0, 0.85, 0.32), 0.35)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.74, 0.18)
		m.emission_energy_multiplier = 1.8
		return m
	# Dark, slightly reflective glass.
	return _mat(Color(0.07, 0.09, 0.13), 0.25, 0.3)

static func _beam_material() -> StandardMaterial3D:
	var m := _scratch_mat(Color(1.0, 0.82, 0.28, 0.34), 0.2)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = Color(1.0, 0.78, 0.22)
	m.emission_energy_multiplier = 1.4
	return m

## University of Memphis hall/dorm: multi-story red-brick block with limestone
## trim, rows of window panes, a flat parapet roof, and a columned entrance —
## reads as campus architecture, not a suburban house.
static func _build_campus_hall() -> Node3D:
	var root := Node3D.new()
	var brick := _mat(Color(0.52, 0.26, 0.18), 0.9)
	var limestone := _mat(Color(0.83, 0.8, 0.72), 0.85)
	var glass := _mat(Color(0.16, 0.22, 0.32), 0.25, 0.25)
	var h := randf_range(1.5, 1.9)
	var body := BoxMesh.new()
	body.size = Vector3(1.55, h, 1.2)
	root.add_child(_mesh_node(body, brick, Vector3(0, h * 0.5, 0)))
	# Limestone base course + parapet cap.
	var base_band := BoxMesh.new()
	base_band.size = Vector3(1.62, 0.16, 1.27)
	root.add_child(_mesh_node(base_band, limestone, Vector3(0, 0.08, 0)))
	var parapet := BoxMesh.new()
	parapet.size = Vector3(1.62, 0.12, 1.27)
	root.add_child(_mesh_node(parapet, limestone, Vector3(0, h + 0.06, 0)))
	# Window rows on the front and back faces (slightly proud of the brick).
	var rows := 2 if h < 1.7 else 3
	for r in rows:
		var wy := 0.42 + float(r) * ((h - 0.6) / float(maxi(rows - 1, 1)))
		for c in 4:
			var wx := -0.57 + float(c) * 0.38
			for side in [-1.0, 1.0]:
				var pane := BoxMesh.new()
				pane.size = Vector3(0.22, 0.3, 0.03)
				root.add_child(_mesh_node(pane, glass, Vector3(wx, wy, side * 0.605)))
	# Columned entrance: two limestone columns + a small pediment on -Z.
	for side in [-1.0, 1.0]:
		var col := CylinderMesh.new()
		col.top_radius = 0.045
		col.bottom_radius = 0.05
		col.height = 0.5
		root.add_child(_mesh_node(col, limestone, Vector3(side * 0.2, 0.25, -0.68)))
	var pediment := BoxMesh.new()
	pediment.size = Vector3(0.56, 0.1, 0.2)
	root.add_child(_mesh_node(pediment, limestone, Vector3(0, 0.55, -0.66)))
	var door := BoxMesh.new()
	door.size = Vector3(0.26, 0.4, 0.04)
	root.add_child(_mesh_node(door, _mat(Color(0.12, 0.24, 0.45), 0.5), Vector3(0, 0.2, -0.61)))
	return root

## Four distinct downtown / midtown high-rises. `style` picks the look;
## `seed` drives height (5-11 stories, mid-rise style capped at 7) so every
## client agrees. Mesh count stays lean (about 6-8 children) for mobile WebGL2.
static func _build_tower(style: int = 0, seed: int = 1) -> Node3D:
	var stories := 5 + absi(seed) % 7
	if clampi(style, 0, 3) == 2:
		stories = 5 + absi(seed) % 3
	match clampi(style, 0, 3):
		1:
			return _build_tower_deco(stories)
		2:
			return _build_tower_loft(stories)
		3:
			return _build_tower_charcoal(stories)
		_:
			return _build_tower_glass(stories)


static func _tower_body(root: Node3D, size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> void:
	var box := BoxMesh.new()
	box.size = size
	root.add_child(_mesh_node(box, mat, pos))


static func _build_tower_glass(stories: int) -> Node3D:
	var root := Node3D.new()
	var h := float(stories) * 0.38
	var glass := _mat(Color(0.18, 0.38, 0.48), 0.18, 0.45)
	var silver := _mat(Color(0.72, 0.76, 0.80), 0.35, 0.7)
	_tower_body(root, Vector3(1.15, h, 1.05), Vector3(0, h * 0.5, 0), glass)
	# Slim mullion edges + a couple of warm lit floor bands (not per-window panes).
	_tower_body(root, Vector3(1.18, h, 0.04), Vector3(0, h * 0.5, -0.53), silver)
	_tower_body(root, Vector3(0.04, h, 1.08), Vector3(0.58, h * 0.5, 0), silver)
	var band := _emit_mat(Color(0.95, 0.82, 0.55), Color(1.0, 0.78, 0.4), 0.7, 0.3)
	for i in range(2, stories, 3):
		var y := float(i) * 0.38
		_tower_body(root, Vector3(1.20, 0.08, 1.10), Vector3(0, y, 0), band)
	# Stepped glass crown.
	_tower_body(root, Vector3(0.85, 0.28, 0.75), Vector3(0, h + 0.14, 0), glass)
	_tower_body(root, Vector3(0.45, 0.22, 0.40), Vector3(0, h + 0.36, 0), silver)
	return root


static func _build_tower_deco(stories: int) -> Node3D:
	var root := Node3D.new()
	var h := float(stories) * 0.38
	var stone := _mat(Color(0.86, 0.78, 0.62), 0.7)
	var gold := _mat(Color(0.78, 0.62, 0.28), 0.35, 0.55)
	_tower_body(root, Vector3(1.35, h * 0.62, 1.25), Vector3(0, h * 0.31, 0), stone)
	_tower_body(root, Vector3(1.10, h * 0.28, 1.00), Vector3(0, h * 0.62 + h * 0.14, 0), stone)
	_tower_body(root, Vector3(0.82, h * 0.18, 0.75), Vector3(0, h * 0.90 + h * 0.05, 0), stone)
	_tower_body(root, Vector3(1.40, 0.06, 1.30), Vector3(0, h * 0.62, 0), gold)
	_tower_body(root, Vector3(1.15, 0.05, 1.05), Vector3(0, h * 0.90, 0), gold)
	# Illuminated lantern crown.
	var lantern := _emit_mat(Color(0.95, 0.82, 0.40), Color(1.0, 0.85, 0.4), 0.9, 0.3, 0.2)
	_tower_body(root, Vector3(0.28, 0.42, 0.28), Vector3(0, h + 0.22, 0), lantern)
	_tower_body(root, Vector3(0.42, 0.06, 0.42), Vector3(0, h + 0.44, 0), gold)
	return root


static func _build_tower_loft(stories: int) -> Node3D:
	var root := Node3D.new()
	var h := float(stories) * 0.36
	var brick := _mat(Color(0.62, 0.28, 0.18), 0.9)
	var steel := _mat(Color(0.18, 0.18, 0.20), 0.4, 0.55)
	_tower_body(root, Vector3(1.45, h, 1.20), Vector3(0, h * 0.5, 0), brick)
	_tower_body(root, Vector3(1.50, 0.08, 1.25), Vector3(0, 0.08, 0), steel)
	# Dark steel window bands every other floor.
	for i in range(1, stories, 2):
		var y := float(i) * 0.36 + 0.1
		_tower_body(root, Vector3(1.50, 0.14, 1.24), Vector3(0, y, 0), steel)
	# Rooftop water tower.
	_tower_body(root, Vector3(1.48, 0.06, 1.22), Vector3(0, h + 0.02, 0), steel)
	var tank := CylinderMesh.new()
	tank.top_radius = 0.18
	tank.bottom_radius = 0.18
	tank.height = 0.32
	root.add_child(_mesh_node(tank, _mat(Color(0.45, 0.46, 0.48), 0.45, 0.3), Vector3(-0.25, h + 0.28, 0.1)))
	_tower_body(root, Vector3(0.36, 0.18, 0.40), Vector3(0.32, h + 0.16, -0.15), steel)
	return root


static func _build_tower_charcoal(stories: int) -> Node3D:
	var root := Node3D.new()
	var h := float(stories) * 0.38
	var slate := _mat(Color(0.16, 0.17, 0.19), 0.45, 0.2)
	var amber := _emit_mat(Color(0.85, 0.62, 0.28), Color(1.0, 0.7, 0.3), 0.75, 0.3)
	var gold := _mat(Color(0.72, 0.58, 0.30), 0.35, 0.5)
	_tower_body(root, Vector3(1.22, h, 1.10), Vector3(0, h * 0.5, 0), slate)
	for i in range(1, stories, 2):
		var y := float(i) * 0.38 + 0.08
		_tower_body(root, Vector3(1.26, 0.10, 1.14), Vector3(0, y, 0), amber)
	_tower_body(root, Vector3(1.30, 0.10, 1.16), Vector3(0, h + 0.02, 0), gold)
	_tower_body(root, Vector3(0.70, 0.28, 0.62), Vector3(0, h + 0.22, 0), slate)
	_tower_body(root, Vector3(0.40, 0.16, 0.36), Vector3(0, h + 0.42, 0), gold)
	return root


## Low-rise Downtown / Midtown storefronts (1-2 stories) so they never hide the camera.
static func _build_shop(style: int = 0, seed: int = 1) -> Node3D:
	match clampi(style, 0, 2):
		1:
			return _build_shop_cafe(seed)
		2:
			return _build_shop_bbq(seed)
		_:
			return _build_shop_brick(seed)


static func _build_shop_brick(seed: int) -> Node3D:
	var root := Node3D.new()
	var brick := _mat(Color(0.62, 0.22, 0.16), 0.9)
	var cream := _mat(Color(0.93, 0.90, 0.82), 0.8)
	var awning_cols := [Color(0.15, 0.35, 0.62), Color(0.75, 0.18, 0.16), Color(0.15, 0.45, 0.28), Color(0.82, 0.55, 0.12)]
	var awning := _mat(awning_cols[absi(seed) % awning_cols.size()], 0.75)
	_tower_body(root, Vector3(1.55, 1.15, 1.10), Vector3(0, 0.58, 0), brick)
	_tower_body(root, Vector3(1.62, 0.08, 1.16), Vector3(0, 1.18, 0), cream)
	# Colorful awning over the sidewalk-facing facade (-Z).
	_tower_body(root, Vector3(1.40, 0.06, 0.42), Vector3(0, 0.78, -0.72), awning)
	var pane := _emit_mat(Color(0.85, 0.92, 1.0), Color(0.9, 0.85, 0.55), 0.55, 0.25)
	_tower_body(root, Vector3(0.50, 0.42, 0.04), Vector3(-0.38, 0.50, -0.56), pane)
	_tower_body(root, Vector3(0.50, 0.42, 0.04), Vector3(0.38, 0.50, -0.56), pane)
	_tower_body(root, Vector3(0.28, 0.48, 0.04), Vector3(0.0, 0.36, -0.56), _mat(Color(0.18, 0.10, 0.08), 0.7))
	return root


static func _build_shop_cafe(seed: int) -> Node3D:
	var root := Node3D.new()
	var stucco := _mat(Color(0.93, 0.86, 0.72), 0.85)
	var stripe_a := _mat(Color(0.82, 0.22, 0.20), 0.7)
	var stripe_b := _mat(Color(0.95, 0.93, 0.88), 0.7)
	_tower_body(root, Vector3(1.45, 0.95, 1.05), Vector3(0, 0.48, 0), stucco)
	_tower_body(root, Vector3(1.50, 0.08, 1.10), Vector3(0, 0.98, 0), _mat(Color(0.35, 0.22, 0.14), 0.75))
	# Striped awning.
	_tower_body(root, Vector3(1.30, 0.05, 0.38), Vector3(0, 0.72, -0.68), stripe_a)
	_tower_body(root, Vector3(0.22, 0.05, 0.38), Vector3(-0.45, 0.72, -0.68), stripe_b)
	_tower_body(root, Vector3(0.22, 0.05, 0.38), Vector3(0.45, 0.72, -0.68), stripe_b)
	var pane := _emit_mat(Color(0.9, 0.95, 1.0), Color(1.0, 0.9, 0.6), 0.5, 0.25)
	_tower_body(root, Vector3(0.85, 0.40, 0.04), Vector3(0.18, 0.42, -0.54), pane)
	_tower_body(root, Vector3(0.26, 0.46, 0.04), Vector3(-0.52, 0.35, -0.54), _mat(Color(0.28, 0.14, 0.10), 0.7))
	return root


static func _build_shop_bbq(seed: int) -> Node3D:
	var root := Node3D.new()
	var brick := _mat(Color(0.38, 0.16, 0.12), 0.9)
	var sign := _emit_mat(Color(0.75, 0.18, 0.12), Color(1.0, 0.35, 0.15), 0.65, 0.5)
	_tower_body(root, Vector3(1.50, 0.85, 1.15), Vector3(0, 0.43, 0), brick)
	_tower_body(root, Vector3(1.58, 0.10, 1.22), Vector3(0, 0.90, 0), _mat(Color(0.12, 0.12, 0.12), 0.6, 0.2))
	_tower_body(root, Vector3(1.10, 0.18, 0.08), Vector3(0, 1.02, -0.58), sign)
	var pane := _emit_mat(Color(0.9, 0.85, 0.55), Color(1.0, 0.7, 0.3), 0.45, 0.35)
	_tower_body(root, Vector3(0.55, 0.36, 0.04), Vector3(0.32, 0.42, -0.58), pane)
	_tower_body(root, Vector3(0.30, 0.50, 0.04), Vector3(-0.40, 0.35, -0.58), _mat(Color(0.15, 0.10, 0.08), 0.7))
	return root


## The Memphis Pyramid: a shiny 4-sided pyramid (cylinder with 4 radial segs).
## The Memphis Pyramid: a shiny 4-sided pyramid (cylinder with 4 radial segs).
## Wide squat base — the real landmark reads as massive, not needle-tall.
static func _build_pyramid() -> Node3D:
	var root := Node3D.new()
	# Dark stainless body with a glass-like sheen.
	var steel := _scratch_mat(Color(0.42, 0.48, 0.55), 0.18, 0.85)
	steel.emission_enabled = true
	steel.emission = Color(0.12, 0.18, 0.22)
	steel.emission_energy_multiplier = 0.25
	var pyr := CylinderMesh.new()
	pyr.top_radius = 0.02
	pyr.bottom_radius = 2.85
	pyr.height = 2.45
	pyr.radial_segments = 4
	var node := _mesh_node(pyr, steel, Vector3(0, 1.24, 0))
	node.rotation.y = PI * 0.25
	root.add_child(node)
	# Gold capstone so the landmark reads clearly against the sky.
	var cap := CylinderMesh.new()
	cap.top_radius = 0.0
	cap.bottom_radius = 0.28
	cap.height = 0.38
	cap.radial_segments = 4
	var gold := _scratch_mat(Color(0.95, 0.78, 0.28), 0.22, 0.7)
	gold.emission_enabled = true
	gold.emission = Color(1.0, 0.82, 0.3)
	gold.emission_energy_multiplier = 1.1
	var cap_n := _mesh_node(cap, gold, Vector3(0, 2.55, 0))
	cap_n.rotation.y = PI * 0.25
	root.add_child(cap_n)
	var base := BoxMesh.new()
	base.size = Vector3(5.6, 0.16, 5.6)
	root.add_child(_mesh_node(base, _mat(Color(0.22, 0.24, 0.28), 0.55, 0.35), Vector3(0, 0.08, 0)))
	# Gold trim around the plinth — this is the cash drop-off rim on every side.
	var trim := BoxMesh.new()
	trim.size = Vector3(5.7, 0.07, 5.7)
	var rim := gold.duplicate()
	if rim is StandardMaterial3D:
		(rim as StandardMaterial3D).emission_enabled = true
		(rim as StandardMaterial3D).emission = Color(1.0, 0.82, 0.3)
		(rim as StandardMaterial3D).emission_energy_multiplier = 1.15
	root.add_child(_mesh_node(trim, rim, Vector3(0, 0.18, 0)))
	return root

## Big-box store/warehouse (Kroger, FedEx hub, airport terminal): wide flat
## slab with a colored sign band across the front. `tint` = brand color.
static func _build_bigbox(tint: Color) -> Node3D:
	var root := Node3D.new()
	var wall_mat := _mat(Color(0.78, 0.76, 0.72), 1.0, 0.0)
	var slab := BoxMesh.new()
	slab.size = Vector3(2.6, 1.0, 1.5)
	root.add_child(_mesh_node(slab, wall_mat, Vector3(0.5, 0.5, 0)))
	# Sign band sits ON TOP of the slab (no overlap — overlap caused z-fighting
	# / white roof shimmer when the camera moved).
	var band := BoxMesh.new()
	band.size = Vector3(2.62, 0.24, 1.52)
	root.add_child(_mesh_node(band, _mat(tint, 0.85, 0.0), Vector3(0.5, 1.12, 0)))
	var door := BoxMesh.new()
	door.size = Vector3(0.7, 0.55, 0.05)
	root.add_child(_mesh_node(door, _mat(Color(0.2, 0.26, 0.3), 0.3, 0.0), Vector3(0.5, 0.28, 0.76)))
	return root


## Distinct FedEx Superhub: purple body, orange brand band, loading dock, beacon.
static func _build_fedex_hub() -> Node3D:
	var root := Node3D.new()
	var wall := _mat(Color(0.22, 0.12, 0.36), 0.7)
	var slab := BoxMesh.new()
	slab.size = Vector3(3.1, 1.15, 1.8)
	root.add_child(_mesh_node(slab, wall, Vector3(0.5, 0.58, 0)))
	var orange := _scratch_mat(Color(1.0, 0.48, 0.08), 0.45)
	orange.emission_enabled = true
	orange.emission = Color(1.0, 0.45, 0.08)
	orange.emission_energy_multiplier = 0.55
	var band := BoxMesh.new()
	band.size = Vector3(3.14, 0.32, 1.84)
	root.add_child(_mesh_node(band, orange, Vector3(0.5, 1.22, 0)))
	var sign := Label3D.new()
	sign.text = "FEDEX"
	sign.font_size = 64
	sign.modulate = Color(1, 1, 1)
	sign.outline_size = 10
	sign.outline_modulate = Color(0.15, 0.05, 0.25, 1)
	sign.position = Vector3(0.5, 1.22, 0.95)
	root.add_child(sign)
	# Loading dock / door bays.
	var dock := _mat(Color(0.12, 0.1, 0.16), 0.5)
	for x in [-0.35, 0.85]:
		var bay := BoxMesh.new()
		bay.size = Vector3(0.7, 0.55, 0.06)
		root.add_child(_mesh_node(bay, dock, Vector3(x, 0.3, 0.93)))
	# Roof sort tower + purple beacon.
	var tower := BoxMesh.new()
	tower.size = Vector3(0.45, 0.7, 0.45)
	root.add_child(_mesh_node(tower, _mat(Color(0.3, 0.16, 0.48), 0.5), Vector3(1.3, 1.7, 0)))
	var nub := SphereMesh.new()
	nub.radius = 0.1
	nub.height = 0.2
	var glint := _scratch_mat(Color(0.85, 0.5, 1.0), 0.25)
	glint.emission_enabled = true
	glint.emission = Color(0.8, 0.4, 1.0)
	glint.emission_energy_multiplier = 1.6
	root.add_child(_mesh_node(nub, glint, Vector3(1.3, 2.15, 0)))
	return root


## Distinct Kroger grocery: blue fascia, white body, storefront sign, auto doors.
static func _build_kroger() -> Node3D:
	var root := Node3D.new()
	var wall := _mat(Color(0.88, 0.88, 0.9), 0.85)
	var slab := BoxMesh.new()
	slab.size = Vector3(3.1, 1.15, 1.7)
	root.add_child(_mesh_node(slab, wall, Vector3(0.5, 0.58, 0)))
	var blue := _scratch_mat(Color(0.08, 0.28, 0.62), 0.5)
	blue.emission_enabled = true
	blue.emission = Color(0.1, 0.3, 0.7)
	blue.emission_energy_multiplier = 0.35
	var band := BoxMesh.new()
	band.size = Vector3(3.14, 0.34, 1.74)
	root.add_child(_mesh_node(band, blue, Vector3(0.5, 1.22, 0)))
	var sign := Label3D.new()
	sign.text = "KROGER"
	sign.font_size = 64
	sign.modulate = Color(1, 1, 1)
	sign.outline_size = 12
	sign.outline_modulate = Color(0.04, 0.1, 0.3, 1)
	sign.position = Vector3(0.5, 1.22, 0.9)
	root.add_child(sign)
	var door := BoxMesh.new()
	door.size = Vector3(0.85, 0.7, 0.06)
	root.add_child(_mesh_node(door, _mat(Color(0.25, 0.45, 0.7), 0.2, 0.3), Vector3(0.5, 0.36, 0.88)))
	return root

static func _build_mata_bus() -> Node3D:
	var root := Node3D.new()
	# White body, raised enough that the wheels sit under it and read clearly.
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(0.95, 0.55, 2.2)
	root.add_child(_mesh_node(body_mesh, _mat(Color(0.93, 0.94, 0.95), 0.45, 0.1), Vector3(0, 0.5, 0)))
	# MATA green horizontal stripe wrapping the sides (slightly wider than the
	# body so it visibly stands proud of the white panels).
	var stripe := BoxMesh.new()
	stripe.size = Vector3(1.0, 0.14, 2.1)
	root.add_child(_mesh_node(stripe, _mat(Color(0.08, 0.55, 0.28), 0.5), Vector3(0, 0.42, 0)))
	# Dark side-window band above the stripe.
	var windows := BoxMesh.new()
	windows.size = Vector3(0.97, 0.16, 1.55)
	root.add_child(_mesh_node(windows, _mat(Color(0.12, 0.16, 0.2), 0.25, 0.3), Vector3(0, 0.62, -0.15)))
	# Windshield: protrudes from the front face so it's actually visible.
	var windshield := BoxMesh.new()
	windshield.size = Vector3(0.8, 0.3, 0.07)
	root.add_child(_mesh_node(windshield, _mat(Color(0.14, 0.2, 0.26), 0.2, 0.35), Vector3(0, 0.58, 1.09)))
	# Wheels: pushed out past the body sides so they aren't buried.
	var wheel_mat := _mat(Color(0.05, 0.05, 0.06), 0.9)
	for wx in [-0.5, 0.5]:
		for wz in [-0.78, 0.78]:
			var wheel := CylinderMesh.new()
			wheel.top_radius = 0.17
			wheel.bottom_radius = 0.17
			wheel.height = 0.12
			var w := _mesh_node(wheel, wheel_mat, Vector3(wx, 0.17, wz))
			w.rotation_degrees = Vector3(0, 0, 90)
			root.add_child(w)
	_add_vehicle_lights(root, 1.12, -1.12, 0.28, 0.38)
	return root

static func _build_charger() -> Node3D:
	var root := Node3D.new()
	var body_mat := _mat(Color(0.08, 0.08, 0.1), 0.32, 0.45)
	var trim_mat := _mat(Color(0.55, 0.08, 0.06), 0.42, 0.2)
	var glass_mat := _mat(Color(0.04, 0.09, 0.13), 0.2, 0.5)
	var body := BoxMesh.new()
	body.size = Vector3(0.68, 0.24, 1.22)
	root.add_child(_mesh_node(body, body_mat, Vector3(0, 0.24, 0)))
	var hood := BoxMesh.new()
	hood.size = Vector3(0.66, 0.08, 0.44)
	root.add_child(_mesh_node(hood, trim_mat, Vector3(0, 0.38, 0.32)))
	var cabin := BoxMesh.new()
	cabin.size = Vector3(0.54, 0.18, 0.4)
	root.add_child(_mesh_node(cabin, glass_mat, Vector3(0, 0.47, -0.13)))
	var windshield := BoxMesh.new()
	windshield.size = Vector3(0.52, 0.055, 0.28)
	var ws := _mesh_node(windshield, glass_mat, Vector3(0, 0.5, 0.12))
	ws.rotation.x = 0.48
	root.add_child(ws)
	var rear := BoxMesh.new()
	rear.size = Vector3(0.7, 0.08, 0.25)
	root.add_child(_mesh_node(rear, trim_mat, Vector3(0, 0.36, -0.46)))
	var tag := BoxMesh.new()
	tag.size = Vector3(0.26, 0.09, 0.025)
	root.add_child(_mesh_node(tag, _mat(Color(0.95, 0.9, 0.62), 0.75), Vector3(0, 0.29, -0.625)))
	var wheel_mat := _mat(Color(0.025, 0.025, 0.03), 0.85)
	for wx in [-0.36, 0.36]:
		for wz in [-0.38, 0.4]:
			var wheel := CylinderMesh.new()
			wheel.top_radius = 0.14
			wheel.bottom_radius = 0.14
			wheel.height = 0.1
			var w := _mesh_node(wheel, wheel_mat, Vector3(wx, 0.14, wz))
			w.rotation_degrees = Vector3(0, 0, 90)
			root.add_child(w)
	_add_vehicle_lights(root, 0.63, -0.63, 0.22, 0.26)
	return root

## Pickup truck: cab up front, open bed in back sized so two vaults fit inside
## (carried vaults render IN the bed — see Creature.update_carried_display).
## Bigger than the Altima/Charger, smaller than a MATA bus.
static func _build_truck() -> Node3D:
	var root := Node3D.new()
	var paint := _mat(Color(0.55, 0.35, 0.12), 0.4, 0.35)   # work-truck brown
	var dark := _mat(Color(0.16, 0.14, 0.12), 0.6, 0.2)
	var glass := _mat(Color(0.1, 0.15, 0.2), 0.2, 0.4)
	# Chassis running the full length.
	var chassis := BoxMesh.new()
	chassis.size = Vector3(0.78, 0.22, 1.8)
	root.add_child(_mesh_node(chassis, paint, Vector3(0, 0.24, 0)))
	# Cab at the front (+Z is forward for vehicle meshes).
	var cab := BoxMesh.new()
	cab.size = Vector3(0.72, 0.32, 0.55)
	root.add_child(_mesh_node(cab, paint, Vector3(0, 0.5, 0.55)))
	var windshield := BoxMesh.new()
	windshield.size = Vector3(0.6, 0.2, 0.06)
	root.add_child(_mesh_node(windshield, glass, Vector3(0, 0.54, 0.85)))
	# Open bed: floor + three low walls (rear stays visually open-ish with a
	# shorter tailgate) so cargo inside reads clearly.
	var bed_floor := BoxMesh.new()
	bed_floor.size = Vector3(0.72, 0.05, 1.1)
	root.add_child(_mesh_node(bed_floor, dark, Vector3(0, 0.36, -0.32)))
	for side in [-1.0, 1.0]:
		var wall := BoxMesh.new()
		wall.size = Vector3(0.05, 0.22, 1.1)
		root.add_child(_mesh_node(wall, paint, Vector3(side * 0.365, 0.46, -0.32)))
	var tailgate := BoxMesh.new()
	tailgate.size = Vector3(0.72, 0.18, 0.05)
	root.add_child(_mesh_node(tailgate, paint, Vector3(0, 0.44, -0.87)))
	var bed_front := BoxMesh.new()
	bed_front.size = Vector3(0.72, 0.22, 0.05)
	root.add_child(_mesh_node(bed_front, paint, Vector3(0, 0.46, 0.24)))
	# Wheels — chunkier than a sedan's.
	var wheel_mat := _mat(Color(0.05, 0.05, 0.06), 0.9)
	for wx in [-0.4, 0.4]:
		for wz in [-0.58, 0.62]:
			var wheel := CylinderMesh.new()
			wheel.top_radius = 0.17
			wheel.bottom_radius = 0.17
			wheel.height = 0.12
			var w := _mesh_node(wheel, wheel_mat, Vector3(wx, 0.17, wz))
			w.rotation_degrees = Vector3(0, 0, 90)
			root.add_child(w)
	_add_vehicle_lights(root, 0.92, -0.9, 0.22, 0.28)
	return root

## ATM kiosk: freestanding cash machine. Not shapeshiftable — ram it with any
## vehicle and it bursts open (3 money bags), then reseeds the next day.
static func _build_karen() -> Node3D:
	# Boxy white luxury suburban SUV — unmistakable next to the rusty Altima
	# or the dark Charger: tall cabin, roof rails, chrome grille, chunky wheels.
	var root := Node3D.new()
	var white := _mat(Color(0.93, 0.93, 0.94), 0.28, 0.35)
	var glass := _mat(Color(0.05, 0.07, 0.09, 0.92), 0.12, 0.55)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var chrome := _mat(Color(0.72, 0.74, 0.76), 0.25, 0.8)
	var black := _mat(Color(0.08, 0.08, 0.09), 0.45, 0.2)
	# Tall boxy body.
	var body := BoxMesh.new()
	body.size = Vector3(0.82, 0.42, 1.32)
	root.add_child(_mesh_node(body, white, Vector3(0, 0.42, 0)))
	# Dark tinted glass cabin, slightly inset.
	var cabin := BoxMesh.new()
	cabin.size = Vector3(0.72, 0.32, 0.72)
	root.add_child(_mesh_node(cabin, glass, Vector3(0, 0.76, -0.06)))
	# Tinted rear window.
	var rear_win := BoxMesh.new()
	rear_win.size = Vector3(0.66, 0.22, 0.05)
	root.add_child(_mesh_node(rear_win, glass, Vector3(0, 0.74, -0.44)))
	# Windshield rake.
	var windshield := BoxMesh.new()
	windshield.size = Vector3(0.68, 0.22, 0.06)
	var ws := _mesh_node(windshield, glass, Vector3(0, 0.74, 0.32))
	ws.rotation.x = 0.35
	root.add_child(ws)
	# Silver roof rails / rack.
	for x in [-0.28, 0.28]:
		var rail := BoxMesh.new()
		rail.size = Vector3(0.04, 0.04, 0.7)
		root.add_child(_mesh_node(rail, chrome, Vector3(x, 0.96, -0.04)))
	for z in [-0.22, 0.14]:
		var bar := BoxMesh.new()
		bar.size = Vector3(0.58, 0.025, 0.03)
		root.add_child(_mesh_node(bar, chrome, Vector3(0, 0.99, z)))
	# Front grille + chrome bumper.
	var grille := BoxMesh.new()
	grille.size = Vector3(0.42, 0.16, 0.05)
	root.add_child(_mesh_node(grille, black, Vector3(0, 0.36, 0.66)))
	var bumper := BoxMesh.new()
	bumper.size = Vector3(0.84, 0.1, 0.1)
	root.add_child(_mesh_node(bumper, chrome, Vector3(0, 0.2, 0.66)))
	var rear_bump := BoxMesh.new()
	rear_bump.size = Vector3(0.84, 0.1, 0.08)
	root.add_child(_mesh_node(rear_bump, chrome, Vector3(0, 0.2, -0.66)))
	# Chunky wheels.
	var wheel_mat := _mat(Color(0.07, 0.07, 0.08), 0.85)
	for wx in [-0.42, 0.42]:
		for wz in [-0.42, 0.42]:
			var wheel := CylinderMesh.new()
			wheel.top_radius = 0.17
			wheel.bottom_radius = 0.17
			wheel.height = 0.13
			var w := _mesh_node(wheel, wheel_mat, Vector3(wx, 0.17, wz))
			w.rotation_degrees = Vector3(0, 0, 90)
			root.add_child(w)
			var hub := CylinderMesh.new()
			hub.top_radius = 0.07
			hub.bottom_radius = 0.07
			hub.height = 0.14
			var h := _mesh_node(hub, chrome, Vector3(wx, 0.17, wz))
			h.rotation_degrees = Vector3(0, 0, 90)
			root.add_child(h)
	_add_vehicle_lights(root, 0.68, -0.68, 0.36, 0.3)
	return root


static func _build_atm() -> Node3D:
	var root := Node3D.new()
	var shell := _mat(Color(0.16, 0.32, 0.5), 0.45, 0.3)
	var face := _mat(Color(0.75, 0.78, 0.8), 0.5, 0.2)
	# Kiosk body with a slightly wider base plinth.
	var base := BoxMesh.new()
	base.size = Vector3(0.5, 0.12, 0.42)
	root.add_child(_mesh_node(base, _mat(Color(0.25, 0.26, 0.28), 0.8), Vector3(0, 0.06, 0)))
	var body := BoxMesh.new()
	body.size = Vector3(0.42, 0.75, 0.34)
	root.add_child(_mesh_node(body, shell, Vector3(0, 0.5, 0)))
	# Angled top hood.
	var hood := BoxMesh.new()
	hood.size = Vector3(0.44, 0.1, 0.38)
	root.add_child(_mesh_node(hood, shell, Vector3(0, 0.9, 0)))
	# "ATM" sign printed on the hood band, above the screen (not a billboard —
	# it reads like real signage on the kiosk face).
	var atm_sign := Label3D.new()
	atm_sign.text = "ATM"
	atm_sign.font_size = 44
	atm_sign.pixel_size = 0.004
	atm_sign.modulate = Color(1.0, 0.95, 0.55)
	atm_sign.outline_size = 10
	atm_sign.outline_modulate = Color(0.04, 0.09, 0.16)
	atm_sign.position = Vector3(0, 0.9, 0.2)
	root.add_child(atm_sign)
	# Screen + keypad + cash slot on the front face (+Z).
	var screen := BoxMesh.new()
	screen.size = Vector3(0.26, 0.2, 0.03)
	var screen_mat := _scratch_mat(Color(0.15, 0.9, 0.45), 0.25, 0.0)
	screen_mat.emission_enabled = true
	screen_mat.emission = Color(0.15, 1.0, 0.45)
	screen_mat.emission_energy_multiplier = 1.4
	var screen_n := _mesh_node(screen, screen_mat, Vector3(0, 0.68, 0.18))
	screen_n.name = "AtmScreen"
	root.add_child(screen_n)
	var keypad := BoxMesh.new()
	keypad.size = Vector3(0.26, 0.12, 0.03)
	root.add_child(_mesh_node(keypad, face, Vector3(0, 0.48, 0.18)))
	var slot := BoxMesh.new()
	slot.size = Vector3(0.3, 0.05, 0.03)
	root.add_child(_mesh_node(slot, _mat(Color(0.08, 0.08, 0.1), 0.6), Vector3(0, 0.3, 0.18)))
	return root

## BBQ smoker trailer: big black barrel on a trailer frame, offset firebox,
## a tall chimney, and two wheels — reads as "Memphis BBQ rig" at a glance.
static func _build_smoker() -> Node3D:
	var root := Node3D.new()
	var steel := _mat(Color(0.08, 0.08, 0.09), 0.55, 0.35)
	# Trailer frame + hitch bar.
	var frame := BoxMesh.new()
	frame.size = Vector3(0.5, 0.06, 0.85)
	root.add_child(_mesh_node(frame, _mat(Color(0.2, 0.2, 0.22), 0.8, 0.2), Vector3(0, 0.22, 0.05)))
	var hitch := BoxMesh.new()
	hitch.size = Vector3(0.08, 0.06, 0.35)
	root.add_child(_mesh_node(hitch, _mat(Color(0.25, 0.25, 0.27), 0.8, 0.2), Vector3(0, 0.22, -0.5)))
	# Main barrel (horizontal along the trailer).
	var barrel := CylinderMesh.new()
	barrel.top_radius = 0.24
	barrel.bottom_radius = 0.24
	barrel.height = 0.7
	var b := _mesh_node(barrel, steel, Vector3(0, 0.48, 0.08))
	b.rotation_degrees = Vector3(90, 0, 0)
	root.add_child(b)
	# Offset firebox at the back + hidden ember (lit while cooking).
	var firebox := BoxMesh.new()
	firebox.size = Vector3(0.3, 0.3, 0.28)
	root.add_child(_mesh_node(firebox, steel, Vector3(0, 0.36, 0.52)))
	var ember_mat := _scratch_mat(Color(1.0, 0.35, 0.08), 0.3)
	ember_mat.emission_enabled = true
	ember_mat.emission = Color(1.0, 0.4, 0.08)
	ember_mat.emission_energy_multiplier = 2.2
	var ember_mesh := BoxMesh.new()
	ember_mesh.size = Vector3(0.18, 0.08, 0.16)
	var ember := _mesh_node(ember_mesh, ember_mat, Vector3(0, 0.28, 0.52))
	ember.name = "SmokerEmber"
	ember.visible = false
	root.add_child(ember)
	# Chimney with a red-hot lid handle accent.
	var chimney := CylinderMesh.new()
	chimney.top_radius = 0.05
	chimney.bottom_radius = 0.05
	chimney.height = 0.45
	root.add_child(_mesh_node(chimney, steel, Vector3(0, 0.85, 0.45)))
	var handle := BoxMesh.new()
	handle.size = Vector3(0.4, 0.04, 0.06)
	root.add_child(_mesh_node(handle, _mat(Color(0.65, 0.15, 0.1), 0.6), Vector3(0, 0.74, 0.08)))
	# Wheels.
	var wheel_mat := _mat(Color(0.05, 0.05, 0.06), 0.9)
	for wx in [-0.28, 0.28]:
		var wheel := CylinderMesh.new()
		wheel.top_radius = 0.14
		wheel.bottom_radius = 0.14
		wheel.height = 0.09
		var w := _mesh_node(wheel, wheel_mat, Vector3(wx, 0.14, 0.15))
		w.rotation_degrees = Vector3(0, 0, 90)
		root.add_child(w)
	return root

static func set_smoker_cooking(root: Node3D, cooking: bool) -> void:
	if root == null or not is_instance_valid(root):
		return
	var ember := root.find_child("SmokerEmber", true, false) as MeshInstance3D
	if ember:
		ember.visible = cooking
	root.set_meta("smoker_cooking", cooking)


static func _build_money_stack(tint: Color = Color(0.45, 0.78, 0.38)) -> Node3D:
	var root := Node3D.new()
	var col := tint
	if is_equal_approx(tint.r, 0.6) and is_equal_approx(tint.g, 0.6) and is_equal_approx(tint.b, 0.6):
		col = Color(0.45, 0.78, 0.38)
	var mat := _scratch_mat(col, 0.55)
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 0.35
	for i in 3:
		var bill := BoxMesh.new()
		bill.size = Vector3(0.32, 0.04, 0.18)
		var mi := _mesh_node(bill, mat, Vector3(0, 0.06 + i * 0.045, 0))
		mi.rotation_degrees = Vector3(0, float(i) * 8.0, 0)
		root.add_child(mi)
	return root

static func _build_cargo_crate() -> Node3D:
	var root := Node3D.new()
	var purple := _scratch_mat(Color(0.38, 0.14, 0.62), 0.45, 0.1)
	purple.emission_enabled = true
	purple.emission = Color(0.3, 0.08, 0.5)
	purple.emission_energy_multiplier = 0.25
	var box := BoxMesh.new()
	box.size = Vector3(0.52, 0.38, 0.4)
	root.add_child(_mesh_node(box, purple, Vector3(0, 0.22, 0)))
	var orange := _scratch_mat(Color(1.0, 0.5, 0.1), 0.4)
	orange.emission_enabled = true
	orange.emission = Color(1.0, 0.45, 0.08)
	orange.emission_energy_multiplier = 0.7
	var band := BoxMesh.new()
	band.size = Vector3(0.54, 0.07, 0.42)
	root.add_child(_mesh_node(band, orange, Vector3(0, 0.22, 0)))
	var lid := BoxMesh.new()
	lid.size = Vector3(0.54, 0.05, 0.42)
	root.add_child(_mesh_node(lid, _mat(Color(0.28, 0.1, 0.48), 0.5), Vector3(0, 0.43, 0)))
	# Beacon glint on the lid so crates pop from a distance.
	var nub := SphereMesh.new()
	nub.radius = 0.05
	nub.height = 0.1
	var glint_mat := _scratch_mat(Color(1.0, 0.7, 0.2), 0.25)
	glint_mat.emission_enabled = true
	glint_mat.emission = Color(1.0, 0.75, 0.25)
	glint_mat.emission_energy_multiplier = 1.8
	root.add_child(_mesh_node(nub, glint_mat, Vector3(0, 0.52, 0)))
	return root

static func _build_money_bag() -> Node3D:
	var root := Node3D.new()
	var bag := SphereMesh.new()
	bag.radius = 0.22
	bag.height = 0.38
	root.add_child(_mesh_node(bag, _mat(Color(0.72, 0.55, 0.18), 0.75), Vector3(0, 0.22, 0)))
	var tie := BoxMesh.new()
	tie.size = Vector3(0.12, 0.06, 0.12)
	root.add_child(_mesh_node(tie, _mat(Color(0.35, 0.22, 0.08)), Vector3(0, 0.38, 0)))
	return root

static func _build_vault(tint: Color = Color(0.28, 0.32, 0.38)) -> Node3D:
	var root := Node3D.new()
	var steel_col := tint if not (is_equal_approx(tint.r, 0.6) and is_equal_approx(tint.g, 0.6)) else Color(0.28, 0.32, 0.38)
	var steel := _mat(steel_col, 0.35, 0.55)
	var brass := _mat(Color(0.85, 0.72, 0.2), 0.3, 0.6)
	var box := BoxMesh.new()
	box.size = Vector3(0.55, 0.55, 0.55)
	root.add_child(_mesh_node(box, steel, Vector3(0, 0.28, 0)))
	# Door slab standing proud of the front face, with a brass frame line.
	var door := BoxMesh.new()
	door.size = Vector3(0.42, 0.42, 0.04)
	root.add_child(_mesh_node(door, _mat(Color(0.22, 0.26, 0.32), 0.35, 0.6), Vector3(0, 0.28, 0.29)))
	# Round handle wheel you'd spin to open it: brass ring + hub + 4 spokes.
	var ring := TorusMesh.new()
	ring.inner_radius = 0.085
	ring.outer_radius = 0.115
	var r := _mesh_node(ring, brass, Vector3(0, 0.28, 0.33))
	r.rotation_degrees = Vector3(90, 0, 0)
	root.add_child(r)
	var hub := CylinderMesh.new()
	hub.top_radius = 0.035
	hub.bottom_radius = 0.035
	hub.height = 0.07
	var hb := _mesh_node(hub, brass, Vector3(0, 0.28, 0.33))
	hb.rotation_degrees = Vector3(90, 0, 0)
	root.add_child(hb)
	for i in 4:
		var spoke := BoxMesh.new()
		spoke.size = Vector3(0.2, 0.025, 0.025)
		var s := _mesh_node(spoke, brass, Vector3(0, 0.28, 0.33))
		s.rotation_degrees = Vector3(0, 0, 45.0 * float(i))
		root.add_child(s)
	# Small combination dial up on top, off to the side of the wheel.
	var dial := CylinderMesh.new()
	dial.top_radius = 0.06
	dial.bottom_radius = 0.06
	dial.height = 0.035
	var d := _mesh_node(dial, brass, Vector3(0.17, 0.45, 0.3))
	d.rotation_degrees = Vector3(90, 0, 0)
	root.add_child(d)
	return root

## Animate quadruped legs on meshes built by _build_tiger / _build_bear.
## `amount` 0 = idle, 1 = full stride.
static func quadruped_yaw(move: Vector2) -> float:
	if move.length_squared() < 0.0001:
		return 0.0
	# Meshes face -Z at yaw 0; add PI so the head leads the walk direction.
	return atan2(move.x, move.y) + PI

static func animate_quadruped(root: Node3D, phase: float, amount: float) -> void:
	if root == null or amount <= 0.01:
		return
	var swing := sin(phase) * 0.55 * amount
	for leg_name in ["LegFL", "LegFR", "LegBL", "LegBR"]:
		var leg := root.get_node_or_null(leg_name) as MeshInstance3D
		if leg == null:
			continue
		var front: bool = leg_name.contains("F")
		var phase_off := PI if front else 0.0
		leg.rotation.x = sin(phase + phase_off) * swing

static func _leg_node(pos: Vector3, color: Color, thick := 0.06, tall := 0.22) -> MeshInstance3D:
	var leg_mesh := CylinderMesh.new()
	leg_mesh.top_radius = thick
	leg_mesh.bottom_radius = thick * 0.85
	leg_mesh.height = tall
	var leg := _mesh_node(leg_mesh, _mat(color), pos + Vector3(0, tall * 0.5, 0))
	leg.name = "Leg"
	return leg

static func _build_tiger() -> Node3D:
	var root := Node3D.new()
	var orange := _mat(Color(0.92, 0.48, 0.12), 0.75)
	var stripe := _mat(Color(0.08, 0.05, 0.04), 0.95)
	# Slim body — noticeably smaller than the bear.
	var body := BoxMesh.new()
	body.size = Vector3(0.26, 0.16, 0.48)
	root.add_child(_mesh_node(body, orange, Vector3(0, 0.22, 0.0)))
	var head := BoxMesh.new()
	head.size = Vector3(0.16, 0.14, 0.18)
	root.add_child(_mesh_node(head, orange, Vector3(0, 0.28, -0.28)))
	# Vertical stripes along the body.
	for i in 5:
		var s := BoxMesh.new()
		s.size = Vector3(0.03, 0.14, 0.44)
		root.add_child(_mesh_node(s, stripe, Vector3(-0.1 + i * 0.05, 0.22, 0.0)))
	for i in 3:
		var hs := BoxMesh.new()
		hs.size = Vector3(0.025, 0.1, 0.06)
		root.add_child(_mesh_node(hs, stripe, Vector3(-0.06 + i * 0.06, 0.28, -0.26)))
	var tail := BoxMesh.new()
	tail.size = Vector3(0.04, 0.04, 0.16)
	var tail_n := _mesh_node(tail, orange, Vector3(0, 0.24, 0.26))
	tail_n.rotation.x = 0.2
	root.add_child(tail_n)
	var leg_defs := [
		["LegFL", Vector3(-0.1, 0.0, -0.14)],
		["LegFR", Vector3(0.1, 0.0, -0.14)],
		["LegBL", Vector3(-0.1, 0.0, 0.12)],
		["LegBR", Vector3(0.1, 0.0, 0.12)],
	]
	for def in leg_defs:
		var leg := _leg_node(def[1], Color(0.92, 0.48, 0.12), 0.045, 0.28)
		leg.name = def[0]
		root.add_child(leg)
	return root

static func _build_bear() -> Node3D:
	var root := Node3D.new()
	var brown := _mat(Color(0.4, 0.26, 0.14), 0.85)
	var body := BoxMesh.new()
	body.size = Vector3(0.5, 0.32, 0.56)
	root.add_child(_mesh_node(body, brown, Vector3(0, 0.32, 0.0)))
	var head := SphereMesh.new()
	head.radius = 0.17
	head.height = 0.28
	root.add_child(_mesh_node(head, brown, Vector3(0, 0.46, -0.32)))
	var snout := BoxMesh.new()
	snout.size = Vector3(0.11, 0.09, 0.1)
	root.add_child(_mesh_node(snout, _mat(Color(0.32, 0.2, 0.1)), Vector3(0, 0.42, -0.44)))
	var leg_defs := [
		["LegFL", Vector3(-0.18, 0.0, -0.17)],
		["LegFR", Vector3(0.18, 0.0, -0.17)],
		["LegBL", Vector3(-0.18, 0.0, 0.15)],
		["LegBR", Vector3(0.18, 0.0, 0.15)],
	]
	for def in leg_defs:
		var leg := _leg_node(def[1], Color(0.4, 0.26, 0.14), 0.08, 0.26)
		leg.name = def[0]
		root.add_child(leg)
	return root

# ---------------------------------------------------------------------------
# Humans (Slice 9): parameterized so seeded NPCs come in randomized variations.
# Bipeds face -Z at yaw 0 (same convention as the quadrupeds / quadruped_yaw).
# ---------------------------------------------------------------------------

const HUMAN_SKIN_TONES: Array = [
	Color(0.94, 0.80, 0.68), Color(0.87, 0.68, 0.52), Color(0.72, 0.52, 0.36),
	Color(0.55, 0.38, 0.26), Color(0.42, 0.28, 0.18),
]
const HUMAN_SHIRT_COLORS: Array = [
	Color(0.85, 0.2, 0.2), Color(0.2, 0.4, 0.85), Color(0.15, 0.6, 0.3),
	Color(0.9, 0.75, 0.15), Color(0.6, 0.25, 0.7), Color(0.9, 0.5, 0.15),
	Color(0.92, 0.92, 0.9), Color(0.15, 0.15, 0.18), Color(0.95, 0.55, 0.75),
]
const HUMAN_PANTS_COLORS: Array = [
	Color(0.2, 0.28, 0.48), Color(0.12, 0.12, 0.14), Color(0.62, 0.55, 0.4),
	Color(0.35, 0.35, 0.38), Color(0.3, 0.2, 0.14),
]
const HUMAN_SHOE_COLORS: Array = [
	Color(0.92, 0.92, 0.92), Color(0.1, 0.1, 0.12), Color(0.75, 0.15, 0.15),
	Color(0.25, 0.3, 0.55),
]
const HUMAN_HAIR_COLORS: Array = [
	Color(0.08, 0.06, 0.05), Color(0.3, 0.18, 0.08), Color(0.78, 0.62, 0.28),
	Color(0.5, 0.2, 0.1),
]

static func random_human_params() -> Dictionary:
	var female := randf() < 0.5
	return {
		"female": female,
		# Roughly a third of the women hit the town in a crop top + short skirt.
		"skimpy": female and randf() < 0.35,
		"skin": HUMAN_SKIN_TONES.pick_random(),
		"shirt": HUMAN_SHIRT_COLORS.pick_random(),
		"pants": HUMAN_PANTS_COLORS.pick_random(),
		"shoes": HUMAN_SHOE_COLORS.pick_random(),
		"hair": HUMAN_HAIR_COLORS.pick_random(),
	}

## Limb pivot: a Node3D at the joint (hip/shoulder) whose children hang below,
## so rotation.x swings the whole limb naturally (walk cycle / panic wave).
static func _limb(pivot_pos: Vector3, length: float, thick: float, mat: StandardMaterial3D) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = pivot_pos
	var seg := CylinderMesh.new()
	seg.top_radius = thick
	seg.bottom_radius = thick * 0.85
	seg.height = length
	pivot.add_child(_mesh_node(seg, mat, Vector3(0, -length * 0.5, 0)))
	return pivot

static func build_human(p: Dictionary) -> Node3D:
	var root := Node3D.new()
	var female: bool = p.get("female", false)
	var skimpy: bool = p.get("skimpy", false)
	var skin := _mat(p.get("skin", HUMAN_SKIN_TONES[0]) as Color, 0.85)
	var shirt := _mat(p.get("shirt", HUMAN_SHIRT_COLORS[0]) as Color, 0.9)
	var pants := _mat(p.get("pants", HUMAN_PANTS_COLORS[0]) as Color, 0.9)
	var shoes := _mat(p.get("shoes", HUMAN_SHOE_COLORS[0]) as Color, 0.7)
	var hair := _mat(p.get("hair", HUMAN_HAIR_COLORS[0]) as Color, 0.95)

	var hip_y := 0.34
	var shoulder_y := 0.60
	var torso_w := 0.20 if female else 0.26

	# Legs pivot at the hip. Skimpy outfit = bare legs, otherwise pants-colored.
	var leg_mat := skin if skimpy else pants
	for side in [-1.0, 1.0]:
		var leg := _limb(Vector3(side * 0.06, hip_y, 0), 0.30, 0.038, leg_mat)
		leg.name = "LegL" if side < 0.0 else "LegR"
		var shoe := BoxMesh.new()
		shoe.size = Vector3(0.07, 0.045, 0.11)
		leg.add_child(_mesh_node(shoe, shoes, Vector3(0, -0.315, -0.015)))
		root.add_child(leg)

	# Torso. Skimpy = bare midriff + crop top + short skirt; otherwise one shirt.
	if skimpy:
		var midriff := BoxMesh.new()
		midriff.size = Vector3(torso_w * 0.9, 0.10, 0.12)
		root.add_child(_mesh_node(midriff, skin, Vector3(0, hip_y + 0.05, 0)))
		var crop := BoxMesh.new()
		crop.size = Vector3(torso_w, 0.15, 0.13)
		root.add_child(_mesh_node(crop, shirt, Vector3(0, hip_y + 0.185, 0)))
		var skirt := BoxMesh.new()
		skirt.size = Vector3(torso_w + 0.06, 0.09, 0.17)
		root.add_child(_mesh_node(skirt, pants, Vector3(0, hip_y - 0.03, 0)))
	else:
		var torso := BoxMesh.new()
		torso.size = Vector3(torso_w, 0.26, 0.13)
		root.add_child(_mesh_node(torso, shirt, Vector3(0, hip_y + 0.13, 0)))

	# Arms pivot at the shoulder (sleeve + skin hand).
	for side in [-1.0, 1.0]:
		var arm := _limb(Vector3(side * (torso_w * 0.5 + 0.035), shoulder_y, 0), 0.26, 0.032,
			skin if skimpy else shirt)
		arm.name = "ArmL" if side < 0.0 else "ArmR"
		var hand := SphereMesh.new()
		hand.radius = 0.034
		hand.height = 0.068
		arm.add_child(_mesh_node(hand, skin, Vector3(0, -0.27, 0)))
		root.add_child(arm)

	# Head + nose (nose marks the -Z facing side).
	var head := SphereMesh.new()
	head.radius = 0.085
	head.height = 0.17
	root.add_child(_mesh_node(head, skin, Vector3(0, 0.71, 0)))
	var nose := BoxMesh.new()
	nose.size = Vector3(0.025, 0.03, 0.03)
	root.add_child(_mesh_node(nose, skin, Vector3(0, 0.71, -0.09)))

	# Hair: shared male cut (short cap) vs shared female cut (cap + long back).
	var cap := SphereMesh.new()
	cap.radius = 0.09
	cap.height = 0.1
	root.add_child(_mesh_node(cap, hair, Vector3(0, 0.755, 0.008)))
	if female:
		var mane := BoxMesh.new()
		mane.size = Vector3(0.15, 0.2, 0.05)
		root.add_child(_mesh_node(mane, hair, Vector3(0, 0.64, 0.08)))
	return root

## Walk / panic animation for the biped rig built above.
## amount 0..1 scales the swing; panic raises both arms and waves them.
static func animate_biped(root: Node3D, phase: float, amount: float, panic := false) -> void:
	if root == null:
		return
	var swing := sin(phase) * 0.7 * amount
	for limb_name in ["LegL", "LegR", "ArmL", "ArmR"]:
		var limb := root.get_node_or_null(limb_name) as Node3D
		if limb == null:
			continue
		var left: bool = limb_name.ends_with("L")
		var is_arm: bool = limb_name.begins_with("Arm")
		if is_arm and panic:
			# Arms straight up, waving side to side in alternating phase.
			limb.rotation.x = PI * 0.95
			limb.rotation.z = sin(phase * 1.6 + (0.0 if left else PI)) * 0.3
			continue
		limb.rotation.z = 0.0
		# Opposite legs swing together; arms counter-swing their own side's leg.
		var flip := 1.0 if left else -1.0
		limb.rotation.x = swing * flip * (-0.65 if is_arm else 1.0)

static func _build_trash() -> Node3D:
	var root := Node3D.new()
	var pile := SphereMesh.new()
	pile.radius = 0.32
	pile.height = 0.44
	root.add_child(_mesh_node(pile, _mat(Color(0.28, 0.26, 0.22), 0.95), Vector3(0, 0.18, 0)))
	var bag := BoxMesh.new()
	bag.size = Vector3(0.3, 0.28, 0.28)
	var b := _mesh_node(bag, _mat(Color(0.1, 0.1, 0.12), 0.7), Vector3(0.18, 0.16, 0.1))
	b.rotation_degrees = Vector3(0, 25, 12)
	root.add_child(b)
	return root
