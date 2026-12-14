extends Control
## Attach to a Replay or pass a live device dictionary to display().
const ON := Color("#62f1c4")
const INK := Color("#101827")
const SHELL := Color("#233149")
const CAP := Color("#3a4c69")
const EDGE := Color("#526782")
const LIGHT := Color("#e5eefc")

# Compact keyboard. Each cell is key[:width] in key units. An underscore leaves a gap.
const ROWS := [
	"Escape _ F1 F2 F3 F4 _ F5 F6 F7 F8 _ F9 F10 F11 F12",
	"Backquote 1 2 3 4 5 6 7 8 9 0 Minus Equal Backspace:3",
	"Tab:1.5 Q W E R T Y U I O P BracketLeft BracketRight Backslash:2.5",
	"CapsLock:1.75 A S D F G H J K L Semicolon Quote Enter:3.25",
	"ShiftLeft:2.25 Z X C V B N M Comma Period Slash ShiftRight:1.5 _:0.25 ArrowUp",
	"ControlLeft:1.25 MetaLeft:1.25 AltLeft:1.25 Space:5 AltRight MetaRight ContextMenu ControlRight _:0.25 ArrowLeft ArrowDown ArrowRight"
]
const LEGEND := {
	"Escape": "Esc", "Backquote": "`", "Minus": "−", "Equal": "=",
	"BracketLeft": "[", "BracketRight": "]", "Backslash": "\\", "CapsLock": "Caps", "Semicolon": ";",
	"Quote": "'", "ShiftLeft": "Shift", "ShiftRight": "Shift", "Comma": ",", "Period": ".", "Slash": "/",
	"ControlLeft": "Ctrl", "ControlRight": "Ctrl", "MetaLeft": "◆", "MetaRight": "◆", "AltLeft": "Alt",
	"AltRight": "Alt", "ContextMenu": "≡", "ArrowLeft": "←", "ArrowDown": "↓", "ArrowRight": "→",
	"ArrowUp": "↑"
}
const ALIAS := {
	"Left": "ArrowLeft", "Right": "ArrowRight", "Down": "ArrowDown", "Up": "ArrowUp",
	"Shift": "ShiftLeft", "Ctrl": "ControlLeft", "Alt": "AltLeft", "Meta": "MetaLeft",
	"Windows": "MetaLeft", "Command": "MetaLeft", "Menu": "ContextMenu", "QuoteLeft": "Backquote",
	"Apostrophe": "Quote", "BackSlash": "Backslash", "Backtab": "Tab"
}

var inputs: Dictionary
var source
var _devices := []
var _keys := []
var _styles := {}

func _init() -> void:
	for i in ROWS.size():
		var unit := 0.0
		for cell: String in ROWS[i].split(" "):
			var fields := cell.split(":")
			var code := fields[0]
			var w := float(fields[1]) if fields.size() > 1 else 1.0
			var x := roundi(9 + unit * 34)
			unit += w
			if code == "_":
				continue
			var rect := Rect2(x, 29 + i * 23 + (5 if i else 0), roundi(9 + unit * 34) - x - 3, 21)
			var label: String = LEGEND.get(code, code)
			var font_size := 15 if code.begins_with("Arrow") else (11 if label.length() > 1 else 13)
			_keys.append([code, rect, label, font_size])

func bind(replay) -> void:
	if source != null:
		source.changed.disconnect(_refresh)
	source = replay
	source.changed.connect(_refresh)
	_refresh()

func _refresh() -> void:
	display(source.controls, source.devices)

func display(values: Dictionary, devices := []) -> void:
	inputs = values
	var keyboards := []
	var others := []
	for device: String in (devices if devices else inputs.keys()):
		if device.begins_with("keyboard"):
			keyboards.append(device)
		else:
			others.append(device)
	_devices = keyboards + others
	custom_minimum_size = Vector2(560, 182 * maxi(1, keyboards.size() + ceili(others.size() / 2.0)))
	queue_redraw()

func _box(rect: Rect2, color: Color, radius := 3) -> void:
	var key := Vector2i(color.to_rgba32(), radius)
	if not _styles.has(key):
		var style := StyleBoxFlat.new()
		style.bg_color = color
		style.set_corner_radius_all(radius)
		style.anti_aliasing_size = 0.5
		_styles[key] = style
	draw_style_box(_styles[key], rect)

