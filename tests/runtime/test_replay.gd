extends SceneTree

const Replay = preload("res://addons/psygodot/replay.gd")
var x := 0.0
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func reset(profile, _build):
	x = profile.initial_state.x
	return {"x": x}

func update(actions, dt, _tick):
	check(is_equal_approx(dt, 0.01), "fixed simulation dt")
	x += actions[0].value
	return {"x": x}

func _initialize():
	call_deferred("run")

func run():
	var r := Replay.new()
	var path := ProjectSettings.globalize_path("res://../psyspec/examples/replay/replay_demo_raw_events.jsonl")
	var problem := r.load_file(path)
	if problem:
		printerr(problem)
		quit(1)
		return
	var view = preload("res://addons/psygodot/input_overlay.gd").new()
	root.add_child(view)
	view.bind(r)
	var bar = preload("res://addons/psygodot/replay_controls.gd").new(r)
	root.add_child(bar)
	r.seek(13000)
	check(view.inputs["gamepad:0"].south == 1 and r.controls["keyboard:0"].KeyD == 0, "tap and tied inputs")
	r.seek(23000)
	check(r.controls.is_empty() and r.devices.size() == 2, "blur clears highlights without moving devices")
	var keys := {}
	for key in view._keys:
		keys[key[0]] = key[1].position
	check(keys.size() == 78 and keys.has_all(["7", "F12", "ArrowUp", "ArrowLeft", "ArrowDown", "ArrowRight"]), "compact keyboard")
	check(not keys.has("Numpad7") and not keys.has("Home") and not keys.has("PrintScreen"), "omit auxiliary clusters")
	check(keys.ArrowUp.x == keys.ArrowDown.x and keys.ArrowUp.y < keys.ArrowDown.y, "inverted T arrows")
	r.seek(3000)
	check(r.controls["keyboard:0"].KeyD == 1, "seek back")
	r.speed = 2
	r.play()
	r.advance(0.006)
	r.pause()
	r.advance(1)
	check(r.state.x == 1 and r.controls["gamepad:0"].south == 0, "clock and release")
	r.interpolate_fields = ["x"]
	r.seek(15000)
	check(r.state.x == 1.25 and r.rows[r.frames[1]].payload.x == 1, "display interpolation")
	r.step(1)
	check(r.position_usec == 20000, "next state")
	r.step(-1)
	check(r.position_usec == 10000, "previous state")
	check(r.simulate(reset, update) == "", "input simulation")
	r.rows[9].payload.actions[0].value = 0
	check(r.simulate(reset, update) == "Divergence at tick 2", "first divergence")
	r.seek(20000)
	check(r.state.x == 1.5, "state fallback")
	r.manifest.recording.complete = false
	check(r.simulate(reset, update) == "Incomplete recording", "incomplete recording rejected")
	r.manifest.metadata.erase("replay")
	check(r.simulate(reset, update) != "", "legacy simulation rejected")
	var native := []
	for payload in [
			{"keycode": KEY_Q, "physical_keycode": KEY_SHIFT, "location": KEY_LOCATION_RIGHT, "pressed": true},
			{"class": "InputEventMouseButton", "x": 5, "y": 3, "button_index": MOUSE_BUTTON_MIDDLE, "pressed": true},
			{"class": "InputEventJoypadButton", "device": 1, "button_index": JOY_BUTTON_LEFT_SHOULDER, "pressed": true},
			{"class": "InputEventJoypadMotion", "device": 1, "axis": JOY_AXIS_TRIGGER_RIGHT, "axis_value": 0.7}]:
		native.append({"event_type":"input", "event_tag":"input_raw", "payload":payload, "session_elapsed_usec":native.size()+1})
	check(r.load_rows({}, native) == "" and r.devices.size() == 3 and r.controls.is_empty(), "neutral device layout")
	r.seek(4)
	check(view.inputs["keyboard:0"].ShiftRight == 1, "physical right shift")
	check(view.inputs["pointer:0"].button1 == 1, "middle click")
	check(view.inputs["gamepad:1"].button4 == 1 and view.inputs["gamepad:1"].button7 == 0.7, "bumper and trigger")
	r.seek(1)
	check(r.devices.size() == 3 and view.inputs.size() == 1, "seek clears future highlights")
	var runtime = preload("res://addons/psygodot/psych_runtime.gd").new()
	root.add_child(runtime)
	runtime.start_session({"game_name":"test", "output_dir":"user://replay_tests"})
	runtime.record_input("keyboard:0", "KeyD", 1)
	runtime.record_step(1, [{"action":"move_x","value":1}], {"x":1})
	var raw: String = runtime.get_raw_events_path()
	await runtime.end_session()
	runtime.shutdown()
	check(r.load_file(raw) == "" and r.frames.size() == 1 and r.rows[2].event_tag == "input_step", "capture round trip")
	if not failures:
		print("PASS: replay, input overlay, clock, simulation and capture")
	quit(int(failures > 0))
