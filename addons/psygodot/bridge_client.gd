extends RefCounted
## One WebSocket per lab session. Poll on the game thread. Never wait inside an event hook.

const CLOCK := "godot_ticks"
var socket := WebSocketPeer.new()
var sid: String
var driver: String
var phase := "connecting"
var error := ""
var report: Dictionary
var counts := {"sent": 0, "rejected": 0, "suppressed": 0, "unknown": 0, "failed": 0}
var _logger
var _sequence := 0
var _pending := {}
var _next_ping := 0
var _ping_sent := 0

static func hello(settings: Dictionary) -> Dictionary:
	var body := {"token": settings.get("token", OS.get_environment("PSY_TOKEN")),
		"clock_id": CLOCK, "sdk": "psygodot", "sdk_version": "0.1.0", "driver": settings.get("driver", "mock")}
	if settings.get("record", false) and OS.get_name() == "Windows" and DisplayServer.get_name() != "headless":
		body.window = DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
	if settings.has("desktop_output"):
		body.output = settings.desktop_output
		body.game = settings.game
	return body

func connect_lab(tree: SceneTree, context: Dictionary, config: Dictionary, logger) -> void:
	sid = context.session_id
	driver = config.get("driver", "mock")
	_logger = logger
	var url := "ws://127.0.0.1:%d/v1" % int(config.get("port", 18761))
	if socket.connect_to_url(url) != OK:
		fail("connect_failed")
		return
	await _wait(tree, "connected", 3500)
	if error:
		return
	_send("hello", hello(config))
	await _wait(tree, "paired", 3500)
	if error:
		return
	_send("session.open", {"driver": driver, "record": config.get("record", false), "catalog": context.metadata.get("event_catalog")})
	await _wait(tree, "active", 40000 if driver == "lsl" else 22000)
	if not error:
		ping()

func _wait(tree: SceneTree, target: String, timeout_ms := 30000) -> void:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not error and phase != target:
		poll()
		if error or phase == target:
			return
		if Time.get_ticks_msec() >= deadline:
			fail("connect_failed" if target == "connected" else "timeout")
			return
		await tree.process_frame

func _send(kind: String, body: Dictionary) -> Dictionary:
	_sequence += 1
	var packet := {"v": "0.1", "type": kind, "session_id": sid, "request_id": "r%d" % _sequence, "body": body}
	if socket.send_text(JSON.stringify(packet)) != OK:
		fail("send_failed")
	return packet

func marker(row: Dictionary, code: int) -> void:
	if driver == "none":
		return
	if row.is_empty() or phase != "active":
		counts.suppressed += 1
		return
	var body := {"event_id": row.event_id, "event_tag": row.event_tag, "code": code, "clock_id": CLOCK,
		"source_usec": row.timestamp_usec, "requested_usec": Time.get_ticks_usec()}
	if _pending.size() >= 256:
		counts.rejected += 1
		_logger.audit("marker_requests", {"type": "local.rejected", "body": body, "reason": "queue_full"})
		return
	var packet := _send("marker.request", body)
	_logger.audit("marker_requests", packet)
	_pending[packet.request_id] = true
	counts.sent += 1

func ping() -> void:
	_ping_sent = Time.get_ticks_usec()
	_next_ping = _ping_sent + 5000000
	_send("clock.ping", {"t0_usec": _ping_sent})

func poll() -> void:
	if error or phase == "closed":
		return
	socket.poll()
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN and phase == "connecting":
		phase = "connected"
	while socket.get_available_packet_count() > 0:
		var packet: Dictionary = JSON.parse_string(socket.get_packet().get_string_from_utf8())
		var body: Dictionary = packet.body
		match packet.type:
			"hello.ok":
				phase = "paired"
			"session.ready":
				phase = "active"
				_next_ping = Time.get_ticks_usec() + 5000000
			"error":
				fail(body.reason)
			"clock.pong":
				body.t3_usec = Time.get_ticks_usec()
				body.source_clock = CLOCK
				body.session_id = sid
				_logger.audit("clock_pairs", body)
				_ping_sent = 0
			"marker.result", "marker.rejected", "marker.accepted":
				_logger.audit("marker_requests", packet)
				if packet.type != "marker.accepted":
					_pending.erase(packet.request_id)
				if packet.type == "marker.rejected":
					counts.rejected += 1
				elif body.get("status") in ["failed", "cancelled"]:
					counts.failed += 1
			"session.closed":
				report = body
				phase = "closed"
				socket.close()
				if body.status != "closed":
					fail(body.get("reason", "interrupted"))
				return
	if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		var reason := socket.get_close_reason()
		fail(reason if reason else "disconnected")
	elif phase == "active" and Time.get_ticks_usec() >= _next_ping:
		if _ping_sent:
			fail("ping_timeout")
		else:
			ping()

func fail(reason: String) -> void:
	if not error:
		error = reason
		socket.close()

func finish(tree: SceneTree) -> void:
	if not error and phase == "active":
		phase = "closing"
		ping()
		_send("session.close", {"counts": counts})
		await _wait(tree, "closed")

func complete() -> bool:
	return _pending.is_empty() and counts.failed == 0 and counts.rejected == 0 and counts.suppressed == 0

func summary() -> Dictionary:
	counts.unknown = _pending.size()
	return {"driver": driver, "status": "interrupted" if error else phase, "reason": error,
		"counts": counts, "pending": _pending.keys()}
