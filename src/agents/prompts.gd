class_name Prompts
extends RefCounted
## Builds compact, strongly-structured prompts (tuned for small local models).

static func role_goal(role: int) -> String:
	if role == GameEnums.Role.IMPOSTOR:
		return "You are an IMPOSTOR. Secretly kill crewmates when no one is watching, avoid suspicion, and lie convincingly in meetings. You have no real tasks."
	return "You are a CREWMATE. Complete your tasks and figure out who the impostors are, then vote them out in meetings."

static func freeroam_system(view: Dictionary) -> String:
	return ("You are %s, playing a text version of Among Us. %s\n" +
		"Always answer with ONE JSON object only. No explanations, no markdown.") % [
			view["self"]["name"], role_goal(view["self"]["role"])]

static func freeroam_user(view: Dictionary) -> String:
	var s: Dictionary = view["self"]
	var lines := []
	lines.append("Tick %d. You are in %s." % [view["clock"], s["room"]])
	var here: Array = view["here_names"]
	lines.append("Players here with you: %s" % ("none" if here.is_empty() else ", ".join(here)))
	lines.append("Adjacent rooms: %s" % ", ".join(view["neighbors"]))
	if not view["tasks_here"].is_empty():
		var titles: Array = view["tasks_here"].map(func(t): return t["title"])
		lines.append("Your tasks you can do HERE: %s" % ", ".join(titles))
	lines.append("Your tasks remaining: %d" % view["tasks_remaining"])
	if view["body_here"]:
		lines.append("!! There is a DEAD BODY here you can report.")
	if not view["kill_targets"].is_empty():
		var tn: Array = view["kill_targets"].map(func(t): return "%s(id %d)" % [t["name"], t["id"]])
		lines.append("You can KILL: %s" % ", ".join(tn))
	lines.append("")
	lines.append("Choose ONE action. Valid JSON forms:")
	for opt in _action_menu(view):
		lines.append("  " + opt)
	lines.append("Reply with only the JSON object.")
	return "\n".join(lines)

static func _action_menu(view: Dictionary) -> Array:
	var legal: Array = view["legal_actions"]
	var out := []
	out.append('{"type":"move","room":"<one adjacent room>"}')
	if "task" in legal:
		out.append('{"type":"task"}')
	if "kill" in legal:
		out.append('{"type":"kill","target":<id>}')
	if "report" in legal:
		out.append('{"type":"report"}')
	if "meeting" in legal:
		out.append('{"type":"meeting"}   (emergency meeting)')
	out.append('{"type":"wait"}')
	return out

static func discuss_system(name: String, role: int) -> String:
	return ("You are %s in a game of Among Us. %s\n" +
		"In the meeting, speak in ONE short line (max 25 words), plain text, in character.") % [name, role_goal(role)]

static func discuss_user(view: Dictionary) -> String:
	var lines := []
	lines.append(view["meeting_summary"])
	if not view["transcript"].is_empty():
		lines.append("Discussion so far:")
		for m in view["transcript"]:
			lines.append("  %s: %s" % [m["speaker"], m["text"]])
	lines.append("")
	lines.append("Say your one line now (plain text only):")
	return "\n".join(lines)

static func vote_system(name: String, role: int) -> String:
	return ("You are %s in Among Us. %s\n" +
		'Vote to eject a suspect. Reply with ONLY JSON: {"vote": <player id>} or {"vote": "skip"}.') % [name, role_goal(role)]

static func vote_user(view: Dictionary) -> String:
	var lines := []
	lines.append(view["meeting_summary"])
	if not view["transcript"].is_empty():
		lines.append("Discussion:")
		for m in view["transcript"]:
			lines.append("  %s: %s" % [m["speaker"], m["text"]])
	lines.append("")
	lines.append("Candidates:")
	for c in view["candidates"]:
		lines.append("  id %d = %s" % [c["id"], c["name"]])
	lines.append('Reply with only: {"vote": <id>} or {"vote": "skip"}')
	return "\n".join(lines)

static func task_system() -> String:
	return "You are solving a required task. Think briefly, then give the exact answer in the requested format."
