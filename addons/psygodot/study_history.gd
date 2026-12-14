extends RefCounted

static func local_start(info: Dictionary) -> String:
	var utc := Time.get_unix_time_from_datetime_string(info.wall_time_iso)
	var bias := int(info.metadata.get("local_offset_minutes", Time.get_time_zone_from_system().bias))
	return Time.get_datetime_string_from_unix_time(utc + bias * 60, true)

static func video_status(info: Dictionary, root: String) -> String:
	if not info.metadata.get("equipment", {}).get("record", false):
		return "Video off"
	var dir := root.path_join("bridge").path_join(info.session_id)
	var report := dir.path_join("bridge.json")
	if not FileAccess.file_exists(report):
		return "Check the PsyBridge video folder"
	var data = JSON.parse_string(FileAccess.get_file_as_string(report))
	if data is Dictionary and data.get("session_id") == info.session_id:
		var obs: Dictionary = data.get("obs", {})
		if obs.get("status") == "archived" and obs.has("video"):
			var video := dir.path_join(str(obs.video).get_file())
			if FileAccess.file_exists(video) and FileAccess.get_size(video) > 0:
				return "Video saved · " + video.get_file()
	return "Video not confirmed"

# Preserve the SDK and Bridge IDs. The human-readable log sits beside the session directory.
static func write(manifest: String) -> String:
	if not FileAccess.file_exists(manifest):
		return ""
	var info = JSON.parse_string(FileAccess.get_file_as_string(manifest))
	if not info is Dictionary or not info.has_all(["session_id", "recording", "metadata", "wall_time_iso"]):
		return ""
	manifest = manifest.replace("\\", "/")
	var root := manifest.get_base_dir().get_base_dir()
	var name := str(info.get("participant_label", "anonymous")).validate_filename().left(32)
	var stamp := local_start(info).replace(" ", "_").replace(":", "-")
	var sid := str(info.session_id)
	var title := str(info.game_name).capitalize().validate_filename()
	var path := root.path_join("%s_%s_%s_%s.log" % [title, stamp, name, sid.sha256_text().left(6)])
	if FileAccess.file_exists(path):
		return path
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	var stats: Dictionary = info.recording
	file.store_line(title + "    " + local_start(info) + "    " + name)
	file.store_line("Session   " + sid)
	file.store_line("Log       %s    %d records" % [stats.get("status", "unknown"), stats.get("written_events", 0)])
	file.store_line("Dropped   %d events, %d samples" % [stats.get("dropped_events", 0), stats.get("dropped_samples", 0)])
	file.store_line("Markers   " + str(info.metadata.get("equipment", {}).get("driver", "none")))
	file.store_line("Media     " + video_status(info, root))
	if info.metadata.get("equipment", {}).get("record", false):
		file.store_line("Bridge    " + root.path_join("bridge").path_join(sid))
	file.store_line("Events    " + manifest.trim_suffix("_session_manifest.json") + "_raw_events.jsonl")
	file.store_line("Manifest  " + manifest)
	file.close()
	return path

static func sessions(output_folder: String, game_name: String) -> Array:
	var items := []
	if DirAccess.dir_exists_absolute(output_folder):
		var ids := DirAccess.get_directories_at(output_folder)
		ids.reverse()
		for id in ids:
			var stem := output_folder.path_join(id).path_join(id)
			var manifest := stem + "_session_manifest.json"
			var raw := stem + "_raw_events.jsonl"
			if not FileAccess.file_exists(manifest) or not FileAccess.file_exists(raw):
				continue
			var info = JSON.parse_string(FileAccess.get_file_as_string(manifest))
			if not info is Dictionary or not info.has_all(["metadata", "wall_time_iso"]) or info.get("game_name") != game_name or info.get("session_id") != id:
				continue
			var local_time := local_start(info)
			var label := "%s   ·   %s" % [info.get("participant_label", "anonymous"), local_time]
			var device: Dictionary = info.get("metadata", {}).get("equipment", {})
			var mode := "Log"
			if device.get("driver", "none") != "none":
				mode += " + " + str(device.driver).to_upper()
			var bridge_dir := ""
			if device.get("record", false):
				mode += " + OBS"
				bridge_dir = output_folder.path_join("bridge").path_join(id)
			var recording: Dictionary = info.get("recording", {})
			var complete: bool = recording.get("complete", false) and info.get("transport", {}).get("status", "closed") == "closed"
			var summary := "%d records   ·   %s" % [recording.get("written_events", 0), video_status(info, output_folder)]
			if not complete:
				summary = "Incomplete   ·   " + summary
			items.append({"label": label + "   ·   " + mode, "path": raw, "summary": summary, "video_folder": bridge_dir})
	return items
