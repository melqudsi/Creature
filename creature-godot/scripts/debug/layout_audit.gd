extends SceneTree

## Headless street-hygiene audit (Dec 5). Fails (exit code 1) if anything
## decorative, solid or seeded would sit on a road, if roads crowd each other
## or cut the Pyramid plaza, or if the Zoo overlaps asphalt.
##   godot --headless --path creature-godot -s res://scripts/debug/layout_audit.gd

var _problems: PackedStringArray = PackedStringArray()
var _notes: PackedStringArray = PackedStringArray()

func _init() -> void:
	_check_roads()
	_check_static_scenery()
	_check_landmarks()
	_check_seeds()
	_check_dressing()
	_check_zoo()
	for n in _notes:
		print("[audit] ", n)
	if _problems.is_empty():
		print("[audit] PASS — no props, scenery or seeds on roads")
		quit(0)
	else:
		for p in _problems:
			print("[audit] FAIL ", p)
		print("[audit] %d problem(s)" % _problems.size())
		quit(1)


func _fail(msg: String) -> void:
	if _problems.size() < 400:
		_problems.append(msg)


func _roads() -> Array:
	var out: Array = []
	for r in MemphisLayout.ROADS:
		if str(r["kind"]) != "bridge":
			out.append(r)
	return out


func _check_roads() -> void:
	var roads := _roads()
	for r in roads:
		var rect: Rect2i = r["rect"]
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				if MemphisLayout.is_pyramid_plaza(Vector2i(x, y)):
					_fail("road %s %s cuts the Pyramid plaza" % [r["name"], rect])
					break
	# Parallel roads must not sit 0–2 tiles apart along a real stretch (an
	# overlap of <= 2 tiles is just two roads meeting the same cross street).
	for i in roads.size():
		for j in range(i + 1, roads.size()):
			var a: Rect2i = roads[i]["rect"]
			var b: Rect2i = roads[j]["rect"]
			var ha := a.size.x >= a.size.y
			var hb := b.size.x >= b.size.y
			if ha != hb:
				continue
			var overlap: int
			var gap: int
			if ha:
				overlap = mini(a.end.x, b.end.x) - maxi(a.position.x, b.position.x)
				gap = maxi(a.position.y, b.position.y) - mini(a.end.y, b.end.y)
			else:
				overlap = mini(a.end.y, b.end.y) - maxi(a.position.y, b.position.y)
				gap = maxi(a.position.x, b.position.x) - mini(a.end.x, b.end.x)
			if overlap > 2 and gap >= 0 and gap <= 2:
				_fail("roads %s %s and %s %s run %d tile(s) apart" % [roads[i]["name"], a, roads[j]["name"], b, gap])
	_notes.append("roads: %d segments checked" % roads.size())


func _tile_bad(t: Vector2i) -> String:
	if MemphisLayout.is_road(t):
		return "road"
	if MemphisLayout.is_water(t):
		return "water"
	return ""


func _check_static_scenery() -> void:
	var groups := {
		"tree": MemphisLayout.tree_tiles(),
		"house": MemphisLayout.house_tiles(),
		"tower": MemphisLayout.tower_tiles(),
		"shop": MemphisLayout.shop_tiles(),
		"landmark solid": MemphisLayout.landmark_solid_tiles(),
	}
	for g in groups.keys():
		for t in groups[g]:
			var why := _tile_bad(t)
			if not why.is_empty():
				_fail("%s at %s sits on %s" % [g, t, why])
			elif MemphisLayout.is_pyramid_plaza(t) and g != "landmark solid":
				_fail("%s at %s sits in the Pyramid plaza" % [g, t])
	_notes.append("scenery: %d trees, %d houses, %d towers, %d shops" % [
		MemphisLayout.tree_tiles().size(), MemphisLayout.house_tiles().size(),
		MemphisLayout.tower_tiles().size(), MemphisLayout.shop_tiles().size()])


func _rect_hits_road(rect: Rect2i) -> bool:
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if MemphisLayout.is_road(Vector2i(x, y)):
				return true
	return false


func _check_landmarks() -> void:
	var named := {
		"UofM": MemphisLayout.UOFM_RECT, "Zoo": MemphisLayout.ZOO_RECT,
		"Overton Park": MemphisLayout.OVERTON_RECT, "Shelby Farms": MemphisLayout.SHELBY_RECT,
		"Airport": MemphisLayout.AIRPORT_RECT, "Tom Lee Park": MemphisLayout.TOM_LEE_RECT,
	}
	for n in named.keys():
		if _rect_hits_road(named[n]):
			_fail("landmark %s %s overlaps a road" % [n, named[n]])
	for site in MemphisLayout.KROGER_SITES:
		var lot := Rect2i(site + Vector2i(-1, 1), Vector2i(5, 2))
		var box := Rect2i(site, Vector2i(2, 1))
		if _rect_hits_road(lot) or _rect_hits_road(box):
			_fail("Kroger at %s (box/lot) overlaps a road" % site)


func _check_seed_list(label: String, entries: Array) -> void:
	var blocked := MemphisLayout.blocked_tiles()
	for e in entries:
		var key := str(e.get("key", ""))
		var tile: Vector2 = e["tile"]
		var t := Vector2i(int(floor(tile.x)), int(floor(tile.y)))
		if MemphisLayout.ROAD_OK_TYPES.has(key):
			# Hazards are meant to sit in a lane (old-world Dump props excepted).
			if not MemphisLayout.is_road(t) and not MemphisLayout.OLD_WORLD_RECT.has_point(t) \
					and not GameConfig.LANDFILL_RECT.has_point(t):
				_notes.append("%s: %s at %s is not on a road" % [label, key, t])
			continue
		if not MemphisLayout.object_tile_ok(key, tile):
			var why := _tile_bad(t)
			if why.is_empty():
				why = "plaza" if MemphisLayout.is_pyramid_plaza(t) else ("solid tile" if blocked.has(t) else "off map")
			_fail("%s: %s at %s lands on %s" % [label, key, tile, why])


