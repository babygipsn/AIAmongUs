class_name Simulation
extends Node
## Discrete-event engine. Alive players are scheduled by `next_ready`; the actor
## with the smallest one acts next, and its action sets its next ready time.
## Slow puzzles therefore cost real in-game time, opening windows for impostors.
## Produces an EventLog the renderer consumes (live or replayed).

signal match_finished(winner: int)

var gs: GameState
var log: EventLog
var config: Dictionary = {}
var rules: Dictionary = {}
var use_llm: bool = false
var brains: Dictionary = {}          # pid -> Brain
var _seats_by_pid: Dictionary = {}   # pid -> seat config
var _pending_meeting: Dictionary = {}
var _captcha_renderer: Callable = Callable()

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
	_build_players()
	_assign_roles()
	_assign_tasks()
	_build_brains()
	_emit_setup_events()

func set_captcha_renderer(cb: Callable) -> void:
	_captcha_renderer = cb
	for pid in brains:
		var b = brains[pid]
		if b is LLMBrain:
			b.captcha_renderer = cb

# --- Build -------------------------------------------------------------------
func _build_players() -> void:
	var seats: Array = config.get("seats", [])
	var count := int(rules.get("player_count", seats.size()))
	if seats.is_empty():
		push_error("No seats configured")
		return
	var used_names := {}
	for i in range(count):
		var seat: Dictionary = (seats[i % seats.size()]).duplicate(true)
		seat["seat"] = i
		var p := PlayerState.new()
		p.id = i
		p.seat = i
		var base_name := str(seat.get("name", "Bot%d" % i))
		var nm := base_name
		var suffix := 2
		while used_names.has(nm):
			nm = "%s%d" % [base_name, suffix]
			suffix += 1
		used_names[nm] = true
		p.pname = nm
		p.color = str(seat.get("color", "white"))
		p.model_label = ProviderRegistry.model_label(seat)
		p.room = SkeldMap.SPAWN_ROOM
		p.emergency_left = int(rules.get("emergency_meetings_per_player", 1))
		gs.players.append(p)
		_seats_by_pid[p.id] = seat

func _assign_roles() -> void:
	var imp := int(rules.get("impostor_count", 1))
	var ids := gs.players.map(func(p): return p.id)
	# Deterministic shuffle via rng.
	for i in range(ids.size() - 1, 0, -1):
		var j := gs.rng.randi_range(0, i)
		var t = ids[i]; ids[i] = ids[j]; ids[j] = t
	var impostor_ids := ids.slice(0, imp)
	for p in gs.players:
		if p.id in impostor_ids:
			p.role = GameEnums.Role.IMPOSTOR
			p.kill_ready_at = int(rules.get("first_kill_delay_ticks", 15))
		else:
			p.role = GameEnums.Role.CREWMATE

func _assign_tasks() -> void:
	var per := int(rules.get("tasks_per_crewmate", 3))
	var rooms := SkeldMap.all_rooms()
	for p in gs.players:
		for k in range(per):
			var room: String = rooms[gs.rng.randi_range(0, rooms.size() - 1)]
			var slot := k % SkeldMap.task_slots(room)
			var kind := TaskFactory.random_kind(gs.rng)
			var task := TaskFactory.generate(kind, gs.rng, room, slot)
			p.tasks.append(task)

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
		"id": p.id, "name": p.pname, "color": p.color,
		"model": p.model_label, "role": p.role})
	log.add("match_start", 0, {
		"players": gs.players.size(),
		"impostors": int(rules.get("impostor_count", 1)),
		"seed": log.seed_val,
		"llm": use_llm})
	for p in gs.players:
		log.add("spawn", 0, {
			"id": p.id, "name": p.pname, "color": p.color, "seat": p.seat,
			"model": p.model_label, "room": p.room,
			"role": p.role, "tasks": p.real_tasks().size()})
	log.add("roles", 0, {"impostors": gs.impostors().map(func(p): return p.id)})
	log.add("progress", 0, {"done": 0, "total": gs.total_real_tasks()})

# --- Main loop ---------------------------------------------------------------
func run() -> void:
	gs.phase = GameEnums.Phase.FREEROAM
	log.add("phase", gs.clock, {"phase": "freeroam"})
	while true:
		var w := _check_win()
		if w != GameEnums.Winner.NONE:
			_end(w)
			return
		if gs.clock > int(rules.get("max_ticks", 600)):
			_end(GameEnums.Winner.TIMEOUT)
			return
		var actor := _next_actor()
		if actor == null:
			_end(GameEnums.Winner.TIMEOUT)
			return
		gs.clock = max(gs.clock, actor.next_ready)
		await _take_turn(actor)
		if not _pending_meeting.is_empty():
			await _run_meeting(_pending_meeting)
			_pending_meeting = {}

