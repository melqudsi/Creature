class_name GridNav
extends RefCounted

const NEIGHBORS_8: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]
## Tiles this far (or farther) from a solid are treated as fully clear.
const CLEARANCE_RING := 3


static func in_bounds(tile: Vector2i) -> bool:
	return tile.x >= 0 and tile.y >= 0 and tile.x < GameConfig.MAP_W and tile.y < GameConfig.MAP_H


static func clamp_tile(tile: Vector2i) -> Vector2i:
	return Vector2i(
		clampi(tile.x, 0, GameConfig.MAP_W - 1),
		clampi(tile.y, 0, GameConfig.MAP_H - 1)
	)


static func is_blocked(tile: Vector2i, blocked_tiles: Dictionary, unit_tiles: Dictionary) -> bool:
	if not in_bounds(tile):
		return true
	if blocked_tiles.has(tile):
		return true
	if unit_tiles.has(tile):
		return true
	return false


static func distance(a: Vector2, b: Vector2) -> float:
	return a.distance_to(b)


## Min distance (in tiles) from `tile`'s center to the center of a blocked tile.
## Missing/far solids report CLEARANCE_RING + 0.5 so A* can treat the tile as roomy.
static func tile_clearance(tile: Vector2i, blocked_tiles: Dictionary, clearance_map: Dictionary = {}) -> float:
	if blocked_tiles.has(tile):
		return 0.0
	if not clearance_map.is_empty():
		return float(clearance_map.get(tile, float(CLEARANCE_RING) + 0.5))
	var best := float(CLEARANCE_RING) + 0.5
	for dx in range(-CLEARANCE_RING, CLEARANCE_RING + 1):
		for dy in range(-CLEARANCE_RING, CLEARANCE_RING + 1):
			if dx == 0 and dy == 0:
				continue
			if blocked_tiles.has(tile + Vector2i(dx, dy)):
				var d := Vector2(dx, dy).length()
				if d < best:
					best = d
	return best


## Precompute min-distance-to-solid for every tile within CLEARANCE_RING of a
## blocked cell. Call once per path so A* doesn't rescan a 7x7 every step.
static func build_clearance_map(blocked_tiles: Dictionary) -> Dictionary:
	var m: Dictionary = {}
	for key in blocked_tiles.keys():
		var tile: Vector2i = key
		m[tile] = 0.0
		for dx in range(-CLEARANCE_RING, CLEARANCE_RING + 1):
			for dy in range(-CLEARANCE_RING, CLEARANCE_RING + 1):
				if dx == 0 and dy == 0:
					continue
				var t := tile + Vector2i(dx, dy)
				var d := Vector2(dx, dy).length()
				if not m.has(t) or d < float(m[t]):
					m[t] = d
	return m


## Closest walkable tile whose clearance is at least `want` (used to back a
## car out of a tight driveway / Dump slot before the real path starts).
static func nearest_with_clearance(
	start: Vector2i,
	blocked_tiles: Dictionary,
	unit_tiles: Dictionary,
	want: float
) -> Vector2i:
	if want <= 0.0:
		return start
	var cmap := build_clearance_map(blocked_tiles)
	if tile_clearance(start, blocked_tiles, cmap) + 0.001 >= want and not is_blocked(start, blocked_tiles, unit_tiles):
		return start
	var queue: Array[Vector2i] = [start]
	var visited: Dictionary = {start: true}
	var best := Vector2i(-1, -1)
	var best_cl := -1.0
	var steps := 0
	while not queue.is_empty() and steps < 1600:
		var tile: Vector2i = queue.pop_front()
		steps += 1
		if not is_blocked(tile, blocked_tiles, unit_tiles) or tile == start:
			var cl := tile_clearance(tile, blocked_tiles, cmap)
			if cl + 0.001 >= want:
				return tile
			if cl > best_cl:
				best_cl = cl
				best = tile
		for offset in NEIGHBORS_8:
			if offset.x != 0 and offset.y != 0:
				continue
			var next := tile + offset
			if not in_bounds(next) or visited.has(next):
				continue
			if is_blocked(next, blocked_tiles, unit_tiles) and next != start:
				continue
			visited[next] = true
			queue.append(next)
	return best


