extends Control
## Broadcast overlay: top status bar + task progress, playback controls, a live
## thought/chat feed (YouTube mode), and the meeting/vote overlay. Drawn in code.

signal restart_requested(use_llm: bool)

var director: Director
var game_scene: Node2D = null       # optional live GameScene for FOV/focus controls
var use_llm: bool = false
var show_thoughts: bool = true
var _font: Font

const PANEL := Color(0.10, 0.12, 0.17, 0.94)
const PANEL_EDGE := Color(0.28, 0.34, 0.45)
const CREW := Color(0.55, 0.75, 1.0)
const IMP := Color(1.0, 0.42, 0.42)
const FEED_W := 360.0

var _btn_pause: Button
var _btn_speed: Button
var _btn_thoughts: Button
var _btn_mode: Button
var _btn_restart: Button
var _btn_fov: Button
var _btn_focus: Button
var _btn_sound: Button
var _btn_tts: Button
var _fov_on := false
var sound: Node = null
var tts: Node = null

func _ready() -> void:
	_font = ThemeDB.fallback_font
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_btn_pause = _make_button("⏸ Pause", 0)
	_btn_speed = _make_button("1x", 1)
	_btn_thoughts = _make_button("Thoughts: On", 2)
	_btn_mode = _make_button("Mode: Heuristic", 3)
	_btn_fov = _make_button("FOV: Off", 4)
	_btn_focus = _make_button("Focus ▸", 5)
	_btn_sound = _make_button("Sound: On", 6)
	_btn_tts = _make_button("TTS: On", 7)
	_btn_restart = _make_button("⟳ New Match", 8)
	_btn_pause.pressed.connect(_on_pause)
	_btn_speed.pressed.connect(_on_speed)
	_btn_thoughts.pressed.connect(_on_thoughts)
	_btn_mode.pressed.connect(_on_mode)
	_btn_fov.pressed.connect(_on_fov)
	_btn_focus.pressed.connect(_on_focus)
	_btn_sound.pressed.connect(_on_sound)
	_btn_tts.pressed.connect(_on_tts)
	_btn_restart.pressed.connect(func(): restart_requested.emit(use_llm))

func bind(dir: Director) -> void:
	director = dir

