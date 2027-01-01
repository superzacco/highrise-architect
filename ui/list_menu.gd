class_name ListMenu
extends PanelContainer
## A pop-up list of cards with sub-tabs, sorting and filtering. Its size stays the same whatever it
## shows, so nothing moves from under the cursor. Cards fill up to three rows, then page.

signal picked(id: StringName)
## Any click inside, so the owner can keep the menu open.
signal used

const COLUMNS := 6
const ROWS := 3
const CARD := Vector2(170, 56)
const GAP := 4
const BUTTON_HEIGHT := 36
const SORT_NAMES: PackedStringArray = ["Price", "Size", "Name"]


class Section:
	var title := ""
	var items: Array[MenuItem] = []
	## Picked the first time; &"" for whatever is listed first.
	var default_id: StringName = &""
	## The item used last here.
	var last: StringName = &""

	func has(id: StringName) -> bool:
		for item: MenuItem in items:
			if item.id == id:
				return true
		return false


var filter := ListFilter.new()
var sections: Array[Section] = []
var section := 0
## The sub-tab last picked from or armed by key: where the tab opens. `section` is what is shown.
var used_section := 0
## Highlighted card.
var selected: StringName = &""
var page := 0

var _money: Money
## Sizes are widths in meters rather than footprints.
var _widths := false
var _sizes: Array[Vector2i] = []
var _columns := 1
var _rows := 1
var _section_buttons: Array[Button] = []
var _sort_buttons: Array[Button] = []
var _size_buttons: Array[Button] = []
var _afford_button: Button
var _pager: HBoxContainer
var _page_label: Label
var _grid: GridContainer
var _empty: Label
var _cards: Dictionary[StringName, Button] = {}
var _shown: Array[MenuItem] = []


static func make_section(title: String, items: Array[MenuItem], default_id: StringName = &"") -> Section:
	var result := Section.new()
	result.title = title
	result.items = items
	result.default_id = default_id
	return result


func setup(list: Array[Section], money: Money, widths: bool = false) -> void:
	sections = list
	_money = money
	_widths = widths
	var most := 1
	for entry: Section in sections:
		most = maxi(most, entry.items.size())
		for item: MenuItem in entry.items:
			if not _sizes.has(item.size):
				_sizes.append(item.size)
	_sizes.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x * a.y < b.x * b.y if a.x * a.y != b.x * b.y else a.x < b.x)
	_columns = mini(most, COLUMNS)
	_rows = mini(ceili(most / float(_columns)), ROWS)

	add_theme_stylebox_override(&"panel", UiStyle.box(Color(UiStyle.PANEL, 0.96), 6))
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", GAP)
	add_child(column)
	_add_header(column)

	var area := Control.new()
	area.mouse_filter = Control.MOUSE_FILTER_PASS
	area.custom_minimum_size = Vector2(_columns * CARD.x + (_columns - 1) * GAP, _rows * CARD.y + (_rows - 1) * GAP)
	column.add_child(area)
	_grid = GridContainer.new()
	_grid.columns = _columns
	_grid.mouse_filter = Control.MOUSE_FILTER_PASS
	_grid.add_theme_constant_override(&"h_separation", GAP)
	_grid.add_theme_constant_override(&"v_separation", GAP)
	area.add_child(_grid)
	_empty = UiStyle.label("Nothing matches", 17, UiStyle.DIM)
	_empty.position = Vector2(8, 16)
	area.add_child(_empty)

	_money.changed.connect(func(_balance: int) -> void: _on_money())
	_rebuild()


func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"scroll_down") or event.is_action_pressed(&"scroll_up"):
		turn_page(1 if event.is_action_pressed(&"scroll_down") else -1)
		accept_event()


func show_section(index: int) -> void:
	if index == section:
		return
	section = index
	page = 0
	_rebuild()


## The next sub-tab, going around.
func step_section() -> void:
	if sections.size() > 1:
		show_section((section + 1) % sections.size())


