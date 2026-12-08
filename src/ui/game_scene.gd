extends Node2D
## Live renderer for a running World. Accurate Skeld floors/halls/walls + props,
## animated crewmates, bodies, a camera, and FOV lighting. FOV uses a SINGLE light
## on the focused player (like real Among Us) so vision never washes out to white.
## Drop an image at res://assets/skeld_map.png to use it as the map background.

var world: World
var beans: Dictionary = {}
var camera: Camera2D
var _canvas_mod: CanvasModulate
var _light_tex: Texture2D
var _font: Font
var fov := false
var focus_id := -1
var _bg: Sprite2D = null

const VISION_R := 380.0
const BG := Color(0.05, 0.06, 0.09)
const ROOM_FLOOR := Color(0.19, 0.23, 0.30)
const HALL_FLOOR := Color(0.14, 0.17, 0.23)
const GRID := Color(1, 1, 1, 0.035)
const WALL := Color(0.46, 0.55, 0.68)
const WALL_HI := Color(0.62, 0.72, 0.86)
const STEEL := Color(0.30, 0.36, 0.46)
const TASK_MARK := Color(0.98, 0.85, 0.30)

func init(w: World) -> void:
	world = w
	_font = ThemeDB.fallback_font
	_light_tex = _make_light_texture()

	_canvas_mod = CanvasModulate.new()
	_canvas_mod.color = Color.WHITE
	add_child(_canvas_mod)

	_try_background()
	_build_walls()
	_spawn_beans()

	camera = Camera2D.new()
	camera.enabled = true
	add_child(camera)
	_fit_camera_full()

func _try_background() -> void:
	var path := "res://assets/skeld_map.png"
	if ResourceLoader.exists(path):
		_bg = Sprite2D.new()
		_bg.texture = load(path)
		_bg.centered = true
		_bg.position = SkeldGeometry.WORLD_SIZE * 0.5
		var tex_size: Vector2 = _bg.texture.get_size()
		if tex_size.x > 0 and tex_size.y > 0:
			_bg.scale = SkeldGeometry.WORLD_SIZE / tex_size
		_bg.z_index = -10
		add_child(_bg)

func set_fov(on: bool) -> void:
	fov = on
	_canvas_mod.color = Color(0.10, 0.11, 0.16) if on else Color.WHITE
	if on and world.gs.by_id(focus_id) == null and not world.gs.players.is_empty():
		focus_id = world.gs.players[0].id
	_update_lights()

func cycle_focus() -> void:
	var ids := world.gs.players.map(func(p): return p.id)
	if ids.is_empty():
		return
	focus_id = ids[(ids.find(focus_id) + 1) % ids.size()]
	_update_lights()

func _update_lights() -> void:
	# Only the focused player emits vision (single soft light → no white-out).
	for pid in beans:
		var lt: PointLight2D = beans[pid].vision_light
		if lt:
			lt.enabled = fov and pid == focus_id

# --- Build -------------------------------------------------------------------
func _build_walls() -> void:
	var body := StaticBody2D.new()
	add_child(body)
	for poly in SkeldGeometry.merged_outlines():
		var occ := LightOccluder2D.new()
		var op := OccluderPolygon2D.new()
		op.polygon = poly
		op.closed = true
		occ.occluder = op
		add_child(occ)
		var col := CollisionPolygon2D.new()
		col.polygon = poly
		col.build_mode = CollisionPolygon2D.BUILD_SEGMENTS
		body.add_child(col)

func _spawn_beans() -> void:
	var bean_script := load("res://src/entities/bean.gd")
	for p in world.gs.players:
		var b := Node2D.new()
		b.set_script(bean_script)
		b.bind(p)
		var light := PointLight2D.new()
		light.texture = _light_tex
		light.texture_scale = VISION_R / 128.0
		light.energy = 1.35
		light.blend_mode = Light2D.BLEND_MODE_MIX
		light.shadow_enabled = true
		light.enabled = false
		b.add_child(light)
		b.vision_light = light
		add_child(b)
		beans[p.id] = b

func _make_light_texture() -> Texture2D:
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(size / 2, size / 2)
	for y in range(size):
		for x in range(size):
			var d := Vector2(x, y).distance_to(c) / float(size / 2)
			var a: float = clampf(1.0 - smoothstep(0.55, 1.0, d), 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)

# --- Per-frame ---------------------------------------------------------------
func _process(_delta: float) -> void:
	queue_redraw()
	if world == null:
		return
	if fov:
		var f := world.gs.by_id(focus_id)
		if f == null and not world.gs.players.is_empty():
			focus_id = world.gs.players[0].id
			_update_lights()
			f = world.gs.by_id(focus_id)
		if f != null:
			camera.global_position = camera.global_position.lerp(f.pos, 0.15)
			camera.zoom = camera.zoom.lerp(Vector2(1.6, 1.6), 0.1)
	else:
		_fit_camera_full()

