extends VBoxContainer

const Study = preload("res://addons/psygodot/study_tools.gd")
const Summary = preload("res://addons/psygodot/study_history.gd")
const DRIVERS = Study.DRIVERS
var controller := Study.new()
var game_name := ""
var defaults := {}
var verified: bool:
	get: return controller.verified
var output_folder := ProjectSettings.globalize_path("user://output")
var replay_path := ""
var video_folder := ""
var last_subject := ""
var applied := {}

func _ready() -> void:
	$Markers.initialize(defaults)
	$Tools/Replay.hide()
	$Tools/Browse.hide()
	controller.progress.connect(func(message): $Lab/Status.text = message)
	controller.test_progress.connect(func(message): $Markers/Result.text = message)
	for name in ["None", "Mock markers", "LSL", "Serial", "Serial loopback"]:
		$Mode.add_item(name)
	$Mode.item_selected.connect(_mode_changed)
	$SerialPort.text = OS.get_environment("PSY_SERIAL_PORT")
	$Participant.text_changed.connect(subject_changed)
	var args := launch_options()
	$Blocks.button_pressed = "--study-blocks" in args
	$Logging.button_pressed = "--psygodot" in args or "--obs" in args
	$OBS.button_pressed = "--obs" in args
	$Lab/Actions/LogOnly.pressed.connect(use_behavior_only)
	$Lab/Actions/Advanced.toggled.connect(show_access)
	$Lab/Actions/Check.pressed.connect(check_devices.bind(false))
	$Lab/Access/External.toggled.connect(func(_on): _mode_changed($Mode.selected))
	for field in [$Lab/Token, $Lab/Access/Port, $SerialPort]:
		field.text_changed.connect(func(_text): _mode_changed($Mode.selected))
	$Markers/Test/Send.pressed.connect(check_devices.bind(true))
	for title in ["   Study   ", "  Event markers  ", "   Sessions   "]:
		$Tabs.add_tab(title)
	$Tabs.tab_changed.connect(show_page)
	show_page(0)
	$Logging.toggled.connect(func(on):
		if on:
			_mode_changed($Mode.selected)
		else:
			use_behavior_only())
	$OBS.toggled.connect(func(_on): _mode_changed($Mode.selected))
	for arg in args:
		if arg.begins_with("--driver="):
			$Mode.select(DRIVERS.find(arg.trim_prefix("--driver=")))
		if arg.begins_with("--port="):
			$Lab/Token.text = OS.get_environment("PSY_TOKEN")
			$Lab/Access/Port.text = arg.trim_prefix("--port=")
			$Lab/Access/External.set_pressed_no_signal(true)
	_mode_changed($Mode.selected)
	$History.item_selected.connect(select_recording)
	$Tools/Log.pressed.connect(open_log)
	$Tools/Video.pressed.connect(func(): OS.shell_open(video_folder))
	$Tools/Folder.pressed.connect(func(): OS.shell_open(replay_path.get_base_dir()))
	minimum_size_changed.connect(reset_size)

func launch_options() -> PackedStringArray:
	return PackedStringArray()

func show_page(page: int) -> void:
	$Tabs.current_tab = page
	for node in [$ParticipantLabel, $Participant, $Logging, $OBS, $ModeLabel, $Mode, $Blocks, $Hint]:
		node.visible = page == 0
	$Lab.visible = page == 0 and not equipment().is_empty()
	$SerialPort.visible = $Lab.visible and $Mode.selected == 3 and not external()
	$Markers.visible = page == 1
	for node in [$Recordings, $History, $Tools, $Location]:
		node.visible = page == 2
	if page == 0:
		$Lab/Actions/Advanced.button_pressed = false
	reset_size()

func external() -> bool:
	return $Lab/Access/External.button_pressed

func show_access(on: bool) -> void:
	$Lab/Access.visible = on
	$Lab/Access/Port.visible = external()
	$Lab/Token.visible = on and external()
	reset_size()

func request_access() -> void:
	show_page(0)
	$Lab/Actions/Advanced.button_pressed = true
	$Hint.text = "Enter the external Bridge port and access key."
	$Lab/Token.grab_focus()

func _auto_check(version: int) -> void:
	# Coalesce rapid changes, including typing a serial port.
	await get_tree().create_timer(0.2).timeout
	if version == controller.revision:
		await check_devices(false)

func check_devices(send_marker: bool) -> void:
	var settings := equipment()
	if settings.is_empty() or controller.checking or (send_marker and settings.driver == "none"):
		return
	if external() and (settings.token.is_empty() or settings.port < 1 or settings.port > 65535):
		request_access()
		return
	if controller.validation_error():
		$Lab/Status.text = controller.validation_error()
		return
	var code := 0
	if send_marker:
		var value: String = $Markers/Test/Code.text.strip_edges()
		code = value.to_int()
		if not value.is_valid_int() or code < 1 or code > 255:
			$Markers/Result.text = "Enter a test code from 1 to 255."
			return
	$Apply.disabled = true
	$Lab/Actions/Check.disabled = true
	$Markers/Test/Send.disabled = true
	var pending_revision := controller.revision + 1
	await controller.check_devices(get_tree(), game_name, output_folder, code)
	if pending_revision != controller.revision or not is_inside_tree():
		return
	$Apply.disabled = false
	$Lab/Actions/Check.disabled = false
	$Markers/Test/Send.disabled = settings.driver == "none"

