extends VBoxContainer

const Study = preload("res://addons/psygodot/study_tools.gd")
var defaults := {}
var fields := {}

func initialize(catalog: Dictionary) -> void:
	defaults = catalog
	for rule in defaults.get("rules", []):
		var title := Label.new()
		title.text = str(rule.id).capitalize()
		title.add_theme_font_size_override("font_size", 15)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		$Grid.add_child(title)
		var field := LineEdit.new()
		field.max_length = 3
		field.alignment = HORIZONTAL_ALIGNMENT_CENTER
		field.custom_minimum_size = Vector2(58, 32)
		field.tooltip_text = rule.id
		$Grid.add_child(field)
		fields[rule.id] = field
		field.text_changed.connect(func(_text): $Result.text = "")
	$Heading/Reset.pressed.connect(reset)
	reset()

func reset() -> void:
	for rule in defaults.get("rules", []):
		fields[rule.id].text = str(int(rule.code))
	$Result.text = ""

func read_config() -> Dictionary:
	var overrides := {}
	for id in fields:
		var text: String = fields[id].text.strip_edges()
		overrides[id] = text.to_int() if text.is_valid_int() else 0
	var result := Study.resolve_catalog(defaults, overrides)
	if result.has("error"):
		$Result.text = result.error
		if result.has("field"):
			fields[result.field].grab_focus.call_deferred()
			fields[result.field].select_all.call_deferred()
		return {}
	return result.config
