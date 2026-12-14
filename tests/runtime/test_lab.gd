extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var runtime = preload("res://addons/psygodot/psych_runtime.gd").new()
	root.add_child(runtime)
	var args = OS.get_cmdline_user_args()
	var rules = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var config = {"game_name": rules.game_name, "marker_config": rules, "output_dir": args[1]}
	var context = await runtime.start_lab(config, {"port": int(args[2]), "driver": args[3], "pulses": true})
	if context.is_empty():
		print("open failed: ", runtime.capture_error)
		runtime.shutdown()
		quit(1)
		return
	runtime.begin_block()
	runtime.start_episode("round", {})
	runtime.start_probe("target", {})
	runtime.log_event_with_marker("gameplay", "response", {"hit": true})
	runtime.log_event_with_marker("gameplay", "response", {"hit": false})
	runtime.log_event_with_marker("gameplay", "response", {"hit": true})
	runtime.end_probe("P_00001", {})
	runtime.end_episode("E_00001", {})
	runtime.end_block(true)
	runtime.begin_block()
	await runtime.sync_pulse()
	# A delayed gameplay callback must not send another code after the closing anchor.
	create_timer(0.05).timeout.connect(func():
		assert(runtime.log_event_with_marker("gameplay", "response", {"hit": true}).is_empty())
	)
	await runtime.end_session()
	runtime.shutdown()
	print("SESSION ", context.session_id, " ", runtime.capture_error)
	quit(0 if runtime.capture_error.is_empty() and runtime.get_statistics().complete else 1)
