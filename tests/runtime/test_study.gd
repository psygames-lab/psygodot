extends SceneTree
## Optional arguments: PsySpec example, output root and running Mock port.
const Study = preload("res://addons/psygodot/study_tools.gd")
const Run = preload("res://addons/psygodot/study_session.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, why: String) -> void:
	if not value:
		failures += 1
		push_error(why)

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[0] if args.size() else ProjectSettings.globalize_path("res://../psyspec/examples/study_tools.json")
	var spec := {}
	if FileAccess.file_exists(path):
		spec = JSON.parse_string(FileAccess.get_file_as_string(path))
		check(spec.common_rules == JSON.parse_string(JSON.stringify(Study.common_rules())), "shared rules")
	var defaults := {"game_name": "target", "catalog_id": "target.study", "catalog_version": "1.0.0", "rules": Study.common_rules()}
	for code in spec.get("invalid_round_codes", [0, 11, 241, 242, 243, 256, 1.5]):
		check(Study.resolve_catalog(defaults, {"round_start": code}).has("error"), "invalid code")
	defaults.rules.append({"id": "hit", "code": 17, "match": {"event_type": "gameplay", "event_tag": "response", "payload.hit": true}})
	var collision := defaults.duplicate(true)
	collision.rules[1].match = collision.rules[0].match
	check(Study.resolve_catalog(collision).get("error") == "ambiguous_rules", "overlap")
	check(Study.resolve_catalog(defaults, {"unknown": 1}).has("error"), "unknown ID")
	var remap := Study.resolve_catalog(defaults, {"round_start": 1})
	check(remap.config.rules[0].code == 1 and defaults.rules[0].code == 10, "copy on override")
	check(remap.config.catalog_version != defaults.catalog_version, "catalog version")
	var panel := preload("res://addons/psygodot/study_panel.tscn").instantiate()
	panel.defaults = defaults
	panel.game_name = "target"
	root.add_child(panel)
	check(await panel.apply_settings() and not panel.applied.enabled, "ordinary play")
	panel.get_node("Participant").text = "A"
	panel.subject_changed("A")
	check(await panel.apply_settings() and panel.applied.label == "BEHAVIOR ONLY", "offline")
	panel.subject_changed("")
	check(await panel.apply_settings() and not panel.applied.enabled, "clear")
	panel.queue_free()
	var study := Study.new()
	study.configure(true, "mock", false)
	check(study.settings("A", true).has("error"), "managed device needs readiness")
	study.configure(true, "none", false)
	var config := {"game_name": "target", "output_dir": ProjectSettings.globalize_path("user://study_tests")}
	for scenario in spec.get("scenarios", []):
		var runtime := Run.new()
		root.add_child(runtime)
		check(await runtime.start_study(config, study.settings("A", scenario.split, defaults)), "start behavior")
		await exercise(runtime)
		var tags := []
		for line in FileAccess.get_file_as_string(runtime.get_raw_events_path()).strip_edges().split("\n"):
			var row = JSON.parse_string(line)
			if row.event_type != "session":
				tags.append(row.event_tag)
		check(tags == scenario.tags, "PsySpec block order")
		runtime.queue_free()
	if args.size() == 3:
		config.output_dir = args[1]
		study.configure(true, "mock", false, "", {"port": int(args[2]), "token": OS.get_environment("PSY_TOKEN")})
		await study.check_devices(self, "target", args[1])
		check(study.verified, "Mock readiness")
		var runtime := Run.new()
		root.add_child(runtime)
		check(await runtime.start_study(config, study.settings("A", true, defaults)), "start Mock")
		await exercise(runtime)
		runtime.queue_free()
	study.stop()
	print("Study Tools failures: ", failures)
	quit(1 if failures else 0)

func exercise(runtime) -> void:
	for rule in Study.common_rules():
		runtime.observe(rule.id)
	await runtime.finish("completed")
	check(runtime.capture_error.is_empty(), "complete session")
	runtime.shutdown()
