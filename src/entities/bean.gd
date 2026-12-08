extends Node2D
## A procedurally-drawn, animated Among-Us-style crewmate bound to a PlayerState.
## Iconic shape: egg body, wide wraparound visor, backpack, stubby legs, plus a
## walk cycle, shadow, rim light, ghost + talk states. Modular so SVG sprites can
## replace the draw calls later.

var ps: PlayerState
var vision_light: PointLight2D
var _font: Font
var _phase := 0.0
var show_labels := true

const H := 40.0            # body height
const W := 30.0            # body width

func bind(p: PlayerState) -> void:
	ps = p

func _ready() -> void:
	_font = ThemeDB.fallback_font
	z_index = 5

func _process(delta: float) -> void:
	if ps == null:
		return
	global_position = ps.pos
	z_index = int(ps.pos.y)
	if ps.moving:
		_phase += delta * 9.0
	else:
		_phase = lerp(_phase, 0.0, delta * 8.0)
	queue_redraw()

func _draw() -> void:
	var col := GameEnums.color_of(ps.color)
	var ghost := not ps.alive
	if ghost:
		col.a = 0.4
	var outline := col.darkened(0.45)
	var bob := (sin(_phase * 2.0) * 2.0) if ps.moving else 0.0
	var swing := (sin(_phase) * 5.0) if ps.moving else 0.0
	var f: float = ps.facing if ps.facing != 0 else 1.0
	var cy := -H * 0.35 + bob                   # torso center y

	if not ghost:
		draw_circle(Vector2(0, H * 0.55), W * 0.62, Color(0, 0, 0, 0.22))   # shadow

	# Legs (behind body).
	var leg := col.darkened(0.28)
	_capsule_v(Vector2(-W * 0.24, H * 0.30 + bob + max(swing, 0.0)), 9.0, 16.0, leg)
	_capsule_v(Vector2(W * 0.24, H * 0.30 + bob + max(-swing, 0.0)), 9.0, 16.0, leg)

	# Backpack (trailing side).
	var bp_x := -W * 0.62 * f
	_capsule_v(Vector2(bp_x, cy + H * 0.08), W * 0.42, H * 0.62, outline)
	_capsule_v(Vector2(bp_x, cy + H * 0.08), W * 0.34, H * 0.54, col.darkened(0.14))

	# Body (egg: wider at the bottom), drawn as outline then fill.
	_egg(Vector2(0, cy), W + 5.0, H + 5.0, outline)
	_egg(Vector2(0, cy), W, H, col)
	# Soft rim light + lower shading.
	draw_arc(Vector2(-W * 0.08, cy - H * 0.06), W * 0.42, PI * 1.05, PI * 1.75, 10, col.lightened(0.25), 3.0)
	draw_arc(Vector2(0, cy + H * 0.05), W * 0.42, 0.15, PI - 0.15, 10, col.darkened(0.16), 4.0)

	# Visor: wide wraparound rounded rectangle, upper-front.
	var vx := W * 0.22 * f
	var vy := cy - H * 0.20
	_capsule_h(Vector2(vx, vy), W * 0.86, H * 0.34, col.darkened(0.5))     # rim
	_capsule_h(Vector2(vx, vy), W * 0.78, H * 0.28, Color(0.42, 0.55, 0.66, col.a))
	_capsule_h(Vector2(vx, vy), W * 0.70, H * 0.22, Color(0.62, 0.80, 0.92, col.a))
	draw_circle(Vector2(vx + W * 0.20 * f, vy - H * 0.03), W * 0.09, Color(0.95, 0.99, 1.0, col.a))

	if ghost:
		var e := Color(1, 1, 1, 0.75)
		draw_line(Vector2(vx - W * 0.12, vy - 5), Vector2(vx + W * 0.02, vy + 5), e, 2)
		draw_line(Vector2(vx + W * 0.02, vy - 5), Vector2(vx - W * 0.12, vy + 5), e, 2)

	if ps.speaking_until > 0.0 and Time.get_ticks_msec() / 1000.0 < ps.speaking_until:
		draw_circle(Vector2(0, cy - H * 0.75), 4.0, Color(0.9, 0.95, 1.0))

	if show_labels:
		var nc := Color(0.96, 0.98, 1.0, 0.45 if ghost else 1.0)
		_label(ps.pname, Vector2(0, H * 0.75), 14, nc)
		_label(ps.model_label, Vector2(0, H * 0.75 + 15), 10, Color(0.62, 0.68, 0.8, 0.9))

# --- Shape helpers -----------------------------------------------------------
func _egg(c: Vector2, w: float, h: float, col: Color) -> void:
	var rt := w * 0.42
	var rb := w * 0.5
	var top := c + Vector2(0, -h * 0.5 + rt)
	var bot := c + Vector2(0, h * 0.5 - rb)
	draw_colored_polygon(PackedVector2Array([
		top + Vector2(-rt, 0), top + Vector2(rt, 0),
		bot + Vector2(rb, 0), bot + Vector2(-rb, 0)]), col)
	draw_circle(top, rt, col)
	draw_circle(bot, rb, col)

func _capsule_v(c: Vector2, w: float, h: float, col: Color) -> void:
	var r := w * 0.5
	draw_rect(Rect2(c.x - r, c.y - h * 0.5 + r, w, h - 2.0 * r), col, true)
	draw_circle(Vector2(c.x, c.y - h * 0.5 + r), r, col)
	draw_circle(Vector2(c.x, c.y + h * 0.5 - r), r, col)

func _capsule_h(c: Vector2, w: float, h: float, col: Color) -> void:
	var r := h * 0.5
	draw_rect(Rect2(c.x - w * 0.5 + r, c.y - r, w - 2.0 * r, h), col, true)
	draw_circle(Vector2(c.x - w * 0.5 + r, c.y), r, col)
	draw_circle(Vector2(c.x + w * 0.5 - r, c.y), r, col)

func _label(text: String, at: Vector2, size: int, col: Color) -> void:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(_font, at - Vector2(w / 2.0, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
