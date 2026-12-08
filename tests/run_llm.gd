extends SceneTree
## Live integration test against a real Ollama server. Runs ONE compact match
## with LLM brains and reports whether models actually drove decisions.
##   godot --headless --path . -s res://tests/run_llm.gd -- model=llama3.2:3b

var _done := false

func _initialize() -> void:
	_run()

func _process(_delta: float) -> bool:
	return _done

func _run() -> void:
	# Wait for the tree to be live before adding nodes — HTTPRequest needs to be
	# genuinely inside the tree, which isn't true yet during _initialize().
	await process_frame
	await process_frame
	var args := _parse_args()
	var model := str(args.get("model", "llama3.2:3b"))
	var rules := _load_json("res://config/game_rules.json")
	var cfg := _load_json("res://config/models.json")

	# Compact, fast match to keep the LLM call count low.
	rules["player_count"] = 3
	rules["impostor_count"] = 1
	rules["tasks_per_crewmate"] = 1
	rules["discussion_rounds"] = 1
	rules["first_kill_delay_ticks"] = 3
	rules["max_ticks"] = 45
	rules["task_max_attempts"] = 2
	cfg["providers"]["ollama"]["request_timeout_sec"] = 40
	cfg["providers"]["ollama"]["num_predict"] = 160

	# All seats on one fast local model (avoids reload thrash).
	var colors := ["red", "blue", "green", "yellow"]
	var seats := []
	for i in range(3):
		seats.append({"name": "Bot-%s" % colors[i], "color": colors[i],
			"provider": "ollama", "model": model, "capabilities": ["tools"]})
	cfg["seats"] = seats

	print("=== LLM integration test — model=%s @ %s ===" % [model, cfg["providers"]["ollama"]["host"]])
	var sim := Simulation.new()
	root.add_child(sim)
	sim.setup(cfg, rules, true, 1234)
	var t0 := Time.get_ticks_msec()
	await sim.run()
	var dt := (Time.get_ticks_msec() - t0) / 1000.0

	var counts := {}
	var sample_thoughts := []
	var sample_chats := []
	for ev in sim.log.events:
		counts[ev["t"]] = int(counts.get(ev["t"], 0)) + 1
		if ev["t"] == "thought" and sample_thoughts.size() < 3:
			sample_thoughts.append("%s: %s" % [ev["d"].get("name", "?"), str(ev["d"]["text"]).substr(0, 120)])
		if ev["t"] == "chat" and sample_chats.size() < 4:
			sample_chats.append("%s: %s" % [ev["d"]["name"], ev["d"]["text"]])

	print("finished in %.1fs — winner=%s, ticks=%d, events=%d" % [dt, _winner(sim), sim.gs.clock, sim.log.events.size()])
	print("event counts: %s" % str(counts))
	print("LLM-driven decisions (thoughts logged): %d" % int(counts.get("thought", 0)))
	print("--- sample reasoning ---")
	for s in sample_thoughts:
		print("  " + s)
	print("--- sample chat ---")
	for s in sample_chats:
		print("  " + s)

	var ok := sim.gs.winner != GameEnums.Winner.NONE
	if int(counts.get("thought", 0)) == 0 and int(counts.get("chat", 0)) == 0:
		print("WARNING: no LLM output detected — provider may be unreachable (all heuristic fallback).")
	print("RESULT: %s" % ("OK" if ok else "FAILED"))
	_done = true
	quit(0 if ok else 1)

func _winner(sim: Simulation) -> String:
	return {GameEnums.Winner.CREW: "crew", GameEnums.Winner.IMPOSTORS: "impostors",
		GameEnums.Winner.TIMEOUT: "timeout", GameEnums.Winner.NONE: "none"}[sim.gs.winner]

func _parse_args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			out[kv[0]] = kv[1]
	return out

func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}
