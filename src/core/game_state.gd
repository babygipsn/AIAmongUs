class_name GameState
extends RefCounted
## Snapshot of the whole match. Serializable, no rendering/LLM.

var players: Array = []           # Array[PlayerState]
var phase: int = GameEnums.Phase.LOBBY
var clock: int = 0                # v1 discrete-event tick
var time: float = 0.0            # v2 real-time seconds
var bodies: Array = []            # [{ "victim": int, "room": String, "reported": bool }]
var rules: Dictionary = {}
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var meetings_called: int = 0
var winner: int = GameEnums.Winner.NONE

func by_id(pid: int) -> PlayerState:
	for p in players:
		if p.id == pid:
			return p
	return null

func alive_players() -> Array:
	return players.filter(func(p): return p.alive)

func impostors() -> Array:
	return players.filter(func(p): return p.role == GameEnums.Role.IMPOSTOR)

func crewmates() -> Array:
	return players.filter(func(p): return p.role == GameEnums.Role.CREWMATE)

func impostors_alive() -> int:
	return players.reduce(func(a, p): return a + (1 if p.alive and p.role == GameEnums.Role.IMPOSTOR else 0), 0)

func crew_alive() -> int:
	return players.reduce(func(a, p): return a + (1 if p.alive and p.role == GameEnums.Role.CREWMATE else 0), 0)

# Players physically present in a room (excludes those in transit, and optionally the dead).
func present_in_room(room: String, include_dead: bool = false) -> Array:
	return players.filter(func(p):
		return p.room == room and not p.in_transit and (include_dead or p.alive))

func undiscovered_body_in(room: String) -> Dictionary:
	for b in bodies:
		if b.room == room and not b.reported:
			return b
	return {}

func total_real_tasks() -> int:
	return players.reduce(func(a, p): return a + p.real_tasks().size(), 0)

func completed_real_tasks() -> int:
	var n := 0
	for p in players:
		for t in p.real_tasks():
			if t.done:
				n += 1
	return n
