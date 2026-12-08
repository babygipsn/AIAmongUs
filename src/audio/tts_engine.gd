extends Node
## Text-to-speech with a distinct voice per model. Pluggable backend:
##   - "system": Godot DisplayServer TTS (OS voices; free, offline, works now).
##   - "piper":  HTTP to a Piper server (Pro / self-host path) — returns WAV audio.
## Toggleable. Speaks meeting chat lines; also flags the speaker for the talk anim.

var enabled := true
var backend := "system"                 # "system" | "piper"
var piper_host := "http://127.0.0.1:59125"
var _world: World
var _voices: Array = []                 # system voice ids
var _voice_for: Dictionary = {}         # model_label -> voice id
var _audio: AudioStreamPlayer

func _ready() -> void:
	_audio = AudioStreamPlayer.new()
	add_child(_audio)
	if DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		for v in DisplayServer.tts_get_voices():
			_voices.append(v.get("id", ""))

func connect_world(world: World) -> void:
	_world = world
	if world != null and world.log != null:
		world.log.event_added.connect(_on_event)

func _on_event(ev: Dictionary) -> void:
	if not enabled:
		return
	if ev["t"] == "chat":
		var p: PlayerState = _world.gs.by_id(ev["d"].get("id", -1)) if _world != null else null
		var model: String = p.model_label if p != null else ""
		if p != null:
			p.speaking_until = Time.get_ticks_msec() / 1000.0 + 3.0
		speak(model, str(ev["d"].get("text", "")))

func speak(model_label: String, text: String) -> void:
	if not enabled or text.strip_edges() == "":
		return
	if backend == "piper":
		_speak_piper(model_label, text)
	else:
		_speak_system(model_label, text)

func _speak_system(model_label: String, text: String) -> void:
	if _voices.is_empty():
		return
	var vid: String = _voice_for.get(model_label, "")
	if vid == "":
		vid = _voices[_voice_for.size() % _voices.size()]
		_voice_for[model_label] = vid
	DisplayServer.tts_speak(text, vid)

# Pro / self-host path. Requires a running Piper HTTP server that returns WAV.
# Left as an integration point; per-model voices map to Piper voice models.
func _speak_piper(model_label: String, text: String) -> void:
	var http := HTTPRequest.new()
	add_child(http)
	var body := {"text": text, "voice": _voice_for.get(model_label, "en_US-amy-medium")}
	var err := http.request(piper_host.rstrip("/") + "/api/tts",
		PackedStringArray(["Content-Type: application/json"]),
		HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		http.queue_free()
		return
	var res: Array = await http.request_completed
	http.queue_free()
	if res[1] != 200:
		return
	var wav := AudioStreamWAV.new()
	wav.data = res[3]           # expects raw PCM/WAV bytes; Piper wrappers vary
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	_audio.stream = wav
	_audio.play()

func voices_available() -> int:
	return _voices.size()
