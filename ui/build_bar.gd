class_name BuildBar
extends Control
## The tabs along the bottom and the menu that pops out above one of them. Only one menu is open at
## a time. Hovering a tab opens its menu until the cursor has left both for a moment; clicking the
## tab or pressing its key keeps it open.

## The player wants to build with this. `id` is the wall, floor, door, window or furniture.
signal tool_wanted(tool: int, id: StringName)
signal menu_changed
## Right click on the bar or its menu: one step back, as anywhere else.
signal back_wanted

enum Tab { ROOM, STRUCTURE, DISPLAYS, EQUIPMENT, BULLDOZE }

const TITLES: PackedStringArray = ["Room", "Structure", "Displays", "Equipment", "Bulldoze"]
const TAB := Vector2(150, 56)
## How long the cursor may be off both the menu and its tab.
const GRACE := 0.35
## How long it has to rest on another tab or sub-tab before that takes over, so that a slanted
## path towards a card doesn't change the menu under it.
const SWITCH_DELAY := 0.15
const SUB_TAB_DELAY := 0.08
const MARGIN := 6.0
## A press this soon after picking a card, this close to it, is part of the same double-click.
const REPEAT_MSEC := 250
const DOUBLE_CLICK_MSEC := 1000
const REPEAT_DISTANCE := 16.0
## What the cursor is over: x is the kind, y which one.
const OFF := Vector2i(0, 0)
const ON_TAB := 1
const ON_SUB_TAB := 2
const ON_BAR := Vector2i(3, 0)

## The row of tab buttons, placed by the HUD.
var row := HBoxContainer.new()
## The open menu, or -1.
var open_tab := -1
var pinned := false
## The cursor is taken away after a pick, so where a click lands says nothing.
var first_person := false
## Set while the pause menu is up.
var suspended := false:
	set(value):
		suspended = value
		_forget_hover()
## A cursor position to use instead of the mouse. For tests and screenshots.
var mouse_override: Variant = null

var _menus: Dictionary[int, ListMenu] = {}
var _armed_tab := -1
var _armed_id: StringName = &""
var _buttons: Array[Button] = []
var _away := 0.0
## Null until the cursor has been seen since hovering was last off.
var _last_mouse: Variant = null
var _target := OFF
## The cursor moved onto the target, and it has not acted yet.
var _pending := false
var _wait := 0.0
var _press_spot := Vector2.ZERO
var _picked_spot := Vector2.ZERO
var _picked_at := -DOUBLE_CLICK_MSEC


func setup(defs: Array[ObjectDef], structures: Array[StructureDef], money: Money) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# The gaps between tabs are part of the bar, not of the world behind.
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	for i: int in TITLES.size():
		var button := UiStyle.button("%d  %s" % [i + 1, TITLES[i]], TAB)
		button.toggle_mode = true
		button.pressed.connect(func() -> void:
			press_tab(i, false)
			_refresh_buttons())
		row.add_child(button)
		_buttons.append(button)

	var walls := _structure_items(structures, StructureDef.Kind.WALL)
	var structure_sections: Array[ListMenu.Section] = [
		ListMenu.make_section("Walls", walls, StructureDef.DEFAULT_WALL),
		ListMenu.make_section("Floors", _structure_items(structures, StructureDef.Kind.FLOOR), StructureDef.DEFAULT_FLOOR),
		ListMenu.make_section("Doors", _structure_items(structures, StructureDef.Kind.DOOR)),
		ListMenu.make_section("Windows", _structure_items(structures, StructureDef.Kind.WINDOW)),
	]
	_add_menu(Tab.STRUCTURE, structure_sections, money, true)

	var displays: Array[ListMenu.Section] = [ListMenu.make_section("All", _object_items(defs, &"display", &""))]
	for group: Array in [["Food and drink", &"food_drink"], ["Clothes", &"clothes"], ["Home", &"home"],
			["Checkout", &"checkout"]]:
		displays.append(ListMenu.make_section(group[0], _object_items(defs, &"display", group[1])))
	_add_menu(Tab.DISPLAYS, displays, money, false)
	var equipment: Array[ListMenu.Section] = [ListMenu.make_section("Equipment", _object_items(defs, &"equipment", &""))]
	_add_menu(Tab.EQUIPMENT, equipment, money, false)