## What picking up this sub-tab without choosing gives: the last used, else the default.
func current_id() -> StringName:
	var here := sections[section]
	if here.last != &"":
		return here.last
	if here.default_id != &"":
		return here.default_id
	var listed := filter.arrange(here.items, _money.balance)
	if listed.is_empty():
		var plain := ListFilter.new()
		listed = plain.arrange(here.items, _money.balance)
	return listed[0].id if not listed.is_empty() else &""


## Notes an item as used, in the sub-tab given, or else the one in use if it has it, or else the
## first that does. The menu shows that sub-tab.
func remember(id: StringName, at: int = -1) -> void:
	if at == -1 and sections[used_section].has(id):
		at = used_section
	for i: int in sections.size():
		if at == -1 and sections[i].has(id):
			at = i
	if at == -1:
		return
	used_section = at
	show_section(at)
	sections[at].last = id
	set_selected(id)


func set_selected(id: StringName) -> void:
	if id == selected:
		return
	selected = id
	_rebuild()


func turn_page(step: int) -> void:
	var next := clampi(page + step, 0, _pages() - 1)
	if next != page:
		page = next
		_rebuild()


## Ids in the order they are listed, over all pages.
func listed_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for item: MenuItem in _shown:
		result.append(item.id)
	return result


func card(id: StringName) -> Button:
	return _cards.get(id)


## The sub-tab under a screen point, or -1.
func section_at(point: Vector2) -> int:
	for i: int in _section_buttons.size():
		if _section_buttons[i].get_global_rect().has_point(point):
			return i
	return -1


func section_button(index: int) -> Button:
	return _section_buttons[index]


func sort_button(which: ListFilter.Sort) -> Button:
	return _sort_buttons[which]


