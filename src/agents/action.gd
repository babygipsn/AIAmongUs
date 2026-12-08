class_name ActionParser
extends RefCounted
## Extracts a JSON action object from arbitrary model text and validates it.

static func extract_json(text: String) -> Dictionary:
	var start := text.find("{")
	if start < 0:
		return {}
	var depth := 0
	var end := -1
	var in_str := false
	var esc := false
	for i in range(start, text.length()):
		var c := text[i]
		if in_str:
			if esc:
				esc = false
			elif c == "\\":
				esc = true
			elif c == "\"":
				in_str = false
			continue
		if c == "\"":
			in_str = true
		elif c == "{":
			depth += 1
		elif c == "}":
			depth -= 1
			if depth == 0:
				end = i
				break
	if end < 0:
		return {}
	var parsed = JSON.parse_string(text.substr(start, end - start + 1))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

# Validate/coerce a freeroam action against what the view says is legal.
# Returns {} if unusable (caller then falls back to heuristics).
static func validate_action(a: Dictionary, view: Dictionary) -> Dictionary:
	if a.is_empty():
		return {}
	var t := str(a.get("type", "")).to_lower()
	var legal: Array = view.get("legal_actions", [])
	match t:
		"move":
			var room := str(a.get("room", ""))
			var known: Array = view.get("all_rooms", SkeldMap.ROOMS.keys())
			if room in known and room != view["self"]["room"]:
				return {"type": "move", "room": room}
		"task":
			if "task" in legal:
				return {"type": "task"}
		"kill":
			if "kill" in legal:
				var target := int(a.get("target", -1))
				for tgt in view.get("kill_targets", []):
					if tgt["id"] == target:
						return {"type": "kill", "target": target}
		"report":
			if "report" in legal:
				return {"type": "report"}
		"meeting":
			if "meeting" in legal:
				return {"type": "meeting"}
		"wait":
			return {"type": "wait"}
	return {}

# Parse a vote reply -> player id, or -1 for skip. Returns -2 if unparseable.
static func parse_vote(text: String, candidate_ids: Array) -> int:
	var low := text.to_lower()
	var obj := extract_json(text)
	var v = obj.get("vote", null)
	if v != null:
		if str(v).to_lower() == "skip":
			return -1
		if str(v).is_valid_int() and int(v) in candidate_ids:
			return int(v)
	# Fallback: first candidate id mentioned, else skip if 'skip' present.
	for cid in candidate_ids:
		if low.contains(str(cid)):
			return cid
	if low.contains("skip"):
		return -1
	return -2
