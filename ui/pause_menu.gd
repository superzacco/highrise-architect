class_name PauseMenu
extends ColorRect
## The small menu behind the last press of Esc.

signal resumed
signal quit_chosen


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
	var title := UiStyle.label("On a break", 26)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var note := UiStyle.label("This one is unpaid.", 17, UiStyle.DIM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(note)
	var resume := UiStyle.button("Resume  (Esc)", Vector2(260, 56))
	resume.pressed.connect(func() -> void: resumed.emit())
	column.add_child(resume)
	var quit := UiStyle.button("Quit", Vector2(260, 56))
	quit.pressed.connect(func() -> void: quit_chosen.emit())
	column.add_child(quit)
	hide()
