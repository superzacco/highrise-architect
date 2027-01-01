class_name ProductApp
extends Control
## The part Orders and Prices share: a furniture list on the left, sort buttons, "Only what my shelves
## hold", and a scrolling list with one entry per product. Entries are made once and only reordered.

## Something on the page changed by itself, without the player or the sim.
signal changed

const SIDEBAR_WIDTH := 186.0
const SIDE_BUTTON := Vector2(SIDEBAR_WIDTH, 30)

var filter := ListFilter.new()
var mine_only := false

var _world: World
var _inventory: ComputerInventory
var _items: Array[MenuItem] = []
var _entries: Dictionary[StringName, Control] = {}
var _shown: Array[StringName] = []
var _side_buttons: Array[Button] = []
var _sort_buttons: Array[Button] = []
var _sort_names: PackedStringArray = ["Price", "Furniture", "Name"]
var _mine_button: Button
var _toolbar: HBoxContainer
var _column: VBoxContainer
var _scroll: ScrollContainer
var _list: Container
var _empty: Label


func setup(world: World, inventory: ComputerInventory) -> void:
	_world = world
	_inventory = inventory
	_make_items()
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_add_sidebar(row)
	_column = VBoxContainer.new()
	_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_column.add_theme_constant_override(&"separation", 6)
	row.add_child(_column)
	_add_above(_column)
	_add_toolbar(_column)
	_add_column_titles(_column)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_column.add_child(_scroll)
	var holder := VBoxContainer.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(holder)
	_list = _make_list()
	holder.add_child(_list)
	_empty = UiStyle.label("Nothing matches", 20, UiStyle.DIM)
	holder.add_child(_empty)
	_add_below(_column)
	for item: MenuItem in _items:
		var entry := _make_entry(_world.products[item.id])
		_entries[item.id] = entry
		_list.add_child(entry)
	arrange()
	refresh()


## Ids in the order they are listed.
func listed_ids() -> Array[StringName]:
	return _shown.duplicate()


func entry(id: StringName) -> Control:
	return _entries.get(id)


func sort_button(which: ListFilter.Sort) -> Button:
	return _sort_buttons[which]


## The button for a furniture id, or for all with &"".
func furniture_button(def_id: StringName) -> Button:
	for button: Button in _side_buttons:
		if button.get_meta(&"def") == def_id:
			return button
	return null


func mine_button() -> Button:
	return _mine_button


func scroll_box() -> ScrollContainer:
	return _scroll


## Applies the sort and filters to the entries.
func arrange() -> void:
	_shown = _wanted()
	for id: StringName in _entries:
		_entries[id].visible = false
	for i: int in _shown.size():
		var made := _entries[_shown[i]]
		made.visible = true
		_list.move_child(made, i)
	_empty.visible = _shown.is_empty()
	for i: int in _sort_buttons.size():
		var active := i == filter.sort
		_sort_buttons[i].set_pressed_no_signal(active)
		_sort_buttons[i].text = _sort_names[i] + ((" ↑" if filter.ascending else " ↓") if active else "")
	var wanted := filter.size_for(_items)
	for button: Button in _side_buttons:
		button.set_pressed_no_signal(button.get_meta(&"size") == wanted)
	_mine_button.set_pressed_no_signal(mine_only)


## Reads the sim again. The order only changes if something dropped out of a filter or came into it,
## so nothing moves from under the cursor.
func refresh() -> void:
	_inventory.count()
	if mine_only or filter.affordable:
		var now := _wanted()
		var same := now.size() == _shown.size()
		for id: StringName in now:
			same = same and _shown.has(id)
		if not same:
			arrange()
	for item: MenuItem in _items:
		item.price = _price_of(_world.products[item.id])
		_update_entry(_world.products[item.id], _entries[item.id])


func _wanted() -> Array[StringName]:
	for item: MenuItem in _items:
		item.price = _price_of(_world.products[item.id])
	var result: Array[StringName] = []
	for item: MenuItem in filter.arrange(_items, _world.money.balance):
		if not mine_only or _inventory.shelves_take(_world.products[item.id]):
			result.append(item.id)
	return result


