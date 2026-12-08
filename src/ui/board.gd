extends Node2D
## Draws the Skeld map + animated beans + bodies from the Director's render state.
## Everything is procedural (no image assets). World space is ~1400x800.

const WORLD := Vector2(1400, 800)

var director: Director
var _font: Font

const ROOM_FILL := Color(0.16, 0.19, 0.26)
const ROOM_EDGE := Color(0.30, 0.36, 0.47)
const CORRIDOR := Color(0.22, 0.26, 0.34)
const TASK_MARK := Color(0.98, 0.85, 0.30, 0.85)

func _ready() -> void:
	_font = ThemeDB.fallback_font

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	# Corridors first (under rooms).
	var drawn := {}
	for room in SkeldMap.all_rooms():
		for nb in SkeldMap.neighbors(room):
			var key: String = room + "|" + nb if room < nb else nb + "|" + room
			if drawn.has(key):
				continue
			drawn[key] = true
			draw_line(SkeldMap.center_of(room), SkeldMap.center_of(nb), CORRIDOR, 10.0)

	# Rooms.
	for room in SkeldMap.all_rooms():
		var rect := SkeldMap.rect_of(room)
		draw_rect(rect, ROOM_FILL, true)
		draw_rect(rect, ROOM_EDGE, false, 3.0)
		draw_string(_font, rect.position + Vector2(10, 22), room,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.75, 0.82, 0.93))
		for s in range(SkeldMap.task_slots(room)):
			var tp := SkeldMap.task_point(room, s)
			_draw_diamond(tp, 7.0, TASK_MARK)

	if director == null:
		return

	# Bodies.
	for b in director.bodies:
		var bpos := SkeldMap.center_of(b["room"]) + Vector2(24, 18)
		_draw_body(bpos, director._color_of(b["victim"]))

	# Group stationary players by room for spread; draw moving players on their path.
	var by_room := {}
	var moving := []
	for id in director.order:
		if not director.players.has(id):
			continue
		var pl: Dictionary = director.players[id]
		if pl["moving"] and director.play_clock < pl["arrive"]:
			moving.append(pl)
		else:
			var rm: String = pl["room"]
			if not by_room.has(rm):
				by_room[rm] = []
			by_room[rm].append(pl)

	for rm in by_room:
		var arr: Array = by_room[rm]
		for i in arr.size():
			var pl: Dictionary = arr[i]
			var pos := SkeldMap.center_of(rm) + _slot_offset(i, arr.size())
			_draw_player(pl, pos)
	for pl in moving:
		var t: float = clampf((director.play_clock - pl["depart"]) / maxf(pl["arrive"] - pl["depart"], 0.001), 0.0, 1.0)
		var pos: Vector2 = SkeldMap.center_of(pl["from"]).lerp(SkeldMap.center_of(pl["to"]), t)
		_draw_player(pl, pos)

func _slot_offset(i: int, n: int) -> Vector2:
	var per_row := 4
	var col := i % per_row
	var row := i / per_row
	var wide: int = min(n, per_row)
	return Vector2((col - (wide - 1) / 2.0) * 34.0, row * 40.0 - 6.0)

func _draw_player(pl: Dictionary, pos: Vector2) -> void:
	var col: Color = GameEnums.color_of(pl["color"])
	var ghost: bool = not pl["alive"]
	if ghost:
		col.a = 0.4
	_draw_bean(pos, 14.0, col, ghost)
	# Name + model labels.
	var name_col := Color(0.95, 0.97, 1.0, 0.5 if ghost else 1.0)
	_draw_centered(pl["name"], pos + Vector2(0, 30), 14, name_col)
	_draw_centered(pl["model"], pos + Vector2(0, 45), 10, Color(0.6, 0.66, 0.78, 0.9))
	if not ghost and str(pl["status"]) != "":
		_draw_centered("⚙ " + str(pl["status"]), pos + Vector2(0, -34), 11, TASK_MARK)

func _draw_bean(pos: Vector2, r: float, col: Color, ghost: bool) -> void:
	if not ghost:
		draw_circle(pos + Vector2(0, r * 1.05), r * 0.75, Color(0, 0, 0, 0.25))
	# Backpack.
	draw_rect(Rect2(pos + Vector2(-r * 1.25, -r * 0.35), Vector2(r * 0.55, r * 1.2)), col.darkened(0.2))
	# Body capsule.
	var w := r * 1.5
	var h := r * 2.1
	var mid := Rect2(pos.x - w / 2.0, pos.y - h / 2.0 + w / 2.0, w, h - w)
	draw_rect(mid, col)
	draw_circle(Vector2(pos.x, mid.position.y), w / 2.0, col)
	draw_circle(Vector2(pos.x, mid.end.y), w / 2.0, col)
	draw_rect(Rect2(pos.x - w / 2.0, mid.position.y, w, mid.size.y), col)
	# Visor.
	var vc := Color(0.72, 0.86, 0.95, col.a)
	draw_circle(pos + Vector2(r * 0.3, -r * 0.45), r * 0.42, vc.darkened(0.25))
	draw_circle(pos + Vector2(r * 0.3, -r * 0.45), r * 0.34, vc)
	draw_circle(pos + Vector2(r * 0.42, -r * 0.55), r * 0.12, Color(0.95, 0.99, 1.0, col.a))
	if ghost:
		# Ghost eyes (X marks) to read as dead.
		var e := Color(1, 1, 1, 0.7)
		draw_line(pos + Vector2(r * 0.1, -r * 0.55), pos + Vector2(r * 0.3, -r * 0.35), e, 2)
		draw_line(pos + Vector2(r * 0.3, -r * 0.55), pos + Vector2(r * 0.1, -r * 0.35), e, 2)

func _draw_body(pos: Vector2, col: Color) -> void:
	# Horizontal capsule with a bone, to read as a corpse.
	var w := 34.0
	var h := 18.0
	var rect := Rect2(pos.x - w / 2.0 + h / 2.0, pos.y - h / 2.0, w - h, h)
	draw_rect(rect, col)
	draw_circle(Vector2(rect.position.x, pos.y), h / 2.0, col)
	draw_circle(Vector2(rect.end.x, pos.y), h / 2.0, col)
	draw_circle(pos + Vector2(w * 0.28, -2), 4.5, Color(0.95, 0.95, 0.95))  # bone

func _draw_diamond(pos: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array([
		pos + Vector2(0, -r), pos + Vector2(r, 0), pos + Vector2(0, r), pos + Vector2(-r, 0)])
	draw_colored_polygon(pts, col)

func _draw_centered(text: String, pos: Vector2, size: int, col: Color) -> void:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(_font, pos - Vector2(w / 2.0, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