func _process(delta: float) -> void:
	if open_tab != -1:
		_place(_menus[open_tab])
	# Any drag, of the camera or a build or anything else, is not hovering.
	if not row.is_visible_in_tree() or suspended or Input.get_mouse_button_mask() != 0:
		_forget_hover()
		return
	if mouse_override == null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_forget_hover()
		return
	var mouse: Vector2 = mouse_override if mouse_override != null else get_viewport().get_mouse_position()
	update_hover(mouse, delta)


## One step of the hover rules, with the cursor at `mouse`. Only real movement onto something new
## counts as hovering it: what turns up under a resting cursor is ignored.
func update_hover(mouse: Vector2, delta: float) -> void:
	var moved := _last_mouse != null and mouse != (_last_mouse as Vector2)
	_last_mouse = mouse
	var target := _target_at(mouse)
	if target != _target:
		_target = target
		_pending = moved
		_wait = 0.0
	if _pending:
		_wait += delta
		if target.x == ON_TAB:
			_hover_tab(target.y)
		elif target.x == ON_SUB_TAB and _wait >= SUB_TAB_DELAY:
			_pending = false
			_menus[open_tab].show_section(target.y)
	if target == OFF and open_tab != -1 and not pinned:
		_away += delta
		if _away >= GRACE:
			close_menu()
	else:
		_away = 0.0


func _hover_tab(tab: int) -> void:
	if open_tab == -1:
		if _menus.has(tab):
			_open(tab, false)
	elif tab != open_tab and _wait >= SWITCH_DELAY:
		if _menus.has(tab):
			_open(tab, false)
		elif not pinned:
			close_menu()


func _target_at(point: Vector2) -> Vector2i:
	var tab := _tab_at(point)
	if tab != -1:
		return Vector2i(ON_TAB, tab)
	if open_tab != -1:
		var found := _menus[open_tab].section_at(point)
		if found != -1:
			return Vector2i(ON_SUB_TAB, found)
		if _menus[open_tab].get_global_rect().grow(MARGIN).has_point(point):
			return ON_BAR
	return ON_BAR if row.get_global_rect().has_point(point) else OFF


# Ahead of the GUI and the world.
func _input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button == null or not button.pressed or suspended or not row.is_visible_in_tree():
		return
	if button.button_index == MOUSE_BUTTON_RIGHT and _covers(button.position):
		back_wanted.emit()
		get_viewport().set_input_as_handled()
	elif button.button_index == MOUSE_BUTTON_LEFT:
		if _repeats_pick(button):
			get_viewport().set_input_as_handled()
		else:
			_press_spot = button.position


func _covers(point: Vector2) -> bool:
	if open_tab != -1 and _menus[open_tab].get_global_rect().has_point(point):
		return true
	return row.get_global_rect().has_point(point)


## The rest of a double-click on a card: its menu is gone, so this would land in the world.
func _repeats_pick(button: InputEventMouseButton) -> bool:
	var since := Time.get_ticks_msec() - _picked_at
	if since > (DOUBLE_CLICK_MSEC if button.double_click else REPEAT_MSEC):
		return false
	return first_person or button.position.distance_to(_picked_spot) < REPEAT_DISTANCE


## A tab's number key or a click on it.
func press_tab(tab: int, from_key: bool) -> void:
	# Asking for something else means the double-click is over.
	_picked_at = -DOUBLE_CLICK_MSEC
	if not _menus.has(tab):
		close_menu()
		tool_wanted.emit(BuildTool.Tool.ROOM if tab == Tab.ROOM else BuildTool.Tool.BULLDOZE, &"")
		return
	var menu := _menus[tab]
	if open_tab == tab and pinned:
		if not from_key:
			close_menu()
			return
		# Step from the sub-tab in use, whatever the cursor has been looking at.
		menu.show_section(menu.used_section)
		menu.step_section()
		_pending = false
	else:
		_open(tab, true)
	var id := menu.current_id()
	menu.remember(id, menu.section)
	tool_wanted.emit(_tool_for(tab), id)


