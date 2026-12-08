class_name SkeldMap
## Static data + helpers for a bare-bones remake of The Skeld.
## Rooms are rectangles in a ~1500x820 world; movement follows an adjacency graph.
## No binary art assets: the renderer draws everything from this data.

# rect = [x, y, w, h] (top-left + size). task_slots = how many task points to scatter.
const ROOMS := {
	"Reactor":        {"rect": [40, 300, 150, 210], "task_slots": 2},
	"UpperEngine":    {"rect": [210, 150, 180, 150], "task_slots": 2},
	"LowerEngine":    {"rect": [210, 520, 180, 150], "task_slots": 2},
	"Security":       {"rect": [250, 340, 120, 120], "task_slots": 1},
	"MedBay":         {"rect": [410, 250, 150, 150], "task_slots": 2},
	"Cafeteria":      {"rect": [580, 100, 230, 210], "task_slots": 2},
	"Weapons":        {"rect": [900, 120, 170, 150], "task_slots": 2},
	"O2":             {"rect": [980, 320, 130, 130], "task_slots": 1},
	"Navigation":     {"rect": [1190, 320, 160, 140], "task_slots": 2},
	"Admin":          {"rect": [650, 430, 160, 140], "task_slots": 2},
	"Communications": {"rect": [770, 620, 140, 130], "task_slots": 1},
	"Storage":        {"rect": [560, 570, 180, 190], "task_slots": 2},
	"Electrical":     {"rect": [370, 560, 160, 160], "task_slots": 2},
	"Shields":        {"rect": [890, 560, 170, 160], "task_slots": 2},
}

# Undirected adjacency (kept symmetric).
const ADJ := {
	"Cafeteria":      ["Weapons", "MedBay", "Admin", "UpperEngine", "Storage"],
	"Weapons":        ["Cafeteria", "O2", "Navigation"],
	"Navigation":     ["Weapons", "O2", "Shields"],
	"O2":             ["Weapons", "Navigation", "Shields"],
	"Shields":        ["O2", "Navigation", "Communications", "Storage"],
	"Communications": ["Shields", "Storage"],
	"Storage":        ["Cafeteria", "Admin", "Shields", "Communications", "Electrical", "LowerEngine"],
	"Admin":          ["Cafeteria", "Storage"],
	"Electrical":     ["Storage", "LowerEngine"],
	"LowerEngine":    ["Electrical", "Storage", "Reactor", "Security"],
	"Reactor":        ["UpperEngine", "LowerEngine", "Security"],
	"UpperEngine":    ["Reactor", "MedBay", "Security", "Cafeteria"],
	"Security":       ["Reactor", "UpperEngine", "LowerEngine", "MedBay"],
	"MedBay":         ["UpperEngine", "Cafeteria", "Security"],
}

const SPAWN_ROOM := "Cafeteria"

static func all_rooms() -> Array:
	return ROOMS.keys()

static func rect_of(room: String) -> Rect2:
	var r: Array = ROOMS[room]["rect"]
	return Rect2(r[0], r[1], r[2], r[3])

static func center_of(room: String) -> Vector2:
	return rect_of(room).get_center()

static func neighbors(room: String) -> Array:
	return ADJ.get(room, [])

# Deterministic task-point positions inside a room (indexed 0..slots-1).
static func task_point(room: String, index: int) -> Vector2:
	var rect := rect_of(room)
	var slots: int = ROOMS[room]["task_slots"]
	slots = max(slots, 1)
	# Spread points along a horizontal band inside the room.
	var t := (float(index) + 1.0) / (float(slots) + 1.0)
	var x := rect.position.x + rect.size.x * (0.25 + 0.5 * t)
	var y := rect.position.y + rect.size.y * (0.4 if index % 2 == 0 else 0.66)
	return Vector2(x, y)

static func task_slots(room: String) -> int:
	return ROOMS[room]["task_slots"]

# Breadth-first shortest path. Returns rooms AFTER `from`, ending at `to`.
# Empty array if already there or unreachable.
static func shortest_path(from: String, to: String) -> Array:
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

# A random room weighted toward those with task slots (for assigning tasks).
static func random_task_room(rng: RandomNumberGenerator) -> String:
	var rooms := all_rooms()
	return rooms[rng.randi_range(0, rooms.size() - 1)]
