extends Node

const BehaviorLoggerScript := preload("res://addons/psygodot/behavior_logger.gd")
const EpisodeManagerScript := preload("res://addons/psygodot/episode_manager.gd")
const ProbeManagerScript := preload("res://addons/psygodot/probe_manager.gd")
const PsychClockScript := preload("res://addons/psygodot/psych_clock.gd")
const SessionManagerScript := preload("res://addons/psygodot/session_manager.gd")
const TriggerManagerScript := preload("res://addons/psygodot/trigger_manager.gd")

var session_manager = SessionManagerScript.new()
var episode_manager = EpisodeManagerScript.new()
var probe_manager = ProbeManagerScript.new()
var trigger_manager = TriggerManagerScript.new()
var logger = BehaviorLoggerScript.new()
var clock = PsychClockScript.new()
var session_active := false
var capture_input := false
var capture_input_actions := false
var frame_sample_enabled := false
var frame_sample_interval := 1
var frame_sampler := Callable()
var _frame_sample_counter := 0
var _actions: Array = []
var _writer_error := OK
var _shutdown := false
signal interrupted(reason: String)
signal degraded(reason: String)
var capture_warning := ""
var bridge
var capture_error := ""
var _pulse: CanvasLayer
var _block := 0
var _in_block := false
var _in_break := false
var _finishing := false
var _cancel_start := false

func begin_block() -> void:
	if not session_active or _finishing or _in_block:
		return
	if _in_break:
		log_event("block", "break_end", {"after_block": _block})
		_in_break = false
	_block += 1
	_in_block = true
	log_event("block", "block_start", {"block": _block})

func end_block(rest := false) -> void:
	if not _in_block:
		return
	log_event("block", "block_end", {"block": _block})
	_in_block = false
	if rest:
		_in_break = true
		log_event("block", "break_start", {"after_block": _block})

## Call while awaiting start_lab. An active device session needs a normal close.
func cancel_lab_start() -> void:
	_cancel_start = true
	if bridge != null and bridge.phase in ["connecting", "connected", "paired"]:
		bridge.fail("cancelled")

## Use this entry point only for a lab session. Pure behavior needs no server.
func start_lab(config: Dictionary, equipment: Dictionary = {}) -> Dictionary:
	if session_active or bridge != null:
		return {}
	_cancel_start = false
	var settings := config.duplicate(true)
	settings.get_or_add("metadata", {})["equipment"] = {"driver": equipment.get("driver", "mock"), "record": equipment.get("record", false), "protocol": "0.1", "pulses": equipment.get("pulses", false) or equipment.get("record", false)}
	var context := start_session(settings)
	if context.is_empty():
		return {}
	set_process_input(false)
	if not await logger.wait_for_file(get_tree(), context.session_id, true):
		capture_error = "output_open_failed"
		_close_events("open_failed")
		return {}
	if _cancel_start:
		capture_error = "cancelled"
		_close_events("cancelled")
		return {}
	bridge = preload("res://addons/psygodot/bridge_client.gd").new()
	await bridge.connect_lab(get_tree(), context, equipment, logger)
	if bridge.error:
		capture_error = bridge.error
		_close_events("cancelled" if _cancel_start else "open_failed")
		return {}
	if equipment.get("record", false):
		var ready_at := Time.get_ticks_msec() + 3500
		while session_active and not _cancel_start and Time.get_ticks_msec() < ready_at:
			await get_tree().process_frame
	if session_active and not _cancel_start and (equipment.get("record", false) or equipment.get("pulses", false)):
		_pulse = preload("res://addons/psygodot/obs_capture.gd").new()
		add_child(_pulse)
		await sync_pulse("start")
	if session_active and _cancel_start:
		await end_session("cancelled")
		if not capture_error:
			capture_error = "cancelled"
		return {}
	if session_active:
		set_process_input(capture_input or capture_input_actions)
	return context if session_active else {}

func sync_pulse(label: String = "check") -> void:
	if not session_active or _finishing or not _pulse:
		return
	await _present_pulse(label)

func _present_pulse(label: String) -> void:
	_pulse.present()
	var code := 241 if label == "start" else (242 if label == "end" else 243)
	var row := _append_event("media", "sync_pulse", {"label": label, "code": code})
	if bridge.driver != "none":
		bridge.marker(row, code)
	await get_tree().create_timer(0.2).timeout
	if _pulse:
		_pulse.bars.hide()
	await get_tree().create_timer(0.2).timeout

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_writer_error = logger.initialize()
	get_window().focus_exited.connect(_reset_inputs)
	Input.joy_connection_changed.connect(_joy_changed)
	set_process_input(false)
	set_physics_process(false)

