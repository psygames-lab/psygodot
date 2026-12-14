# Study Tools for Godot

Keep **Play** and **Study Tools** on the main menu. Leave capture off at launch. Use the [PsySpec checklist](https://github.com/psygames-lab/psyspec/blob/main/STUDY_TOOLS.md) to document game boundaries, supported devices and replay. The SDK ships in `addons/psygodot/` and requires no other repository at runtime for behavior logs.

## Use the panel

Instance [study_panel.tscn](addons/psygodot/study_panel.tscn) under a menu or add it from code. Set the game ID, output directory and optional game catalog **before** the panel enters the tree. Use the same output directory for checks, recording and history.

```gdscript
const Panel = preload("res://addons/psygodot/study_panel.tscn")
const Study = preload("res://addons/psygodot/study_tools.gd")
const Run = preload("res://addons/psygodot/study_session.gd")
var panel = Panel.instantiate()

func _ready():
    panel.game_name = "target"
    panel.defaults = {"game_name": "target", "catalog_id": "target.example",
        "catalog_version": "1.0.0", "rules": Study.common_rules()}
    panel.hide()
    add_child(panel)
    panel.get_node("Apply").pressed.connect(apply_study)

func apply_study():
    if await panel.apply_settings():
        panel.hide()
        # Return to the game menu. Display panel.applied.label beside Study Tools.
```

On opening the panel, call `panel.refresh_recordings(panel.output_folder)`, `panel.show_page(0)` and `panel.show()`. The game owns positioning, typography and navigation. Replay and Browse are hidden until a game supplies handlers and shows the buttons. The Sessions page filters by game and verifies video files against the Bridge report.

## Use a custom interface

Use [study_tools.gd](addons/psygodot/study_tools.gd) directly. Keep one controller alive while the menu and its sessions use it. Bind `progress` and `test_progress` to feedback in your view.

1. A fresh Sub ID enables logging. Clearing it disables capture. Call `configure(enabled, driver, video)` when device choices change. Behavior only uses `configure(true, "none", false)`. For serial, pass the port name as the fourth argument. Advanced can supply an external Bridge dictionary with `port` and `token` as the fifth.
2. For devices, await `check_devices(get_tree(), game_name, output_dir)` and inspect `verified`. A positive fourth argument sends an explicit test marker under a separate ID. The managed launcher uses the bundled executable or Python with PsyBridge installed. Set `PSYBRIDGE_PYTHON` to choose an interpreter. An external service stays under the operator's control.
3. Use `Study.resolve_catalog(defaults, overrides)` with integer codes keyed by rule ID. Handle `error` before reading `config`. Check `controller.settings(subject, split, config)` for an error and keep the successful result in memory. It can contain temporary device credentials. Never serialize the settings dictionary.
4. Call `controller.stop()` at teardown after finalizing recording. The panel handles this when it leaves the tree.

## Record a run

- On Play, skip the recorder when `panel.applied.get("enabled", false)` is false. Otherwise add a fresh `Run.new()` node and connect its `interrupted` signal. Await `run.start_study({"game_name": panel.game_name, "output_dir": panel.output_folder}, panel.applied)` before accepting measured input. Handle a false return with `run.start_error()`. Use `run.cancel_lab_start()` during preparation.
- Report transitions once through `run.observe("round_start")`, `run.observe("pause")` and `run.observe("resume")`. The SDK adds block boundaries when splitting is enabled. Call `run.observe(tag, payload)` for game events. Other block policies can use the underlying runtime with splitting off.
- At stop, await `run.finish(reason)`, display `capture_error` or `saved_message`, then call `shutdown()` and `queue_free()`. Handle an interrupted session as incomplete. The default recorder writes the effective catalog. Override `save_catalog(folder, config)` to bundle game-specific HED mappings.

Run `godot --headless --path . --script tests/runtime/test_study.gd` from this checkout. A sibling PsySpec checkout enables the shared event-order cases. For a real Mock connection run [the cross-engine test](https://github.com/psygames-lab/psyspec/blob/main/README.md) with `--study-tools`.