func _exit_tree() -> void:
	controller.stop()

func subject_changed(value: String) -> void:
	var subject := value.strip_edges()
	if subject == last_subject:
		return
	last_subject = subject
	$Logging.button_pressed = not subject.is_empty()

func use_behavior_only() -> void:
	$OBS.set_pressed_no_signal(false)
	$Mode.select(0)
	_mode_changed(0)

func _configure() -> void:
	var access := {}
	if external():
		access = {"token": $Lab/Token.text.strip_edges(), "port": $Lab/Access/Port.text.to_int()}
	var driver: String = DRIVERS[$Mode.selected] if $Mode.selected >= 0 else ""
	controller.configure($Logging.button_pressed, driver, $OBS.button_pressed, $SerialPort.text.strip_edges(), access)

func _mode_changed(index: int) -> void:
	_configure()
	$Apply.disabled = false
	$Lab/Actions/Check.disabled = false
	var enabled: bool = $Logging.button_pressed
	$OBS.disabled = not enabled
	$Mode.disabled = not enabled
	$Blocks.disabled = not enabled
	var needs_bridge: bool = enabled and (index > 0 or $OBS.button_pressed)
	$Lab.visible = $Tabs.current_tab == 0 and needs_bridge
	$SerialPort.visible = $Lab.visible and index == 3 and not external() and controller.managed.desktop().is_empty()
	$Markers/Test/Send.disabled = not enabled or index <= 0
	$Markers/Driver.text = "Select a marker output in Study to run a test." if $Markers/Test/Send.disabled else "Test output   ·   " + $Mode.get_item_text(index)
	$Markers/Result.text = ""
	if not needs_bridge:
		$Lab/Actions/Advanced.button_pressed = false
	show_access($Lab/Actions/Advanced.button_pressed)
	$Logging.text = "Gameplay log   ·   " + ("ON" if enabled else "OFF")
	$OBS.text = "Video via OBS   ·   " + ("ON" if $OBS.button_pressed else "OFF")
	if needs_bridge:
		$Hint.text = "Video starts at Play." if $OBS.button_pressed else "Markers start at Play."
		if external():
			$Lab/Status.text = "External PsyBridge · " + ("access key needed" if $Lab/Token.text.strip_edges().is_empty() else "not checked")
		else:
			$Lab/Status.text = "Connecting automatically…"
			$Apply.disabled = true
			_auto_check(controller.revision)
	elif enabled:
		$Hint.text = "Behavior only. No external devices needed."
	else:
		$Hint.text = "Play without logs, video or device connections."

func equipment() -> Dictionary:
	return controller.equipment()

func apply_settings() -> bool:
	# Programmatic external port changes do not emit LineEdit.text_changed.
	if external():
		_configure()
	var error := controller.validation_error()
	if error:
		show_page(0)
		if external():
			request_access()
		$Hint.text = error
		return false
	if not equipment().is_empty() and not external() and (not verified or not controller.managed.running()):
		show_page(0)
		await check_devices(false)
		if not verified:
			return false
	var enabled: bool = $Logging.button_pressed
	var catalog := {}
	if enabled and not defaults.is_empty():
		catalog = $Markers.read_config()
		if catalog.is_empty() or catalog.game_name != game_name:
			show_page(1)
			if not catalog.is_empty():
				$Markers/Result.text = "Catalog belongs to another game."
			return false
	var selected := controller.settings($Participant.text, $Blocks.button_pressed, catalog)
	if selected.has("error"):
		show_page(0)
		$Hint.text = selected.error
		return false
	applied = selected
	return true

func open_log() -> void:
	var manifest := replay_path.trim_suffix("_raw_events.jsonl") + "_session_manifest.json"
	var path := Summary.write(manifest)
	if path == "" or OS.shell_open(path) != OK:
		$Location.text = "Could not open the log. Check the output folder."

func refresh_recordings(folder: String, selected := "", message := "") -> void:
	output_folder = ProjectSettings.globalize_path(folder)
	$History.clear()
	$Tools/Video.hide()
	var index := 0
	for item in Summary.sessions(output_folder, game_name):
		var i: int = $History.item_count
		$History.add_item(item.label)
		$History.set_item_metadata(i, item)
		if item.path == selected:
			index = i
	$History.disabled = $History.item_count == 0
	$Tools/Replay.disabled = $History.disabled
	$Tools/Folder.disabled = $History.disabled
	$Tools/Log.disabled = $History.disabled
	if $History.disabled:
		replay_path = ""
		$History.add_item("No recordings yet")
		$Location.text = message
	else:
		$History.select(index)
		select_recording(index)
		if message != "":
			$Location.text = message + ("   ·   " + $Location.text if replay_path == selected else "")

func select_recording(index: int) -> void:
	var item: Dictionary = $History.get_item_metadata(index)
	replay_path = item.path
	video_folder = item.video_folder
	$Tools/Video.visible = not video_folder.is_empty() and DirAccess.dir_exists_absolute(video_folder)
	$Location.text = item.summary
	$History.tooltip_text = replay_path.get_base_dir()
