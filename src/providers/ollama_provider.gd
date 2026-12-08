class_name OllamaProvider
extends LLMProvider
## Talks to a local Ollama server (/api/chat). Default for this project.

var keep_alive: String = "10m"
var temperature: float = 0.7
var num_predict: int = 300     # cap output length so turns stay fast

func complete(system: String, user: String, images: Array = [], fmt = "") -> String:
	var user_msg := {"role": "user", "content": user}
	if supports_vision and not images.is_empty():
		var b64 := []
		for img in images:
			b64.append(LLMProvider.png_base64(img))
		user_msg["images"] = b64
	var body := {
		"model": model,
		"stream": false,
		"keep_alive": keep_alive,
		"options": {"temperature": temperature, "num_predict": num_predict},
		"messages": [
			{"role": "system", "content": system},
			user_msg,
		],
	}
	# Structured output: "json" or a JSON-schema Dictionary (Ollama 0.5+).
	if typeof(fmt) == TYPE_DICTIONARY:
		body["format"] = fmt
	elif typeof(fmt) == TYPE_STRING and fmt != "":
		body["format"] = fmt
	var url := host.rstrip("/") + "/api/chat"
	var res := await _post_json(url, ["Content-Type: application/json"], body)
	if not res.ok:
		return ""
	var data: Dictionary = res.data
	if data.has("message") and typeof(data["message"]) == TYPE_DICTIONARY:
		return str(data["message"].get("content", ""))
	last_error = "unexpected ollama response"
	return ""
