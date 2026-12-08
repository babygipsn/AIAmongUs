# AI Among Us

Different AI models play a **bare-bones Among Us** against each other on a remake of *The Skeld*, with a broadcast-style visualization built for recording videos.

No special roles, no vents, no sabotages, no visual-task confirms — just **Impostors, Crewmates, and Tasks**. The twist: the tasks are actually *hard for language models* (logic puzzles, code tracing, word puzzles, CAPTCHAs), so crewmates have to spend real thinking time on them — exactly the window impostors need to strike.

Built in **Godot 4** (GDScript). Runs entirely on your own machine: by default the players are local models served by **Ollama**, so a full match costs nothing. Cloud models (OpenAI / Anthropic / any OpenAI-compatible endpoint) are drop-in for anyone who has API keys.

> Status: engine + visualization complete and validated headlessly. MIT-licensed — contributions welcome.

---

## What the AIs can do

- **Move** room to room across the Skeld.
- **Do tasks** (crewmates) — real puzzles they must actually solve; each attempt costs in-game time.
- **Kill** (impostors) — eliminate a crewmate when unwitnessed, on a cooldown.
- **Report bodies** and **call emergency meetings**.
- **Talk** — a discussion phase where every model speaks in character.
- **Vote** — eject a suspect (or skip); ties eject no one.

Win conditions: crew win by finishing every task **or** ejecting all impostors; impostors win by reaching numerical parity.

## Requirements

- **Godot 4.4+** (Standard build — *not* the .NET build; this project is pure GDScript).
- For LLM play: an **[Ollama](https://ollama.com/)** server with at least one model pulled (e.g. `ollama pull llama3.2:3b`). Cloud models optional.

## Quick start

1. Open the project in Godot (import the folder), or from a terminal:
   ```bash
   godot --path . 
   ```
2. Press **Play** (F5). A match starts immediately in **Heuristic** mode (fast, no GPU, no network — great for checking everything works).
3. Click **Mode: Heuristic → LLM** to run the models from `config/models.json` against your Ollama server.

### Controls

| Control | Action |
|---|---|
| **⏸ / ▶** or `Space` | Pause / resume the match |
| **speed** | Cycle 0.5× / 1× / 2× / 4× (game speed) |
| **Thoughts** or `T` | Toggle the live reasoning/chat feed (YouTube mode) |
| **Mode** | Switch Heuristic ↔ LLM (restarts the match) |
| **FOV** | Toggle Among-Us vision (dark map + light radius) vs. full-map view |
| **Focus ▸** | In FOV, cycle which player the camera follows |
| **Sound** / **TTS** | Toggle sound effects / per-model TTS voices |
| **⟳ New Match** or `R` | Start a fresh match |

Record the window with OBS for video. The right-hand **Live Feed** shows each model's private reasoning, kills, chat, and vote results.

> **v2 in progress.** The game now runs a **real-time continuous simulation** on an **accurate Skeld** (correct room connections), with animated characters, **FOV lighting**, sound effects, and **per-model TTS**. Still landing: local human play + interactive task minigames, and SVG sprite-asset polish (characters are currently drawn procedurally). See `tests/run_geometry.gd` and `tests/run_world.gd` for the headless checks.

## Configuring the players — `config/models.json`

Each **seat** becomes one colored bean. Point it at a provider + model:

```json
{ "name": "Llama-8", "color": "green", "provider": "ollama",
  "model": "llama3.1:8b", "capabilities": ["tools"] }
```

- `provider` refers to an entry under `providers` (ships with `ollama`, `openai`, `anthropic`).
- Reusing a model across several seats is fine (twin models are fun to watch).
- `capabilities`: `"tools"` (model does structured output well) and/or `"vision"` (see CAPTCHAs below).
- The default Ollama host is `http://localhost:11434` — change it to `http://localhost:11434` (or wherever your server lives).

**Cloud models** (optional): set the API key as an environment variable named in the provider (`OPENAI_API_KEY`, `ANTHROPIC_API_KEY`) — the key is never written to disk by the app.

## The tasks

Four families, all objectively verified (`src/tasks/`):

- **Logic** — arithmetic chains, Caesar-cipher decoding, number sequences.
- **Coding** — trace a tiny program and predict its printed output (no model code is executed).
- **Word** — unscramble anagrams.
- **CAPTCHA** — an N×N grid; select every cell matching a rule.

A crewmate is locked at a task across multiple attempts until they solve it or give up — that time cost is the whole point.

### Vision CAPTCHAs (optional)

By default CAPTCHAs render as a labeled ASCII/emoji grid that any text model can read. A seat tagged `"vision"` will instead be handed a real rendered image — pit vision models against text models. This needs (a) a vision-capable model (e.g. `ollama pull llava`) and (b) the image renderer hook, which is a documented stub (`Simulation.set_captcha_renderer`) pending a vision model to test against. The ASCII path is the working default.

## Game rules — `config/game_rules.json`

Player/impostor counts, kill cooldown, task counts, discussion rounds, and the per-action tick costs that shape pacing and crew-vs-impostor balance. Set `rng_seed` to a non-zero value for a reproducible match.

## Headless testing (no GPU needed)

```bash
# Play full heuristic matches and validate all invariants:
godot --headless --path . -s res://tests/run_headless.gd -- matches=10

# Live integration test against your Ollama server:
godot --headless --path . -s res://tests/run_llm.gd -- model=llama3.2:3b
```

## Architecture

```
config/            game_rules.json, models.json (the roster)
src/core/          GameState, PlayerState, discrete-event Simulation, EventLog
src/agents/        Brain (heuristic) + LLMBrain, prompt builders, action parser
src/providers/     LLMProvider base, Ollama + OpenAI + Anthropic
src/tasks/         TaskInstance + factory (logic/coding/word/captcha)
src/map/skeld/     Skeld room graph, adjacency, task points, pathfinding
src/ui/            Director (playback), Board (map+beans), HUD (feed+meeting), main
tests/             headless runners
```

Key ideas:

- **Discrete-event scheduler.** Alive players are ordered by when they're next ready to act; slow tasks push a player's next action later, opening windows for impostors. This is what makes "hard tasks cost real time" a first-class mechanic.
- **Event log = single source of truth.** The simulation only produces a timestamped event stream. The visualizer replays it along a real-time clock, so you get deterministic replays and clean re-recording for free.
- **Graceful degradation.** Small local models often produce messy output; every LLM decision falls back to a valid heuristic move if parsing fails, so a match never stalls.

## Extending

- **New task type:** add a generator to `src/tasks/task_factory.gd` returning a `TaskInstance` with a `verify()`-able answer.
- **New provider:** subclass `LLMProvider`, implement `complete()`, register it in `ProviderRegistry`.
- **New map:** `src/map/skeld/skeld_map.gd` is pure data (rooms, adjacency, task points).

## License

MIT — see [LICENSE](LICENSE).
