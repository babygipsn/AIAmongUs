class_name EventLog
extends RefCounted
## Ordered, timestamped event stream. The renderer consumes this (live or replayed).

signal event_added(ev: Dictionary)

var events: Array = []
var seed_val: int = 0
var roster: Array = []            # [{id,name,color,model,role}] (role revealed for spectator view)

func add(type: String, clock: int, data: Dictionary = {}) -> void:
	var ev := {"t": type, "clock": clock, "d": data}
	events.append(ev)
	event_added.emit(ev)

func save_jsonl(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("EventLog: cannot open %s" % path)
		return
	f.store_line(JSON.stringify({"t": "header", "seed": seed_val, "roster": roster}))
	for ev in events:
		f.store_line(JSON.stringify(ev))
	f.close()

static func load_jsonl(path: String) -> EventLog:
	var log := EventLog.new()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("EventLog: cannot read %s" % path)
		return log
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty():
			continue
		var parsed = JSON.parse_string(line)
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		if parsed.get("t", "") == "header":
			log.seed_val = int(parsed.get("seed", 0))
			log.roster = parsed.get("roster", [])
		else:
			log.events.append(parsed)
	f.close()
	return log
