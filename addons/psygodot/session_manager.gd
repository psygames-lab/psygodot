class_name SessionManager
extends RefCounted

const DEFAULT_OUTPUT_DIR := "user://psygodot"
const SCHEMA_VERSION := "0.2.0"
const INCOMPLETE_REASONS := ["shutdown", "interrupted", "open_failed", "aborted", "cancelled", "marker_config_write_failed"]
var context: Dictionary = {}

static func file_part(value: String, limit: int) -> String:
	var unsafe := RegEx.create_from_string("[^\\p{L}\\p{N}_-]+")
	var part := unsafe.sub(value.strip_edges(), "-", true).left(limit).strip_edges()
	return part if not part.replace("-", "").replace("_", "").is_empty() else "anonymous"

func start_session(config: Dictionary, time_origin_usec: int) -> Dictionary:
	var game_name := String(config.get("game_name", "godot_game"))
	var wall_time := Time.get_datetime_string_from_system(true)
	var offset := int(Time.get_time_zone_from_system().bias)
	var local := Time.get_unix_time_from_datetime_string(wall_time) + offset * 60
	var stamp := Time.get_datetime_string_from_unix_time(local).replace("-", "").replace(":", "").replace("T", "-")
	var subject := str(config.get("participant_label", "anonymous")).strip_edges()
	var file_stem := "gd_sub-%s_%s_%s_%s" % [file_part(subject, 20), file_part(game_name, 18), stamp, Crypto.new().generate_random_bytes(5).hex_encode()]
	var output_dir := String(config.get("output_dir", DEFAULT_OUTPUT_DIR))
	output_dir = output_dir.path_join(file_stem)
	context = {
		"schema_version": SCHEMA_VERSION,
		"session_id": file_stem,
		"game_name": game_name,
		"study_id": config.get("study_id", game_name),
		"participant_label": subject if subject else "anonymous",
		"build_version": config.get("build_version", "dev"),
		"platform": OS.get_name(),
		"time_origin_usec": time_origin_usec,
		"wall_time_iso": wall_time + "Z",
		"metadata": config.get("metadata", {}).duplicate(true),
		"output_dir": output_dir,
		"file_stem": file_stem,
		"raw_events_path": output_dir.path_join(file_stem + "_raw_events.jsonl"),
		"manifest_path": output_dir.path_join(file_stem + "_session_manifest.json")
	}
	context.metadata.local_offset_minutes = offset
	return context