func _fit_camera_full() -> void:
	var vp := get_viewport_rect().size
	var z: float = min(vp.x / (SkeldGeometry.WORLD_SIZE.x + 80.0), (vp.y - 120.0) / (SkeldGeometry.WORLD_SIZE.y + 80.0))
	camera.zoom = camera.zoom.lerp(Vector2(z, z), 0.2)
	camera.global_position = camera.global_position.lerp(SkeldGeometry.WORLD_SIZE * 0.5, 0.2)

# --- Map drawing -------------------------------------------------------------
func _draw() -> void:
	draw_rect(Rect2(-200, -200, SkeldGeometry.WORLD_SIZE.x + 400, SkeldGeometry.WORLD_SIZE.y + 400), BG, true)

	if _bg == null:
		# Halls first, then rooms on top so rooms read as distinct spaces.
		for r in SkeldGeometry.corridor_rects():
			draw_rect(r as Rect2, HALL_FLOOR, true)
			draw_rect((r as Rect2).grow(-3), STEEL.darkened(0.2), false, 2.0)
		for room in SkeldGeometry.all_rooms():
			_draw_room(room)
		# Walls: thick steel with a lighter inner highlight.
		for poly in SkeldGeometry.merged_outlines():
			var pts: PackedVector2Array = poly
			for i in range(pts.size()):
				draw_line(pts[i], pts[(i + 1) % pts.size()], WALL, 6.0)
				draw_line(pts[i], pts[(i + 1) % pts.size()], WALL_HI, 2.0)
		_draw_props()

	# Task markers + bodies (always).
	for room in SkeldGeometry.all_rooms():
		for s in range(SkeldGeometry.task_slots(room)):
			_diamond(SkeldGeometry.task_point(room, s), 7.0, TASK_MARK)
	if world != null:
		for b in world.gs.bodies:
			_draw_body(Vector2(b["x"], b["y"]), GameEnums.color_of(_color_of(b["victim"])))

func _draw_room(room: String) -> void:
	var rect := SkeldGeometry.rect_of(room)
	draw_rect(rect, ROOM_FLOOR, true)
	# Plating grid.
	var step := 44.0
	var x := rect.position.x + step
	while x < rect.end.x:
		draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), GRID, 1.0)
		x += step
	var y := rect.position.y + step
	while y < rect.end.y:
		draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), GRID, 1.0)
		y += step
	draw_rect(rect, STEEL, false, 2.0)
	draw_string(_font, rect.position + Vector2(12, 26), room.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.58, 0.66, 0.80))

func _draw_props() -> void:
	# A few recognizable Skeld fixtures.
	var reactor := SkeldGeometry.center_of("Reactor")
	draw_arc(reactor, 46, 0, TAU, 32, Color(0.9, 0.45, 0.3, 0.8), 5.0)
	draw_circle(reactor, 24, Color(0.9, 0.55, 0.35, 0.5))
	var caf := SkeldGeometry.center_of("Cafeteria")
	draw_circle(caf, 60, STEEL)
	draw_circle(caf, 52, ROOM_FLOOR.lightened(0.05))
	draw_circle(caf, 16, Color(0.8, 0.2, 0.2))            # emergency button
	_table(SkeldGeometry.center_of("Admin"), 90, 46)
	_table(SkeldGeometry.center_of("Navigation"), 70, 40)
	_table(SkeldGeometry.center_of("Weapons"), 70, 40)
	for i in range(2):
		draw_rect(Rect2(SkeldGeometry.rect_of("MedBay").position + Vector2(24 + i * 60, 70), Vector2(44, 22)), STEEL, true)

func _table(c: Vector2, w: float, h: float) -> void:
	draw_rect(Rect2(c.x - w / 2, c.y - h / 2, w, h), STEEL, true)
	draw_rect(Rect2(c.x - w / 2, c.y - h / 2, w, h), STEEL.lightened(0.2), false, 2.0)

func _diamond(c: Vector2, r: float, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)]), col)

func _draw_body(pos: Vector2, col: Color) -> void:
	var w := 42.0
	var h := 22.0
	draw_rect(Rect2(pos.x - w / 2.0 + h / 2.0, pos.y - h / 2.0, w - h, h), col, true)
	draw_circle(Vector2(pos.x - w / 2.0 + h / 2.0, pos.y), h / 2.0, col)
	draw_circle(Vector2(pos.x + w / 2.0 - h / 2.0, pos.y), h / 2.0, col)
	draw_circle(pos + Vector2(w * 0.28, -3), 5.0, Color(0.95, 0.95, 0.95))    # bone

func _color_of(pid: int) -> String:
	var p := world.gs.by_id(pid)
	return p.color if p != null else "white"
