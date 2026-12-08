class_name World
extends Node
## Real-time authoritative simulation on the continuous Skeld (v2). Reuses the
## Brains, tasks, providers, and meeting/vote logic; movement is continuous
## waypoint-following and time is real seconds. `step(delta)` advances it (called
## from _physics_process live, or in a tight loop headlessly with heuristic AIs).
## Also appends to an EventLog for replay.

signal match_finished(winner: int)

var gs: GameState
var log: EventLog
var config: Dictionary = {}
var rules: Dictionary = {}
var use_llm: bool = false
var brains: Dictionary = {}
var _seats_by_pid: Dictionary = {}
var _pending_meeting: Dictionary = {}
var active: bool = false
var _meeting_running: bool = false

# Cached real-time params.
var _speed: float
var _kill_cd: float
var _first_kill: float
var _task_sec: float
var _kill_r: float
var _witness_r: float
var _vision_r: float
var _report_r: float
var _think_iv: float
var _wait_sec: float
var _max_time: float

func setup(cfg: Dictionary, rules_in: Dictionary, use_llm_in: bool, seed_in: int) -> void:
	config = cfg
	rules = rules_in
	use_llm = use_llm_in
	gs = GameState.new()
	gs.rules = rules
	gs.rng = RandomNumberGenerator.new()
	var s := seed_in
	if s == 0:
		s = int(Time.get_unix_time_from_system()) ^ (randi())
	gs.rng.seed = s
	log = EventLog.new()
	log.seed_val = s
	_cache_params()
	_build_players()
	_assign_roles()
	_assign_tasks()
	_build_brains()
	_emit_setup_events()
	gs.phase = GameEnums.Phase.FREEROAM
	active = true
	log.add("phase", 0, {"phase": "freeroam"})

func _cache_params() -> void:
	_speed = float(rules.get("move_speed_px", 135.0))
	_kill_cd = float(rules.get("kill_cooldown_sec", 25.0))
	_first_kill = float(rules.get("first_kill_delay_sec", 10.0))
	_task_sec = float(rules.get("task_attempt_sec", 4.0))
	_kill_r = float(rules.get("kill_radius", 74.0))
	_witness_r = float(rules.get("witness_radius", 300.0))
	_vision_r = float(rules.get("vision_radius", 340.0))
	_report_r = float(rules.get("report_radius", 95.0))
	_think_iv = float(rules.get("think_interval_sec", 0.35))
	_wait_sec = float(rules.get("wait_sec", 1.0))
	_max_time = float(rules.get("max_time_sec", 300.0))

func set_captcha_renderer(cb: Callable) -> void:
	for pid in brains:
		if brains[pid] is LLMBrain:
			brains[pid].captcha_renderer = cb

func _clk() -> int:
	return int(round(gs.time * 1000.0))

# --- Build (mirrors the v1 simulation, positioned in continuous space) -------
func _build_players() -> void:
	var seats: Array = config.get("seats", [])
	var count := int(rules.get("player_count", seats.size()))
	if seats.is_empty():
		push_error("No seats configured")
		return
	var center := SkeldGeometry.center_of(SkeldGeometry.SPAWN_ROOM)
	var used := {}
	for i in range(count):
		var seat: Dictionary = (seats[i % seats.size()]).duplicate(true)
		seat["seat"] = i
		var p := PlayerState.new()
		p.id = i
		p.seat = i
		var base := str(seat.get("name", "Bot%d" % i))
		var nm := base
		var sfx := 2
		while used.has(nm):
			nm = "%s%d" % [base, sfx]
			sfx += 1
		used[nm] = true
		p.pname = nm
		p.color = str(seat.get("color", "white"))
		p.model_label = ProviderRegistry.model_label(seat)
		p.room = SkeldGeometry.SPAWN_ROOM
		p.emergency_left = int(rules.get("emergency_meetings_per_player", 1))
		var ang := TAU * float(i) / float(count)
		p.pos = center + Vector2(cos(ang), sin(ang)) * 105.0
		p.move_speed = _speed
		gs.players.append(p)
		_seats_by_pid[p.id] = seat

