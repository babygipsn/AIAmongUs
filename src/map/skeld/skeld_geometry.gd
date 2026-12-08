class_name SkeldGeometry
extends RefCounted
## Accurate-topology continuous Skeld: rooms as rectangles connected by L-shaped
## corridors, with connections matching the real map. One source of truth for
## rendering, movement, wall collision, and light occlusion.
##
## Navigation is waypoint-based (no NavigationServer needed): corridors are
## generated so a straight center→corner→center path always lies inside the
## walkable union, which keeps AI movement valid and fully headless-testable.

const CORRIDOR_W := 78.0

# room -> [x, y, w, h] (top-left + size), in a ~2400x1360 world.
const ROOMS := {
	"Reactor":        [120, 560, 260, 300],
	"UpperEngine":    [430, 380, 260, 200],
	"LowerEngine":    [430, 860, 260, 200],
	"Security":       [520, 645, 170, 150],
	"MedBay":         [760, 430, 220, 190],
	"Cafeteria":      [1000, 250, 320, 260],
	"Weapons":        [1470, 290, 250, 190],
	"O2":             [1600, 560, 190, 170],
	"Navigation":     [2020, 560, 230, 190],
	"Admin":          [1140, 690, 220, 160],
	"Storage":        [1010, 940, 280, 240],
	"Electrical":     [700, 980, 220, 200],
	"Shields":        [1520, 980, 250, 200],
	"Communications": [1300, 1120, 220, 160],
}

# Connections that match the real Skeld topology.
const ADJ := {
	"Reactor":        ["UpperEngine", "LowerEngine", "Security"],
	"UpperEngine":    ["Reactor", "MedBay", "Security"],
	"LowerEngine":    ["Reactor", "Electrical", "Security"],
	"Security":       ["Reactor", "UpperEngine", "LowerEngine"],
	"MedBay":         ["UpperEngine", "Cafeteria"],
	"Electrical":     ["LowerEngine", "Storage"],
	"Cafeteria":      ["MedBay", "Weapons", "Admin", "Storage"],
	"Weapons":        ["Cafeteria", "O2", "Navigation"],
	"O2":             ["Weapons", "Navigation"],
	"Navigation":     ["Weapons", "O2", "Shields"],
	"Admin":          ["Cafeteria", "Storage"],
	"Storage":        ["Cafeteria", "Admin", "Electrical", "Communications", "Shields"],
	"Shields":        ["Navigation", "Communications", "Storage"],
	"Communications": ["Storage", "Shields"],
}

const SPAWN_ROOM := "Cafeteria"
const WORLD_SIZE := Vector2(2400, 1360)

static func all_rooms() -> Array:
	return ROOMS.keys()

static func rect_of(room: String) -> Rect2:
	var r: Array = ROOMS[room]
	return Rect2(r[0], r[1], r[2], r[3])

static func center_of(room: String) -> Vector2:
	return rect_of(room).get_center()

static func neighbors(room: String) -> Array:
	return ADJ.get(room, [])

static func room_at(pos: Vector2) -> String:
	for room in ROOMS:
		if rect_of(room).has_point(pos):
			return room
	return ""

# Deterministic task-point positions inside a room.
static func task_point(room: String, index: int) -> Vector2:
	var rect := rect_of(room)
	var cols := 2
	var col := index % cols
	var row := index / cols
	var x := rect.position.x + rect.size.x * (0.3 + 0.4 * float(col))
	var y := rect.position.y + rect.size.y * (0.35 + 0.3 * float(row % 2))
	return Vector2(x, y)

static func task_slots(_room: String) -> int:
	return 2

# --- Corridors / navigation -------------------------------------------------
# Canonical L-corner for a pair, identical regardless of traversal direction,
# so both center→corner→center routes stay inside the generated corridor rects.
static func _corner(a: String, b: String) -> Vector2:
	var first := a if a < b else b
	var second := b if a < b else a
	return Vector2(center_of(second).x, center_of(first).y)

