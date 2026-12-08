extends Node
## Procedurally-synthesized sound effects (no audio files needed). Subscribes to a
## World's event log and plays a cue per event. Global on/off + volume.

var enabled := true
var _streams: Dictionary = {}
var _pool: Array = []
var _pool_i := 0

const RATE := 22050

func _ready() -> void:
	for i in range(8):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_streams = {
		"step": _wav(_noise(0.06, 0.25)),
		"kill": _wav(_sweep(520.0, 90.0, 0.35, 0.6)),
		"report": _wav(_klaxon(0.7)),
		"meeting": _wav(_klaxon(0.5)),
		"vote": _wav(_tone(880.0, 0.14, "sine")),
		"task": _wav(_arp([660.0, 880.0, 1174.0], 0.09)),
		"win": _wav(_arp([523.0, 659.0, 784.0, 1046.0], 0.12)),
		"lose": _wav(_arp([440.0, 349.0, 262.0], 0.16)),
	}

func connect_world(world: World) -> void:
	if world != null and world.log != null:
		world.log.event_added.connect(_on_event)

func play(name: String, vol_db := 0.0) -> void:
	if not enabled or not _streams.has(name):
		return
	var p: AudioStreamPlayer = _pool[_pool_i]
	_pool_i = (_pool_i + 1) % _pool.size()
	p.stream = _streams[name]
	p.volume_db = vol_db
	p.play()

func _on_event(ev: Dictionary) -> void:
	match ev["t"]:
		"kill": play("kill")
		"meeting_start": play("report" if ev["d"].get("reason", "") == "report" else "meeting")
		"vote": play("vote", -6.0)
		"task_done": play("task", -4.0)
		"win": play("win" if ev["d"].get("winner", "") == "crew" else "lose")

# --- Tiny synthesizer --------------------------------------------------------
func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	w.data = bytes
	return w

func _tone(freq: float, dur: float, shape := "sine") -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var env: float = 1.0 - float(i) / float(n)
		var s := sin(t * freq * TAU)
		if shape == "square":
			s = 1.0 if fmod(t * freq, 1.0) < 0.5 else -1.0
		out[i] = s * env * 0.5
	return out

func _sweep(f0: float, f1: float, dur: float, amp: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var k := float(i) / float(n)
		var f: float = lerp(f0, f1, k)
		phase += f / RATE * TAU
		out[i] = sin(phase) * (1.0 - k) * amp
	return out

func _klaxon(dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var f := 440.0 if fmod(t, 0.18) < 0.09 else 620.0
		out[i] = (1.0 if fmod(t * f, 1.0) < 0.5 else -1.0) * 0.35
	return out

func _noise(dur: float, amp: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = (randf() * 2.0 - 1.0) * amp * (1.0 - float(i) / float(n))
	return out

func _arp(freqs: Array, note: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for f in freqs:
		out.append_array(_tone(f, note, "sine"))
	return out
