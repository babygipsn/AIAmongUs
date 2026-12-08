extends SceneTree
## Steps the continuous World with heuristic AIs to completion and validates.
##   godot --headless --path . -s res://tests/run_world.gd -- matches=5

var _done := false

func _process(_d: float) -> bool:
	return _done

func _initialize() -> void:
	var args := _args()
	var rules := _json("res://config/game_rules.json")
	var cfg := _json("res://config/models.json")
	var matches := int(args.get("matches", 5))
	var rects := SkeldGeometry.walkable_rects()

	var wins := {"crew": 0, "impostors": 0, "timeout": 0}
	var fails := 0
	print("=== World (continuous) smoke test — %d matches ===" % matches)
	for m in range(matches):
		var seed_val := 2000 + m
		var w := World.new()
		root.add_child(w)
		w.setup(cfg, rules, false, seed_val)
		var dt := 1.0 / 30.0
		var iters := 0
		var cap := 30 * 600   # 10 min sim-time hard cap
		var off_map := 0
		while w.active and iters < cap:
			w.step(dt)
			iters += 1
			if iters % 30 == 0:
				for p in w.gs.players:
					if not _in_union(p.pos, rects):
						off_map += 1
		var winner := _winner(w)
		var ok := w.gs.winner != GameEnums.Winner.NONE and off_map == 0
		if not ok:
			fails += 1
			print("  match %d: FAIL winner=%s off_map=%d iters=%d" % [m, winner, off_map, iters])
		else:
			wins[winner] = wins.get(winner, 0) + 1
			print("  match %d (seed %d): winner=%s  time=%.1fs  tasks=%d/%d  meetings=%d  events=%d" % [
				m, seed_val, winner, w.gs.time, w.gs.completed_real_tasks(),
				w.gs.total_real_tasks(), w.gs.meetings_called, w.log.events.size()])
		if m == 0:
			w.save_replay("res://replays/world_sample.jsonl")
		w.queue_free()

	print("--- wins: crew=%d impostors=%d timeout=%d ---" % [wins["crew"], wins["impostors"], wins["timeout"]])
	print("RESULT: %s" % ("OK" if fails == 0 else "FAILED (%d)" % fails))
	_done = true
	quit(0 if fails == 0 else 1)

func _in_union(p: Vector2, rects: Array) -> bool:
	for r in rects:
		if (r as Rect2).grow(6.0).has_point(p):
			return true
	return false

func _winner(w: World) -> String:
	return {GameEnums.Winner.CREW: "crew", GameEnums.Winner.IMPOSTORS: "impostors",
		GameEnums.Winner.TIMEOUT: "timeout", GameEnums.Winner.NONE: "none"}[w.gs.winner]

func _args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			out[kv[0]] = kv[1]
	return out

func _json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	var p = JSON.parse_string(f.get_as_text())
	f.close()
	return p if typeof(p) == TYPE_DICTIONARY else {}
