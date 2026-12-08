class_name ProviderRegistry
extends RefCounted
## Builds a configured LLMProvider node for a given seat, parented to `parent`
## (so it can own HTTPRequest children). Returns null if the seat has no usable
## provider (caller then uses a heuristic Brain).

static func make_provider(seat: Dictionary, providers_cfg: Dictionary, parent: Node) -> LLMProvider:
	var key := str(seat.get("provider", ""))
	if not providers_cfg.has(key):
		return null
	var pc: Dictionary = providers_cfg[key]
	var type := str(pc.get("type", "ollama"))
	var prov: LLMProvider = null
	match type:
		"ollama":
			prov = OllamaProvider.new()
			prov.keep_alive = str(pc.get("keep_alive", "10m"))
			prov.num_predict = int(pc.get("num_predict", 300))
		"openai":
			prov = CloudProviders.OpenAIProvider.new()
		"anthropic":
			prov = CloudProviders.AnthropicProvider.new()
		_:
			return null

	prov.provider_name = key
	prov.host = str(pc.get("host", ""))
	prov.model = str(seat.get("model", ""))
	prov.timeout_sec = float(pc.get("request_timeout_sec", 120))
	var caps: Array = seat.get("capabilities", [])
	prov.supports_tools = "tools" in caps
	prov.supports_vision = "vision" in caps

	var env_name := str(pc.get("api_key_env", ""))
	if env_name != "":
		prov.api_key = OS.get_environment(env_name)

	prov.name = "Provider_%s_%d" % [key, seat.get("seat", 0)]
	parent.add_child(prov)
	return prov

static func model_label(seat: Dictionary) -> String:
	return "%s:%s" % [seat.get("provider", "?"), seat.get("model", "?")]
