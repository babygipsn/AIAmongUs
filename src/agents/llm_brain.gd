class_name LLMBrain
extends Brain
## Uses an LLMProvider to decide. Any empty/invalid reply falls back to the
## inherited heuristics, so weak local models still produce a valid game.

var provider: LLMProvider
var use_vision: bool = false
var captcha_renderer: Callable = Callable()   # optional func(TaskInstance) -> PackedByteArray (PNG)

func setup_llm(state: GameState, player: PlayerState, prov: LLMProvider, vision: bool) -> LLMBrain:
	setup(state, player)
	provider = prov
	use_vision = vision
	return self

const ACTION_SCHEMA := {
	"type": "object",
	"properties": {
		"type": {"type": "string", "enum": ["move", "task", "kill", "report", "meeting", "wait"]},
		"room": {"type": "string"},
		"target": {"type": "integer"},
	},
	"required": ["type"],
}
const VOTE_SCHEMA := {
	"type": "object",
	"properties": {"vote": {"type": ["integer", "string"]}},
	"required": ["vote"],
}

func decide_freeroam(view: Dictionary) -> Dictionary:
	var text := await provider.complete(Prompts.freeroam_system(view), Prompts.freeroam_user(view), [], ACTION_SCHEMA)
	if text.strip_edges().is_empty():
		return _heuristic_freeroam(view)
	var action := ActionParser.validate_action(ActionParser.extract_json(text), view)
	if action.is_empty():
		return _heuristic_freeroam(view)
	action["_reasoning"] = text.strip_edges()
	return action

func discuss(view: Dictionary) -> String:
	var text := await provider.complete(Prompts.discuss_system(me.pname, me.role), Prompts.discuss_user(view))
	text = text.strip_edges()
	if text.is_empty():
		return _heuristic_discuss(view)
	return _clean_line(text)

func vote(view: Dictionary) -> int:
	var text := await provider.complete(Prompts.vote_system(me.pname, me.role), Prompts.vote_user(view), [], VOTE_SCHEMA)
	var ids: Array = view["candidates"].map(func(c): return c["id"])
	var v := ActionParser.parse_vote(text, ids)
	if v == -2:
		return _heuristic_vote(view)
	return v

func solve_task(task: TaskInstance) -> String:
	var images := []
	var user := task.prompt_text
	if use_vision and provider.supports_vision and task.kind == "captcha" and captcha_renderer.is_valid():
		var png = captcha_renderer.call(task)
		if png is PackedByteArray and png.size() > 0:
			images = [png]
			user = ("This CAPTCHA image shows a %dx%d grid (rows/cols 0-indexed). " +
				"Select ALL cells containing a %s. Answer with row,col pairs separated by ';'. " +
				"Example: 0,1;2,3. If none, reply NONE.") % [
					task.render["size"], task.render["size"], task.render["target"]]
	var text := await provider.complete(Prompts.task_system(), user, images)
	if text.strip_edges().is_empty():
		return _heuristic_solve(task)
	return text

func _clean_line(text: String) -> String:
	var line := text.strip_edges()
	var nl := line.find("\n")
	if nl > 0:
		line = line.substr(0, nl)
	line = line.strip_edges().trim_prefix("\"").trim_suffix("\"")
	if line.length() > 220:
		line = line.substr(0, 220)
	return line
