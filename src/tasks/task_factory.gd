class_name TaskFactory
extends RefCounted
## Generates objective, self-verifying puzzles. Deterministic given the rng.
## Families: logic (math/cipher/sequence), coding (compute output),
## word (anagram), captcha (ASCII/vision grid).

const KINDS := ["logic", "coding", "word", "captcha"]

const WORDS := [
	"REACTOR", "OXYGEN", "SHIELD", "ENGINE", "SABOTAGE", "CREWMATE", "IMPOSTOR",
	"WIRING", "DOWNLOAD", "ASTEROID", "NAVIGATE", "STORAGE", "SCANNER", "PLASMA",
	"COOLANT", "MANIFOLD", "SECURITY", "AIRLOCK", "TELEMETRY", "DIAGNOSTIC",
]

# Captcha categories -> emoji. First group are selectable targets; distractors fill the rest.
const CAPTCHA_ITEMS := {
	"stop sign": "🛑", "car": "🚗", "traffic light": "🚦", "bus": "🚌",
	"bicycle": "🚲", "boat": "⛵", "tree": "🌳", "rocket": "🚀",
}
const CAPTCHA_DISTRACTORS := ["🌵", "🏠", "🐟", "🍎", "⭐", "🎈", "🐘", "🍕", "🎸", "🌙"]

static func generate(kind: String, rng: RandomNumberGenerator, room: String, slot: int) -> TaskInstance:
	var t := TaskInstance.new()
	t.kind = kind
	t.room = room
	t.slot = slot
	match kind:
		"logic":
			_gen_logic(t, rng)
		"coding":
			_gen_coding(t, rng)
		"word":
			_gen_word(t, rng)
		"captcha":
			_gen_captcha(t, rng)
		_:
			_gen_logic(t, rng)
	return t

static func random_kind(rng: RandomNumberGenerator) -> String:
	return KINDS[rng.randi_range(0, KINDS.size() - 1)]

# --- Logic: arithmetic chain, Caesar cipher, or arithmetic sequence ---------
static func _gen_logic(t: TaskInstance, rng: RandomNumberGenerator) -> void:
	var pick := rng.randi_range(0, 2)
	if pick == 0:
		# Sequential arithmetic (unambiguous, no precedence).
		var v := rng.randi_range(2, 12)
		var steps := []
		var human := "Start with %d." % v
		for i in range(rng.randi_range(3, 4)):
			var op := rng.randi_range(0, 2)
			if op == 0:
				var a := rng.randi_range(2, 15)
				v += a; human += " Add %d." % a
			elif op == 1:
				var a := rng.randi_range(2, 12)
				v -= a; human += " Subtract %d." % a
			else:
				var a := rng.randi_range(2, 4)
				v *= a; human += " Multiply by %d." % a
		t.subkind = "arithmetic"
		t.title = "Reactor Math"
		t.answer = str(v)
		t.prompt_text = "%s What is the final result? Reply with only the integer." % human
		t.render = {"text": human}
	elif pick == 1:
		var word: String = WORDS[rng.randi_range(0, WORDS.size() - 1)]
		var shift := rng.randi_range(1, 25)
		var cipher := _caesar(word, shift)
		t.subkind = "cipher"
		t.title = "Decrypt Signal"
		t.answer = word
		t.prompt_text = ("This word was Caesar-shifted forward by %d. Decode it back to the original.\n" +
			"Ciphertext: %s\nReply with only the decoded word.") % [shift, cipher]
		t.render = {"cipher": cipher, "shift": shift}
	else:
		var start := rng.randi_range(1, 9)
		var diff := rng.randi_range(2, 9)
		var seq := []
		for i in range(5):
			seq.append(start + diff * i)
		var nxt := start + diff * 5
		t.subkind = "sequence"
		t.title = "Pattern Scan"
		t.answer = str(nxt)
		t.prompt_text = ("Find the next number in this sequence:\n%s, ?\n" +
			"Reply with only the integer.") % ", ".join(seq.map(func(x): return str(x)))
		t.render = {"seq": seq}
	t.difficulty = 1

static func _caesar(s: String, shift: int) -> String:
	var out := ""
	for c in s:
		var code := c.unicode_at(0)
		if code >= 65 and code <= 90:
			out += char(65 + (code - 65 + shift) % 26)
		else:
			out += c
	return out

