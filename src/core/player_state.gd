class_name PlayerState
extends RefCounted
## Pure data for one seat/bean. No LLM or rendering here.

var id: int = 0
var pname: String = ""            # display name (also the model persona)
var color: String = "white"
var seat: int = 0
var model_label: String = ""      # e.g. "ollama:llama3.1:8b" for on-screen labels

var role: int = GameEnums.Role.CREWMATE
var alive: bool = true
var activity: int = GameEnums.Activity.IDLE

# Location / movement (room-graph based; renderer interpolates using move_* below).
var room: String = SkeldMap.SPAWN_ROOM
var dest: String = ""
var path: Array = []              # remaining rooms toward dest
var in_transit: bool = false
var move_from: String = ""
var move_to: String = ""
var move_depart: int = 0          # clock tick
var move_arrive: int = 0          # clock tick

# Scheduling (discrete-event clock; v1 room-graph sim).
var next_ready: int = 0

# --- Continuous world (v2 real-time sim) ---
var pos: Vector2 = Vector2.ZERO       # world position
var facing: float = 1.0               # +1 right, -1 left (for sprite flip)
var waypoints: Array = []             # remaining world-space points to walk
var moving: bool = false
var move_speed: float = 135.0
var busy: bool = false                # an async decision/task attempt is in flight
var think_at: float = 0.0             # earliest time (s) this agent may decide again
var task_timer: float = 0.0           # seconds left on the current task attempt
var speaking_until: float = 0.0       # for TTS/talk animation

# Impostor state.
var kill_ready_at: int = 0        # clock tick the next kill becomes legal

# Meeting state.
var emergency_left: int = 1

# Tasks (crewmates hold real tasks; impostors may hold fake ones for cover).
var tasks: Array = []             # Array[TaskInstance]

func real_tasks() -> Array:
	# Impostor tasks never count toward the crew win.
	return [] if role == GameEnums.Role.IMPOSTOR else tasks

func tasks_done() -> bool:
	for t in real_tasks():
		if not t.done:
			return false
	return true

func next_incomplete_task_here() -> int:
	for i in tasks.size():
		var t = tasks[i]
		if not t.done and t.room == room:
			return i
	return -1

func has_task_here() -> bool:
	return next_incomplete_task_here() != -1

func to_dict() -> Dictionary:
	return {
		"id": id, "name": pname, "color": color, "seat": seat,
		"model": model_label, "role": role, "alive": alive, "room": room,
	}