func _make_button(text: String, index: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(126, 34)
	b.size = Vector2(126, 34)
	b.position = Vector2(14 + index * 160, 0)   # repositioned each frame in _draw
	add_child(b)
	return b

func _process(_delta: float) -> void:
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				_on_pause()
			KEY_T:
				_on_thoughts()
			KEY_R:
				restart_requested.emit(use_llm)

func _on_pause() -> void:
	if director:
		director.playing = not director.playing

func _on_speed() -> void:
	if not director:
		return
	var steps := [0.5, 1.0, 2.0, 4.0]
	var i := steps.find(director.speed)
	director.speed = steps[(i + 1) % steps.size()]

func _on_thoughts() -> void:
	show_thoughts = not show_thoughts

func _on_mode() -> void:
	use_llm = not use_llm
	restart_requested.emit(use_llm)

func _on_fov() -> void:
	_fov_on = not _fov_on
	if game_scene != null:
		game_scene.set_fov(_fov_on)

func _on_focus() -> void:
	if game_scene == null:
		return
	if not _fov_on:
		_fov_on = true
		game_scene.set_fov(true)
	game_scene.cycle_focus()

func _on_sound() -> void:
	if sound != null:
		sound.enabled = not sound.enabled

func _on_tts() -> void:
	if tts != null:
		tts.enabled = not tts.enabled

func _draw() -> void:
	var vp := get_viewport_rect().size
	_layout_buttons(vp)
	_draw_topbar(vp)
	if director == null:
		return
	_btn_pause.text = "▶ Play" if not director.playing else "⏸ Pause"
	_btn_speed.text = "%sx" % str(director.speed).trim_suffix(".0")
	_btn_thoughts.text = "Thoughts: %s" % ("On" if show_thoughts else "Off")
	_btn_mode.text = "Mode: %s" % ("LLM" if use_llm else "Heuristic")
	_btn_fov.text = "FOV: %s" % ("On" if _fov_on else "Off")
	if sound != null:
		_btn_sound.text = "Sound: %s" % ("On" if sound.enabled else "Off")
	if tts != null:
		_btn_tts.text = "TTS: %s" % ("On" if tts.enabled else "Off")
	if show_thoughts:
		_draw_feed(vp)
	if director.meeting.get("active", false):
		_draw_meeting(vp)
	if director.phase == "ended":
		_draw_end_banner(vp)

func _layout_buttons(vp: Vector2) -> void:
	var y := vp.y - 46.0
	var row := [_btn_pause, _btn_speed, _btn_thoughts, _btn_mode, _btn_fov, _btn_focus, _btn_sound, _btn_tts, _btn_restart]
	for i in row.size():
		row[i].position = Vector2(10 + i * 132, y)

func _draw_topbar(vp: Vector2) -> void:
	draw_rect(Rect2(0, 0, vp.x, 54), PANEL, true)
	draw_line(Vector2(0, 54), Vector2(vp.x, 54), PANEL_EDGE, 2.0)
	draw_string(_font, Vector2(16, 34), "AI AMONG US", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.9, 0.95, 1.0))
	if director == null:
		return
	var phase_txt: String = {"freeroam": "TASKS", "meeting": "MEETING", "ended": "GAME OVER", "lobby": "LOBBY"}.get(director.phase, director.phase)
	draw_string(_font, Vector2(190, 33), phase_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.75, 0.82, 0.95))
	# Task progress bar (center).
	var bar := Rect2(vp.x / 2.0 - 200, 18, 400, 20)
	draw_rect(bar, Color(0.06, 0.07, 0.10), true)
	var frac := 0.0
	if director.tasks_total > 0:
		frac = float(director.tasks_done) / float(director.tasks_total)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), Color(0.35, 0.85, 0.45), true)
	draw_rect(bar, PANEL_EDGE, false, 2.0)
	draw_string(_font, bar.position + Vector2(bar.size.x + 10, 16),
		"Tasks %d/%d" % [director.tasks_done, director.tasks_total], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
	# Alive count + clock (right).
	var alive := director.alive_count()
	draw_string(_font, Vector2(vp.x - 260, 33),
		"Alive %d   ·   tick %d" % [alive, int(director.play_clock)],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.85, 0.9, 1.0))
	# Event ticker.
	if director.last_event_text != "":
		draw_string(_font, Vector2(16, vp.y - 58), "» " + director.last_event_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.7, 0.78, 0.9))