func _assign_roles() -> void:
	var imp := int(rules.get("impostor_count", 1))
	var ids := gs.players.map(func(p): return p.id)
	for i in range(ids.size() - 1, 0, -1):
		var j := gs.rng.randi_range(0, i)
		var t = ids[i]; ids[i] = ids[j]; ids[j] = t
	var imp_ids := ids.slice(0, imp)
	for p in gs.players:
		if p.id in imp_ids:
			p.role = GameEnums.Role.IMPOSTOR
			p.kill_ready_at = _first_kill
		else:
			p.role = GameEnums.Role.CREWMATE

func _assign_tasks() -> void:
	var per := int(rules.get("tasks_per_crewmate", 3))
	var rooms := SkeldGeometry.all_rooms()
	for p in gs.players:
		for k in range(per):
			var room: String = rooms[gs.rng.randi_range(0, rooms.size() - 1)]
			var slot := k % SkeldGeometry.task_slots(room)
			var kind := TaskFactory.random_kind(gs.rng)
			p.tasks.append(TaskFactory.generate(kind, gs.rng, room, slot))

func _build_brains() -> void:
	for p in gs.players:
		var seat: Dictionary = _seats_by_pid[p.id]
		var brain: Brain = null
		if use_llm:
			var prov := ProviderRegistry.make_provider(seat, config.get("providers", {}), self)
			if prov != null:
				var vision: bool = "vision" in seat.get("capabilities", [])
				brain = LLMBrain.new().setup_llm(gs, p, prov, vision)
		if brain == null:
			brain = Brain.new().setup(gs, p)
		brains[p.id] = brain

func _emit_setup_events() -> void:
	log.roster = gs.players.map(func(p): return {
		"id": p.id, "name": p.pname, "color": p.color, "model": p.model_label, "role": p.role})
	log.add("match_start", 0, {"players": gs.players.size(),
		"impostors": int(rules.get("impostor_count", 1)), "seed": log.seed_val, "llm": use_llm})
	for p in gs.players:
		log.add("spawn", 0, {"id": p.id, "name": p.pname, "color": p.color, "seat": p.seat,
			"model": p.model_label, "room": p.room, "role": p.role, "tasks": p.real_tasks().size(),
			"x": p.pos.x, "y": p.pos.y})
	log.add("roles", 0, {"impostors": gs.impostors().map(func(p): return p.id)})
	log.add("progress", 0, {"done": 0, "total": gs.total_real_tasks()})

# --- Real-time step ----------------------------------------------------------
func step(delta: float) -> void:
	if not active:
		return
	if gs.phase == GameEnums.Phase.MEETING:
		return
	gs.time += delta
	if gs.time > _max_time:
		_end(GameEnums.Winner.TIMEOUT)
		return
	for a in gs.players:
		if not _can_act(a) or a.busy:
			continue
		_step_agent(a, delta)
	if not _pending_meeting.is_empty() and not _meeting_running:
		var m := _pending_meeting
		_pending_meeting = {}
		gs.phase = GameEnums.Phase.MEETING
		_run_meeting(m)   # fire-and-forget; resolves synchronously for heuristic
	var w := _check_win()
	if w != GameEnums.Winner.NONE:
		_end(w)

func _step_agent(a: PlayerState, delta: float) -> void:
	if a.moving:
		_advance_move(a, delta)
		return
	if a.task_timer > 0.0:
		a.task_timer -= delta
		if a.task_timer <= 0.0:
			_do_task_attempt(a)
		return
	if gs.time >= a.think_at:
		_request_decision(a)

func _advance_move(a: PlayerState, delta: float) -> void:
	var budget := a.move_speed * delta
	while budget > 0.0 and not a.waypoints.is_empty():
		var target: Vector2 = a.waypoints[0]
		var to := target - a.pos
		var d := to.length()
		if d <= budget:
			a.pos = target
			a.waypoints.pop_front()
			budget -= d
		else:
			a.pos += to / d * budget
			if absf(to.x) > 1.0:
				a.facing = signf(to.x)
			budget = 0.0
	var rm := SkeldGeometry.room_at(a.pos)
	if rm != "":
		a.room = rm
	if a.waypoints.is_empty():
		a.moving = false
		a.think_at = gs.time   # decide immediately on arrival