static func find_path(
	from: Vector2,
	target: Vector2,
	blocked_tiles: Dictionary,
	unit_tiles: Dictionary,
	clearance: float = 0.0
) -> Array[Vector2]:
	var start := Vector2i(int(round(from.x)), int(round(from.y)))
	var goal := clamp_tile(Vector2i(int(round(target.x)), int(round(target.y))))
	var cmap := build_clearance_map(blocked_tiles) if clearance > 0.0 else {}

	if is_blocked(goal, blocked_tiles, unit_tiles) \
			or (clearance > 0.0 and tile_clearance(goal, blocked_tiles, cmap) + 0.001 < clearance * 0.6):
		if clearance > 0.0:
			goal = nearest_with_clearance(goal, blocked_tiles, unit_tiles, clearance)
		else:
			goal = nearest_walkable(goal, start, blocked_tiles, unit_tiles)
		if goal.x < 0:
			return []

	if start == goal:
		return []

	var open: Array[Vector2i] = [start]
	var open_lookup: Dictionary = {start: true}
	var came_from: Dictionary = {}
	var g_score: Dictionary = {start: 0.0}
	var f_score: Dictionary = {start: _heuristic(start, goal)}

	# Hard cap on expansions (the whole map is MAP_W * MAP_H tiles) so a
	# pathological search can never hang the main thread.
	var expand_budget := GameConfig.MAP_W * GameConfig.MAP_H + 64
	while not open.is_empty() and expand_budget > 0:
		expand_budget -= 1
		var current := _pop_lowest(open, f_score)
		open_lookup.erase(current)

		if current == goal:
			var path := _reconstruct_path(came_from, goal)
			return simplify_path(from, path, blocked_tiles, unit_tiles, clearance, cmap)

		for offset in NEIGHBORS_8:
			var neighbor := current + offset
			if not in_bounds(neighbor):
				continue
			if is_blocked(neighbor, blocked_tiles, unit_tiles) and neighbor != goal:
				continue
			if offset.x != 0 and offset.y != 0:
				if is_blocked(Vector2i(current.x + offset.x, current.y), blocked_tiles, unit_tiles):
					continue
				if is_blocked(Vector2i(current.x, current.y + offset.y), blocked_tiles, unit_tiles):
					continue

			var step_cost := 1.414213562 if offset.x != 0 and offset.y != 0 else 1.0
			if clearance > 0.0:
				var cl := tile_clearance(neighbor, blocked_tiles, cmap)
				if cl < clearance:
					# Prefer roomy tiles (road center) so cars don't clip house
					# corners. Never hard-blocks a lane — a 2-tile street with
					# buildings on both sides stays usable.
					step_cost += (clearance - cl) * 2.4
			var tentative_g: float = g_score[current] + step_cost
			if tentative_g >= g_score.get(neighbor, INF):
				continue

			came_from[neighbor] = current
			g_score[neighbor] = tentative_g
			f_score[neighbor] = tentative_g + _heuristic(neighbor, goal)
			if not open_lookup.has(neighbor):
				open.append(neighbor)
				open_lookup[neighbor] = true

	return []


static func nearest_walkable(
	goal: Vector2i,
	start: Vector2i,
	blocked_tiles: Dictionary,
	unit_tiles: Dictionary
) -> Vector2i:
	if not is_blocked(goal, blocked_tiles, unit_tiles):
		return goal

	var queue: Array[Vector2i] = [goal]
	var visited: Dictionary = {goal: true}
	var best := Vector2i(-1, -1)
	var best_dist := INF

	while not queue.is_empty():
		var tile: Vector2i = queue.pop_front()
		if not is_blocked(tile, blocked_tiles, unit_tiles):
			var dist := Vector2(tile - start).length_squared()
			if dist < best_dist:
				best_dist = dist
				best = tile
			continue
		for offset in NEIGHBORS_8:
			if offset.x != 0 and offset.y != 0:
				continue
			var next := tile + offset
			if not in_bounds(next) or visited.has(next):
				continue
			visited[next] = true
			queue.append(next)

	return best


