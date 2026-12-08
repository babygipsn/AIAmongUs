class_name LLMProvider
extends Node
## Base LLM provider. Subclasses implement complete(). Lives in the scene tree
## so it can own HTTPRequest children. All calls are async (await).

var provider_name: String = "base"
var host: String = ""
var model: String = ""
var api_key: String = ""
var timeout_sec: float = 120.0
var supports_tools: bool = false
var supports_vision: bool = false
var last_error: String = ""

# Return the assistant's raw text. `images` is an array of PackedByteArray PNGs
# (only used when supports_vision). `fmt` requests structured output: "" for free
# text, "json" for a JSON object, or a JSON-schema Dictionary to constrain fields.
# Empty string means failure (see last_error).
func complete(system: String, user: String, images: Array = [], fmt = "") -> String:
	last_error = "complete() not implemented"
	return ""

func _post_json(url: String, headers: Array, body: Dictionary) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = timeout_sec
	add_child(http)
	var err := http.request(url, PackedStringArray(headers), HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		http.queue_free()
		last_error = "request() error %d" % err
		return {"ok": false}
	var res: Array = await http.request_completed
	http.queue_free()
	# res = [result, response_code, headers, body]
	var code: int = res[1]
	var raw: PackedByteArray = res[3]
	var text := raw.get_string_from_utf8()
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		last_error = "transport result %d" % res[0]
		return {"ok": false}
	if code < 200 or code >= 300:
		last_error = "HTTP %d: %s" % [code, text.substr(0, 240)]
		return {"ok": false}
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		last_error = "non-JSON body: %s" % text.substr(0, 160)
		return {"ok": false}
	return {"ok": true, "data": parsed}

static func png_base64(bytes: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(bytes)
