extends RefCounted
## Operator checks use separate IDs. No participant label or gameplay logger is involved.
const BridgeClient = preload("res://addons/psygodot/bridge_client.gd")
var game_name := ""
var result := ""
var verified := false

func test_id() -> String:
	return "test_%s_%s_%s" % [game_name, OS.get_process_id(), Time.get_ticks_usec()]

# The authenticated check reads device status without opening a session.
func check(tree: SceneTree, settings: Dictionary) -> String:
	var socket := WebSocketPeer.new()
	if socket.connect_to_url("ws://127.0.0.1:%d/v1" % settings.port) != OK:
		return "Cannot reach PsyBridge."
	var sid := test_id()
	var deadline := Time.get_ticks_msec() + 3500
	var sent := false
	while Time.get_ticks_msec() < deadline:
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			break
		if not sent and socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
			var hello := {"v": "0.1", "type": "hello", "session_id": sid, "request_id": "check",
				"body": BridgeClient.hello(settings)}
			hello.body.check = {"driver": settings.driver, "record": settings.record}
			socket.send_text(JSON.stringify(hello))
			sent = true
			deadline = Time.get_ticks_msec() + (16000 if settings.record else 7500)
		if socket.get_available_packet_count():
			var reply = JSON.parse_string(socket.get_packet().get_string_from_utf8())
			socket.close()
			if not reply is Dictionary or reply.get("session_id") != sid or reply.get("type") != "hello.ok":
				return "Authorization failed. Check Advanced."
			var capabilities: Dictionary = reply.body
			if settings.driver != "none" and capabilities.driver != settings.driver:
				return "Driver mismatch · Bridge offers %s, Study requests %s." % [capabilities.driver, settings.driver]
			if settings.record and not capabilities.record:
				return "Bridge reached. Restart PsyBridge with --obs for video."
			var status: String = capabilities.get("check", "unknown")
			if status != "ready":
				return {
					"busy": "Another game is using PsyBridge.",
					"obs_dependency_missing": "PsyBridge needs video support. Install psybridge[obs].",
					"obs_unreachable": "Install OBS Studio from obsproject.com or start it. Enable WebSocket and click Recheck.",
					"obs_unavailable": "OBS unavailable. Check OBS WebSocket and password.",
					"obs_busy": "Finish active OBS outputs and exit Studio Mode.",
					"obs_audio": "Mute desktop and mic audio in OBS. Game audio is captured separately.",
					"window_missing": "Keep one visible game window open. Run outside the embedded editor.",
					"serial_missing": "Serial port not found.",
					"driver_unavailable": "Driver unavailable. Check PsyBridge device packages.",
				}.get(status, "Device check unavailable. Update PsyBridge.")
			verified = true
			var detail: String = {"none":"", "mock":"Mock · no hardware", "lsl":"LSL · receiver checked at Play",
				"serial":"Serial port found", "loop":"Serial loopback ready"}[settings.driver]
			if settings.record:
				detail += (" · " if detail else "") + "OBS ready"
				if settings.get("automatic", false) and DisplayServer.get_name() != "headless" and OS.get_name() == "Windows":
					detail += " · Game window found"
			return ("PsyBridge Desktop · " if settings.has("desktop_output") else "PsyBridge connected · ") + detail
		await tree.process_frame
	socket.close()
	return "Device check timed out." if sent else "PsyBridge unavailable. Check the local service."

func audit(_stream: String, packet: Dictionary) -> void:
	if packet.get("type") == "marker.result":
		result = packet.body.status

func send_test(tree: SceneTree, settings: Dictionary, code: int) -> String:
	var client := BridgeClient.new()
	var context := {"session_id": test_id(), "metadata": {}}
	settings.record = false
	await client.connect_lab(tree, context, settings, self)
	if client.error:
		return "Test failed · " + client.error
	client.marker({"event_id": "test", "event_tag": "test_marker", "timestamp_usec": Time.get_ticks_usec()}, code)
	await client.finish(tree)
	if client.error or not client.complete() or result.is_empty():
		return "Test unconfirmed · " + (client.error if client.error else "check the Bridge log")
	if result == "simulated":
		return "Mock · simulated code %d. No hardware output." % code
	if settings.driver == "loop" and result == "driver_returned":
		return "Serial loopback verified code %d." % code
	if result != "driver_returned":
		return "Test unconfirmed. Check the Bridge log."
	return "%s sent %d. Confirm receipt on the recorder." % [str(settings.driver).to_upper(), code]