func start_session(config: Dictionary) -> Dictionary:
	if _shutdown or _writer_error != OK or session_active or _finishing:
		return {}
	var marker_config: Dictionary = config.get("marker_config", {})
	var pulses = config.get("metadata", {}).get("equipment", {}).get("pulses", false)
	capture_error = trigger_manager.configure(marker_config, pulses)
	if not marker_config.is_empty() and marker_config.get("game_name") != config.get("game_name", "godot_game"):
		capture_error = "wrong_game"
	if capture_error:
		return {}
	capture_warning = ""
	clock.start_session()
	var context: Dictionary = session_manager.start_session(config, clock.session_start_usec)
	_block = 0
	_in_block = false
	_in_break = false
	context.metadata.merge({"clock_id": "godot_ticks", "sdk": "psygodot", "sdk_version": "0.1.0"}, true)
	if not marker_config.is_empty():
		context["metadata"]["event_catalog"] = {
			"id": marker_config["catalog_id"], "version": marker_config["catalog_version"]
		}
	logger.queue_capacity = maxi(4, int(config.get("queue_capacity", 4096)))
	logger.sample_reserve = maxi(0, int(config.get("sample_reserve", 256)))
	if not logger.open(context):
		capture_error = "logger_full"
		return {}
	capture_input = bool(config.get("capture_input", false))
	capture_input_actions = bool(config.get("capture_input_actions", false))
	_actions = Array(InputMap.get_actions()) if capture_input_actions else []
	_frame_sample_counter = 0
	session_active = true
	set_process_input(capture_input or capture_input_actions)
	log_event("session", "session_start", {}, clock.session_start_usec)
	return context

func end_session(reason: String = "completed") -> void:
	if _finishing or not session_active:
		return
	var is_lab := bridge != null
	_finish_task()
	if is_lab:
		_finishing = true
		if _pulse:
			await _present_pulse("end")
		await bridge.finish(get_tree())
		capture_error = bridge.error
		if not capture_error and not bridge.complete():
			capture_error = "markers_incomplete"
	_close_events(reason if not capture_error else "interrupted")
	if is_lab:
		if not await logger.wait_for_file(get_tree(), get_session_file_stem(), false):
			capture_error = "recording_incomplete"
		_finishing = false

func _finish_task() -> void:
	set_process_input(false)
	unregister_frame_sampler()
	if not probe_manager.current_probe_id.is_empty():
		end_probe(probe_manager.current_probe_id, {})
	if not episode_manager.current_episode_id.is_empty():
		end_episode(episode_manager.current_episode_id, {})
	end_block()
	if _in_break:
		log_event("block", "break_end", {"after_block": _block})
		_in_break = false

func _close_events(reason: String) -> void:
	if not session_active:
		return
	_finish_task()
	_append_event("session", "session_end", {"reason": reason})
	session_active = false
	logger.close(bridge.summary() if bridge != null else {}, reason)
	bridge = null
	if _pulse:
		_pulse.queue_free()
		_pulse = null

func log_event(event_type: String, event_tag: String, payload: Dictionary, timestamp_usec: int = -1) -> Dictionary:
	if not session_active or _finishing:
		return {}
	return _append_event(event_type, event_tag, payload, timestamp_usec)

func _append_event(event_type: String, event_tag: String, payload: Dictionary, timestamp_usec: int = -1) -> Dictionary:
	var event: Dictionary = clock.event_time_fields(timestamp_usec)
	if event.is_empty():
		logger.reject_event()
		push_error("Invalid timestamp for " + event_tag)
		return {}
	if _in_block:
		event["block_index"] = _block
	event["event_type"] = event_type
	event["event_tag"] = event_tag
	event["payload"] = payload
	if episode_manager.current_episode_id != "":
		event["episode_id"] = episode_manager.current_episode_id
	if probe_manager.current_probe_id != "":
		event["probe_id"] = probe_manager.current_probe_id
	return logger.log_event(event, event_type == "frame")

func start_episode(episode_type: String, metadata: Dictionary) -> String:
	if not session_active or _finishing or not episode_manager.current_episode_id.is_empty():
		return ""
	var episode: Dictionary = episode_manager.start_episode(episode_type, metadata)
	log_event("episode", "episode_start", episode)
	return episode["episode_id"]

func end_episode(episode_id: String, metadata: Dictionary) -> void:
	if episode_id.is_empty() or episode_id != episode_manager.current_episode_id:
		return
	log_event("episode", "episode_end", {"episode_id": episode_id, "metadata": metadata})
	episode_manager.clear()

func start_probe(probe_type: String, metadata: Dictionary) -> String:
	if not session_active or _finishing or not probe_manager.current_probe_id.is_empty():
		return ""
	var probe: Dictionary = probe_manager.start_probe(probe_type, metadata)
	log_event("probe", "probe_start", probe)
	return probe["probe_id"]

func end_probe(probe_id: String, metadata: Dictionary) -> void:
	if probe_id.is_empty() or probe_id != probe_manager.current_probe_id:
		return
	log_event("probe", "probe_end", {"probe_id": probe_id, "metadata": metadata})
	probe_manager.clear()