func _add_header(column: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_PASS
	header.add_theme_constant_override(&"separation", 14)
	column.add_child(header)
	if sections.size() > 1:
		var tabs := _group(header)
		for i: int in sections.size():
			var button := _small_button(tabs, sections[i].title, 72.0)
			button.toggle_mode = true
			button.pressed.connect(func() -> void:
				show_section(i)
				_after_click())
			_section_buttons.append(button)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_PASS
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	var sorts := _group(header)
	for i: int in SORT_NAMES.size():
		var button := _small_button(sorts, SORT_NAMES[i], 66.0)
		button.toggle_mode = true
		button.pressed.connect(func() -> void:
			filter.choose_sort(i as ListFilter.Sort)
			page = 0
			_rebuild()
			_after_click())
		_sort_buttons.append(button)

	if _sizes.size() > 1:
		var sizes := _group(header)
		var values: Array[Vector2i] = [ListFilter.ANY]
		values.append_array(_sizes)
		for value: Vector2i in values:
			var button := _small_button(sizes, _size_name(value), 46.0)
			button.toggle_mode = true
			button.set_meta(&"size", value)
			button.pressed.connect(func() -> void:
				filter.size = value
				page = 0
				_rebuild()
				_after_click())
			_size_buttons.append(button)

	_afford_button = _small_button(header, "Can afford", 96.0)
	_afford_button.toggle_mode = true
	_afford_button.pressed.connect(func() -> void:
		filter.affordable = not filter.affordable
		page = 0
		_rebuild()
		_after_click())

	_pager = _group(header)
	_small_button(_pager, "<", 44.0).pressed.connect(turn_page.bind(-1))
	_page_label = UiStyle.label("", 16)
	_pager.add_child(_page_label)
	_small_button(_pager, ">", 44.0).pressed.connect(turn_page.bind(1))


func _after_click() -> void:
	_refresh_header()
	used.emit()


static func _group(parent: Control) -> HBoxContainer:
	var result := HBoxContainer.new()
	result.mouse_filter = Control.MOUSE_FILTER_PASS
	result.add_theme_constant_override(&"separation", 2)
	parent.add_child(result)
	return result


static func _small_button(parent: Control, text: String, width: float) -> Button:
	var button := UiStyle.button(text, Vector2(width, BUTTON_HEIGHT))
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	button.add_theme_font_size_override(&"font_size", 16)
	parent.add_child(button)
	return button


func _size_name(value: Vector2i) -> String:
	if value == ListFilter.ANY:
		return "Any"
	if _widths:
		return BuildPlan.meters(value.x) + " m"
	return "%sx%s" % [BuildPlan.meters(value.x), BuildPlan.meters(value.y)]


func _pages() -> int:
	return maxi(ceili(_shown.size() / float(_columns * _rows)), 1)


func _on_money() -> void:
	var listed := _shown.duplicate()
	if filter.affordable and filter.arrange(sections[section].items, _money.balance) != listed:
		_rebuild()
		return
	for item: MenuItem in _shown:
		if _cards.has(item.id):
			_color_price(_cards[item.id], item.price)


func _refresh_header() -> void:
	for i: int in _section_buttons.size():
		_section_buttons[i].set_pressed_no_signal(i == section)
	for i: int in _sort_buttons.size():
		var active := i == filter.sort
		_sort_buttons[i].set_pressed_no_signal(active)
		_sort_buttons[i].text = SORT_NAMES[i] + ((" ↑" if filter.ascending else " ↓") if active else "")
	var items := sections[section].items
	var wanted := filter.size_for(items)
	for button: Button in _size_buttons:
		var value: Vector2i = button.get_meta(&"size")
		button.set_pressed_no_signal(value == wanted)
		button.disabled = value != ListFilter.ANY and not items.any(
				func(item: MenuItem) -> bool: return item.size == value)
	_afford_button.set_pressed_no_signal(filter.affordable)
	_pager.visible = _pages() > 1
	_page_label.text = "%d/%d" % [page + 1, _pages()]


func _rebuild() -> void:
	for child: Node in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_cards.clear()
	_shown = filter.arrange(sections[section].items, _money.balance)
	page = mini(page, _pages() - 1)
	var per_page := _columns * _rows
	for item: MenuItem in _shown.slice(page * per_page, (page + 1) * per_page):
		var made := _card(item)
		_grid.add_child(made)
		_cards[item.id] = made
	_empty.visible = _shown.is_empty()
	_refresh_header()


func _card(item: MenuItem) -> Button:
	var result := UiStyle.button("", CARD)
	result.mouse_filter = Control.MOUSE_FILTER_PASS
	result.pressed.connect(func() -> void: picked.emit(item.id))
	if item.id == selected:
		var style := UiStyle.box(UiStyle.BUTTON_HOVER, 6)
		style.set_border_width_all(3)
		style.border_color = UiStyle.ACCENT
		result.add_theme_stylebox_override(&"normal", style)
		result.add_theme_stylebox_override(&"hover", style)

	var stripe := ColorRect.new()
	stripe.color = item.color
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stripe.position = Vector2(4, 5)
	stripe.size = Vector2(8, CARD.y - 10)
	result.add_child(stripe)

	var title := UiStyle.label(item.title, 16)
	title.clip_text = true
	title.position = Vector2(18, 5)
	title.size = Vector2(CARD.x - 22, 22)
	result.add_child(title)
	var price := UiStyle.label(BuildPlan.money_text(item.price), 16)
	price.name = &"Price"
	price.position = Vector2(18, 29)
	price.size = Vector2(90, 22)
	result.add_child(price)
	var measure := UiStyle.label(item.size_text, 15, UiStyle.DIM)
	measure.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	measure.position = Vector2(CARD.x - 78, 30)
	measure.size = Vector2(70, 20)
	result.add_child(measure)
	_color_price(result, item.price)
	return result


func _color_price(made: Button, price: int) -> void:
	var label := made.get_node(^"Price") as Label
	label.add_theme_color_override(&"font_color", UiStyle.ACCENT if _money.can_pay(price) else UiStyle.BAD)