func _next_actor() -> PlayerState:
	var best: PlayerState = null
	for p in gs.players:
		if not _can_act(p):
			continue
		if best == null or p.next_ready < best.next_ready or (p.next_ready == best.next_ready and p.seat < best.seat):
			best = p
	return best

# A dead crewmate keeps finishing tasks as a ghost (as in Among Us), so the crew
# task bar can still be completed. Ghosts can't kill, report, meet, or be seen.
func _has_ghost_tasks(p: PlayerState) -> bool:
	if p.alive or p.role != GameEnums.Role.CREWMATE:
		return false
	for t in p.real_tasks():
		if not t.done:
			return true
	return false

func _can_act(p: PlayerState) -> bool:
	return p.alive or _has_ghost_tasks(p)

func _take_turn(actor: PlayerState) -> void:
	if actor.activity == GameEnums.Activity.MOVING:
		_advance_move(actor)
		if actor.activity == GameEnums.Activity.IDLE:
			await _decide(actor)
	else:
		await _decide(actor)

func _decide(actor: PlayerState) -> void:
	var view := _build_view(actor)
	var action: Dictionary = await brains[actor.id].decide_freeroam(view)
	if action.has("_reasoning"):
		log.add("thought", gs.clock, {"id": actor.id, "name": actor.pname, "text": action["_reasoning"]})
	await _apply_action(actor, action)

# --- Movement ----------------------------------------------------------------
func _start_move(actor: PlayerState, dest: String) -> bool:
	if not SkeldMap.ROOMS.has(dest) or dest == actor.room:
		return false
	var path := SkeldMap.shortest_path(actor.room, dest)
	if path.is_empty():
		return false
	actor.dest = dest
	actor.path = path
	actor.activity = GameEnums.Activity.MOVING
	_schedule_hop(actor)
	return true

func _schedule_hop(actor: PlayerState) -> void:
	var next_hop: String = actor.path[0]
	actor.in_transit = true
	actor.move_from = actor.room
	actor.move_to = next_hop
	actor.move_depart = gs.clock
	actor.move_arrive = gs.clock + int(rules.get("move_ticks_per_room", 4))
	actor.next_ready = actor.move_arrive
	log.add("move", gs.clock, {
		"id": actor.id, "from": actor.move_from, "to": next_hop,
		"depart": actor.move_depart, "arrive": actor.move_arrive})

func _advance_move(actor: PlayerState) -> void:
	actor.room = actor.move_to
	actor.in_transit = false
	if not actor.path.is_empty():
		actor.path.pop_front()
	if actor.path.is_empty():
		actor.activity = GameEnums.Activity.IDLE
	else:
		_schedule_hop(actor)

# --- Actions -----------------------------------------------------------------
func _apply_action(actor: PlayerState, action: Dictionary) -> void:
	match str(action.get("type", "wait")):
		"move":
			if not _start_move(actor, str(action.get("room", ""))):
				_do_wait(actor)
		"task":
			await _do_task(actor)
		"kill":
			_do_kill(actor, int(action.get("target", -1)))
		"report":
			_do_report(actor)
		"meeting":
			_do_emergency(actor)
		_:
			_do_wait(actor)

func _do_wait(actor: PlayerState) -> void:
	actor.activity = GameEnums.Activity.IDLE
	actor.next_ready = gs.clock + int(rules.get("wait_ticks", 3))

func _do_task(actor: PlayerState) -> void:
	var idx := actor.next_incomplete_task_here()
	if idx < 0:
		_do_wait(actor)
		return
	var task: TaskInstance = actor.tasks[idx]
	log.add("task_start", gs.clock, {"id": actor.id, "name": actor.pname,
		"title": task.title, "kind": task.kind, "room": task.room})
	var answer: String = await brains[actor.id].solve_task(task)
	var ok := task.verify(answer)
	actor.next_ready = gs.clock + int(rules.get("task_attempt_ticks", int(rules.get("move_ticks_per_room", 4)) * 2))
	log.add("task_attempt", gs.clock, {"id": actor.id, "name": actor.pname,
		"title": task.title, "ok": ok, "attempt": task.attempts})
	if ok:
		task.done = true
		log.add("task_done", gs.clock, {"id": actor.id, "name": actor.pname, "title": task.title, "room": task.room})
	elif task.attempts >= int(rules.get("task_max_attempts", 4)):
		task.done = true
		log.add("task_failed", gs.clock, {"id": actor.id, "name": actor.pname, "title": task.title, "room": task.room})
	if actor.role == GameEnums.Role.CREWMATE:
		log.add("progress", gs.clock, {"done": gs.completed_real_tasks(), "total": gs.total_real_tasks()})