static func _corridor_rects(a: String, b: String) -> Array:
	var ca := center_of(a)
	var cb := center_of(b)
	var corner := _corner(a, b)
	var hw := CORRIDOR_W * 0.5
	# Horizontal leg along y = corner.y, spanning the two x's.
	var x0: float = min(ca.x, cb.x)
	var x1: float = max(ca.x, cb.x)
	var h_rect := Rect2(x0 - hw, corner.y - hw, (x1 - x0) + CORRIDOR_W, CORRIDOR_W)
	# Vertical leg along x = corner.x, spanning the two y's.
	var y0: float = min(ca.y, cb.y)
	var y1: float = max(ca.y, cb.y)
	var v_rect := Rect2(corner.x - hw, y0 - hw, CORRIDOR_W, (y1 - y0) + CORRIDOR_W)
	return [h_rect, v_rect]

# Just the corridor rectangles (for styling halls differently from rooms).
static func corridor_rects() -> Array:
	var rects := []
	for a in ADJ:
		for b in ADJ[a]:
			if a < b:
				for r in _corridor_rects(a, b):
					rects.append(r)
	return rects

# Every walkable rectangle (rooms + both legs of each corridor), deduped by pair.
static func walkable_rects() -> Array:
	var rects := []
	for room in ROOMS:
		rects.append(rect_of(room))
	for a in ADJ:
		for b in ADJ[a]:
			if a < b:
				for r in _corridor_rects(a, b):
					rects.append(r)
	return rects

# BFS over the room graph. Returns rooms AFTER `from`, ending at `to`.
static func room_path(from: String, to: String) -> Array:
	if from == to or not ROOMS.has(from) or not ROOMS.has(to):
		return []
	var prev := {from: from}
	var queue := [from]
	while not queue.is_empty():
		var cur: String = queue.pop_front()
		if cur == to:
			break
		for nb in neighbors(cur):
			if not prev.has(nb):
				prev[nb] = cur
				queue.append(nb)
	if not prev.has(to):
		return []
	var path := []
	var node := to
	while node != from:
		path.push_front(node)
		node = prev[node]
	return path

# World-space waypoints from a start position to a destination room, routed
# through corridor corners so every segment stays inside the walkable union.
static func waypoints_to_room(from_pos: Vector2, to_room: String) -> Array:
	var from_room := room_at(from_pos)
	if from_room == "":
		from_room = _nearest_room(from_pos)
	var rooms := room_path(from_room, to_room)
	var pts := []
	# Walk to the current room's center first: corridors are sized for the
	# center-line path, so an off-center start (spawn ring, post-meeting) must
	# rejoin the center before entering a corridor.
	if from_pos.distance_to(center_of(from_room)) > 2.0:
		pts.append(center_of(from_room))
	var cur_room := from_room
	for r in rooms:
		pts.append(_corner(cur_room, r))
		pts.append(center_of(r))
		cur_room = r
	if rooms.is_empty():
		pts.append(center_of(to_room))
	return pts

static func _nearest_room(pos: Vector2) -> String:
	var best := ""
	var best_d := INF
	for room in ROOMS:
		var d := pos.distance_squared_to(center_of(room))
		if d < best_d:
			best_d = d
			best = room
	return best

# Outer boundary outline(s) of the walkable union, for wall colliders + light
# occluders. Fixed-point pairwise merge until stable. Interior courtyard holes
# are omitted (a minor FOV refinement for later); the walkable area is connected
# so this collapses to a single silhouette.
static func merged_outlines() -> Array:
	var polys := []   # Array[PackedVector2Array], CCW solids
	for r in walkable_rects():
		polys.append(_rect_poly(r))
	var i := 0
	while i < polys.size():
		var merged_into_i := true
		while merged_into_i:
			merged_into_i = false
			var j := i + 1
			while j < polys.size():
				var res := Geometry2D.merge_polygons(polys[i], polys[j])
				var solids := []
				var overlapped := res.size() == 1
				for p in res:
					if Geometry2D.is_polygon_clockwise(p):
						overlapped = true   # a hole means the two overlapped
					else:
						solids.append(p)
				if overlapped and not solids.is_empty():
					polys[i] = solids[0]
					polys.remove_at(j)
					merged_into_i = true
				else:
					j += 1
		i += 1
	return polys

static func _rect_poly(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		r.position,
		Vector2(r.end.x, r.position.y),
		r.end,
		Vector2(r.position.x, r.end.y)])
