extends CanvasLayer
var bars := HBoxContainer.new()
var beep := AudioStreamPlayer.new()

func _ready() -> void:
	layer = 120
	add_child(bars)
	bars.add_theme_constant_override("separation", 0)
	bars.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	for color in [Color.MAGENTA, Color.LIME, Color.MAGENTA]:
		var bar := ColorRect.new()
		bar.color = color
		bar.custom_minimum_size = Vector2(36, 30)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bars.add_child(bar)
	bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bars.hide()
	var tone := AudioStreamWAV.new()
	tone.format = AudioStreamWAV.FORMAT_16_BITS
	tone.mix_rate = 48000
	var samples := PackedByteArray()
	samples.resize(4800 * 2)
	for i in 4800:
		samples.encode_s16(i * 2, roundi(4500 * sin(TAU * 1000 * i / 48000.0) * minf(1, mini(i, 4799-i) / 120.0)))
	tone.data = samples
	beep.stream = tone
	add_child(beep)

func present() -> void:
	bars.show()
	beep.play()