func _do_kill(actor: PlayerState, target_id: int) -> void:
	var victim := gs.by_id(target_id)
	if actor.role != GameEnums.Role.IMPOSTOR or gs.clock < actor.kill_ready_at:
		_do_wait(actor); return
	if victim == null or not victim.alive or victim.room != actor.room or victim.in_transit or actor.in_transit:
		_do_wait(actor); return
	if bool(rules.get("kill_requires_unwitnessed", true)):
		var witnesses := gs.present_in_room(actor.room).filter(func(p):
			return p.id != actor.id and p.id != victim.id and p.role == GameEnums.Role.CREWMATE)
		if not witnesses.is_empty():
			_do_wait(actor); return
	victim.alive = false
	victim.in_transit = false
	victim.path = []
	victim.activity = GameEnums.Activity.IDLE if _has_ghost_tasks(victim) else GameEnums.Activity.DEAD
	victim.next_ready = gs.clock + int(rules.get("wait_ticks", 3))
	gs.bodies.append({"victim": victim.id, "room": actor.room, "reported": false})
	actor.kill_ready_at = gs.clock + int(rules.get("kill_cooldown_ticks", 20))
	actor.next_ready = gs.clock + int(rules.get("kill_ticks", 2))
	log.add("kill", gs.clock, {"killer": actor.id, "killer_name": actor.pname,
		"victim": victim.id, "victim_name": victim.pname, "room": actor.room})

func _do_report(actor: PlayerState) -> void:
	var body := gs.undiscovered_body_in(actor.room)
	if body.is_empty():
		_do_wait(actor); return
	_pending_meeting = {"reason": "report", "reporter": actor.id,
		"body": body["victim"], "room": actor.room}

func _do_emergency(actor: PlayerState) -> void:
	if actor.room != "Cafeteria" or actor.emergency_left <= 0:
		_do_wait(actor); return
	actor.emergency_left -= 1
	_pending_meeting = {"reason": "emergency", "caller": actor.id}

# --- View --------------------------------------------------------------------
func _build_view(actor: PlayerState) -> Dictionary:
	var here := gs.present_in_room(actor.room).filter(func(p): return p.id != actor.id)
	var tasks_here := []
	for i in actor.tasks.size():
		var t: TaskInstance = actor.tasks[i]
		if not t.done and t.room == actor.room:
			tasks_here.append({"index": i, "title": t.title})
	var is_ghost := not actor.alive
	var body_here := (not is_ghost) and not gs.undiscovered_body_in(actor.room).is_empty()

	var kill_targets := []
	if actor.alive and actor.role == GameEnums.Role.IMPOSTOR and gs.clock >= actor.kill_ready_at:
		var crew_present := here.filter(func(p): return p.role == GameEnums.Role.CREWMATE)
		if not bool(rules.get("kill_requires_unwitnessed", true)) or crew_present.size() == 1:
			kill_targets = crew_present.map(func(p): return {"id": p.id, "name": p.pname})

	var can_meeting := actor.alive and actor.room == "Cafeteria" and actor.emergency_left > 0
	var legal := ["move", "wait"]
	if actor.has_task_here():
		legal.append("task")
	if not kill_targets.is_empty():
		legal.append("kill")
	if body_here:
		legal.append("report")
	if can_meeting:
		legal.append("meeting")

	var remaining := actor.real_tasks().filter(func(t): return not t.done).size()
	return {
		"self": {"id": actor.id, "name": actor.pname, "color": actor.color,
			"room": actor.room, "role": actor.role},
		"clock": gs.clock,
		"here_names": here.map(func(p): return p.pname),
		"neighbors": SkeldMap.neighbors(actor.room),
		"tasks_here": tasks_here,
		"tasks_remaining": remaining,
		"body_here": body_here,
		"kill_targets": kill_targets,
		"can_call_meeting": can_meeting,
		"legal_actions": legal,
	}

