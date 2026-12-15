extends RefCounted
## UI-independent Study Tools. Keep the controller alive until the last session closes.
signal progress(message: String)
signal test_progress(message: String)

const DeviceCheck = preload("res://addons/psygodot/study_devices.gd")
const Triggers = preload("res://addons/psygodot/trigger_manager.gd")
const DRIVERS := ["none", "mock", "lsl", "serial", "loop"]
var managed := preload("res://addons/psygodot/managed_bridge.gd").new()
var revision := 0
var checking := false
var verified := false
var enabled := false
var external := false
var serial_port := ""
var python_path := ""
var _settings := {}
var _game_name := ""

static func common_rules() -> Array:
	var rules := []
	for tag in ["round_start", "pause", "resume"]:
		rules.append({"id": tag, "match": {"event_type": "gameplay", "event_tag": tag}, "code": 10 + rules.size()})
	return rules

static func resolve_catalog(defaults: Dictionary, overrides := {}) -> Dictionary:
	var config := defaults.duplicate(true)
	var used := []
	var ids := {}
	var changed := false
	if not config.get("rules", []) is Array:
		return {"error": "Invalid marker rules."}
	for rule in config.get("rules", []):
		if not rule is Dictionary or not rule.get("id") is String or ids.has(rule.id):
			return {"error": "Missing or duplicate marker ID."}
		ids[rule.id] = true
		var code = overrides.get(rule.id, rule.get("code"))
		if typeof(code) not in [TYPE_INT, TYPE_FLOAT] or code != int(code) or code < 1 or code > 255 or int(code) in [241, 242, 243] or int(code) in used:
			return {"error": "Use unique codes from 1 to 255. Codes 241–243 are reserved.", "field": rule.id}
		changed = changed or code != rule.get("code")
		used.append(int(code))
		rule.code = int(code)
	if not ids.has_all(overrides.keys()):
		return {"error": "Unknown marker ID."}
	var error := Triggers.new().configure(config, true)
	if error:
		return {"error": error}
	if changed:
		config.catalog_version += "+" + JSON.stringify(used).sha256_text().left(10)
	return {"config": config}

static func mode_label(enabled: bool, devices: Dictionary) -> String:
	if not enabled:
		return ""
	if devices.is_empty():
		return "BEHAVIOR ONLY"
	var label := "LOG + VIDEO" if devices.record else "LOG"
	if devices.driver != "none":
		label += " + " + str(devices.driver).to_upper()
	return label

func stop() -> void:
	revision += 1
	checking = false
	verified = false
	managed.stop()
	enabled = false
	_settings = {}

func configure(log_enabled: bool, driver: String, video: bool, serial := "", access := {}) -> void:
	stop()
	enabled = log_enabled
	external = not access.is_empty()
	serial_port = serial
	if enabled and (driver != "none" or video):
		_settings = {"driver": driver, "record": video, "pulses": true,
			"port": access.get("port", 0), "token": access.get("token", "")}

func equipment() -> Dictionary:
	var settings := _settings.duplicate()
	if not external and not settings.is_empty():
		settings.automatic = true
		settings.token = managed.token
		settings.port = managed.port
		if managed.shared:
			settings.desktop_output = managed.folder
			settings.game = _game_name
	return settings

func validation_error() -> String:
	if _settings.is_empty():
		return ""
	if _settings.driver not in DRIVERS:
		return "Unknown driver. Select a marker output."
	if external and (_settings.token.is_empty() or _settings.port < 1 or _settings.port > 65535):
		return "Enter the external Bridge port and access key."
	return ""

func settings(subject: String, split: bool, catalog := {}) -> Dictionary:
	var issue := validation_error()
	if issue:
		return {"error": issue}
	var devices := equipment()
	if checking or (not devices.is_empty() and not external and (not verified or not managed.running())):
		return {"error": "Check PsyBridge before applying."}
	return {"enabled": enabled, "participant_label": subject.strip_edges(), "study_blocks": split,
		"equipment": devices, "marker_config": catalog.duplicate(true), "label": mode_label(enabled, devices)}

func _python() -> String:
	var configured := OS.get_environment("PSYBRIDGE_PYTHON")
	if not configured.is_empty():
		return configured
	if not python_path.is_empty():
		return python_path
	return "python.exe" if OS.get_name() == "Windows" else "python3"

func _writable(folder: String) -> bool:
	var path := folder.path_join(".write-test-" + Crypto.new().generate_random_bytes(8).hex_encode())
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return false
	file.store_8(1)
	file.close()
	var written := FileAccess.get_size(path) == 1
	return DirAccess.remove_absolute(path) == OK and written

func check_devices(tree: SceneTree, game_name: String, output: String, code := 0) -> void:
	var settings := equipment()
	if settings.is_empty() or checking:
		return
	var issue := validation_error()
	if issue:
		progress.emit(issue)
		return
	if code < 0 or code > 255 or (code != 0 and settings.driver == "none"):
		test_progress.emit("Select a marker output and a code from 1 to 255.")
		return
	revision += 1
	var version := revision
	checking = true
	verified = false
	var probe := DeviceCheck.new()
	probe.game_name = game_name
	_game_name = game_name
	var folder := output.path_join("bridge")
	if not external and settings.record and not _writable(folder):
		issue = "Cannot write video here. Choose a writable output folder."
	elif not external and not managed.running():
		progress.emit("Starting PsyBridge…")
		issue = await managed.start(tree, _python(), folder, settings.driver, settings.record, serial_port)
		if version != revision:
			return
		settings = equipment()
	if issue.is_empty():
		progress.emit("Connecting to OBS… First launch may take a few seconds." if settings.record else "Checking PsyBridge…")
		issue = await probe.check(tree, settings)
		if version != revision:
			return
	verified = probe.verified
	progress.emit(issue)
	if code:
		test_progress.emit(issue)
		if verified:
			test_progress.emit("Connect an LSL receiver within 15 seconds." if settings.driver == "lsl" else "Sending test marker…")
			var result := await probe.send_test(tree, settings, code)
			if version != revision:
				return
			test_progress.emit(result)
	checking = false
