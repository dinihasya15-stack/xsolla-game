extends CanvasLayer
## Settings gear (top right) with a master volume slider. Drives the Master audio bus.

var gear: Button
var panel: PanelContainer
var slider: HSlider
var value_label: Label
var mute_box: CheckBox
var god_box: CheckBox
var god_mode := false   # read by main.gd: no damage from enemies or shots


func _ready() -> void:
	layer = 10

	gear = Button.new()
	gear.text = "⚙"
	gear.focus_mode = Control.FOCUS_NONE
	gear.add_theme_font_size_override("font_size", 26)
	gear.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	gear.offset_left = -56
	gear.offset_right = -8
	gear.offset_top = 4
	gear.offset_bottom = 48
	gear.pressed.connect(func() -> void: panel.visible = not panel.visible)
	add_child(gear)

	panel = PanelContainer.new()
	panel.visible = false
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left = -300
	panel.offset_right = -8
	panel.offset_top = 56
	add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)

	var title := Label.new()
	title.text = "SETTINGS"
	box.add_child(title)

	var row := HBoxContainer.new()
	box.add_child(row)
	var lbl := Label.new()
	lbl.text = "Volume"
	lbl.custom_minimum_size.x = 70
	row.add_child(lbl)
	slider = HSlider.new()
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 1
	slider.value = 100
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size = Vector2(120, 24)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(_on_volume_changed)
	row.add_child(slider)
	value_label = Label.new()
	value_label.text = "100"
	value_label.custom_minimum_size.x = 36
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)

	mute_box = CheckBox.new()
	mute_box.text = "Mute"
	mute_box.focus_mode = Control.FOCUS_NONE
	mute_box.toggled.connect(func(on: bool) -> void: AudioServer.set_bus_mute(0, on))
	box.add_child(mute_box)

	god_box = CheckBox.new()
	god_box.text = "God mode (no damage)"
	god_box.focus_mode = Control.FOCUS_NONE
	god_box.toggled.connect(func(on: bool) -> void: god_mode = on)
	box.add_child(god_box)


func _on_volume_changed(v: float) -> void:
	value_label.text = str(int(v))
	AudioServer.set_bus_volume_db(0, linear_to_db(v / 100.0))


## True if a screen position is over the gear or the open panel (so the game ignores that click).
func blocks(pos: Vector2) -> bool:
	if gear.get_global_rect().has_point(pos):
		return true
	return panel.visible and panel.get_global_rect().has_point(pos)
