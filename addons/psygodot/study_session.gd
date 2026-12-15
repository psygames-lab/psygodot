extends "res://addons/psygodot/psych_runtime.gd"
## One run. The game reports actual gameplay transitions through observe().
const Summary = preload("res://addons/psygodot/study_history.gd")
var saved_message := ""
var equipment := {}
var study_blocks := false

func start_status() -> String:
	if _cancel_start:
		return "Cancelling..."
	if bridge == null:
		return "Opening gameplay log..."
	match bridge.phase:
		"connecting":
			return "Connecting to PsyBridge..."
		"connected":
			return "Checking Bridge access..."
		"paired":
			if equipment.get("driver") == "lsl":
				return "Connect LSL receiver within 15s"
			return "Starting OBS..." if equipment.record else "Opening device..."
	return "Synchronizing recording..."

func start_error() -> String:
	match capture_error:
		"cancelled":
			return "Recording cancelled. No game started."
		"disconnected", "connect_failed", "timeout":
			return "PsyBridge unavailable. Recheck or select Behavior only."
		"pairing_failed":
			return "PsyBridge access denied. Check the key under Advanced."
		"unsupported_capability", "device_open_failed":
			if equipment.get("record", false):
				return "Check OBS and its WebSocket or select Behavior only."
		"busy":
			return "Another game is using PsyBridge."
		"obs_busy":
			return "Finish active OBS outputs and exit Studio Mode."
		"window_missing":
			return "Keep one game window visible and recheck."
		"obs_audio":
			return "Mute desktop and microphone audio in OBS."
	return "Could not start · " + (capture_error if capture_error else "Check the output folder")

func start_study(config: Dictionary, settings: Dictionary) -> bool:
	if not settings.get("enabled", false):
		return false
	saved_message = ""
	equipment = settings.equipment.duplicate()
	study_blocks = settings.study_blocks
	config = config.duplicate(true)
	config.participant_label = settings.participant_label if settings.participant_label else "anonymous"
	var resolved := preload("res://addons/psygodot/study_tools.gd").resolve_catalog(settings.marker_config)
	if resolved.has("error"):
		capture_error = resolved.error
		return false
	config.marker_config = resolved.config
	var metadata: Dictionary = config.get_or_add("metadata", {})
	metadata.study_blocks = study_blocks
	metadata.local_offset_minutes = Time.get_time_zone_from_system().bias
	if equipment.is_empty():
		var context := start_session(config)
		if context.is_empty():
			return false
		if not await logger.wait_for_file(get_tree(), context.session_id, true):
			capture_error = "output_open_failed"
			await end_session("open_failed")
			return false
		if _cancel_start:
			capture_error = "cancelled"
			await end_session("cancelled")
			return false
	elif (await start_lab(config, equipment)).is_empty():
		return false
	if not save_catalog(get_output_dir(), config.marker_config):
		await end_session("marker_config_write_failed")
		capture_error = "marker_config_write_failed"
		return false
	return true

func save_catalog(folder: String, config: Dictionary) -> bool:
	if config.is_empty():
		return true
	var file := FileAccess.open(folder.path_join("marker_config.json"), FileAccess.WRITE)
	if not file:
		return false
	file.store_string(JSON.stringify(config, "  ") + "\n")
	file.flush()
	return file.get_error() == OK

func observe(tag: String, data: Dictionary = {}) -> void:
	if study_blocks:
		if tag == "pause":
			end_block(true)
		elif tag in ["round_start", "resume"]:
			begin_block()
	if equipment.is_empty():
		log_event("gameplay", tag, data)
	else:
		log_event_with_marker("gameplay", tag, data)

func finish(reason: String) -> void:
	var connection = bridge
	await end_session(reason)
	if equipment.is_empty() and not await logger.wait_for_file(get_tree(), get_session_file_stem(), false):
		capture_error = "recording_incomplete"
	if capture_error:
		push_error("Study session incomplete: " + capture_error)
	else:
		var log_path := Summary.write(get_manifest_path())
		saved_message = "Saved log   /   Video off"
		if equipment.get("record", false):
			var obs: Dictionary = connection.report.get("obs", {}) if connection != null else {}
			saved_message = "Saved log + OBS video" if obs.get("status") == "archived" else "Saved log   /   Check OBS"
		if log_path.is_empty():
			saved_message = "Saved raw data   /   Log missing"
		print("Saved session: ", get_output_dir())