func log_event_with_marker(event_type: String, event_tag: String, payload: Dictionary, timestamp_usec: int = -1) -> Dictionary:
	if not session_active or _finishing:
		return {}
	var source: Dictionary = log_event(event_type, event_tag, payload, timestamp_usec)
	var marker: Dictionary = trigger_manager.marker_for({"event_type": event_type, "event_tag": event_tag, "payload": payload} if source.is_empty() else source)
	if marker.is_empty():
		return source
	if bridge != null:
		bridge.marker(source, marker.code)
	elif not source.is_empty():
		marker["driver"] = "mock"
		marker["linked_event_id"] = source["event_id"]
		log_event("marker", "marker_sent", {"marker": marker}, source["timestamp_usec"])
	return source

# Call after each fixed game update. The ordered batch includes short taps between samples.
func record_step(tick: int, actions: Array, state: Dictionary) -> void:
	var stamp := Time.get_ticks_usec()
	log_event("input", "input_step", {"tick": tick, "actions": actions}, stamp)
	var sample := state.duplicate()
	sample.tick = tick
	log_event("frame", "frame_sample", sample, stamp)

func record_input(device: String, control: String, value: float) -> void:
	log_event("input", "input_raw", {"device": device, "control": control, "value": value})

func register_frame_sampler(sampler: Callable, interval: int = 1) -> void:
	frame_sampler = sampler
	frame_sample_interval = maxi(1, interval)
	frame_sample_enabled = true
	_frame_sample_counter = 0
	set_physics_process(true)

func unregister_frame_sampler() -> void:
	frame_sampler = Callable()
	frame_sample_enabled = false
	set_physics_process(false)

func _process(_delta: float) -> void:
	logger.pump()
	if session_active and not _finishing and capture_warning.is_empty():
		capture_warning = logger.health_error(get_session_file_stem())
		if capture_warning:
			degraded.emit(capture_warning)
	if bridge != null and bridge.phase == "active" and not _finishing:
		bridge.poll()
		if bridge.error:
			capture_error = bridge.error
			_close_events("interrupted")
			interrupted.emit(capture_error)

func _physics_process(_delta: float) -> void:
	if not session_active or not frame_sampler.is_valid():
		return
	_frame_sample_counter += 1
	if _frame_sample_counter % frame_sample_interval == 0:
		var timestamp := Time.get_ticks_usec()
		var sample = frame_sampler.call()
		if sample is Dictionary:
			log_event("frame", "frame_sample", sample, timestamp)
		else:
			logger.reject_sample()

func _reset_inputs() -> void:
	if capture_input and is_processing_input():
		log_event("input", "input_reset", {})

func _joy_changed(device: int, connected: bool) -> void:
	if not connected and capture_input and is_processing_input():
		log_event("input", "input_reset", {"device": "gamepad:%d" % device})

func _input(event: InputEvent) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	var timestamp := Time.get_ticks_usec()
	if capture_input:
		log_event("input", "input_raw", _input_event_payload(event), timestamp)
	for action in _actions:
		if event.is_action(action):
			log_event("input", "input_action", {
				"action": String(action), "pressed": event.is_action_pressed(action),
				"released": event.is_action_released(action), "strength": event.get_action_strength(action)
			}, timestamp)

func _input_event_payload(event: InputEvent) -> Dictionary:
	var payload := {"class": event.get_class(), "device": event.device}
	if event is InputEventKey:
		payload.merge({"keycode": event.keycode, "physical_keycode": event.physical_keycode, "location": event.location, "pressed": event.pressed, "echo": event.echo})
	elif event is InputEventMouseButton:
		payload.merge({"button_index": event.button_index, "pressed": event.pressed, "x": event.position.x, "y": event.position.y})
	elif event is InputEventMouseMotion:
		payload.merge({"x": event.position.x, "y": event.position.y, "relative_x": event.relative.x, "relative_y": event.relative.y})
	elif event is InputEventJoypadButton:
		payload.merge({"button_index": event.button_index, "pressed": event.pressed})
	elif event is InputEventJoypadMotion:
		payload.merge({"axis": event.axis, "axis_value": event.axis_value})
	elif event is InputEventScreenTouch or event is InputEventScreenDrag:
		payload.merge({"index": event.index, "x": event.position.x, "y": event.position.y})
	return payload

func get_statistics() -> Dictionary:
	var statistics: Dictionary = logger.get_statistics()
	if _writer_error != OK:
		statistics["write_error"] = _writer_error
		statistics["complete"] = false
	return statistics

func shutdown() -> void:
	if _shutdown:
		return
	if bridge != null:
		bridge.fail("shutdown")
	_close_events("shutdown")
	logger.shutdown()
	_shutdown = true

func _exit_tree() -> void:
	shutdown()

func get_output_dir() -> String:
	return String(session_manager.context.get("output_dir", SessionManagerScript.DEFAULT_OUTPUT_DIR))

func get_session_file_stem() -> String:
	return String(session_manager.context.get("file_stem", ""))

func get_raw_events_path() -> String:
	return logger.raw_events_path

func get_manifest_path() -> String:
	return String(session_manager.context.get("manifest_path", ""))