func _make_items() -> void:
	var furniture: Array[StringName] = []
	for product: ProductDef in _world.products.values():
		if not furniture.has(product.display):
			furniture.append(product.display)
	furniture.sort_custom(func(a: StringName, b: StringName) -> bool:
		return furniture_name(a).naturalnocasecmp_to(furniture_name(b)) < 0)
	# ListFilter's size stands for the furniture here: its place in the alphabet.
	for product: ProductDef in _world.products.values():
		_items.append(MenuItem.make(product.id, product.display_name, _price_of(product),
				Vector2i(furniture.find(product.display) + 1, 1), furniture_name(product.display), product.color))
	set_meta(&"furniture", furniture)


func furniture_name(def_id: StringName) -> String:
	var def: ObjectDef = _world.defs.get(def_id)
	return def.display_name if def != null else String(def_id).capitalize()


func _add_sidebar(row: HBoxContainer) -> void:
	var side := VBoxContainer.new()
	side.add_theme_constant_override(&"separation", 2)
	row.add_child(side)
	var furniture: Array = get_meta(&"furniture")
	for i: int in furniture.size() + 1:
		var def_id: StringName = &"" if i == 0 else furniture[i - 1]
		var button := UiStyle.button("All furniture" if i == 0 else furniture_name(def_id), SIDE_BUTTON)
		button.add_theme_font_size_override(&"font_size", 16)
		button.toggle_mode = true
		button.clip_text = true
		# Thin margins, so that every kind of furniture fits the screen at once.
		for state: Array in [[&"normal", UiStyle.BUTTON], [&"hover", UiStyle.BUTTON_HOVER], [&"pressed", UiStyle.ACCENT],
				[&"hover_pressed", UiStyle.ACCENT.lightened(0.2)]]:
			button.add_theme_stylebox_override(state[0], UiStyle.box(state[1], 2))
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var size_key := ListFilter.ANY if i == 0 else Vector2i(i, 1)
		button.set_meta(&"size", size_key)
		button.set_meta(&"def", def_id)
		button.pressed.connect(func() -> void:
			filter.size = size_key
			_changed_view())
		side.add_child(button)
		_side_buttons.append(button)


func _add_toolbar(column: VBoxContainer) -> void:
	_toolbar = HBoxContainer.new()
	_toolbar.add_theme_constant_override(&"separation", 4)
	column.add_child(_toolbar)
	_toolbar.add_child(UiStyle.label("Sort", 17, UiStyle.DIM))
	for i: int in _sort_names.size():
		var button := UiStyle.button(_sort_names[i], Vector2(112, 40))
		button.toggle_mode = true
		button.pressed.connect(func() -> void:
			filter.choose_sort(i as ListFilter.Sort)
			_changed_view())
		_toolbar.add_child(button)
		_sort_buttons.append(button)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toolbar.add_child(spacer)
	_add_filters(_toolbar)
	_mine_button = UiStyle.button("Only what my shelves hold", Vector2(250, 40))
	_mine_button.toggle_mode = true
	_mine_button.pressed.connect(func() -> void:
		mine_only = not mine_only
		_changed_view())
	_toolbar.add_child(_mine_button)


func _changed_view() -> void:
	arrange()
	_scroll.scroll_vertical = 0


# For the two apps to fill in.

func _add_above(_into: VBoxContainer) -> void:
	pass


func _add_filters(_into: HBoxContainer) -> void:
	pass


func _add_column_titles(_into: VBoxContainer) -> void:
	pass


func _add_below(_into: VBoxContainer) -> void:
	pass


func _make_list() -> Container:
	return VBoxContainer.new()


func _make_entry(_product: ProductDef) -> Control:
	return Control.new()


func _update_entry(_product: ProductDef, _made: Control) -> void:
	pass


## What "Price" sorts by and "Can afford" compares, in cents.
func _price_of(product: ProductDef) -> int:
	return product.box_cost()


static func _text(parent: Control, at: Vector2, size_to: Vector2, font: int, color: Color = UiStyle.TEXT) -> Label:
	var label := UiStyle.label("", font, color)
	label.clip_text = true
	label.position = at
	label.size = size_to
	parent.add_child(label)
	return label