# --- Meetings ----------------------------------------------------------------
func _run_meeting(meeting: Dictionary) -> void:
	gs.phase = GameEnums.Phase.MEETING
	gs.meetings_called += 1
	var alive := gs.alive_players()
	var summary := ""
	if meeting["reason"] == "report":
		summary = "%s reported %s's body in %s." % [
			gs.by_id(meeting["reporter"]).pname, gs.by_id(meeting["body"]).pname, meeting["room"]]
	else:
		summary = "%s called an emergency meeting." % gs.by_id(meeting["caller"]).pname
	log.add("meeting_start", gs.clock, {"reason": meeting["reason"], "summary": summary,
		"alive": alive.map(func(p): return p.id)})
	# All bodies are now known; clear the map.
	for b in gs.bodies:
		b["reported"] = true
	gs.bodies.clear()

	var transcript := []
	for round_idx in range(int(rules.get("discussion_rounds", 2))):
		for p in alive:
			var vw := {"meeting_summary": summary, "transcript": transcript,
				"self": {"id": p.id, "name": p.pname}}
			var line: String = await brains[p.id].discuss(vw)
			transcript.append({"speaker": p.pname, "id": p.id, "text": line})
			log.add("chat", gs.clock, {"id": p.id, "name": p.pname, "text": line, "round": round_idx})
			gs.clock += int(rules.get("chat_ticks", 2))

	var candidates := alive.map(func(p): return {"id": p.id, "name": p.pname})
	var candidate_ids := alive.map(func(p): return p.id)
	var tally := {}
	for p in alive:
		var vw := {"meeting_summary": summary, "transcript": transcript,
			"candidates": candidates, "self": {"id": p.id, "name": p.pname}}
		var tgt: int = await brains[p.id].vote(vw)
		if tgt != -1 and not (tgt in candidate_ids):
			tgt = -1
		tally[tgt] = int(tally.get(tgt, 0)) + 1
		log.add("vote", gs.clock, {"voter": p.id, "voter_name": p.pname, "target": tgt})
		gs.clock += 1

	var ejected := _resolve_vote(tally)
	log.add("vote_result", gs.clock, {"tally": _named_tally(tally), "ejected": ejected})
	if ejected != -1:
		var ep := gs.by_id(ejected)
		ep.alive = false
		ep.in_transit = false
		ep.path = []
		ep.activity = GameEnums.Activity.IDLE if _has_ghost_tasks(ep) else GameEnums.Activity.DEAD
		log.add("eject", gs.clock, {"id": ejected, "name": ep.pname,
			"was_impostor": ep.role == GameEnums.Role.IMPOSTOR})
	else:
		log.add("eject", gs.clock, {"id": -1, "name": "", "was_impostor": false})

	_post_meeting_reset()
	gs.phase = GameEnums.Phase.FREEROAM
	log.add("phase", gs.clock, {"phase": "freeroam"})

func _resolve_vote(tally: Dictionary) -> int:
	var best := -999
	var best_target := -1
	var tie := false
	for k in tally:
		var v: int = tally[k]
		if v > best:
			best = v; best_target = k; tie = false
		elif v == best:
			tie = true
	if tie or best_target == -1:
		return -1
	return best_target

func _named_tally(tally: Dictionary) -> Dictionary:
	var out := {}
	for k in tally:
		var label := "skip" if k == -1 else gs.by_id(k).pname
		out[label] = tally[k]
	return out

func _post_meeting_reset() -> void:
	gs.clock += int(rules.get("meeting_ticks", 5))
	for p in gs.players:
		if p.alive:
			p.room = SkeldMap.SPAWN_ROOM
			p.in_transit = false
			p.path = []
			p.dest = ""
			p.activity = GameEnums.Activity.IDLE
			p.next_ready = gs.clock
			if p.role == GameEnums.Role.IMPOSTOR:
				p.kill_ready_at = gs.clock + int(rules.get("kill_cooldown_ticks", 20))
		elif _has_ghost_tasks(p):
			p.next_ready = gs.clock

# --- Win / end ---------------------------------------------------------------
func _check_win() -> int:
	if gs.impostors_alive() == 0:
		return GameEnums.Winner.CREW
	if gs.impostors_alive() >= gs.crew_alive():
		return GameEnums.Winner.IMPOSTORS
	if gs.total_real_tasks() > 0 and gs.completed_real_tasks() >= gs.total_real_tasks():
		return GameEnums.Winner.CREW
	return GameEnums.Winner.NONE

func _end(winner: int) -> void:
	gs.phase = GameEnums.Phase.ENDED
	gs.winner = winner
	var names := {GameEnums.Winner.CREW: "crew", GameEnums.Winner.IMPOSTORS: "impostors",
		GameEnums.Winner.TIMEOUT: "timeout", GameEnums.Winner.NONE: "none"}
	log.add("win", gs.clock, {"winner": names[winner]})
	match_finished.emit(winner)

func save_replay(path: String) -> void:
	log.save_jsonl(path)