func _request_decision(a: PlayerState) -> void:
	a.busy = true
	var view := _build_view(a)
	var action: Dictionary = await brains[a.id].decide_freeroam(view)
	if not active:
		a.busy = false
		return
	if action.has("_reasoning"):
		log.add("thought", _clk(), {"id": a.id, "name": a.pname, "text": action["_reasoning"]})
	_apply_intent(a, action)
	a.think_at = gs.time + _think_iv
	a.busy = false

func _apply_intent(a: PlayerState, action: Dictionary) -> void:
	match str(action.get("type", "wait")):
		"move":
			_start_move(a, str(action.get("room", "")))
		"task":
			_begin_task(a)
		"kill":
			_do_kill(a, int(action.get("target", -1)))
		"report":
			_do_report(a)
		"meeting":
			_do_emergency(a)
		_:
			a.think_at = gs.time + _wait_sec

func _start_move(a: PlayerState, room: String) -> void:
	if not SkeldGeometry.ROOMS.has(room):
		a.think_at = gs.time + _wait_sec
		return
	a.waypoints = SkeldGeometry.waypoints_to_room(a.pos, room)
	a.moving = not a.waypoints.is_empty()
	if not a.moving:
		a.think_at = gs.time + _wait_sec

func _begin_task(a: PlayerState) -> void:
	var idx := a.next_incomplete_task_here()
	if idx < 0:
		a.think_at = gs.time + _wait_sec
		return
	var task: TaskInstance = a.tasks[idx]
	a.task_timer = _task_sec
	log.add("task_start", _clk(), {"id": a.id, "name": a.pname, "title": task.title,
		"kind": task.kind, "room": task.room})

func _do_task_attempt(a: PlayerState) -> void:
	a.busy = true
	var idx := a.next_incomplete_task_here()
	if idx < 0:
		a.busy = false
		return
	var task: TaskInstance = a.tasks[idx]
	var answer: String = await brains[a.id].solve_task(task)
	if not active:
		a.busy = false
		return
	var ok := task.verify(answer)
	log.add("task_attempt", _clk(), {"id": a.id, "name": a.pname, "title": task.title,
		"ok": ok, "attempt": task.attempts})
	if ok:
		task.done = true
		log.add("task_done", _clk(), {"id": a.id, "name": a.pname, "title": task.title, "room": task.room})
	elif task.attempts >= int(rules.get("task_max_attempts", 4)):
		task.done = true
		log.add("task_failed", _clk(), {"id": a.id, "name": a.pname, "title": task.title, "room": task.room})
	if a.role == GameEnums.Role.CREWMATE:
		log.add("progress", _clk(), {"done": gs.completed_real_tasks(), "total": gs.total_real_tasks()})
	a.think_at = gs.time
	a.busy = false

func _do_kill(a: PlayerState, target_id: int) -> void:
	if a.role != GameEnums.Role.IMPOSTOR or gs.time < a.kill_ready_at:
		return
	var v := gs.by_id(target_id)
	if v == null or not v.alive or a.pos.distance_to(v.pos) > _kill_r:
		return
	if bool(rules.get("kill_requires_unwitnessed", true)):
		for w in gs.players:
			if w.alive and w.id != a.id and w.id != v.id and w.role == GameEnums.Role.CREWMATE:
				if w.pos.distance_to(a.pos) <= _witness_r:
					return
	v.alive = false
	v.moving = false
	v.waypoints = []
	v.activity = GameEnums.Activity.IDLE if _has_ghost_tasks(v) else GameEnums.Activity.DEAD
	v.think_at = gs.time + _wait_sec
	gs.bodies.append({"victim": v.id, "room": v.room, "x": v.pos.x, "y": v.pos.y, "reported": false})
	a.kill_ready_at = gs.time + _kill_cd
	a.think_at = gs.time + 0.5
	log.add("kill", _clk(), {"killer": a.id, "killer_name": a.pname, "victim": v.id,
		"victim_name": v.pname, "room": v.room, "x": v.pos.x, "y": v.pos.y})

