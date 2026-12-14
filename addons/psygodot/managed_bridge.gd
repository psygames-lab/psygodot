extends RefCounted
## One private PsyBridge child. The launcher's pipe carries the port and temporary key.
var _child := {}
var port := 0
var token := ""

func running() -> bool:
	return not _child.is_empty() and OS.is_process_running(_child.pid)

func stop() -> void:
	if not _child.is_empty():
		if running():
			_child.stdio.store_line("stop")
			_child.stdio.flush()
		_child.stdio.close()
		_child.stderr.close()
		_child = {}
	port = 0
	token = ""

func start(tree: SceneTree, python: String, output: String, driver: String, video: bool, serial_port: String) -> String:
	stop()
	var args := PackedStringArray()
	var program := python
	var bundled := OS.has_feature("psybridge_bundle")
	if bundled:
		program = OS.get_executable_path().get_base_dir().path_join("PsyBridge/PsyBridge.exe")
		if not FileAccess.file_exists(program):
			return "PsyBridge is missing. Extract the full game package."
	else:
		args.append_array(["-I", "-u", "-m", "psybridge"])
	args.append_array(["--managed", "--output", output, "--driver", "mock" if driver == "none" else driver])
	if video:
		args.append("--obs")
	if driver == "serial":
		if serial_port.is_empty():
			return "Select the serial port first."
		args.append_array(["--serial-port", serial_port])
	_child = OS.execute_with_pipe(program, args, false)
	if _child.is_empty():
		if bundled:
			return "Cannot launch the bundled PsyBridge."
		return "Python not found. Set PSYBRIDGE_PYTHON."
	var pipe = _child.stdio
	var line := ""
	var deadline := Time.get_ticks_msec() + 5000
	while _child.get("stdio") == pipe and running() and Time.get_ticks_msec() < deadline:
		line += pipe.get_buffer(512).get_string_from_utf8()
		if "\n" in line:
			var ready = JSON.parse_string(line.get_slice("\n", 0))
			if ready is Dictionary and ready.has_all(["port", "token"]):
				port = int(ready.port)
				token = ready.token
				return ""
			break
		await tree.process_frame
	if _child.get("stdio") == pipe:
		stop()
	return "Check the bundled PsyBridge files." if bundled else "Could not start PsyBridge. Check the Python installation."
