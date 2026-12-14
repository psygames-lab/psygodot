extends VBoxContainer
## Optional standalone transport. It owns clock advancement while attached.
var replay
var slider := HSlider.new()
var toggle := Button.new()

func _init(source) -> void:
	replay = source
	add_child(slider)
	slider.step = 1
	slider.value_changed.connect(func(v): replay.pause(); replay.seek(v))
	var bar := HBoxContainer.new()
	add_child(bar)
	for direction in [-1, 0, 1]:
		var button := toggle if direction == 0 else Button.new()
		button.text = ["Previous", "Play", "Next"][direction + 1]
		bar.add_child(button)
		if direction:
			button.pressed.connect(replay.step.bind(direction))
		else:
			button.pressed.connect(func():
				if replay.playing:
					replay.pause()
				else:
					replay.play())
	var rates := OptionButton.new()
	bar.add_child(rates)
	for rate in [0.25, 0.5, 1, 2]:
		rates.add_item(str(rate) + "x")
	rates.select(2)
	rates.item_selected.connect(func(i): replay.speed = [0.25, 0.5, 1, 2][i])

func _process(delta: float) -> void:
	if not replay.times.is_empty():
		replay.advance(delta)
		slider.max_value = replay.times[-1]
		slider.set_value_no_signal(replay.position_usec)
		toggle.text = "Pause" if replay.playing else "Play"