func _do_report(a: PlayerState) -> void:
	for b in gs.bodies:
		if not b["reported"] and a.pos.distance_to(Vector2(b["x"], b["y"])) <= _report_r:
			_pending_meeting = {"reason": "report", "reporter": a.id, "body": b["victim"], "room": a.room}
			return
	a.think_at = gs.time + _wait_sec

func _do_emergency(a: PlayerState) -> void:
	if a.room == "Cafeteria" and a.emergency_left > 0:
		a.emergency_left -= 1
		_pending_meeting = {"reason": "emergency", "caller": a.id}
	else:
		a.think_at = gs.time + _wait_sec

# --- Perception (FOV) --------------------------------------------------------
func _build_view(a: PlayerState) -> Dictionary:
	var room := a.room if a.room != "" else SkeldGeometry._nearest_room(a.pos)
	var visible := []
	for p in gs.players:
		if p.id != a.id and p.alive and p.pos.distance_to(a.pos) <= _vision_r:
			visible.append(p)
	var tasks_here := []
	for i in a.tasks.size():
		var t: TaskInstance = a.tasks[i]
		if not t.done and t.room == room:
			tasks_here.append({"index": i, "title": t.title})
	var body_here := false
	for b in gs.bodies:
		if not b["reported"] and a.pos.distance_to(Vector2(b["x"], b["y"])) <= _report_r:
			body_here = true
			break
	var kill_targets := []
	if a.alive and a.role == GameEnums.Role.IMPOSTOR and gs.time >= a.kill_ready_at:
		for p in visible:
			if p.role == GameEnums.Role.CREWMATE and a.pos.distance_to(p.pos) <= _kill_r:
				var witnessed := false
				if bool(rules.get("kill_requires_unwitnessed", true)):
					for w in gs.players:
						if w.alive and w.id != a.id and w.id != p.id and w.role == GameEnums.Role.CREWMATE and w.pos.distance_to(a.pos) <= _witness_r:
							witnessed = true
							break
				if not witnessed:
					kill_targets.append({"id": p.id, "name": p.pname})
	var can_meeting := a.alive and room == "Cafeteria" and a.emergency_left > 0
	var legal := ["move", "wait"]
	if a.has_task_here():
		legal.append("task")
	if not kill_targets.is_empty():
		legal.append("kill")
	if body_here:
		legal.append("report")
	if can_meeting:
		legal.append("meeting")
	return {
		"self": {"id": a.id, "name": a.pname, "color": a.color, "room": room, "role": a.role},
		"clock": int(gs.time),
		"here_names": visible.map(func(p): return p.pname),
		"neighbors": SkeldGeometry.neighbors(room),
		"all_rooms": SkeldGeometry.all_rooms(),
		"tasks_here": tasks_here,
		"tasks_remaining": a.real_tasks().filter(func(t): return not t.done).size(),
		"body_here": body_here,
		"kill_targets": kill_targets,
		"can_call_meeting": can_meeting,
		"legal_actions": legal,
	}

