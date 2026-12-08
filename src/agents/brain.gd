class_name Brain
extends RefCounted
## Base decision-maker. This base IS the heuristic bot: it plays a complete,
## valid game with no LLM, so the engine can run/tests headlessly. LLMBrain
## subclasses this and falls back to these heuristics on any failure.

var gs: GameState
var me: PlayerState

func setup(state: GameState, player: PlayerState) -> Brain:
	gs = state
	me = player
	return self

# --- Public API (overridden by LLMBrain) ------------------------------------
func decide_freeroam(view: Dictionary) -> Dictionary:
	return _heuristic_freeroam(view)

func discuss(view: Dictionary) -> String:
	return _heuristic_discuss(view)

func vote(view: Dictionary) -> int:
	return _heuristic_vote(view)

func solve_task(task: TaskInstance) -> String:
	return _heuristic_solve(task)

# --- Heuristic implementations ----------------------------------------------
func _heuristic_freeroam(view: Dictionary) -> Dictionary:
	if view["body_here"] and gs.rng.randf() < 0.85:
		return {"type": "report"}
	if me.role == GameEnums.Role.IMPOSTOR:
		return _imp_freeroam(view)
	return _crew_freeroam(view)

func _crew_freeroam(view: Dictionary) -> Dictionary:
	if me.has_task_here():
		return {"type": "task"}
	var target := _nearest_task_room()
	if target != "":
		return {"type": "move", "room": target}
	if view["can_call_meeting"] and gs.rng.randf() < 0.03:
		return {"type": "meeting"}
	return {"type": "move", "room": _random_room_not_current()}

func _imp_freeroam(view: Dictionary) -> Dictionary:
	var targets: Array = view["kill_targets"]
	if not targets.is_empty() and gs.rng.randf() < 0.8:
		var pick = targets[gs.rng.randi_range(0, targets.size() - 1)]
		return {"type": "kill", "target": pick["id"]}
	if gs.rng.randf() < 0.15:
		return {"type": "wait"}
	return {"type": "move", "room": _random_room_not_current()}

func _heuristic_discuss(view: Dictionary) -> String:
	var others: Array = _other_alive_names()
	if me.role == GameEnums.Role.IMPOSTOR:
		var opts := [
			"I was doing tasks in %s the whole time." % me.room,
			"Not me. %s was acting strange." % (_pick(others)),
			"I didn't see anything suspicious, honestly.",
		]
		return _pick(opts)
	var opts2 := [
		"I was in %s, saw nobody die." % me.room,
		"%s seems suspicious to me." % (_pick(others)),
		"Where was the body found? I have an alibi.",
		"I'm a crewmate, focus on who was near the body.",
	]
	return _pick(opts2)

func _heuristic_vote(view: Dictionary) -> int:
	var candidates: Array = view["candidates"]
	var skip_first: bool = gs.rng.randf() < 0.4
	if candidates.is_empty() or skip_first:
		return -1
	if me.role == GameEnums.Role.IMPOSTOR:
		# Prefer voting a crewmate.
		var crew := candidates.filter(func(c): return c["id"] != me.id and not _is_impostor(c["id"]))
		if not crew.is_empty():
			return crew[gs.rng.randi_range(0, crew.size() - 1)]["id"]
	var pool := candidates.filter(func(c): return c["id"] != me.id)
	if pool.is_empty():
		return -1
	return pool[gs.rng.randi_range(0, pool.size() - 1)]["id"]

func _heuristic_solve(task: TaskInstance) -> String:
	var p := 0.6 if task.difficulty <= 1 else 0.5
	if gs.rng.randf() < p:
		return task.answer
	match task.kind:
		"captcha":
			return "0,0"
		"word":
			return "ZZZZ"
		_:
			if task.answer.is_valid_int():
				return str(int(task.answer) + gs.rng.randi_range(1, 5))
			return "0"

# --- Helpers ----------------------------------------------------------------
func _nearest_task_room() -> String:
	var best := ""
	var best_len := 9999
	for t in me.tasks:
		if t.done:
			continue
		var l := 0 if t.room == me.room else SkeldMap.shortest_path(me.room, t.room).size()
		if l < best_len:
			best_len = l
			best = t.room
	return best

func _random_room_not_current() -> String:
	var rooms := SkeldMap.all_rooms()
	var r: String = rooms[gs.rng.randi_range(0, rooms.size() - 1)]
	var guard := 0
	while r == me.room and guard < 20:
		r = rooms[gs.rng.randi_range(0, rooms.size() - 1)]
		guard += 1
	return r

func _other_alive_names() -> Array:
	return gs.alive_players().filter(func(p): return p.id != me.id).map(func(p): return p.pname)

func _is_impostor(pid: int) -> bool:
	var p := gs.by_id(pid)
	return p != null and p.role == GameEnums.Role.IMPOSTOR

func _pick(arr: Array):
	if arr.is_empty():
		return "hmm"
	return arr[gs.rng.randi_range(0, arr.size() - 1)]
