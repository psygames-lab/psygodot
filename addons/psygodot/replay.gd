extends RefCounted
## Offline playback. No references to a recording runtime, hardware or OS input.
signal changed

var manifest: Dictionary
var rows: Array
var times := PackedInt64Array()
var frames := PackedInt32Array()
var events := PackedInt32Array()
var controls := {}
var devices := []
var state := {}
var index := -1
var position_usec := 0.0
var playing := false
var speed := 1.0
var interpolate_fields: Array = []
var apply_state: Callable
var _simulated := []
var _input_rows := PackedInt32Array()
var _input_cursor := 0

func load_file(raw: String) -> String:
	var path := raw.trim_suffix("_raw_events.jsonl") + "_session_manifest.json"
	var file := FileAccess.open(raw, FileAccess.READ)
	if not file or not FileAccess.file_exists(path):
		return "Missing recording or manifest"
	var info = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not info is Dictionary or info.get("session_id") != raw.get_file().trim_suffix("_raw_events.jsonl"):
		return "Mismatched manifest"
	var records := []
	while file.get_position() < file.get_length():
		var line := file.get_line().strip_edges()
		if not line.is_empty():
			records.append(JSON.parse_string(line))
	return load_rows(info, records)

func load_rows(info: Dictionary, records: Array) -> String:
	if records.is_empty():
		return "Empty recording"
	var last := -1
	for row in records:
		if not row is Dictionary or not row.has_all(["event_tag", "event_type", "session_elapsed_usec", "payload"]) or not row.payload is Dictionary:
			return "Invalid replay row"
		var t = row.session_elapsed_usec
		if typeof(t) not in [TYPE_INT, TYPE_FLOAT] or t < 0 or t < last or int(t) != t:
			return "Invalid replay time"
		last = int(t)
	manifest = info
	rows = records
	pause()
	_simulated.clear()
	times.clear()
	frames.clear()
	events.clear()
	_input_rows.clear()
	controls.clear()
	_input_cursor = 0
	for i in rows.size():
		var r = rows[i]
		times.append(int(r.session_elapsed_usec))
		if r.event_tag == "frame_sample":
			frames.append(i)
		elif r.event_type == "gameplay":
			events.append(i)
		if r.event_tag in ["input_raw", "direction_key", "blur", "focus_lost", "visibility", "session_end", "input_reset"]:
			_input_rows.append(i)
		if r.event_tag in ["input_raw", "direction_key"]:
			_input(r)
	devices = controls.keys()
	controls.clear()
	seek(0)
	return ""

func play() -> void:
	if not rows.is_empty():
		if position_usec >= times[-1]:
			seek(0)
		playing = true

func pause() -> void:
	playing = false

func advance(delta_seconds: float) -> void:
	if playing and delta_seconds >= 0 and speed > 0:
		seek(position_usec + delta_seconds * speed * 1e6)
		if position_usec >= times[-1]:
			pause()

func seek(usec: float) -> void:
	if rows.is_empty():
		return
	position_usec = clampf(usec, 0, times[-1])
	_select(times.bsearch(floori(position_usec), false) - 1)

func seek_row(i: int) -> void:
	if not rows.is_empty():
		i = clampi(i, 0, rows.size() - 1)
		position_usec = times[i]
		_select(i)

func step(direction := 1) -> void:
	pause()
	if frames.is_empty():
		seek_row(index + direction)
		return
	var n := frames.bsearch(index, direction < 0) - (1 if direction < 0 else 0)
	seek_row(frames[clampi(n, 0, frames.size() - 1)])

func _select(i: int) -> void:
	if i < index:
		controls.clear()
		_input_cursor = 0
	index = i
	while _input_cursor < _input_rows.size() and _input_rows[_input_cursor] <= i:
		_input(rows[_input_rows[_input_cursor]])
		_input_cursor += 1
	var n := frames.bsearch(i, false) - 1
	state = {}
	if n >= 0:
		state = _sample(n).duplicate(true)
		if not interpolate_fields.is_empty() and n + 1 < frames.size():
			_interpolate(n)
		if apply_state.is_valid():
			apply_state.call(state.duplicate(true))
	changed.emit()

func _sample(n: int) -> Dictionary:
	return rows[frames[n]].payload if _simulated.is_empty() else _simulated[n]

func _interpolate(n: int) -> void:
	var a := times[frames[n]]
	var b := times[frames[n + 1]]
	var after := _sample(n + 1)
	if b <= a or position_usec <= a or state.get("paused", false) or after.get("paused", false):
		return
	if state.has("tick") and after.get("tick") != state.tick + 1:
		return
	for prop in ["life_index", "level", "phase", "segment"]:
		if state.get(prop) != after.get(prop):
			return
	for field in interpolate_fields:
		if typeof(state.get(field)) in [TYPE_INT, TYPE_FLOAT] and typeof(after.get(field)) in [TYPE_INT, TYPE_FLOAT]:
			state[field] = lerpf(state[field], after[field], (position_usec - a) / (b - a))

