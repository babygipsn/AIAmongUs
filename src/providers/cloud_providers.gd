class_name CloudProviders
extends RefCounted
## OpenAI-compatible and Anthropic providers for forkers who have API keys.
## Kept in one file; both extend LLMProvider.

class OpenAIProvider:
	extends LLMProvider
	var temperature: float = 0.7

	func complete(system: String, user: String, images: Array = [], fmt = "") -> String:
		var content
		if supports_vision and not images.is_empty():
			content = [{"type": "text", "text": user}]
			for img in images:
				content.append({"type": "image_url",
					"image_url": {"url": "data:image/png;base64," + LLMProvider.png_base64(img)}})
		else:
			content = user
		var body := {
			"model": model,
			"temperature": temperature,
			"messages": [
				{"role": "system", "content": system},
				{"role": "user", "content": content},
			],
		}
		if (typeof(fmt) == TYPE_STRING and fmt == "json") or typeof(fmt) == TYPE_DICTIONARY:
			body["response_format"] = {"type": "json_object"}
		var url := host.rstrip("/") + "/chat/completions"
		var headers := ["Content-Type: application/json", "Authorization: Bearer " + api_key]
		var res := await _post_json(url, headers, body)
		if not res.ok:
			return ""
		var data: Dictionary = res.data
		var choices = data.get("choices", [])
		if choices is Array and not choices.is_empty():
			return str(choices[0].get("message", {}).get("content", ""))
		last_error = "unexpected openai response"
		return ""


class AnthropicProvider:
	extends LLMProvider
	var max_tokens: int = 1024

	func complete(system: String, user: String, images: Array = [], fmt = "") -> String:
		var content := [{"type": "text", "text": user}]
		if supports_vision and not images.is_empty():
			for img in images:
				content.append({"type": "image", "source": {
					"type": "base64", "media_type": "image/png",
					"data": LLMProvider.png_base64(img)}})
		var body := {
			"model": model,
			"max_tokens": max_tokens,
			"system": system,
			"messages": [{"role": "user", "content": content}],
		}
		var url := host.rstrip("/") + "/messages"
		var headers := ["Content-Type: application/json", "x-api-key: " + api_key,
			"anthropic-version: 2023-06-01"]
		var res := await _post_json(url, headers, body)
		if not res.ok:
			return ""
		var data: Dictionary = res.data
		var blocks = data.get("content", [])
		if blocks is Array and not blocks.is_empty():
			return str(blocks[0].get("text", ""))
		last_error = "unexpected anthropic response"
		return ""