func _check_seeds() -> void:
	# The exact list an offline session spawns (and the live seed's source).
	var fb := GameConfig.fallback_world_objects()
	_check_seed_list("fallback", fb)
	# Raw lists before tidy (info only: how many entries tidy had to move).
	var raw_moves := 0
	for e in GameConfig.city_parked_vehicle_seed_objects() + GameConfig.suburb_parked_vehicle_seed_objects() + GameConfig.slice8_seed_objects():
		if not MemphisLayout.object_tile_ok(str(e["key"]), e["tile"]):
			raw_moves += 1
	_notes.append("seeds: %d fallback entries; %d raw entries needed tidying" % [fb.size(), raw_moves])
	# No parked car inside a fenced park / the Zoo, nothing in an animal habitat.
	for e in fb:
		var et: Vector2 = e["tile"]
		var eti := Vector2i(int(floor(et.x)), int(floor(et.y)))
		if MemphisLayout.PARKED_VEHICLE_TYPES.has(str(e["key"])) and MemphisLayout.in_car_free_park(eti):
			_fail("fallback: %s at %s is parked inside a park" % [e["key"], et])
	# Parked-car slots must be curbside or driveway, never asphalt.
	for slot in GameConfig.city_parked_vehicle_slots():
		if MemphisLayout.is_road(slot):
			_fail("city parked slot %s is on a road" % slot)
	# Random region tiles (money top-up, ATM / prop reseeds) never hit a road.
	seed(12345)
	for r in GameConfig.money_spawn_regions():
		for _i in 40:
			var t := GameConfig.random_open_tile_in_rect(r["rect"] as Rect2i)
			if not MemphisLayout.object_tile_ok("money_stack", t):
				_fail("random_open_tile_in_rect(%s) gave %s" % [r["name"], t])
				break
	for typ in ["altima", "truck", "charger", "karen", "propane", "bbq_grill", "atm"]:
		for _i in 30:
			var t: Vector2 = GameConfig.reseed_tile_for_type(typ, Vector2(45, 40))
			if not MemphisLayout.object_tile_ok(typ, t):
				_fail("reseed_tile_for_type(%s) gave %s" % [typ, t])
				break
	# Curb snapping from the middle of a few roads.
	for p in [Vector2(30.5, 34.5), Vector2(21.5, 30.5), Vector2(89.0, 40.0), Vector2(120.0, 64.5)]:
		var c := MemphisLayout.nearest_curb_tile(p)
		if MemphisLayout.is_road(Vector2i(int(c.x), int(c.y))):
			_fail("nearest_curb_tile(%s) returned asphalt %s" % [p, c])


func _check_dressing() -> void:
	var plan: Array = MemphisLayout.suburb_dressing_plan()
	var kept := 0
	var dropped := 0
	for item in plan:
		var pos: Vector3 = item["pos"]
		var p := Vector2(pos.x, pos.z)
		if MemphisLayout.prop_spot_ok(p, float(item["radius"])):
			kept += 1
			# Belt and braces: a kept prop's center is never on asphalt.
			if MemphisLayout.is_road(Vector2i(int(floor(p.x)), int(floor(p.y)))):
				_fail("dressing %s at %s on a road" % [item["kind"], p])
		else:
			dropped += 1
	_notes.append("dressing: %d props placed, %d dropped by the road guard" % [kept, dropped])
	# Every house's mailbox must be in front (toward its street).
	var facing_bad := 0
	for h in MemphisLayout.house_tiles():
		if not MemphisLayout.is_house_snap_region(MemphisLayout.region_name(Vector2(h))):
			continue
		var d := MemphisLayout.house_face_dir(h)
		var yaw := MemphisLayout.house_face_yaw(h)
		var fwd := Vector3(0, 0, -1).rotated(Vector3.UP, yaw)
		if Vector2(fwd.x, fwd.z).dot(Vector2(d)) < 0.9:
			facing_bad += 1
	if facing_bad > 0:
		_fail("%d houses face away from their street" % facing_bad)


func _check_zoo() -> void:
	var z := MemphisLayout.ZOO_RECT
	for enc in [MemphisLayout.TIGER_ENCLOSURE, MemphisLayout.BEAR_ENCLOSURE, MemphisLayout.ZOO_LAGOON,
			MemphisLayout.ZOO_CROSS_PATH, MemphisLayout.ZOO_WALKWAY, MemphisLayout.ZOO_PLAZA]:
		if not z.encloses(enc):
			_fail("zoo part %s sticks out of ZOO_RECT %s" % [enc, z])
	var blocked := MemphisLayout.blocked_tiles()
	for t in [Vector2i(49, 27), Vector2i(50, 27), Vector2i(49, 24), Vector2i(50, 25)]:
		if blocked.has(t):
			_fail("zoo entry tile %s is blocked" % t)
	var rt := MemphisLayout.zoo_respawn_tile()
	if blocked.has(Vector2i(int(rt.x), int(rt.y))):
		_fail("zoo respawn tile %s is blocked" % rt)
	# The gate must open onto Union (street directly south of the gate row).
	if not MemphisLayout.is_road(MemphisLayout.ZOO_GATE_TILE + Vector2i(0, 1)):
		_fail("zoo gate %s does not open onto a street" % MemphisLayout.ZOO_GATE_TILE)