func _text(center: Vector2, title: String, color := LIGHT, font_size := 12) -> void:
	var font := ThemeDB.fallback_font
	var baseline := (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
	draw_string(font, center + Vector2(-100, roundf(baseline)), title, HORIZONTAL_ALIGNMENT_CENTER, 200, font_size, color)

func _draw() -> void:
	if _devices.is_empty():
		_text(Vector2(280, 91), "No input recorded")
	var n := 0
	var top := 0
	for i in _devices.size():
		var device: String = _devices[i]
		var v: Dictionary = inputs.get(device, {})
		var title := device.replace("pointer", "mouse").replace(":", "  ").to_upper()
		if v.has_all(["x", "y"]):
			title += "    (%d, %d)" % [v.x, v.y]
		if device.begins_with("keyboard"):
			draw_set_transform(Vector2(0, top))
			_text(Vector2(280, 11), title, ON, 11)
			_keyboard(v)
			top += 182
		else:
			var x := 157 if n == 0 and i == _devices.size() - 1 else 17 + (n % 2) * 280
			draw_set_transform(Vector2(x, top + 23))
			_text(Vector2(123, -12), title, ON, 11)
			if device.begins_with("gamepad"):
				_pad(v)
			elif device.begins_with("pointer") or device.begins_with("mouse"):
				_mouse(v)
			n += 1
			if n % 2 == 0:
				top += 182

func _keyboard(v: Dictionary) -> void:
	_box(Rect2(0, 22, 560, 157), EDGE, 9)
	_box(Rect2(1, 23, 558, 155), SHELL, 8)
	var held := {}
	for key: String in v:
		if v[key]:
			held[ALIAS.get(key, key.trim_prefix("Key").trim_prefix("Digit"))] = true
	for k in _keys:
		var rect: Rect2 = k[1]
		var down := held.has(k[0])
		_box(Rect2(rect.position + Vector2.DOWN, rect.size), INK)
		_box(Rect2(rect.position, rect.size - Vector2.DOWN), ON if down else CAP)
		_text(rect.get_center(), k[2], INK if down else LIGHT, k[3])

func _mouse(v: Dictionary) -> void:
	_box(Rect2(82, 6, 82, 142), EDGE, 41)
	_box(Rect2(84, 8, 78, 138), SHELL, 39)
	for i in 2:
		var shape := PackedVector2Array()
		for j in 17:
			shape.append(Vector2(121 + 4 * i, 45) + Vector2.UP.rotated((2 * i - 1) * j * PI / 32) * 34)
		shape.append(Vector2(87 + 72 * i, 68))
		shape.append(Vector2(121 + 4 * i, 68))
		draw_colored_polygon(shape, ON if v.get("button%d" % (2 * i)) else CAP)
		_box(Rect2(77, 60 + i * 22, 6, 19), ON if v.get("button%d" % (4 - i)) else CAP)
	_box(Rect2(115, 23, 16, 37), INK, 8)
	_box(Rect2(118, 26, 10, 29), ON if v.get("button1") else EDGE, 5)
	for y in range(33, 48, 5):
		draw_rect(Rect2(120, y, 6, 1), INK)
	_box(Rect2(111, 119, 24, 3), EDGE)

func _pad(v: Dictionary) -> void:
	var outline := PackedVector2Array([
		Vector2(7, 136), Vector2(10, 106), Vector2(19, 66), Vector2(25, 50), Vector2(34, 40),
		Vector2(48, 34), Vector2(65, 33), Vector2(93, 38), Vector2(107, 42), Vector2(139, 42),
		Vector2(153, 38), Vector2(181, 33), Vector2(198, 34), Vector2(212, 40), Vector2(221, 50),
		Vector2(227, 66), Vector2(236, 106), Vector2(239, 136), Vector2(237, 144), Vector2(232, 150),
		Vector2(224, 153), Vector2(214, 151), Vector2(206, 144), Vector2(185, 116), Vector2(175, 109),
		Vector2(157, 114), Vector2(89, 114), Vector2(71, 109), Vector2(61, 116), Vector2(40, 144),
		Vector2(32, 151), Vector2(22, 153), Vector2(14, 150), Vector2(9, 144)])
	draw_colored_polygon(outline, SHELL)
	outline.append(outline[0])
	draw_polyline(outline, EDGE, 1, true)
	for i in 2:
		var x := 167 if i else 31
		var trigger: float = v.get("rt" if i else "lt", v.get("button%d" % (6 + i), 0))
		_box(Rect2(x + 5, 2, 38, 15), CAP, 6)
		if trigger > 0:
			_box(Rect2(x + 5, 2, 38 * trigger, 15), ON, 6)
		_text(Vector2(x + 24, 10), "RT" if i else "LT", INK if trigger else LIGHT, 10)
		var bumper = v.get("rb" if i else "lb", v.get("button%d" % (4 + i)))
		_box(Rect2(x, 19, 48, 13), ON if bumper else CAP, 5)
		_text(Vector2(x + 24, 26), "RB" if i else "LB", INK if bumper else LIGHT, 10)
		var side := "right" if i else "left"
		var axis := Vector2(v.get(side + "_x", v.get("axis%d" % (2 * i), 0)),
			v.get(side + "_y", v.get("axis%d" % (2 * i + 1), 0)))
		var down = v.get(side + "_stick", v.get("button%d" % (10 + i)))
		var at := Vector2(151 if i else 95, 96)
		draw_circle(at, 19, INK)
		at += axis.limit_length() * 8
		draw_circle(at, 11, ON if down or axis.length() > 0.05 else EDGE)
		if not down:
			draw_circle(at, 8, CAP)
		var menu = v.get("start" if i else "back", v.get("button%d" % (8 + i)))
		_box(Rect2(137 if i else 96, 53, 13, 7), ON if menu else EDGE)
	draw_circle(Vector2(123, 57), 8, ON if v.get("guide", v.get("button16")) else EDGE)
	_box(Rect2(51, 66, 14, 14), CAP)
	for i in 4:
		var direction = v.get(["dpad_up", "dpad_down", "dpad_left", "dpad_right"][i], v.get("button%d" % (12 + i)))
		_box(Rect2([51, 51, 36, 66][i], [51, 81, 66, 66][i], 14, 14), ON if direction else CAP)
		var at := Vector2([188, 210, 166, 188][i], [95, 73, 73, 51][i])
		var face = v.get(["south", "east", "west", "north"][i], v.get("button%d" % i))
		draw_circle(at, 11, ON if face else CAP)
		_text(at, "ABXY"[i], INK if face else LIGHT)