# --- Coding: predict the printed output of a tiny program -------------------
static func _gen_coding(t: TaskInstance, rng: RandomNumberGenerator) -> void:
	t.kind = "coding"
	t.title = "Trace Program"
	var tmpl := rng.randi_range(0, 1)
	var code := ""
	var result := 0
	if tmpl == 0:
		var x := rng.randi_range(1, 6)
		var n := rng.randi_range(2, 5)
		var m := rng.randi_range(2, 3)
		var b := rng.randi_range(1, 5)
		code = "x = %d\nfor i in range(%d):\n    x = x * %d + %d\nprint(x)" % [x, n, m, b]
		for i in range(n):
			x = x * m + b
		result = x
	else:
		var n := rng.randi_range(4, 8)
		var k := rng.randi_range(2, 3)
		var total := 0
		for i in range(1, n + 1):
			if i % k == 0:
				total += i * i
			else:
				total += i
		code = ("total = 0\nfor i in range(1, %d):\n    if i %% %d == 0:\n" +
			"        total += i * i\n    else:\n        total += i\nprint(total)") % [n + 1, k]
		result = total
	t.subkind = "trace"
	t.answer = str(result)
	t.prompt_text = ("What does this program print? Reason step by step, then reply with only the integer.\n\n%s" % code)
	t.render = {"code": code}
	t.difficulty = 2

# --- Word: unscramble an anagram --------------------------------------------
static func _gen_word(t: TaskInstance, rng: RandomNumberGenerator) -> void:
	t.kind = "word"
	t.title = "Unscramble"
	var word: String = WORDS[rng.randi_range(0, WORDS.size() - 1)]
	var letters := []
	for ch in word:
		letters.append(ch)
	# Fisher-Yates shuffle (deterministic via rng).
	for i in range(letters.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = letters[i]; letters[i] = letters[j]; letters[j] = tmp
	var scrambled := "".join(letters)
	t.subkind = "anagram"
	t.answer = word
	t.prompt_text = ("Unscramble these letters into a single word:\n%s\nReply with only the word." % scrambled)
	t.render = {"scrambled": scrambled}
	t.difficulty = 2

# --- Captcha: NxN grid, select all matching cells ---------------------------
static func _gen_captcha(t: TaskInstance, rng: RandomNumberGenerator) -> void:
	t.kind = "captcha"
	t.title = "Verify Human"
	var n := 4
	var names := CAPTCHA_ITEMS.keys()
	var target: String = names[rng.randi_range(0, names.size() - 1)]
	var target_emoji: String = CAPTCHA_ITEMS[target]
	var grid := []
	var solution := []
	# Guarantee between 3 and 7 target cells.
	var want := rng.randi_range(3, 7)
	var cells := []
	for r in range(n):
		for c in range(n):
			cells.append(Vector2i(r, c))
	# shuffle cells
	for i in range(cells.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = cells[i]; cells[i] = cells[j]; cells[j] = tmp
	var target_cells := {}
	for i in range(want):
		target_cells[cells[i]] = true
	for r in range(n):
		var row := []
		for c in range(n):
			if target_cells.has(Vector2i(r, c)):
				row.append(target_emoji)
				solution.append([r, c])
			else:
				row.append(CAPTCHA_DISTRACTORS[rng.randi_range(0, CAPTCHA_DISTRACTORS.size() - 1)])
		grid.append(row)
	solution.sort_custom(func(a, b): return (a[0] * n + a[1]) < (b[0] * n + b[1]))
	t.subkind = "grid"
	t.answer = ";".join(solution.map(func(p): return "%d,%d" % [p[0], p[1]]))
	t.render = {"grid": grid, "target": target, "target_emoji": target_emoji, "size": n, "solution": solution}
	t.prompt_text = _captcha_prompt(grid, target, n)
	t.difficulty = 2

static func _captcha_prompt(grid: Array, target: String, n: int) -> String:
	var header := "    "
	for c in range(n):
		header += "c%d " % c
	var lines := [header]
	for r in range(n):
		var line := "r%d  " % r
		for c in range(n):
			line += "%s " % grid[r][c]
		lines.append(line)
	return ("CAPTCHA: select ALL cells containing a %s.\n" % target +
		"Answer with row,col pairs (0-indexed), separated by ';'. Example: 0,1;2,3\n" +
		"If none match, reply NONE.\n\n" + "\n".join(lines))