## Returns whether there was one to close.
func close_menu() -> bool:
	if open_tab == -1:
		return false
	_menus[open_tab].hide()
	open_tab = -1
	pinned = false
	_away = 0.0
	_pending = false
	menu_changed.emit()
	return true


func menu(tab: int) -> ListMenu:
	return _menus.get(tab)


func tab_button(tab: int) -> Button:
	return _buttons[tab]


## Keeps the tabs showing what is armed, however it was chosen.
func note_armed(tool: BuildTool.Tool, structure_id: StringName, def_id: StringName) -> void:
	var tab := -1
	var id: StringName = &""
	match tool:
		BuildTool.Tool.ROOM:
			tab = Tab.ROOM
		BuildTool.Tool.BULLDOZE:
			tab = Tab.BULLDOZE
		BuildTool.Tool.STRUCTURE:
			tab = Tab.STRUCTURE
			id = structure_id
		BuildTool.Tool.FURNITURE:
			tab = Tab.EQUIPMENT if _menus[Tab.EQUIPMENT].sections[0].has(def_id) else Tab.DISPLAYS
			id = def_id
	_armed_tab = tab
	_refresh_buttons()
	# Only when it changes, or looking at another sub-tab would jump straight back.
	if id != &"" and id != _armed_id:
		_menus[tab].remember(id)
	_armed_id = id


func _refresh_buttons() -> void:
	for i: int in _buttons.size():
		_buttons[i].set_pressed_no_signal(i == _armed_tab)


static func _tool_for(tab: int) -> BuildTool.Tool:
	return BuildTool.Tool.STRUCTURE if tab == Tab.STRUCTURE else BuildTool.Tool.FURNITURE


func _open(tab: int, keep: bool) -> void:
	if open_tab != -1 and open_tab != tab:
		_menus[open_tab].hide()
	open_tab = tab
	pinned = keep
	_away = 0.0
	_pending = false
	var opened := _menus[tab]
	# Looking at another sub-tab never changes where a tab opens.
	opened.show_section(opened.used_section)
	opened.show()
	_place(opened)
	menu_changed.emit()


## Centered above its tab, as far as the screen allows, and touching the row of tabs.
func _place(opened: ListMenu) -> void:
	opened.reset_size()
	var tab_rect := _buttons[open_tab].get_global_rect()
	var at := Vector2(tab_rect.get_center().x - opened.size.x * 0.5, tab_rect.position.y - opened.size.y)
	var view := get_viewport_rect().size
	at.x = clampf(at.x, 8.0, maxf(view.x - opened.size.x - 8.0, 8.0))
	# Rounded down onto the tabs, so no sliver of the world shows between them.
	opened.position = Vector2(roundf(at.x), ceilf(at.y))


func _tab_at(point: Vector2) -> int:
	for i: int in _buttons.size():
		if _buttons[i].get_global_rect().has_point(point):
			return i
	return -1


func _forget_hover() -> void:
	_last_mouse = null
	_target = OFF
	_pending = false
	_away = 0.0


func _add_menu(tab: int, sections: Array[ListMenu.Section], money: Money, widths: bool) -> void:
	var made := ListMenu.new()
	add_child(made)
	made.setup(sections, money, widths)
	made.hide()
	made.picked.connect(func(id: StringName) -> void:
		_picked_at = Time.get_ticks_msec()
		_picked_spot = _press_spot
		made.remember(id, made.section)
		close_menu()
		tool_wanted.emit(_tool_for(tab), id))
	made.used.connect(func() -> void: pinned = true)
	_menus[tab] = made


static func _structure_items(structures: Array[StructureDef], kind: StructureDef.Kind) -> Array[MenuItem]:
	var result: Array[MenuItem] = []
	for def: StructureDef in structures:
		if def.kind == kind:
			result.append(MenuItem.from_structure(def))
	return result


## An empty group means the whole category.
static func _object_items(defs: Array[ObjectDef], category: StringName, group: StringName) -> Array[MenuItem]:
	var result: Array[MenuItem] = []
	for def: ObjectDef in defs:
		if def.category == category and (group == &"" or def.group == group):
			result.append(MenuItem.from_object(def))
	return result
