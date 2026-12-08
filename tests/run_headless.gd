extends SceneTree
## Headless match runner + smoke test. Runs several full heuristic (no-LLM)
## matches and validates invariants. Usage:
##   godot --headless --path . -s res://tests/run_headless.gd
## Optional: -- matches=20 seed=1 players=8

var _done := false
var _exit_code := 0

func _initialize() -> void:
	_run_all()   # fire-and-forget coroutine; _process drives frames until done

func _process(_delta: float) -> bool:
	return _done

func _finalize() -> void:
	pass

func _run_all() -> void:
	var args := _parse_args()
	var rules := _load_json("res://config/game_rules.json")
	var cfg := _load_json("res://config/models.json")
	if int(args.get("players", 0)) > 0:
		rules["player_count"] = int(args["players"])

	var matches := int(args.get("matches", 5))
	var wins := {"crew": 0, "impostors": 0, "timeout": 0}
	var total_ticks := 0
	var total_events := 0
	var failures := 0

	print("=== AI Among Us — headless smoke test (%d matches) ===" % matches)
	for m in range(matches):
		var seed_val := int(args.get("seed", 0))
		if seed_val == 0:
			seed_val = 1000 + m
		var sim := Simulation.new()
		root.add_child(sim)
		sim.setup(cfg, rules, false, seed_val)
		await sim.run()
		var res := _validate(sim)
		if not res.ok:
			failures += 1
			print("  match %d (seed %d): FAIL — %s" % [m, seed_val, res.msg])
		else:
			var wname: String = res.winner
			wins[wname] = wins.get(wname, 0) + 1
			total_ticks += sim.gs.clock
			total_events += sim.log.events.size()
			print("  match %d (seed %d): winner=%s  ticks=%d  tasks=%d/%d  meetings=%d  events=%d" % [
				m, seed_val, wname, sim.gs.clock,
				sim.gs.completed_real_tasks(), sim.gs.total_real_tasks(),
				sim.gs.meetings_called, sim.log.events.size()])
		if m == 0:
			sim.save_replay("res://replays/sample.jsonl")
			print("  (saved sample replay to replays/sample.jsonl)")
		sim.queue_free()

	print("--- summary ---")
	print("wins: crew=%d impostors=%d timeout=%d" % [wins["crew"], wins["impostors"], wins["timeout"]])
	if matches - failures > 0:
		print("avg ticks: %.1f   avg events: %.1f" % [
			float(total_ticks) / float(matches - failures),
			float(total_events) / float(matches - failures)])
	if failures > 0:
		print("RESULT: FAILED (%d/%d matches invalid)" % [failures, matches])
		_exit_code = 1
	else:
		print("RESULT: OK (all matches valid)")
	_done = true
	quit(_exit_code)

func _validate(sim: Simulation) -> Dictionary:
	var g: GameState = sim.gs
	if g.winner == GameEnums.Winner.NONE:
		return {"ok": false, "msg": "no winner declared"}
	if g.clock > int(sim.rules.get("max_ticks", 600)) + 50:
		return {"ok": false, "msg": "clock overran max_ticks (%d)" % g.clock}
	if sim.log.events.is_empty():
		return {"ok": false, "msg": "empty event log"}
	if sim.log.events[sim.log.events.size() - 1]["t"] != "win":
		return {"ok": false, "msg": "last event is not 'win'"}
	for ev in sim.log.events:
		if not ev.has("t") or not ev.has("clock") or not ev.has("d"):
			return {"ok": false, "msg": "malformed event: %s" % str(ev)}
	# Sanity: crew win requires all tasks done OR no impostors alive.
	if g.winner == GameEnums.Winner.CREW:
		var tasks_ok := g.total_real_tasks() > 0 and g.completed_real_tasks() >= g.total_real_tasks()
		if not (tasks_ok or g.impostors_alive() == 0):
			return {"ok": false, "msg": "crew win but tasks incomplete and impostors alive"}
	var names := {GameEnums.Winner.CREW: "crew", GameEnums.Winner.IMPOSTORS: "impostors",
		GameEnums.Winner.TIMEOUT: "timeout"}
	return {"ok": true, "winner": names[g.winner]}

func _parse_args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			out[kv[0]] = kv[1]
	return out

func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("cannot open %s" % path)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}
