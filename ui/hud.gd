class_name Hud
extends CanvasLayer
## Everything on screen. It shows state and reports clicks; the game decides what they do.

signal build_toggled
signal tool_chosen(tool: int)
signal furniture_picked(def_id: StringName)
signal cards_dismissed
signal resumed
signal quit_chosen
signal sensitivity_changed(value: float)

var _world: World
var _money_label: Label
var _delta_label: Label
var _time_label: Label
var _speed_buttons: Array[Button] = []
var _hint_label: Label
var _build_bar: HBoxContainer
var _tool_buttons: Array[Button] = []
var _build_button: Button
var _cards: FurnitureMenu
var _tip: CursorTip
var _crosshair: Control
var _targets: Label
var _toast: Label
var _pause_menu: PauseMenu
var _last_balance := 0
## Money moved since the last frame: one action can be many payments.
var _unshown := 0
var _flash: Tween
var _toast_tween: Tween


func setup(world: World, defs: Array[ObjectDef]) -> void:
	_world = world
	_last_balance = world.money.balance
	var root := Control.new()
	root.theme = UiStyle.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_add_money(root)
	_add_speed(root)
	_add_crosshair(root)
	_add_bottom(root)
	_add_cards(root, defs)
	_toast = UiStyle.label("", 20)
	_toast.add_theme_constant_override(&"outline_size", 6)
	_toast.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_toast)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_toast.offset_top = 70.0
	_tip = CursorTip.new()
	root.add_child(_tip)
	_pause_menu = PauseMenu.new()
	root.add_child(_pause_menu)
	_pause_menu.resumed.connect(func() -> void: resumed.emit())
	_pause_menu.quit_chosen.connect(func() -> void: quit_chosen.emit())
	_pause_menu.sensitivity_changed.connect(func(value: float) -> void: sensitivity_changed.emit(value))
	world.money.changed.connect(_on_money_changed)
	_on_money_changed(world.money.balance)


func _process(_delta: float) -> void:
	if _unshown != 0:
		_show_change(_unshown)
		_unshown = 0
	var clock := _world.clock
	_time_label.text = "Day %d   %02d:%02d" % [clock.day(), clock.hour(), clock.minute()]
	_speed_buttons[0].set_pressed_no_signal(clock.paused)
	for i: int in Clock.SPEEDS.size():
		_speed_buttons[i + 1].set_pressed_no_signal(not clock.paused and clock.speed == Clock.SPEEDS[i])


func set_tool_state(build_mode: bool, tool: int, cards_open: bool, overhead: bool) -> void:
	_build_bar.visible = build_mode
	_build_button.visible = overhead and not build_mode
	_cards.visible = cards_open
	for i: int in _tool_buttons.size():
		_tool_buttons[i].set_pressed_no_signal(i + 1 == tool)


func set_hint(text: String) -> void:
	_hint_label.text = text


func set_first_person(value: bool) -> void:
	_crosshair.visible = value
	_targets.visible = value


func set_targets(names: PackedStringArray, selected: int) -> void:
	var lines := PackedStringArray()
	for i: int in names.size():
		lines.append(("> " if i == selected else "   ") + names[i])
	_targets.text = "\n".join(lines)


func show_tip(text: String, color: Color, anchor: Vector2, centered: bool) -> void:
	_tip.show_tip(text, color, anchor, centered)


func toast(text: String) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast, ^"modulate:a", 0.0, 0.5).set_delay(1.0)


func set_paused_menu(open: bool) -> void:
	_pause_menu.visible = open


func set_sensitivity(value: float) -> void:
	_pause_menu.set_sensitivity(value)


func _on_money_changed(balance: int) -> void:
	_money_label.text = BuildPlan.money_text(balance)
	_unshown += balance - _last_balance
	_last_balance = balance


func _show_change(change: int) -> void:
	var color := UiStyle.GOOD if change > 0 else UiStyle.BAD
	_delta_label.text = ("+" if change > 0 else "") + BuildPlan.money_text(change)
	_delta_label.add_theme_color_override(&"font_color", color)
	_delta_label.modulate.a = 1.0
	_money_label.modulate = color
	if _flash != null:
		_flash.kill()
	_flash = create_tween().set_parallel()
	_flash.tween_property(_money_label, ^"modulate", Color.WHITE, 0.5)
	_flash.tween_property(_delta_label, ^"modulate:a", 0.0, 0.6).set_delay(1.0)


func _add_money(root: Control) -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	panel.custom_minimum_size = Vector2(230, 0)
	root.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 0)
	panel.add_child(column)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	column.add_child(row)
	_money_label = UiStyle.label("", 28)
	row.add_child(_money_label)
	_delta_label = UiStyle.label("", 18)
	row.add_child(_delta_label)
	_time_label = UiStyle.label("", 18, UiStyle.DIM)
	column.add_child(_time_label)


func _add_speed(root: Control) -> void:
	var panel := PanelContainer.new()
	root.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = -12.0
	panel.offset_right = -12.0
	panel.offset_top = 12.0
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 2)
	panel.add_child(column)
	var row := HBoxContainer.new()
	column.add_child(row)
	var keys := UiStyle.label("P pause    , slower    . faster", 16, UiStyle.DIM)
	keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(keys)
	var names: PackedStringArray = ["Pause"]
	for speed: int in Clock.SPEEDS:
		names.append("%dx" % speed)
	for i: int in names.size():
		var button := UiStyle.button(names[i], Vector2(68 if i == 0 else 48, 42))
		button.toggle_mode = true
		if i == 0:
			button.pressed.connect(func() -> void: _world.clock.toggle_pause())
		else:
			button.pressed.connect(func() -> void: _world.clock.set_speed(Clock.SPEEDS[i - 1]))
		row.add_child(button)
		_speed_buttons.append(button)


func _add_crosshair(root: Control) -> void:
	_crosshair = Crosshair.new()
	root.add_child(_crosshair)
	_targets = UiStyle.label("", 18)
	_targets.add_theme_constant_override(&"outline_size", 6)
	_targets.add_theme_color_override(&"font_outline_color", Color.BLACK)
	root.add_child(_targets)
	_targets.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_targets.offset_left = 26.0
	_targets.offset_top = 10.0


func _add_bottom(root: Control) -> void:
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_left = 12.0
	column.offset_right = -12.0
	column.offset_bottom = -8.0
	column.offset_top = -8.0

	_build_bar = HBoxContainer.new()
	_build_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_build_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(_build_bar)
	for i: int in range(1, BuildTool.TOOL_NAMES.size()):
		var button := UiStyle.button("%d  %s" % [i, BuildTool.TOOL_NAMES[i]], Vector2(132, 56))
		button.toggle_mode = true
		button.pressed.connect(func() -> void: tool_chosen.emit(i))
		_build_bar.add_child(button)
		_tool_buttons.append(button)

	_build_button = UiStyle.button("Build  (B)", Vector2(170, 56))
	# In the corner, so it stays off the shop.
	_build_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_build_button.pressed.connect(func() -> void: build_toggled.emit())
	column.add_child(_build_button)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(panel)
	_hint_label = UiStyle.label("", 16)
	panel.add_child(_hint_label)


func _add_cards(root: Control, defs: Array[ObjectDef]) -> void:
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Clear of the money panel above and the tool bar below.
	center.offset_top = 92.0
	center.offset_bottom = -98.0
	_cards = FurnitureMenu.new()
	center.add_child(_cards)
	_cards.setup(defs, _world.money)
	_cards.picked.connect(func(id: StringName) -> void: furniture_picked.emit(id))
	_cards.dismissed.connect(func() -> void: cards_dismissed.emit())