func _draw_feed(vp: Vector2) -> void:
	var panel := Rect2(vp.x - FEED_W - 10, 64, FEED_W, vp.y - 64 - 60)
	draw_rect(panel, PANEL, true)
	draw_rect(panel, PANEL_EDGE, false, 2.0)
	draw_string(_font, panel.position + Vector2(12, 24), "LIVE FEED", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.8, 0.86, 0.96))
	var y := panel.position.y + 46.0
	var text_w := panel.size.x - 24.0
	for entry in director.feed:
		if y > panel.end.y - 20:
			break
		var name_col: Color = entry["color"]
		var prefix := _feed_prefix(entry["kind"])
		draw_string(_font, Vector2(panel.position.x + 12, y), prefix + str(entry["name"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, name_col)
		y += 17
		var body := str(entry["text"])
		var sz := _font.get_multiline_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, text_w, 13)
		draw_multiline_string(_font, Vector2(panel.position.x + 12, y), body,
			HORIZONTAL_ALIGNMENT_LEFT, text_w, 13, 4, Color(0.82, 0.87, 0.95))
		y += sz.y + 10

func _feed_prefix(kind: String) -> String:
	match kind:
		"kill": return "☠ "
		"chat": return "💬 "
		"thought": return "🧠 "
		"info": return "★ "
		_: return "• "

func _draw_meeting(vp: Vector2) -> void:
	draw_rect(Rect2(0, 54, vp.x, vp.y - 54), Color(0, 0, 0, 0.55), true)
	var w := 760.0
	var h := minf(600.0, vp.y - 150.0)
	var panel := Rect2((vp.x - w) / 2.0, 80, w, h)
	draw_rect(panel, PANEL, true)
	draw_rect(panel, IMP.darkened(0.2), false, 3.0)
	draw_string(_font, panel.position + Vector2(20, 34), "EMERGENCY MEETING",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 22, IMP)
	draw_multiline_string(_font, panel.position + Vector2(20, 58), str(director.meeting.get("summary", "")),
		HORIZONTAL_ALIGNMENT_LEFT, w - 40, 15, 2, Color(0.85, 0.9, 1.0))

	var y := panel.position.y + 106.0
	var text_w := w - 40.0
	for line in director.meeting.get("transcript", []):
		if y > panel.end.y - 150:
			break
		draw_string(_font, Vector2(panel.position.x + 20, y), str(line["name"]) + ":",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, line["color"])
		var name_w := _font.get_string_size(str(line["name"]) + ": ", HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var sz := _font.get_multiline_string_size(str(line["text"]), HORIZONTAL_ALIGNMENT_LEFT, text_w - name_w, 14)
		draw_multiline_string(_font, Vector2(panel.position.x + 20 + name_w, y), str(line["text"]),
			HORIZONTAL_ALIGNMENT_LEFT, text_w - name_w, 14, 2, Color(0.88, 0.92, 1.0))
		y += maxf(sz.y, 18) + 6

	# Votes + result.
	var vy := panel.end.y - 120.0
	draw_line(Vector2(panel.position.x + 20, vy - 12), Vector2(panel.end.x - 20, vy - 12), PANEL_EDGE, 1.0)
	var votes: Array = director.meeting.get("votes", [])
	var vx := panel.position.x + 20
	for v in votes:
		draw_circle(Vector2(vx + 8, vy + 4), 8, v["color"])
		vx += 22
		if vx > panel.end.x - 40:
			break
	if director.meeting.get("result_ready", false):
		var tally: Dictionary = director.meeting.get("tally", {})
		var parts := []
		for k in tally:
			parts.append("%s: %d" % [k, tally[k]])
		draw_string(_font, Vector2(panel.position.x + 20, vy + 34), "Votes → " + ", ".join(parts),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.85, 0.9, 1.0))
		var ej := int(director.meeting.get("ejected", -1))
		var msg := ""
		if ej == -1:
			msg = "No one was ejected."
		else:
			var tag := "WAS the Impostor" if director.meeting.get("was_impostor", false) else "was NOT the Impostor"
			msg = "%s %s." % [director.meeting.get("ejected_name", "?"), tag]
		draw_string(_font, Vector2(panel.position.x + 20, vy + 60), msg,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 18,
			IMP if director.meeting.get("was_impostor", false) else Color(0.9, 0.9, 0.95))

func _draw_end_banner(vp: Vector2) -> void:
	var w := 520.0
	var panel := Rect2((vp.x - w) / 2.0, vp.y / 2.0 - 70, w, 140)
	draw_rect(panel, PANEL, true)
	var col := CREW if director.winner == "crew" else (IMP if director.winner == "impostors" else Color.GRAY)
	draw_rect(panel, col, false, 3.0)
	var label: String = {"crew": "CREWMATES WIN", "impostors": "IMPOSTORS WIN", "timeout": "OUT OF TIME"}.get(director.winner, "GAME OVER")
	var tw := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
	draw_string(_font, Vector2(panel.get_center().x - tw / 2.0, panel.get_center().y + 4), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 34, col)
	var hint := "Press R or ⟳ New Match"
	var hw := _font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	draw_string(_font, Vector2(panel.get_center().x - hw / 2.0, panel.end.y - 18), hint,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.7, 0.76, 0.88))
