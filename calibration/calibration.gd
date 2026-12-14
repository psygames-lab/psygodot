extends VBoxContainer

var runtime := preload("res://addons/psygodot/psych_runtime.gd").new()
var label := Label.new()
var token := LineEdit.new()
var driver := OptionButton.new()
var record := CheckBox.new()
var button := Button.new()
var folder := Button.new()

func _ready() -> void:
	get_window().title = "PsyGodot Calibration"
	label.text = "Start PsyBridge and enter its pairing code. For OBS, set up window capture and application audio first."
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	token.placeholder_text = "PsyBridge pairing code"
	token.secret = true
	token.text = OS.get_environment("PSY_TOKEN")
	for name in ["mock", "loop", "lsl", "serial"]:
		driver.add_item(name)
	record.text = "Record with OBS"
	button.text = "Send 2 anchors and 5 check pulses"
	folder.text = "Open session folder"
	folder.disabled = true
	folder.pressed.connect(func(): OS.shell_open(ProjectSettings.globalize_path(runtime.get_output_dir())))
	for node in [runtime, label, token, driver, record, button, folder]:
		add_child(node)
	button.pressed.connect(run)
	if "--calibrate" in OS.get_cmdline_user_args():
		run.call_deferred()

func set_running(running: bool) -> void:
	button.disabled = running
	driver.disabled = running
	record.disabled = running
	token.editable = not running

func run() -> void:
	set_running(true)
	folder.disabled = true
	label.text = "Connect an LSL receiver to PsyGames within 15 seconds…" if driver.get_item_text(driver.selected) == "lsl" else "Pairing…"
	var options := {"token": token.text.strip_edges(), "pulses": true, "record": record.button_pressed,
		"driver": driver.get_item_text(driver.selected)}
	var context := await runtime.start_lab({"game_name": "calibration",
		"metadata": {"purpose": "timing_calibration", "validation_pulses": 5}}, options)
	if not context.is_empty():
		for i in 5:
			await get_tree().create_timer(1.4 + (i % 3) * 0.27).timeout
			if not runtime.session_active:
				break
			label.text = "Check pulse %d of 5" % (i + 1)
			await runtime.sync_pulse("check_%d" % (i + 1))
		await runtime.end_session()
	var ok := not context.is_empty() and runtime.capture_error.is_empty()
	folder.disabled = context.is_empty()
	if ok:
		label.text = "Sent all 7 pulses. Compare the Bridge log with your acquisition data.\n" + ProjectSettings.globalize_path(context.output_dir)
	else:
		var help := {"pairing_failed": "Re-enter the pairing code.", "disconnected": "Check that PsyBridge is running locally.",
			"obs_paused": "OBS paused. Save these files and start a new session.", "obs_lost": "Check the OBS recording and WebSocket connection.",
			"lsl_no_consumer": "Connect an LSL receiver to the PsyGames stream within 15 seconds.", "output_open_failed": "Check write access to the output folder.",
			"unsupported_capability": "Check the Bridge driver and the --obs option.", "obs_busy": "OBS is already recording. Bridge left that recording alone."}
		label.text = "Incomplete · " + runtime.capture_error + " " + help.get(runtime.capture_error, "")
	set_running(false)
	if "--calibrate" in OS.get_cmdline_user_args():
		get_tree().quit(0 if ok else 1)
