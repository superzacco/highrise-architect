class_name PauseMenu
extends ColorRect
## The small menu behind the last press of Esc.

signal resumed
signal quit_chosen
signal sensitivity_changed(value: float)

var _slider: HSlider
var _value_label: Label


func _ready() -> void:
	color = Color(0.0, 0.0, 0.0, 0.5)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 12)
	panel.add_child(column)
	var title := UiStyle.label("Paused", 26)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var resume := UiStyle.button("Resume  (Esc)", Vector2(260, 56))
	resume.pressed.connect(func() -> void: resumed.emit())
	column.add_child(resume)
	_add_sensitivity(column)
	var quit := UiStyle.button("Quit", Vector2(260, 56))
	quit.pressed.connect(func() -> void: quit_chosen.emit())
	column.add_child(quit)
	hide()


## Shows the saved value without reporting it back as a change.
func set_sensitivity(value: float) -> void:
	_slider.set_value_no_signal(value)
	_show_value(value)


func _add_sensitivity(column: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	column.add_child(row)
	row.add_child(UiStyle.label("Mouse sensitivity"))
	_slider = UiStyle.slider(UserSettings.SENSITIVITY_MIN, UserSettings.SENSITIVITY_MAX,
			UserSettings.SENSITIVITY_STEP, Vector2(280, 40))
	row.add_child(_slider)
	_value_label = UiStyle.label("", 20)
	# Wide enough for any value, so the slider doesn't shift while dragging.
	_value_label.custom_minimum_size = Vector2(48, 0)
	_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_value_label)
	_slider.value_changed.connect(func(value: float) -> void:
		_show_value(value)
		sensitivity_changed.emit(value))
	set_sensitivity(UserSettings.SENSITIVITY_DEFAULT)


func _show_value(value: float) -> void:
	_value_label.text = "%.2f" % value
