<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/psygames-lab/.github/main/profile/assets/marks/dark/psygodot.png">
    <img align="absmiddle" src="https://raw.githubusercontent.com/psygames-lab/.github/main/profile/assets/marks/psygodot.png?v=2" width="56" height="56" alt="">
  </picture>
  PsyGodot
</h1>

[简体中文](README.zh-CN.md) · [Website](https://psygames-lab.github.io/) · [PsyGames Lab](https://github.com/psygames-lab) · [Architecture](https://github.com/psygames-lab/.github/blob/main/profile/README.md#architecture) · [Device session diagram](https://github.com/psygames-lab/psybridge#how-a-session-works)

Record behavior in Godot 4.6.2 using GDScript. Copy the scripts from `addons/psygodot/` into the same path in your project. Behavioral capture runs without Python or external devices.

For game integration, follow the [Study Tools design guide](https://github.com/psygames-lab/psyspec/blob/main/STUDY_TOOLS.md). It covers menu behavior, session boundaries and shared marker semantics. See [Study Tools for Godot](STUDY_TOOLS.md) for the controller, optional panel and session API.

## Record a session

Attach this script to a Node and run the scene.

```gdscript
extends Node

var lab = preload("res://addons/psygodot/psych_runtime.gd").new()

func _ready():
    add_child(lab)
    var context = lab.start_session({"game_name": "target"})
    if context.is_empty():
        push_error("Could not start capture")
        return
    lab.begin_block()
    lab.log_event("gameplay", "response", {"hit": true})
    await lab.end_session()
    lab.shutdown()
    if not lab.get_statistics().complete:
        push_error("Incomplete recording. Check the output directory and write counters.")
    print(ProjectSettings.globalize_path(context.output_dir))
```

## State and input replay

Use `lab.register_frame_sampler(game.capture_state)` to record states. Use `lab.record_input("keyboard:0", "Left", 1)` for a gameplay control and zero for release. For native keyboard, pointer and controller events set `capture_input` in the session config. Keep capture scoped to the game.

For simulation, set `build_version` and [metadata.replay](https://github.com/psygames-lab/psyspec/blob/main/REPLAY.md) at startup. Replace the sampler with `lab.record_step(tick, actions, game.capture_state())` after each fixed update. Start at 1. Include empty batches. The game defines the action format and decides which fields to capture.

```gdscript
var replay = preload("res://addons/psygodot/replay.gd").new()

func show_replay(raw_path, game):
    replay.apply_state = game.apply_state
    var error = replay.load_file(raw_path)
    if error:
        push_error(error)
        return
    var overlay = preload("res://addons/psygodot/input_overlay.gd").new()
    overlay.bind(replay)
    add_child(overlay)
    var bar = preload("res://addons/psygodot/replay_controls.gd").new(replay)
    bar.position.y = overlay.custom_minimum_size.y + 8
    add_child(bar)
```

The 560 px overlay shows a compact 78-key keyboard with inverted-T arrows, a mouse and a controller. It shows the devices recorded during a session and highlights the active controls. The bar advances the clock. For a custom UI call `advance(delta)` yourself and use `play()`, `pause()`, `speed`, `seek(usec)`, `seek_row(index)` and `step(±1)`. Set `interpolate_fields` to selected continuous top-level fields only. Read `state` and `controls` on `changed`. An empty state means there is no earlier sample.

To simulate, pass two callbacks to `replay.simulate(reset, update)`. Reset a separate game with `reset(profile, build)` and return its starting state or null for an incompatible build. Return the new state from `update(actions, delta_seconds, tick)`. The SDK verifies all samples before displaying the result. An empty error string means success. Failure keeps recorded playback available. Call `use_recorded()` to switch back. The game must keep simulation free of external effects.

Run `godot --headless --path . --script res://tests/runtime/test_replay.gd` with PsySpec checked out at `../psyspec`.

## Calibration

Start [PsyBridge](https://github.com/psygames-lab/psybridge) with the default `mock` driver. Open this repository's `project.godot`, press **F5**, enter the pairing code and select **Send 2 anchors and 5 check pulses**.

A colored bar and a tone accompany each pulse. Select **Open session folder** and compare the session with the matching Bridge folder using [PsySpec](https://github.com/psygames-lab/psyspec#check-a-session). Expect `241`, five `243` markers and `242`. Check physical onset and EEG receipt independently.

## Automatic desktop pairing

Study Tools first looks for a running PsyBridge Desktop on Windows. It reads the ephemeral endpoint from the user profile and keeps recordings under the game’s output folder. Closing the game leaves Desktop running. Use a separate visible game window for automatic OBS targeting. Without Desktop, `addons/psygodot/managed_bridge.gd` starts a private local PsyBridge process. Install PsyBridge into the Python environment passed to `start(tree, python, output, driver, video, serial_port)`. Await the result. On an empty error string, use the launcher's `port` and `token` fields in your equipment settings. Keep the object alive, then call `stop()` after ending the session or on shutdown. Never print or persist the key. For an external service, use its configured port and key instead.

## Send markers from your task

Replace the session code inside `_ready()` after `add_child(lab)` with the following. Set `PSY_TOKEN` in the process environment or pass a `token` from an operator prompt in the second argument to `start_lab`. Keep pairing codes out of the project.

```gdscript
var rules = {"game_name": "target", "catalog_id": "target.pilot", "catalog_version": "1.0.0",
    "rules": [{"id": "hit", "code": 17, "match": {
        "event_type": "gameplay", "event_tag": "response", "payload.hit": true}}]}
var context = await lab.start_lab({"game_name": "target", "marker_config": rules},
    {"driver": "mock", "pulses": true})
if context.is_empty():
    push_error(lab.capture_error)
    return
lab.log_event_with_marker("gameplay", "response", {"hit": true})
await lab.end_session()
if lab.capture_error:
    push_error(lab.capture_error)
lab.shutdown()
```

- Connect `lab.interrupted` before starting and stop your task in the signal handler. Wait for `start_lab` to return a nonempty context before presenting stimuli. With LSL, a receiver must subscribe within 15 seconds.
- Set `pulses` to enable audiovisual anchors. To record, configure OBS, start Bridge with `--obs` and set `record` to `true`. Recording also enables anchors.
- `log_event` captures behavior. `log_event_with_marker` requests a marker for matching events. Without Bridge it writes a local mock record.
- Use `begin_block()` and `end_block(true)` to insert a break. Pair the IDs from `start_episode(type, metadata)` and `start_probe(type, metadata)` with `end_episode(id, metadata)` and `end_probe(id, metadata)`.
- Enable `capture_input` or `capture_input_actions` to collect input. Use `register_frame_sampler(callable, interval)` for frame data. The callback should return a dictionary.
- Once `end_session()` starts, late events return an empty dictionary and send no markers. Wait for it to finish and check `lab.capture_error`. To reuse the node, call `shutdown()` only after the last session. Leaving the scene tree triggers emergency cleanup.
- Statistics and event, episode and probe numbers accumulate over the node's lifetime. For a single run, inspect `recording` and `transport` in that session's manifest.

## Capture design

The game thread timestamps each event with a monotonic clock and queues a snapshot of its payload. A worker writes JSONL and a separate session manifest. Each of the three buffers holds up to 4,096 records by default. Keep payloads small because the limit counts records.

When the queue fills, the recorder drops samples first to reserve space for task events. It rejects events if that space runs out. Check drop counts and write errors, and measure frame times in each host game.

## Files and validation

Each session writes `<stem>_raw_events.jsonl` and `<stem>_session_manifest.json` under `user://psygodot/<session_id>`. Set `output_dir` to choose another writable directory. Participant labels default to `anonymous`. Use only a pseudonymous Sub ID. New folder and movie stems include the code, game, local time and random suffix. See [session filenames](https://github.com/psygames-lab/psyspec#session-filenames). Update PsyBridge before using LSL.

Listen for `degraded(reason)` or display `capture_warning` during play. The first lost event, sample or file write failure raises a warning without stopping gameplay. Review the final manifest and transport before accepting a run. Shutdown, interruption and cancellation mark the run incomplete.

```powershell
python analysis/validate_events.py path/to/raw_events.jsonl --manifest path/to/session_manifest.json
python -m unittest discover -s analysis/tests -p test_validate_events.py -v
godot --headless --path . --script tests/runtime/test_capture.gd
godot --headless --path . --script tests/runtime/test_markers.gd
```

[Runtime architecture](architecture.md) · [Event schema](event_schema.md) · [Event catalog](analysis/EVENT_CATALOG.md) · [HED conversion](analysis/HED.md) · [EEG markers](docs/eeg_triggers.md)