# --- Meetings (ported; spatial-agnostic) ------------------------------------
func _run_meeting(meeting: Dictionary) -> void:
	_meeting_running = true
	gs.meetings_called += 1
	var alive := gs.alive_players()
	var summary := ""
	if meeting["reason"] == "report":
		summary = "%s reported %s's body in %s." % [gs.by_id(meeting["reporter"]).pname,
			gs.by_id(meeting["body"]).pname, meeting["room"]]
	else:
		summary = "%s called an emergency meeting." % gs.by_id(meeting["caller"]).pname
	log.add("meeting_start", _clk(), {"reason": meeting["reason"], "summary": summary,
		"alive": alive.map(func(p): return p.id)})
	gs.bodies.clear()

	var transcript := []
	for round_idx in range(int(rules.get("discussion_rounds", 2))):
		for p in alive:
			var vw := {"meeting_summary": summary, "transcript": transcript, "self": {"id": p.id, "name": p.pname}}
			var line: String = await brains[p.id].discuss(vw)
			transcript.append({"speaker": p.pname, "id": p.id, "text": line})
			gs.time += 0.5
			log.add("chat", _clk(), {"id": p.id, "name": p.pname, "text": line, "round": round_idx})

	var candidates := alive.map(func(p): return {"id": p.id, "name": p.pname})
	var candidate_ids := alive.map(func(p): return p.id)
	var tally := {}
	for p in alive:
		var vw := {"meeting_summary": summary, "transcript": transcript, "candidates": candidates,
			"self": {"id": p.id, "name": p.pname}}
		var tgt: int = await brains[p.id].vote(vw)
		if tgt != -1 and not (tgt in candidate_ids):
			tgt = -1
		tally[tgt] = int(tally.get(tgt, 0)) + 1
		gs.time += 0.3
		log.add("vote", _clk(), {"voter": p.id, "voter_name": p.pname, "target": tgt})

	var ejected := _resolve_vote(tally)
	log.add("vote_result", _clk(), {"tally": _named_tally(tally), "ejected": ejected})
	if ejected != -1:
		var ep := gs.by_id(ejected)
		ep.alive = false
		ep.moving = false
		ep.waypoints = []
		ep.activity = GameEnums.Activity.IDLE if _has_ghost_tasks(ep) else GameEnums.Activity.DEAD
		log.add("eject", _clk(), {"id": ejected, "name": ep.pname, "was_impostor": ep.role == GameEnums.Role.IMPOSTOR})
	else:
		log.add("eject", _clk(), {"id": -1, "name": "", "was_impostor": false})

	_post_meeting_reset()
	gs.phase = GameEnums.Phase.FREEROAM
	log.add("phase", _clk(), {"phase": "freeroam"})
	_meeting_running = false
	var w := _check_win()
	if w != GameEnums.Winner.NONE:
		_end(w)

func _resolve_vote(tally: Dictionary) -> int:
	var best := -999
	var best_t := -1
	var tie := false
	for k in tally:
		var v: int = tally[k]
		if v > best:
			best = v; best_t = k; tie = false
		elif v == best:
			tie = true
	if tie or best_t == -1:
		return -1
	return best_t

func _named_tally(tally: Dictionary) -> Dictionary:
	var out := {}
	for k in tally:
		out["skip" if k == -1 else gs.by_id(k).pname] = tally[k]
	return out

func _post_meeting_reset() -> void:
	var center := SkeldGeometry.center_of(SkeldGeometry.SPAWN_ROOM)
	var alive := gs.alive_players()
	var n: int = max(alive.size(), 1)
	var i := 0
	for p in gs.players:
		if p.alive:
			var ang := TAU * float(i) / float(n)
			p.pos = center + Vector2(cos(ang), sin(ang)) * 105.0
			p.room = SkeldGeometry.SPAWN_ROOM
			p.moving = false
			p.waypoints = []
			p.task_timer = 0.0
			p.think_at = gs.time
			i += 1
			if p.role == GameEnums.Role.IMPOSTOR:
				p.kill_ready_at = gs.time + _kill_cd
		elif _has_ghost_tasks(p):
			p.think_at = gs.time

# --- Win / helpers -----------------------------------------------------------
func _has_ghost_tasks(p: PlayerState) -> bool:
	if p.alive or p.role != GameEnums.Role.CREWMATE:
		return false
	for t in p.real_tasks():
		if not t.done:
			return true
	return false

func _can_act(p: PlayerState) -> bool:
	return p.alive or _has_ghost_tasks(p)

func _check_win() -> int:
	if gs.impostors_alive() == 0:
		return GameEnums.Winner.CREW
	if gs.impostors_alive() >= gs.crew_alive():
		return GameEnums.Winner.IMPOSTORS
	if gs.total_real_tasks() > 0 and gs.completed_real_tasks() >= gs.total_real_tasks():
		return GameEnums.Winner.CREW
	return GameEnums.Winner.NONE

func _end(winner: int) -> void:
	if not active:
		return
	gs.phase = GameEnums.Phase.ENDED
	gs.winner = winner
	active = false
	var names := {GameEnums.Winner.CREW: "crew", GameEnums.Winner.IMPOSTORS: "impostors",
		GameEnums.Winner.TIMEOUT: "timeout", GameEnums.Winner.NONE: "none"}
	log.add("win", _clk(), {"winner": names[winner]})
	match_finished.emit(winner)

func save_replay(path: String) -> void:
	log.save_jsonl(path)