func _input(row: Dictionary) -> void:
	var p: Dictionary = row.payload
	if row.event_tag == "input_reset" and p.has("device"):
		controls.erase(p.device)
	elif row.event_tag in ["focus_lost", "blur", "session_end", "input_reset"] or (row.event_tag == "visibility" and p.get("state") == "hidden"):
		controls.clear()
	elif row.event_tag == "direction_key":
		_set_control("keyboard:0", p.key, int(p.pressed))
	elif row.event_tag == "input_raw":
		var device := str(int(p.get("device", 0))) if not p.get("device") is String else str(p.device)
		if p.has_all(["device", "control", "value"]):
			_set_control(device, p.control, p.value)
		elif p.has("keycode"):
			var code := int(p.get("physical_keycode", 0)) if p.get("physical_keycode", 0) else int(p.keycode)
			var key := OS.get_keycode_string(code)
			if code in [KEY_SHIFT, KEY_CTRL, KEY_META, KEY_ALT]:
				key = {KEY_SHIFT:"Shift", KEY_CTRL:"Control", KEY_META:"Meta", KEY_ALT:"Alt"}[code]
				key += "Right" if p.get("location") == KEY_LOCATION_RIGHT else "Left"
			_set_control("keyboard:0", key, int(p.pressed))
		elif p.has("code"):
			_set_control("keyboard:0", p.code, int(p.type == "keydown"))
		elif p.get("class") == "InputEventJoypadMotion":
			var axis: String = {JOY_AXIS_TRIGGER_LEFT:"button6", JOY_AXIS_TRIGGER_RIGHT:"button7"}.get(int(p.axis), "axis%d" % p.axis)
			_set_control("gamepad:" + device, axis, p.axis_value)
		elif p.get("class") == "InputEventJoypadButton":
			# Use the standard browser gamepad order for both SDKs.
			const BUTTONS := [0, 1, 2, 3, 8, 16, 9, 10, 11, 4, 5, 12, 13, 14, 15]
			if p.button_index >= 0 and p.button_index < BUTTONS.size():
				_set_control("gamepad:" + device, "button%d" % BUTTONS[int(p.button_index)], int(p.pressed))
		elif p.has_all(["x", "y"]):
			_set_control("pointer:0", "x", p.x)
			_set_control("pointer:0", "y", p.y)
			var button := int(p.get("button", -1))
			if p.has("button_index"):
				button = {1:0, 2:2, 3:1, 8:3, 9:4}.get(int(p.button_index), -1)
			if button >= 0 and p.get("type") != "pointermove":
				_set_control("pointer:0", "button%d" % button, int(p.get("pressed", p.get("type") == "pointerdown")))

func _set_control(device: String, key: String, value: float) -> void:
	controls.get_or_add(device, {})[key] = value

func use_recorded() -> void:
	_simulated.clear()
	_select(index)

func simulate(reset: Callable, update: Callable) -> String:
	# The adapter owns an isolated game. Publish its timeline only after all checks pass.
	use_recorded()
	var profile = manifest.get("metadata", {}).get("replay")
	var stats: Dictionary = manifest.get("recording", {})
	if not profile is Dictionary or profile.get("version") != "draft-1" \
			or not profile.get("input_map") is String or profile.input_map.is_empty() \
			or not profile.get("state_schema") is String or profile.state_schema.is_empty() \
			or profile.get("seed") == null or not profile.get("initial_state") is Dictionary \
			or typeof(profile.get("step_usec")) not in [TYPE_INT, TYPE_FLOAT] or profile.step_usec <= 0:
		return "Simulation unavailable for this recording"
	if not stats.get("complete", false) or stats.get("status") != "closed" or stats.get("write_error", 0) \
			or stats.get("dropped_events", 0) or stats.get("dropped_samples", 0) \
			or stats.get("written_events") != rows.size() or stats.get("accepted_events") != rows.size() \
			or manifest.get("transport", {}).get("status", "closed") != "closed":
		return "Incomplete recording"
	var simulated := []
	var tick := 0
	var pending := false
	var current = reset.call(profile.duplicate(true), manifest.get("build_version", ""))
	if not current is Dictionary:
		return "Incompatible simulation adapter"
	for row in rows:
		var p: Dictionary = row.payload
		if row.event_tag == "input_step":
			if row.event_type != "input" or pending or p.get("tick") != tick + 1 or not p.get("actions") is Array:
				return "Invalid input step at tick %d" % (tick + 1)
			tick += 1
			pending = true
			current = update.call(p.actions.duplicate(true), float(profile.step_usec) / 1e6, tick)
		elif row.event_tag == "frame_sample":
			if row.event_type != "frame" or p.get("tick") != tick or (not pending and (tick > 0 or not simulated.is_empty())):
				return "Missing input at tick %d" % (tick + 1)
			if not current is Dictionary:
				return "Invalid simulation at tick %d" % tick
			var sample: Dictionary = current.duplicate(true)
			sample.tick = tick
			if not _matches(p, sample):
				return "Divergence at tick %d" % tick
			simulated.append(sample)
			pending = false
	if pending or tick == 0:
		return "Missing simulation steps or samples"
	_simulated = simulated
	_select(index)
	return ""

static func _matches(a: Variant, b: Variant) -> bool:
	if typeof(a) in [TYPE_INT, TYPE_FLOAT]:
		return typeof(b) in [TYPE_INT, TYPE_FLOAT] and absf(float(a) - float(b)) <= 0.00001
	if typeof(a) != typeof(b):
		return false
	if a is Dictionary or a is Array:
		if a.size() != b.size():
			return false
		for k in (a.keys() if a is Dictionary else range(a.size())):
			if (a is Dictionary and not b.has(k)) or not _matches(a[k], b[k]):
				return false
		return true
	return a == b
