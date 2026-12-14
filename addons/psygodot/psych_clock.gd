class_name PsychClock
extends RefCounted

var session_start_usec := 0

var last_usec := 0

func start_session() -> void:
	session_start_usec = Time.get_ticks_usec()
	last_usec = session_start_usec

func event_time_fields(timestamp_usec: int = -1) -> Dictionary:
	var current := Time.get_ticks_usec()
	if timestamp_usec == -1:
		timestamp_usec = current
	if timestamp_usec < last_usec or timestamp_usec > current:
		return {}
	last_usec = timestamp_usec
	return {
		"timestamp_usec": timestamp_usec,
		"session_elapsed_usec": timestamp_usec - session_start_usec
	}