static func simplify_path(
	from: Vector2,
	path: Array[Vector2],
	blocked_tiles: Dictionary,
	unit_tiles: Dictionary,
	clearance: float = 0.0,
	clearance_map: Dictionary = {}
) -> Array[Vector2]:
	if path.is_empty():
		return path

	var simplified: Array[Vector2] = []
	var anchor_i := Vector2i(int(round(from.x)), int(round(from.y)))
	var index := 0

	while index < path.size():
		var far_index := path.size() - 1
		while far_index > index:
			var far_i := Vector2i(int(round(path[far_index].x)), int(round(path[far_index].y)))
			if has_clear_path(anchor_i, far_i, blocked_tiles, unit_tiles, clearance, clearance_map):
				break
			far_index -= 1
		simplified.append(path[far_index])
		anchor_i = Vector2i(int(round(path[far_index].x)), int(round(path[far_index].y)))
		index = far_index + 1

	return simplified


static func has_clear_path(
	from: Vector2i,
	to: Vector2i,
	blocked_tiles: Dictionary,
	unit_tiles: Dictionary,
	clearance: float = 0.0,
	clearance_map: Dictionary = {}
) -> bool:
	if from == to:
		return true
	# Don't let line-of-sight shortcuts clip a house/tree corner: a vehicle
	# whose radius plus a house radius is ~1.45 tiles will overlap any tile
	# whose center is only 1.0 away from the solid.
	var min_ok := 0.0
	if clearance > 0.0:
		min_ok = minf(clearance, 1.15)
	for tile in _line_tiles(from, to):
		if tile == from or tile == to:
			if clearance > 0.0 and tile != from and tile_clearance(tile, blocked_tiles, clearance_map) + 0.001 < min_ok:
				return false
			continue
		if is_blocked(tile, blocked_tiles, unit_tiles):
			return false
		if clearance > 0.0 and tile_clearance(tile, blocked_tiles, clearance_map) + 0.001 < min_ok:
			return false
	return true


static func _line_tiles(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	var x := from.x
	var y := from.y
	var dx := absi(to.x - from.x)
	var dy := absi(to.y - from.y)
	var sx := 1 if to.x > from.x else -1
	var sy := 1 if to.y > from.y else -1
	var err := dx - dy
	# Bresenham visits at most dx + dy + 1 tiles; cap it so bad input can never
	# spin the main thread.
	var guard := dx + dy + 2
	while guard > 0:
		guard -= 1
		tiles.append(Vector2i(x, y))
		if x == to.x and y == to.y:
			break
		var e2 := err * 2
		if e2 > -dy:
			err -= dy
			x += sx
		if e2 < dx:
			err += dx
			y += sy
	return tiles


static func _heuristic(a: Vector2i, b: Vector2i) -> float:
	return Vector2(a - b).length()


static func _reconstruct_path(came_from: Dictionary, goal: Vector2i) -> Array[Vector2]:
	var path: Array[Vector2] = []
	var current := goal
	# A cycle in came_from would loop forever; a real path never has more steps
	# than came_from has entries.
	var guard := came_from.size() + 1
	while came_from.has(current) and guard > 0:
		guard -= 1
		path.push_front(Vector2(current))
		current = came_from[current]
	return path


static func _pop_lowest(open: Array[Vector2i], f_score: Dictionary) -> Vector2i:
	var best_index := 0
	var best_score: float = f_score.get(open[0], INF)
	for i in range(1, open.size()):
		var score: float = f_score.get(open[i], INF)
		if score < best_score:
			best_score = score
			best_index = i
	var node: Vector2i = open[best_index]
	open.remove_at(best_index)
	return node


# Legacy helper — prefer find_path().
static func step_toward(
	from: Vector2,
	target: Vector2,
	blocked_tiles: Dictionary,
	unit_tiles: Dictionary,
	clearance: float = 0.0
) -> Vector2i:
	var path := find_path(from, target, blocked_tiles, unit_tiles, clearance)
	if path.is_empty():
		return Vector2i(int(round(from.x)), int(round(from.y)))
	var next := path[0]
	return Vector2i(int(round(next.x)), int(round(next.y)))