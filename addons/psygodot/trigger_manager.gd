class_name TriggerManager
extends RefCounted

# Generated event selectors and study codes only; no HED or device I/O.
var _buckets: Dictionary = {}

func _same(a: Variant, b: Variant) -> bool:
	if typeof(a) in [TYPE_FLOAT, TYPE_INT] and typeof(b) in [TYPE_FLOAT, TYPE_INT]:
		return float(a) == float(b)
	return typeof(a) == typeof(b) and a == b

func configure(config: Dictionary, pulses := false) -> String:
	_buckets.clear()
	if config.is_empty():
		return ""
	for field in ["catalog_id", "catalog_version", "game_name"]:
		if not config.get(field) is String or config[field].is_empty():
			return "invalid_catalog"
	if not config.get("rules") is Array:
		return "invalid_rules"
	var previous := []
	for rule in config.rules:
		if not rule is Dictionary or not rule.get("id") is String or rule.id.is_empty() or not rule.get("match") is Dictionary:
			return "invalid_rule"
		var code: Variant = rule.get("code")
		if typeof(code) not in [TYPE_FLOAT, TYPE_INT] or code != int(code) or code < 1 or code > 255:
			return "invalid_code"
		if pulses and int(code) in [241, 242, 243]:
			return "reserved_code"
		var selector: Dictionary = rule["match"]
		for key in ["event_type", "event_tag"]:
			if not selector.get(key) is String or selector[key].is_empty():
				return "invalid_selector"
		for prior in previous:
			var overlaps := true
			for key in selector:
				if prior.has(key) and not _same(selector[key], prior[key]):
					overlaps = false
					break
			if overlaps:
				return "ambiguous_rules"
		previous.append(selector)
		var event_type: String = selector["event_type"]
		var event_tag: String = selector["event_tag"]
		var conditions: Array = []
		for path in selector:
			if path != "event_type" and path != "event_tag":
				if not path.begins_with("payload.") or "" in path.split(".") or typeof(selector[path]) not in [TYPE_BOOL, TYPE_STRING, TYPE_INT, TYPE_FLOAT]:
					return "invalid_selector"
				conditions.append({"path": String(path).split("."), "value": selector[path]})
		if not _buckets.has(event_type):
			_buckets[event_type] = {}
		if not _buckets[event_type].has(event_tag):
			_buckets[event_type][event_tag] = []
		_buckets[event_type][event_tag].append({"id": rule["id"], "code": int(rule["code"]), "conditions": conditions})
	return ""

func marker_for(event: Dictionary) -> Dictionary:
	var matches: Array = _buckets.get(event["event_type"], {}).get(event["event_tag"], [])
	for rule in matches:
		if _matches(event, rule.conditions):
			return {"code": rule.code, "label": rule.id}
	return {}

func _matches(event: Dictionary, conditions: Array) -> bool:
	for condition in conditions:
		var value: Variant = event
		for key in condition["path"]:
			if not value is Dictionary or not value.has(key):
				return false
			value = value[key]
		if not _same(value, condition.value):
			return false
	return true
