class_name TaskInstance
extends RefCounted
## One puzzle instance bound to a room. Objective, self-verifying.

var kind: String = "logic"        # logic | coding | word | captcha
var subkind: String = ""
var room: String = ""
var slot: int = 0                 # which task-point in the room
var title: String = ""
var prompt_text: String = ""      # shown to the AI (ASCII form)
var answer: String = ""           # canonical answer for verification
var render: Dictionary = {}       # data for the UI (grid, expression, ...)
var difficulty: int = 1
var done: bool = false
var attempts: int = 0

static var _int_re: RegEx = null
static var _coord_re: RegEx = null

static func _re(pattern: String) -> RegEx:
	var r := RegEx.new()
	r.compile(pattern)
	return r

static func int_re() -> RegEx:
	if _int_re == null:
		_int_re = _re(r"-?\d+")
	return _int_re

static func coord_re() -> RegEx:
	if _coord_re == null:
		_coord_re = _re(r"\d+\s*,\s*\d+")
	return _coord_re

func verify(response: String) -> bool:
	attempts += 1
	match kind:
		"captcha":
			return _verify_captcha(response)
		"word":
			return _verify_word(response)
		_:
			return _verify_numeric(response)

func _verify_numeric(response: String) -> bool:
	var matches := int_re().search_all(response)
	if matches.is_empty():
		return false
	var last := matches[matches.size() - 1].get_string()
	return last == answer

func _verify_word(response: String) -> bool:
	var want := _norm(answer)
	# Accept if the target word appears as a normalized token anywhere in the reply.
	for tok in _norm(response).split(" ", false):
		if tok == want:
			return true
	return false

func _verify_captcha(response: String) -> bool:
	var got := {}
	for m in coord_re().search_all(response):
		var parts := m.get_string().split(",")
		got[Vector2i(int(parts[0].strip_edges()), int(parts[1].strip_edges()))] = true
	var want := {}
	if answer != "":
		for pair in answer.split(";", false):
			var p := pair.split(",")
			want[Vector2i(int(p[0]), int(p[1]))] = true
	if got.size() != want.size():
		return false
	for k in want:
		if not got.has(k):
			return false
	return true

static func _norm(s: String) -> String:
	var out := ""
	for c in s.to_upper():
		if (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c == " ":
			out += c
	return out.strip_edges()
