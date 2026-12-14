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
	label.text = "启动 PsyBridge，输入本次配对码。选择 OBS 时请先设置窗口与应用音频来源。"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	token.placeholder_text = "PsyBridge 配对码"
	token.secret = true
	token.text = OS.get_environment("PSY_TOKEN")
	for name in ["mock", "loop", "lsl", "serial"]:
		driver.add_item(name)
	record.text = "同步录制 OBS"
	button.text = "发送 2 个锚点和 5 个独立检查脉冲"
	folder.text = "打开本局数据目录"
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
	label.text = "请在 15 秒内订阅 PsyGames 流…" if driver.get_item_text(driver.selected) == "lsl" else "正在配对…"
	var options := {"token": token.text.strip_edges(), "pulses": true, "record": record.button_pressed,
		"driver": driver.get_item_text(driver.selected)}
	var context := await runtime.start_lab({"game_name": "calibration",
		"metadata": {"purpose": "timing_calibration", "validation_pulses": 5}}, options)
	if not context.is_empty():
		for i in 5:
			await get_tree().create_timer(1.4 + (i % 3) * 0.27).timeout
			if not runtime.session_active:
				break
			label.text = "检查点 %d / 5" % (i + 1)
			await runtime.sync_pulse("check_%d" % (i + 1))
		await runtime.end_session()
	var ok := not context.is_empty() and runtime.capture_error.is_empty()
	folder.disabled = context.is_empty()
	if ok:
		label.text = "已完成 7 次同步脉冲。请核对 Bridge 记录及采集端数据。\n" + ProjectSettings.globalize_path(context.output_dir)
	else:
		var help := {"pairing_failed": "请重新输入配对码。", "disconnected": "请检查本机 PsyBridge 是否已启动。",
			"obs_paused": "检测到 OBS 暂停，请保留本局文件并重新采集。", "obs_lost": "请检查 OBS 的录制和连接状态。",
			"lsl_no_consumer": "请在 15 秒内用采集端订阅 PsyGames 流。", "output_open_failed": "请检查数据目录是否可写。",
			"unsupported_capability": "请核对服务端驱动和 --obs 设置。", "obs_busy": "OBS 已在录制，未接管。"}
		label.text = "未完成：" + runtime.capture_error + " " + help.get(runtime.capture_error, "")
	set_running(false)
	if "--calibrate" in OS.get_cmdline_user_args():
		get_tree().quit(0 if ok else 1)
