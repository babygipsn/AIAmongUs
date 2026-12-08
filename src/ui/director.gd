class_name Director
extends Node
## Plays back an EventLog along a real-time clock and holds the render state that
## the Board/HUD draw. Works for a completed log (heuristic) or a log still being
## appended to (live LLM match) — it never advances past the latest event.

signal ended(winner: String)

var log: EventLog
var players: Dictionary = {}      # id -> render dict
var order: Array = []             # ids in seat order
var bodies: Array = []            # [{victim, room}]
var tasks_done: int = 0
var tasks_total: int = 0
var phase: String = "lobby"
var winner: String = ""
var feed: Array = []              # recent [{kind, name, color, text}]
var meeting: Dictionary = {"active": false}
var last_event_text: String = ""

var play_clock: float = 0.0
var _idx: int = 0
var playing: bool = true
var speed: float = 1.0
var base_tps: float = 6.0         # game ticks per real second at 1x
var finished: bool = false
var live: bool = false            # live mode: always catch up to the newest event
                                  # (playing/speed then just drive the world, not playback)

const FEED_MAX := 14

func set_log(l: EventLog) -> void:
	log = l

func alive_count() -> int:
	var n := 0
	for id in players:
		if players[id]["alive"]:
			n += 1
	return n

func _process(delta: float) -> void:
	if log == null:
		return
	if live:
		# Reflect the live world immediately; playing/speed drive the sim, not this.
		play_clock = _max_clock()
		while _idx < log.events.size() and float(log.events[_idx]["clock"]) <= play_clock:
			_apply(log.events[_idx])
			_idx += 1
		return
	if not playing:
		return
	var ceiling := _max_clock()
	play_clock = min(play_clock + delta * base_tps * speed, ceiling)
	while _idx < log.events.size() and float(log.events[_idx]["clock"]) <= play_clock:
		_apply(log.events[_idx])
		_idx += 1

func _max_clock() -> float:
	if log.events.is_empty():
		return 0.0
	return float(log.events[log.events.size() - 1]["clock"])

func caught_up() -> bool:
	return _idx >= log.events.size()

func _apply(ev: Dictionary) -> void:
	var d: Dictionary = ev["d"]
	match ev["t"]:
		"spawn":
			var pl := {
				"id": d["id"], "name": d["name"], "color": d["color"],
				"model": d["model"], "role": int(d["role"]), "room": d["room"],
				"alive": true, "is_ghost": false, "from": d["room"], "to": d["room"],
				"depart": 0.0, "arrive": 0.0, "moving": false, "status": "", "thought": "",
			}
			players[d["id"]] = pl
			if not (d["id"] in order):
				order.append(d["id"])
		"move":
			if players.has(d["id"]):
				var pl2: Dictionary = players[d["id"]]
				pl2["from"] = d["from"]; pl2["to"] = d["to"]
				pl2["depart"] = float(d["depart"]); pl2["arrive"] = float(d["arrive"])
				pl2["moving"] = true; pl2["room"] = d["to"]
		"task_start":
			if players.has(d["id"]):
				players[d["id"]]["status"] = d["title"]
		"task_done", "task_failed":
			if players.has(d["id"]):
				players[d["id"]]["status"] = ""
		"progress":
			tasks_done = int(d["done"]); tasks_total = int(d["total"])
		"thought":
			if players.has(d["id"]):
				players[d["id"]]["thought"] = d["text"]
			_push_feed("thought", d.get("name", ""), _color_of(d.get("id", -1)), d["text"])
		"kill":
			if players.has(d["victim"]):
				var v: Dictionary = players[d["victim"]]
				v["alive"] = false
				v["moving"] = false
				v["is_ghost"] = v["role"] == GameEnums.Role.CREWMATE
				v["room"] = d["room"]
			bodies.append({"victim": d["victim"], "room": d["room"]})
			last_event_text = "%s was killed in %s" % [d.get("victim_name", "?"), d.get("room", "?")]
			_push_feed("kill", d.get("killer_name", "?"), _color_of(d.get("killer", -1)),
				"eliminated %s in %s" % [d.get("victim_name", "?"), d.get("room", "?")])
		"meeting_start":
			phase = "meeting"
			bodies.clear()
			for id in players:
				players[id]["moving"] = false
				players[id]["status"] = ""
			meeting = {"active": true, "summary": d.get("summary", ""),
				"transcript": [], "votes": [], "tally": {}, "result_ready": false,
				"ejected": -1, "ejected_name": "", "was_impostor": false}
			last_event_text = d.get("summary", "Meeting called")
		"chat":
			if meeting.get("active", false):
				meeting["transcript"].append({"name": d["name"], "color": _color_of(d["id"]), "text": d["text"]})
			_push_feed("chat", d["name"], _color_of(d["id"]), d["text"])
		"vote":
			if meeting.get("active", false):
				meeting["votes"].append({"name": d.get("voter_name", "?"),
					"color": _color_of(d.get("voter", -1)), "target": int(d.get("target", -1))})
		"vote_result":
			if meeting.get("active", false):
				meeting["tally"] = d.get("tally", {})
				meeting["result_ready"] = true
		"eject":
			var eid := int(d.get("id", -1))
			if meeting.get("active", false):
				meeting["ejected"] = eid
				meeting["ejected_name"] = d.get("name", "")
				meeting["was_impostor"] = bool(d.get("was_impostor", false))
			if eid != -1 and players.has(eid):
				players[eid]["alive"] = false
				players[eid]["is_ghost"] = not bool(d.get("was_impostor", false))
			if eid == -1:
				_push_feed("info", "Vote", Color.WHITE, "No one was ejected.")
			else:
				var tag := "was an Impostor" if bool(d.get("was_impostor", false)) else "was not an Impostor"
				_push_feed("info", d.get("name", "?"), _color_of(eid), "ejected — %s" % tag)
		"phase":
			if d.get("phase", "") == "freeroam":
				phase = "freeroam"
				meeting = {"active": false}
				for id in players:
					if players[id]["alive"]:
						players[id]["room"] = SkeldMap.SPAWN_ROOM
						players[id]["from"] = SkeldMap.SPAWN_ROOM
						players[id]["to"] = SkeldMap.SPAWN_ROOM
						players[id]["moving"] = false
		"win":
			winner = d.get("winner", "")
			phase = "ended"
			finished = true
			_push_feed("info", "Result", Color.WHITE, "%s win!" % winner.capitalize())
			ended.emit(winner)
		_:
			pass

func _push_feed(kind: String, name: String, color: Color, text: String) -> void:
	feed.append({"kind": kind, "name": name, "color": color, "text": text})
	if feed.size() > FEED_MAX:
		feed = feed.slice(feed.size() - FEED_MAX)

func _color_of(id) -> Color:
	if players.has(id):
		return GameEnums.color_of(players[id]["color"])
	return Color.WHITE
