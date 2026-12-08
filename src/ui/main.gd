extends Node2D
## App entry point (v2). Runs the real-time World, renders it live via GameScene,
## and overlays the HUD (fed by a live Director over the event log).

var config: Dictionary = {}
var rules: Dictionary = {}
var world: World
var scene: Node2D
var director: Director
var hud: Control
var sound: Node
var tts: Node
var _canvas: CanvasLayer

func _ready() -> void:
	config = _load_json("res://config/models.json")
	rules = _load_json("res://config/game_rules.json")
	sound = Node.new()
	sound.set_script(load("res://src/audio/sound_manager.gd"))
	add_child(sound)
	tts = Node.new()
	tts.set_script(load("res://src/audio/tts_engine.gd"))
	add_child(tts)
	_canvas = CanvasLayer.new()
	add_child(_canvas)
	hud = Control.new()
	hud.set_script(load("res://src/ui/hud.gd"))
	_canvas.add_child(hud)
	hud.restart_requested.connect(_on_restart)
	hud.sound = sound
	hud.tts = tts
	start_match(false)

func start_match(use_llm: bool) -> void:
	for n in [world, scene, director]:
		if n != null:
			n.queue_free()
	world = World.new()
	add_child(world)
	world.setup(config, rules, use_llm, int(rules.get("rng_seed", 0)))

	scene = Node2D.new()
	scene.set_script(load("res://src/ui/game_scene.gd"))
	add_child(scene)
	scene.init(world)

	director = Director.new()
	add_child(director)
	director.set_log(world.log)
	director.live = true
	director.speed = float(rules.get("time_scale", 1.0))

	hud.bind(director)
	hud.use_llm = use_llm
	hud.game_scene = scene
	if sound != null:
		sound.connect_world(world)
	if tts != null:
		tts.connect_world(world)

func _on_restart(use_llm: bool) -> void:
	start_match(use_llm)

func _physics_process(delta: float) -> void:
	if world != null and director != null and director.playing and world.active:
		world.step(delta * director.speed)

func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var p = JSON.parse_string(f.get_as_text())
	f.close()
	return p if typeof(p) == TYPE_DICTIONARY else {}
