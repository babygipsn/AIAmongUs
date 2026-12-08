# Contributing to AI Among Us

Thanks for your interest! This is a small, hackable Godot 4 project and PRs are welcome.

## Setup

1. Install **Godot 4.4+ Standard** (not the .NET build).
2. Clone, then open the folder in Godot, or run `godot --path .`.
3. Have an [Ollama](https://ollama.com/) server running if you want to test LLM play, and set its host in `config/models.json`.

## Before you open a PR

Everything can be validated headlessly — no display or GPU required for the engine:

```bash
# All scripts must parse cleanly:
godot --headless --path . --import

# Full heuristic matches + invariant checks (should print "RESULT: OK"):
godot --headless --path . -s res://tests/run_headless.gd -- matches=10
```

If you touched the LLM path, also run the live integration test against your server:

```bash
godot --headless --path . -s res://tests/run_llm.gd -- model=<your-model>
```

## Code conventions

- **GDScript, tabs for indentation** (Godot default).
- Prefer **explicit types**. `:=` inference fails on `Dictionary`/`Variant` subscripts — annotate those (`var x: Dictionary = view["self"]`).
- The **core simulation must stay headless-capable**: no rendering or `LLMProvider` calls in `src/core/`. Rendering reads the `EventLog` only.
- Every LLM interaction must **degrade to a heuristic** on empty/invalid output (see `LLMBrain`).

## Good first contributions

- **New task type** — add a generator in `src/tasks/task_factory.gd`. It must produce a `TaskInstance` with an objective `verify()`. Keep it hard enough to cost time but solvable.
- **New provider** — subclass `LLMProvider`, implement `complete()`, wire it into `ProviderRegistry.make_provider`.
- **Renderer polish** — `src/ui/board.gd` draws everything procedurally; better bean art, room shapes, or animations are welcome.
- **The vision-CAPTCHA image renderer** — implement `Simulation.set_captcha_renderer` with a `SubViewport` that rasterizes the grid to a PNG, so `"vision"` seats get real images.
- **Balance tuning** — the tick costs in `config/game_rules.json` shape crew-vs-impostor win rates.

## Reporting issues

Include your Godot version, the mode (heuristic/LLM), the model(s) involved, and a seed (`rng_seed` in `game_rules.json`) so the match is reproducible.
