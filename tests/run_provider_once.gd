extends SceneTree
## Fast check: build the real OllamaProvider in a live tree and make one call.
var _done := false
func _process(_d: float) -> bool: return _done
func _initialize() -> void: _go()
func _go() -> void:
	await process_frame
	await process_frame
	var cfg: Dictionary = JSON.parse_string(FileAccess.open("res://config/models.json", FileAccess.READ).get_as_text())
	var pc: Dictionary = cfg["providers"]["ollama"]
	var seat := {"provider": "ollama", "model": "llama3.2:3b", "capabilities": ["tools"], "seat": 0}
	var prov := ProviderRegistry.make_provider(seat, {"ollama": pc}, root)
	prov.num_predict = 60
	print("provider=%s host=%s model=%s" % [prov.provider_name, prov.host, prov.model])
	var t0 := Time.get_ticks_msec()
	var schema := {"type":"object","properties":{"type":{"type":"string","enum":["move","task","kill","report","meeting","wait"]},"room":{"type":"string"}},"required":["type"]}
	var out := await prov.complete(
		"You are a Crewmate in Among Us. Reply with ONE JSON action only.",
		"You are in Cafeteria. Adjacent rooms: Weapons, MedBay, Admin. Choose your next action.",
		[], schema)
	var dt := (Time.get_ticks_msec() - t0) / 1000.0
	print("[%.1fs] raw reply: %s" % [dt, out.strip_edges()])
	var parsed := ActionParser.extract_json(out)
	print("parsed action JSON: %s" % str(parsed))
	print("provider.last_error: '%s'" % prov.last_error)
	print("RESULT: %s" % ("OK" if out.strip_edges() != "" else "FAILED (no reply)"))
	_done = true
	quit(0)
