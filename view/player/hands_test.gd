extends Node
## Headless checks of the hands and the computer in the real game, driven with real input events:
##   godot --headless --fixed-fps 60 --path . res://view/player/hands_test.tscn
## Prints a line per check and exits with code 1 if any failed.

const GAME := preload("res://view/game.tscn")
const LEFT := Stock.Hand.LEFT
const RIGHT := Stock.Hand.RIGHT

var _game: GameRoot
var _hands: Hands
var _world: World
var _grid: BuildGrid
var _stock: Stock
var _failures := 0


func _ready() -> void:
	# A script error stops a test without returning; don't leave the run hanging.
	get_tree().create_timer(300.0, true, false, true).timeout.connect(get_tree().quit.bind(1))
	_run.call_deferred()


func _run() -> void:
	var only := &""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--only="):
			only = StringName(argument.trim_prefix("--only="))
	if only == &"":
		await _test_in_turn()
	for test: StringName in FRESH:
		if only == &"" or only == test:
			await _new_game()
			print("-- ", test)
			@warning_ignore("redundant_await")
			await call("_test_" + test)
	print("RESULT: %s (%d failed)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	get_tree().quit(1 if _failures > 0 else 0)


## These share one game, each going on from the one before.
func _test_in_turn() -> void:
	await _new_game()
	await _test_take()
	await _test_put_down()
	await _test_fill()
	await _test_refused()
	await _test_sweep()
	await _test_holds_never_change()
	await _test_both_hands()
	await _test_clear()
	await _test_ending_holds()
	await _test_paused()
	await _test_computer()
	await _test_order_to_shelf()
	await _test_full_stack()
	await _test_shapes()


func _test_take() -> void:
	_check("starts with three boxes of crisps and empty hands", _floor_boxes().size() == 3
			and _stock.held(LEFT) == null and _stock.held(RIGHT) == null)
	_check("they are drawn", _game._stock_views[0].box_count() == 3)
	var box := _floor_boxes()[0]
	_check("can aim at a box", await _aim_box(box))
	_check("the box is named: " + _game._hud.hands.aimed_text(), _game._hud.hands.aimed_text().contains("Crisps, 24 units"))
	_check("hint: " + _hands.hint, _hands.hint == "Left click: take box    Right click: take box")
	var aimed := _hands.aim.box.id
	await _click(MOUSE_BUTTON_LEFT)
	_check("left click takes it in the left hand", _stock.held(LEFT) != null and _stock.held(LEFT).id == aimed
			and _stock.held(RIGHT) == null)
	_check("one box fewer on the floor", _game._stock_views[0].box_count() == 2)
	await _frames(3)
	_check("the held box is seen and labelled: " + _game._hud.hands.held_text(LEFT).replace("\n", " / "),
			_hands.held_node(LEFT).visible and not _hands.held_node(RIGHT).visible
			and _game._hud.hands.held_text(LEFT).ends_with("24 units"))
	var eye := _game.player.camera
	var far := 0.0
	var box_shape := AABB(Vector3(-GoodsMeshes.BOX.x * 0.5, 0.0, -GoodsMeshes.BOX.z * 0.5), GoodsMeshes.BOX)
	for corner: int in 8:
		far = maxf(far, eye.global_position.distance_to(_hands.held_node(LEFT).global_transform * box_shape.get_endpoint(corner)))
	_check("it stays inside the body (%.2f m from the eye)" % far, far < _game.player.radius)

	await _aim_box(_floor_boxes()[0])
	_check("hint: " + _hands.hint, _hands.hint == "Left click: put box on top    Right click: take box")
	await _click(MOUSE_BUTTON_RIGHT)
	_check("right click takes it in the right hand", _stock.held(RIGHT) != null and _floor_boxes().size() == 1)


func _test_put_down() -> void:
	await _aim(Vector2(23.0, 22.5), Vector3(23.0, 0.0, 21.2))
	_check("aims at free floor", _hands.aim.floor_grid != null)
	_check("shows where it will land", _hands.landing().visible)
	_check("hint: " + _hands.hint, _hands.hint == "Left click: put box down    Right click: put box down")
	var box := _stock.held(RIGHT).id
	var shown := _hands.landing().global_position
	await _click(MOUSE_BUTTON_RIGHT)
	_check("right click puts the right box down", _stock.held(RIGHT) == null and _stock.held(LEFT) != null)
	var put := _box(box)
	var at := _grid.get_transform() * StockView.box_transform(put).origin
	_check("where the outline was (%.2f m off)" % at.distance_to(shown), at.distance_to(shown) < 0.05)
	await _aim_box(_box(box))
	_check("the outline is on top of the box", _landing_at(_box(box).spot, 1))
	var other := _stock.held(LEFT).id
	await _click(MOUSE_BUTTON_LEFT)
	_check("clicking a box with a full hand stacks on it", _stock.held(LEFT) == null
			and _box(other).spot == _box(box).spot and _box(other).stack == 1)
	_check("no outline with empty hands", not _hands.landing().visible)
	await _aim_box(_box(box))
	await _click(MOUSE_BUTTON_LEFT)
	_check("taking takes the top of the stack", _stock.held(LEFT).id == other)
	await _empty_hand(LEFT)


func _test_fill() -> void:
	await _take_any(LEFT)
	var shelf := _find(&"dry_shelf")
	await _aim_display(shelf)
	var names := _targets()
	_check("the shelf is named: " + names, names == "Dry Goods Shelf, Empty")
	_check("hint: " + _hands.hint, _hands.hint == "Hold left click: fill")
	_check("an empty ring", is_equal_approx(_game._hud.hands.ring(), 0.0))
	_down(MOUSE_BUTTON_LEFT, true)
	await _frames(3)
	var early := _stock.shelf(shelf).units
	_check("nothing all at once (%d)" % early, early <= 1)
	await _seconds(2.45)
	var half := _stock.shelf(shelf).units
	_check("about half after 2.5 s (%d)" % half, half >= 11 and half <= 13)
	_check("the box has what is left", _stock.held(LEFT).units == 24 - half)
	_check("ring is %.2f" % _game._hud.hands.ring(), absf(_game._hud.hands.ring() - 0.5) < 0.08)
	var view := _game._stock_views[0]
	var slots: int = view.goods_slots(shelf)
	_check("crisps use the shelf's own shape", view.goods_mesh(shelf) == GoodsMeshes.item(GoodsMeshes.Shape.PACK))
	_check("goods on the shelf: %d of %d" % [view.goods_shown(shelf), slots],
			view.goods_shown(shelf) == GoodsMeshes.shown(half, 24, slots))
	await _frames(2)
	_check("the name counts: " + _targets(), _targets().contains("General Snack Company Crisps %d/24" % _stock.shelf(shelf).units))
	_down(MOUSE_BUTTON_LEFT, false)
	await _frames(2)
	half = _stock.shelf(shelf).units
	await _seconds(0.5)
	_check("letting go stops", _stock.shelf(shelf).units == half)
	_check("hint: " + _hands.hint, _hands.hint == "Hold left click: fill    Hold F: clear product")
	_down(MOUSE_BUTTON_LEFT, true)
	await _seconds(3.0)
	_down(MOUSE_BUTTON_LEFT, false)
	_check("full, and the empty box is gone", _stock.shelf(shelf).units == 24 and _stock.held(LEFT) == null)
	_check("all slots show goods", view.goods_shown(shelf) == slots)


func _test_refused() -> void:
	var fridge := _place(&"drinks_fridge", Vector2(19.5, 22.0), 0)
	await _take_any(RIGHT)
	await _aim_display(fridge)
	_check("says why as soon as aimed at: " + _hands.tip, _hands.tip == "Goes on a Dry Goods Shelf")
	_check("and shows it", _game._hud._tip.visible)
	_down(MOUSE_BUTTON_RIGHT, true)
	await _seconds(0.5)
	_down(MOUSE_BUTTON_RIGHT, false)
	_check("holding does nothing there", _stock.shelf(fridge).units == 0 and _stock.held(RIGHT).units == 24)
	await _aim_display(_find(&"dry_shelf"))
	_check("a full shelf says so: " + _hands.tip, _hands.tip == "It's full")
	_world.build.bulldoze(0, 0, _grid.get_object(fridge).footprint())
	await _frames(2)


func _test_sweep() -> void:
	var first := _place(&"dry_shelf", Vector2(19.0, 23.5), 0)
	var second := _place(&"dry_shelf", Vector2(21.0, 23.5), 0)
	await _aim(Vector2(20.0, 25.3), Vector3(20.0, 1.0, 23.7))
	_check("aims at the first", _hands.aim.display != null and _hands.aim.display.id == first)
	_down(MOUSE_BUTTON_RIGHT, true)
	await _seconds(1.0)
	var on_first := _stock.shelf(first).units
	_turn_to(Vector3(22.0, 1.0, 23.7))
	await _seconds(1.0)
	_down(MOUSE_BUTTON_RIGHT, false)
	_check("one hold fills the next shelf too (%d, %d)" % [on_first, _stock.shelf(second).units],
			on_first > 2 and _stock.shelf(second).units > 2 and _stock.shelf(first).units <= on_first + 1)
	for id: int in [first, second]:
		_world.build.bulldoze(0, 0, _grid.get_object(id).footprint())
	await _frames(2)


func _test_holds_never_change() -> void:
	await _empty_hands()
	var shelf := _place(&"dry_shelf", Vector2(19.0, 23.5), 0)
	# A hold that began by taking a box doesn't fill.
	var box := _floor_boxes()[0]
	await _aim_box(box)
	_down(MOUSE_BUTTON_LEFT, true)
	await _frames(3)
	await _aim(Vector2(20.0, 25.3), Vector3(20.0, 1.0, 23.7))
	await _seconds(0.6)
	_check("a hold that took a box never fills", _stock.held(LEFT) != null and _stock.shelf(shelf).units == 0)
	_down(MOUSE_BUTTON_LEFT, false)
	# Nor one that began by putting down.
	await _aim(Vector2(23.0, 22.5), Vector3(23.0, 0.0, 21.2))
	await _take_any(RIGHT)
	await _aim(Vector2(23.0, 22.5), Vector3(22.5, 0.0, 21.2))
	_down(MOUSE_BUTTON_RIGHT, true)
	await _frames(3)
	await _aim(Vector2(20.0, 25.3), Vector3(20.0, 1.0, 23.7))
	await _seconds(0.6)
	_down(MOUSE_BUTTON_RIGHT, false)
	_check("a hold that put a box down never fills", _stock.held(RIGHT) == null and _stock.shelf(shelf).units == 0)
	_world.build.bulldoze(0, 0, _grid.get_object(shelf).footprint())
	await _frames(2)


func _test_both_hands() -> void:
	await _empty_hands()
	await _take_any(LEFT)
	await _take_any(RIGHT)
	var shelf := _place(&"dry_shelf", Vector2(19.0, 23.5), 0)
	await _aim_display(shelf)
	_down(MOUSE_BUTTON_LEFT, true)
	_down(MOUSE_BUTTON_RIGHT, true)
	await _seconds(1.0)
	_down(MOUSE_BUTTON_LEFT, false)
	_down(MOUSE_BUTTON_RIGHT, false)
	var units := _stock.shelf(shelf).units
	_check("both hands fill at once (%d in 1 s)" % units, units >= 8
			and _stock.held(LEFT).units < 24 and _stock.held(RIGHT).units < 24)


func _test_clear() -> void:
	var shelf := _last(&"dry_shelf")
	var units := _stock.shelf(shelf).units
	var boxes := _floor_boxes().size()
	await _aim_display(shelf)
	_key(KEY_F, true)
	await _seconds(0.3)
	_check("F shows a ring", _game._hud.hands.ring() > 0.3)
	_key(KEY_F, false)
	await _frames(3)
	_check("a short press of F keeps the product", _stock.shelf(shelf).units == units)
	_key(KEY_F, true)
	await _seconds(0.8)
	_key(KEY_F, false)
	_check("holding F clears it", _stock.shelf(shelf).units == 0 and _stock.shelf(shelf).product_id == &"")
	_check("the goods are in a box again", _floor_boxes().size() == boxes + 1)
	await _frames(2)
	_check("shelf draws empty", _game._stock_views[0].goods_shown(shelf) == 0)


func _test_ending_holds() -> void:
	var shelf := _last(&"dry_shelf")
	for way: String in ["Tab", "B", "Esc", "focus"]:
		await _aim_display(shelf)
		_down(MOUSE_BUTTON_LEFT, true)
		await _seconds(0.5)
		_check("filling before %s" % way, _hands.hold(LEFT) == Hands.Hold.FILL)
		var key: Key = {"Tab": KEY_TAB, "B": KEY_B, "Esc": KEY_ESCAPE}.get(way, KEY_NONE)
		if way == "focus":
			_hands.notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
		else:
			await _tap(key)
		await _frames(2)
		var units := _stock.shelf(shelf).units
		await _seconds(0.5)
		_check("%s ends the hold" % way, _stock.shelf(shelf).units == units and _hands.hold(LEFT) == Hands.Hold.NONE)
		if way == "Tab":
			_check("overhead shows no hands", not _game._hud.hands.visible)
		if way != "focus":
			await _tap(key)
		# Still down from before: that starts nothing.
		await _seconds(0.3)
		_check("and it stays ended", _stock.shelf(shelf).units == units)
		_down(MOUSE_BUTTON_LEFT, false)
		await _frames(2)


func _test_paused() -> void:
	var shelf := _last(&"dry_shelf")
	await _aim_display(shelf)
	_world.clock.toggle_pause()
	var units := _stock.shelf(shelf).units
	_down(MOUSE_BUTTON_RIGHT, true)
	await _seconds(0.6)
	_down(MOUSE_BUTTON_RIGHT, false)
	_check("hands work while paused", _world.clock.paused and _stock.shelf(shelf).units > units)
	_world.clock.toggle_pause()


func _test_computer() -> void:
	var screens := _game._computers
	var desk := _find(&"computer_desk")
	_check("boxes in both hands", _stock.held(LEFT) != null and _stock.held(RIGHT) != null)
	await _walk_to_desk(desk)
	_check("hint: " + _hands.hint, _hands.hint == "F or click: use computer")
	await _tap(KEY_F)
	_check("F sits down", screens.is_in_use())
	await _frames(20)
	_check("held boxes are out of the way", not _hands.held_node(LEFT).visible and not _game._hud.is_shown())
	await _tap(KEY_ESCAPE)
	_check("Esc stands up", not screens.is_in_use() and _game.player.is_active() and _game._hud.is_shown())
	await _frames(20)

	for button: MouseButton in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		await _walk_to_desk(desk)
		await _click(button)
		_check("a click sits down (button %d)" % button, screens.is_in_use())
		await _frames(20)
		if button == MOUSE_BUTTON_LEFT:
			_key(KEY_W, true)
			await _frames(2)
			_check("W stands up", not screens.is_in_use())
			_key(KEY_W, false)
		else:
			await _tap(KEY_TAB)
			_check("Tab stands up, to overhead", not screens.is_in_use() and _game.is_overhead)
			await _tap(KEY_TAB)
		await _frames(30)

	# The click that leaves does nothing else, though a box is aimed at behind the screen.
	await _aim_box(_floor_boxes()[0])
	await _empty_hand(RIGHT)
	await _walk_to_desk(desk)
	await _tap(KEY_F)
	await _frames(20)
	var held := [_stock.held(LEFT), _stock.held(RIGHT)]
	var boxes := _floor_boxes().size()
	_screen_button(Vector2(2, 2), MOUSE_BUTTON_RIGHT, true)
	await _frames(2)
	_screen_button(Vector2(2, 2), MOUSE_BUTTON_RIGHT, false)
	await _frames(3)
	_check("the click that leaves moves nothing", not screens.is_in_use() and held == [_stock.held(LEFT),
			_stock.held(RIGHT)] and boxes == _floor_boxes().size() and _hands.hold(RIGHT) == Hands.Hold.NONE)
	await _frames(20)


## Order at the computer, take the delivery, fill a shelf.
func _test_order_to_shelf() -> void:
	await _empty_hands()
	var screens := _game._computers
	var desk := _find(&"computer_desk")
	await _walk_to_desk(desk)
	await _tap(KEY_F)
	await _frames(20)
	var app := screens.desktop.orders
	app.scroll_box().ensure_control_visible(app.entry(&"soup"))
	await _frames(2)
	for i: int in 2:
		await _screen_click(app.entry(&"soup").get_global_rect().get_center() - Vector2(100, 30))
	await _screen_click(app.order_button().get_global_rect().get_center())
	_check("ordered soup", _stock.orders().size() == 1 and _stock.orders()[0].product_id == &"soup")
	var known := _floor_boxes().map(func(box: Stock.Box) -> int: return box.id)
	for i: int in 2000:
		if _stock.orders().is_empty():
			break
		_world.advance(1.0)
	var arrived := _floor_boxes().filter(func(box: Stock.Box) -> bool: return not known.has(box.id))
	_check("it arrives, stacked", arrived.size() == 2 and arrived[0].spot == arrived[1].spot
			and arrived[1].stack == arrived[0].stack + 1)
	_check("toast: " + _game._hud._toast.text, _game._hud._toast.text == "Delivery: 2 boxes")
	_check("seen at the computer", screens.is_in_use() and _game._hud._toast.is_visible_in_tree()
			and _game._hud._toast.modulate.a > 0.9)
	await _frames(2)
	_check("clear of the screen's buttons %s" % _toast_covers(), _toast_covers().is_empty())
	await _tap(KEY_ESCAPE)
	await _frames(20)
	_check("toasts go back to their place", _game._hud._toast.offset_top == Hud.TOAST_TOP)
	await _frames(3)
	var top: int = arrived[1].id
	_check("can aim at the delivery", await _aim_box(arrived[0]))
	await _click(MOUSE_BUTTON_LEFT)
	_check("took the soup off the top, though aimed at the bottom", _stock.held(LEFT) != null
			and _stock.held(LEFT).id == top)
	var shelf := _place(&"dry_shelf", Vector2(21.0, 23.5), 0)
	await _aim_display(shelf)
	_down(MOUSE_BUTTON_LEFT, true)
	await _seconds(5.2)
	_down(MOUSE_BUTTON_LEFT, false)
	_check("the shelf is full of soup", _stock.shelf(shelf).product_id == &"soup" and _stock.shelf(shelf).units == 24
			and _stock.held(LEFT) == null)


## A delivery stacks to the top; a box clicked onto such a stack goes beside it.
func _test_full_stack() -> void:
	await _empty_hands()
	var height := StockTuning.STACK_HEIGHT
	var known := _floor_boxes().map(func(box: Stock.Box) -> int: return box.id)
	_stock.order(&"cola", height + 1)
	for i: int in 2000:
		if _stock.orders().is_empty():
			break
		_world.advance(1.0)
	var new := _floor_boxes().filter(func(box: Stock.Box) -> bool: return not known.has(box.id))
	var full := new.filter(func(box: Stock.Box) -> bool: return box.stack == height - 1)
	_check("a full stack was delivered", not full.is_empty())
	var spot: Vector2 = full[0].spot
	var spare: Stock.Box = new.filter(func(box: Stock.Box) -> bool: return box.spot != spot)[0]
	await _aim_box(spare)
	await _click(MOUSE_BUTTON_LEFT)
	_check("can aim at the full stack", _stock.held(LEFT) != null and await _aim_box(full[0]))
	var check := _stock.check_drop(LEFT, 0, 0, spot)
	_check("the outline shows where it goes instead %s" % check.spot, check.ok and check.spot != spot
			and _landing_at(check.spot, check.stack))
	var held := _stock.held(LEFT).id
	await _click(MOUSE_BUTTON_LEFT)
	_check("and it goes there", _stock.held(LEFT) == null and _box(held).spot == check.spot
			and _box(held).stack == check.stack and _hands.tip != "That hand is full")


func _test_shapes() -> void:
	var table := _place(&"furniture_display", Vector2(19.0, 19.5), 0)
	var view := _game._stock_views[0]
	for pair: Array in [[&"chair", GoodsMeshes.Shape.CHAIR], [&"side_table", GoodsMeshes.Shape.TABLE],
			[&"lamp", GoodsMeshes.Shape.LAMP]]:
		_stock.set_product(table, pair[0])
		_stock.shelf(table).units = 2
		_stock.shelf_changed.emit(table)
		_check("%s has its own shape" % pair[0], view.goods_mesh(table) == GoodsMeshes.item(pair[1]))
	var built := 0
	for id: StringName in GoodsMeshes.PRODUCT_SHAPES:
		if _stock.products.has(id) and GoodsMeshes.item(GoodsMeshes.PRODUCT_SHAPES[id]).get_surface_count() > 0:
			built += 1
	_check("every shaped product exists and has a mesh (%d)" % built, built == GoodsMeshes.PRODUCT_SHAPES.size())


## Tests that start from a new game each. `-- --only=name` runs one of them alone.
const FRESH: Array[StringName] = [&"through_walls", &"no_room", &"many_boxes", &"goods_groups"]


func _new_game() -> void:
	if _game != null:
		remove_child(_game)
		_game.free()
		for action: StringName in InputMap.get_actions():
			Input.action_release(action)
	_game = GAME.instantiate()
	_game.settings_path = ""
	add_child(_game)
	_hands = _game._hands
	_world = _game.world
	# No shoppers: they would buy off the shelves under the tests.
	_world.shop.arrivals = false
	_grid = _world.grids[0]
	_stock = _world.stock
	get_tree().root.size = Vector2i(1280, 720)
	await _frames(10)


## Orders this many boxes and brings them in.
func _deliver(product: StringName, count: int) -> void:
	_world.money.earn(100000000000, &"test")
	while count > 0:
		_stock.order(product, mini(count, StockTuning.ORDER_MAX_BOXES))
		count -= StockTuning.ORDER_MAX_BOXES
	for i: int in 60:
		_world.advance(1.0)
	await _frames(3)


## Moves a box from the floor to a spot, through the hands' own sim calls.
func _carry_box(box: Stock.Box, spot: Vector2) -> bool:
	return _stock.take(LEFT, box.id).ok and _stock.drop(LEFT, 0, 0, spot).ok


## Aims all over the near face of a wall that hides a box, and counts the aims that reach it.
## `way` points from the box through the wall to where the player stands.
func _sweep_wall(box: Stock.Box, wall_at: float, way: Vector2, what: String) -> void:
	var side := Vector2(-way.y, way.x)
	var base := box.spot + way * (wall_at + 0.05)
	var named := 0
	var tries := 0
	var clicked := false
	for distance: float in [0.4, 0.7, 1.0, 1.5]:
		for along: float in [-0.3, -0.15, 0.0, 0.15, 0.3]:
			for height: float in [0.03, 0.15, 0.3, 0.42]:
				var at := base + side * along
				var from := at + way * distance
				tries += 1
				await _aim(from, Vector3(at.x, height, at.y))
				if _hands.aim.box != null or _game._hud.hands.aimed_text() != "":
					named += 1
					if not clicked:
						clicked = true
						await _click(MOUSE_BUTTON_LEFT)
						_check("%s: a click takes nothing through it" % what, _stock.held(LEFT) == null)
						if _stock.held(LEFT) != null:
							_stock.drop(LEFT, 0, 0, box.spot)
	_check("%s: no box named through it (%d of %d aims)" % [what, named, tries], named == 0)


## From inside the back room, past the desk, at a box on the delivery spot behind the wall on x = 28.
func _sweep_back_room(box: Stock.Box) -> void:
	var named := 0
	var tries := 0
	for from: Vector2 in [Vector2(27.65, 20.6), Vector2(27.4, 20.4), Vector2(27.7, 20.3), Vector2(27.5, 20.8)]:
		for along: float in [19.55, 19.65, 19.75, 19.85, 19.95]:
			for height: float in [0.03, 0.15, 0.3, 0.6]:
				tries += 1
				await _aim(from, Vector3(27.95, height, along))
				if _hands.aim.box != null or _game._hud.hands.aimed_text() != "":
					named += 1
	_check("back room wall: no box named through it (%d of %d aims)" % [named, tries], named == 0)


func _test_through_walls() -> void:
	# A wall along X on the line y = 28, and one along Y on x = 26.
	_world.build.place_walls(0, 0, _edges_along(40, 48, 56, Edges.NORTH))
	_world.build.place_walls(0, 0, _edges_along(53, 60, 52, Edges.WEST))
	var boxes := _floor_boxes()
	_check("boxes moved beside the walls", _carry_box(boxes[0], Vector2(22.25, 27.75))
			and _carry_box(boxes[1], Vector2(26.25, 27.75)) and _carry_box(boxes[2], Vector2(28.25, 19.75)))
	await _frames(3)
	boxes = _floor_boxes()
	var north := _box_near(Vector2(22.25, 27.75))
	await _sweep_wall(north, 0.25, Vector2(0.0, 1.0), "wall along X")
	await _sweep_wall(_box_near(Vector2(26.25, 27.75)), 0.25, Vector2(-1.0, 0.0), "wall along Y")
	await _sweep_back_room(_box_near(Vector2(28.25, 19.75)))

	# Holding a box, the stack behind the wall is not one to put it on.
	_check("took the box by the back room", _stock.take(LEFT, _box_near(Vector2(28.25, 19.75)).id).ok)
	var offers := 0
	for height: float in [0.03, 0.15, 0.3]:
		await _aim(Vector2(22.25, 29.0), Vector3(22.25, height, 28.05))
		if _hands.aim.box != null or _hands.hint.contains("on top"):
			offers += 1
	_check("no putting a box on one behind a wall (%d)" % offers, offers == 0)
	await _click(MOUSE_BUTTON_LEFT)
	_check("and a click leaves that stack alone", _stack_height(north.spot) == 1)

	# The margin is still generous from the box's own side: a hand's width beside it picks it.
	var picked := 0
	for side: float in [-0.28, 0.28]:
		await _aim(Vector2(22.25, 26.6), Vector3(22.25 + side, 0.34, 27.75))
		picked += 1 if _hands.aim.box != null and _hands.aim.box.id == north.id else 0
	_check("aiming just beside a box still picks it (%d of 2)" % picked, picked == 2)


func _edges_along(from: int, to: int, line: int, side: int) -> Array[Vector3i]:
	var edges: Array[Vector3i] = []
	for i: int in range(from, to):
		edges.append(Vector3i(i, line, 0) if side == Edges.NORTH else Vector3i(line, i, 1))
	return edges


func _box_near(spot: Vector2) -> Stock.Box:
	var best: Stock.Box
	for box: Stock.Box in _floor_boxes():
		if best == null or box.spot.distance_to(spot) < best.spot.distance_to(spot):
			best = box
	return best


func _stack_height(spot: Vector2) -> int:
	return _floor_boxes().filter(func(box: Stock.Box) -> bool: return box.spot.is_equal_approx(spot)).size()


func _test_no_room() -> void:
	await _deliver(&"cola", 200)
	var middle := Vector2(22.25, 28.25)
	# Fill every spot around it to the top, and well around those.
	var placed := 0
	for offset: Vector2 in [Vector2.ZERO, Vector2(0, -1), Vector2(-1, 0), Vector2(1, 0), Vector2(0, 1)]:
		for box: Stock.Box in _stock.boxes():
			if box.hand != Stock.NO_HAND or box.spot.distance_to(middle) < 3.5:
				continue
			if not _carry_box(box, middle + offset):
				_stock.drop(LEFT, 0, 0, Vector2(29.0, 24.0))
				break
			placed += 1
	if _stock.held(LEFT) == null:
		_stock.take(LEFT, _box_near(Vector2(29.0, 20.0)).id)
	_check("a field of full stacks (%d moved), a box in hand" % placed, _stack_height(middle) == StockTuning.STACK_HEIGHT
			and _stock.check_drop(LEFT, 0, 0, middle).reason == Stock.NO_ROOM)
	var top := StockTuning.STACK_HEIGHT * GoodsMeshes.BOX.y
	await _aim(middle + Vector2(0.0, 1.0), Vector3(middle.x, top - 0.02, middle.y))
	_check("aims at a stack with full ones all round", _hands.aim.box != null
			and _hands.aim.box.spot.distance_to(middle) < 0.8
			and _stock.check_drop(LEFT, 0, 0, _hands.aim.box.spot).reason == Stock.NO_ROOM)
	_check("the hint offers nothing on top: '%s'" % _hands.hint, not _hands.hint.contains("Left click: put box"))
	_check("and says there is no room: '%s'" % _hands.tip, _hands.tip == Stock.NO_ROOM)
	await _click(MOUSE_BUTTON_LEFT)
	_check("a click is refused the same way: '%s'" % _hands.tip, _hands.tip == Stock.NO_ROOM and _stock.held(LEFT) != null)


func _look_micros() -> float:
	var start := Time.get_ticks_usec()
	for i: int in 400:
		_hands._look()
	return (Time.get_ticks_usec() - start) / 400.0


func _test_many_boxes() -> void:
	await _aim_box(_floor_boxes()[0])
	var few := _look_micros()
	await _deliver(&"cola", 1000)
	await _aim(Vector2(22.0, 23.0), Vector3(22.0, 0.3, 21.5))
	var count := _floor_boxes().size()
	var far := _look_micros()
	_check("looking costs about the same with %d boxes (%.0f us, %.0f us with three)" % [count, far, few],
			count > 900 and far < few + 150.0)
	# And boxes are still found, as they are taken and put down.
	var box := _floor_boxes()[0]
	_check("one is still aimed at", await _aim_box(box) or _hands.aim.box != null)
	var aimed := _hands.aim.box.id
	await _click(MOUSE_BUTTON_LEFT)
	_check("and taken", _stock.held(LEFT) != null and _stock.held(LEFT).id == aimed)
	await _aim(Vector2(22.0, 23.0), Vector3(22.0, 0.0, 21.5))
	await _click(MOUSE_BUTTON_LEFT)
	var put := _box_near(Vector2(22.0, 21.5))
	await _aim(Vector2(22.0, 23.0), Vector3(put.spot.x, 0.2, put.spot.y))
	_check("and found where it was put", _hands.aim.box != null and _hands.aim.box.id == aimed)


func _test_goods_groups() -> void:
	await _deliver(&"crisps", 40)
	var view := _game._stock_views[0]
	var shelves: Array[int] = []
	for i: int in 20:
		var check := _world.build.place_object(0, 0, &"dry_shelf", Vector2i((i % 5) * 4 + 38, (i / 5) * 2 + 52), 0)
		if check.ok:
			shelves.append(check.object_id)
	var nodes: int = view.get_child_count()
	var spare := _floor_boxes()
	for i: int in shelves.size():
		if _stock.take(LEFT, spare[i].id).ok:
			_stock.set_product(shelves[i], &"crisps")
			_stock.fill(LEFT, shelves[i], 100.0)
	await _frames(3)
	var added: int = view.get_child_count() - nodes
	_check("%d filled shelves add few nodes (%d)" % [shelves.size(), added], shelves.size() == 20 and added <= 8)

	var first := shelves[0]
	var slots: int = view.goods_slots(first)
	_check("a full shelf shows every slot (%d)" % view.goods_shown(first), view.goods_shown(first) == slots)
	var before: PackedVector3Array = view.goods_spots(first)
	_check("moved", _world.build.move_object(0, first, 0, Vector2i(40, 36), 0).ok)
	var after: PackedVector3Array = view.goods_spots(first)
	_check("its goods move with it", after.size() == slots and after[0].distance_to(before[0]) > 3.0
			and view.goods_shown(shelves[1]) == slots)
	_check("sold", _world.build.remove_object(0, first).ok)
	_check("and its goods go", view.goods_shown(first) == 0 and view.goods_shown(shelves[1]) == slots)

	# One unit on an empty shelf, then another product, then none.
	var second := shelves[1]
	_stock.set_product(second, &"")
	await _frames(2)
	_check("cleared draws empty", view.goods_shown(second) == 0)
	_check("and the others stay", view.goods_shown(shelves[2]) == slots)
	var crisps := _box_near(Vector2(22.0, 22.0))
	_stock.take(LEFT, crisps.id) if _stock.held(LEFT) == null else null
	var product := _stock.held(LEFT).product_id
	_stock.fill(LEFT, second, 0.3)
	_check("filling starts showing it (%d)" % view.goods_shown(second), view.goods_shown(second) >= 1
			and view.goods_shown(second) < slots and view.goods_mesh(second) != null and product != &"")
	var micros := Time.get_ticks_usec()
	for i: int in 200:
		_stock.shelf_changed.emit(shelves[5])
	var each := (Time.get_ticks_usec() - micros) / 200.0
	_check("a unit more on a shelf in a full group is cheap (%.0f us)" % each, each < 150.0)

	# The other shapes of one display, and a level upstairs.
	var table := _place(&"furniture_display", Vector2(19.0, 19.5), 0)
	for pair: Array in [[&"chair", GoodsMeshes.Shape.CHAIR], [&"lamp", GoodsMeshes.Shape.LAMP]]:
		await _deliver(pair[0], 1)
		var box: Stock.Box
		for candidate: Stock.Box in _floor_boxes():
			if candidate.product_id == pair[0]:
				box = candidate
		_stock.set_product(table, &"")
		_stock.set_product(table, pair[0])
		if _stock.held(RIGHT) == null and _stock.take(RIGHT, box.id).ok:
			_stock.fill(RIGHT, table, 100.0)
		_check("%s has its own shape" % pair[0], view.goods_mesh(table) == GoodsMeshes.item(pair[1])
				and view.goods_shown(table) > 0)

	var up := _world.build.place_object(0, 2, &"dry_shelf", Vector2i(40, 40), 0)
	_check("a shelf two levels up: %s" % up.reason, up.ok)
	_stock.set_product(up.object_id, &"crisps")
	await _deliver(&"crisps", 1)
	for candidate: Stock.Box in _floor_boxes():
		if candidate.product_id == &"crisps" and _stock.held(LEFT) == null:
			_stock.take(LEFT, candidate.id)
	_stock.fill(LEFT, up.object_id, 100.0)
	_check("is drawn", view.goods_shown(up.object_id) > 0)
	var fresh := StockView.new()
	add_child(fresh)
	fresh.setup(_world, _grid)
	_check("and by a view set up afterwards", fresh.goods_shown(up.object_id) > 0
			and fresh.goods_spots(up.object_id)[0].y > 2.0 * BuildGrid.LEVEL_HEIGHT)
	fresh.queue_free()


# Helpers

func _landing_at(spot: Vector2, stack: int) -> bool:
	var wanted := _grid.get_transform() * Vector3(spot.x, stack * GoodsMeshes.BOX.y, spot.y)
	return _hands.landing().visible and _hands.landing().global_position.distance_to(wanted) < 0.01


## Buttons of the computer's screen that the toast's text lies over.
func _toast_covers() -> PackedStringArray:
	var toast := _game._hud._toast
	var width := toast.get_theme_font(&"font").get_string_size(toast.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			toast.get_theme_font_size(&"font_size")).x
	var rect := toast.get_global_rect()
	var text := Rect2(rect.get_center().x - width * 0.5, rect.position.y, width, rect.size.y)
	var covered := PackedStringArray()
	for button: Button in _game._computers.desktop.find_children("*", "Button", true, false):
		if not button.is_visible_in_tree():
			continue
		var on_screen := button.get_global_rect()
		# Cards scrolled out of the list are cut off by it.
		var scroll := _game._computers.desktop.orders.scroll_box()
		if scroll.is_ancestor_of(button):
			on_screen = on_screen.intersection(scroll.get_global_rect())
			if not on_screen.has_area():
				continue
		var from := _game._computers.screen_to_window(on_screen.position)
		if text.intersects(Rect2(from, _game._computers.screen_to_window(on_screen.end) - from)):
			covered.append(button.text)
	return covered

func _floor_boxes() -> Array[Stock.Box]:
	return _stock.boxes().filter(func(box: Stock.Box) -> bool: return box.hand == Stock.NO_HAND)


func _box(id: int) -> Stock.Box:
	for box: Stock.Box in _stock.boxes():
		if box.id == id:
			return box
	return null


func _find(def_id: StringName) -> int:
	for object: PlacedObject in _grid.get_objects_in(0, Rect2i(Vector2i.ZERO, _grid.size)):
		if object.def_id == def_id:
			return object.id
	return -1


func _last(def_id: StringName) -> int:
	var found := -1
	for object: PlacedObject in _grid.get_objects_in(0, Rect2i(Vector2i.ZERO, _grid.size)):
		if object.def_id == def_id:
			found = maxi(found, object.id)
	return found


## Places furniture with its corner at this spot in grid meters.
func _place(def_id: StringName, corner: Vector2, rotation: int) -> int:
	var check := _world.build.place_object(0, 0, def_id, BuildGrid.cell_at(corner + Vector2.ONE * 0.01), rotation)
	if not check.ok:
		print("could not place %s: %s" % [def_id, check.reason])
	return _last(def_id)


## Stands on a spot in grid meters and looks at (x, height, y).
func _aim(from: Vector2, at: Vector3) -> void:
	var spot := _grid.get_transform() * Vector3(from.x, 0.02, from.y)
	_game.player.teleport(spot, 0.0)
	await _frames(3)
	_turn_to(at)
	await _frames(3)


func _turn_to(at: Vector3) -> void:
	var player := _game.player
	var offset := _grid.get_transform() * at - player.camera.global_position
	var per_count := deg_to_rad(player.sensitivity * player.sensitivity_scale * 0.05)
	var yaw := atan2(-offset.x, -offset.z)
	var pitch := atan2(offset.y, Vector2(offset.x, offset.z).length())
	var now := player.camera.global_rotation
	player.look(Vector2(-wrapf(yaw - now.y, -PI, PI), -(pitch - now.x)) / per_count)


## Looks at a box's stack from wherever it can be seen.
func _aim_box(box: Stock.Box) -> bool:
	var top := (box.stack + 0.5) * GoodsMeshes.BOX.y
	for distance: float in [1.0, 0.8, 1.4]:
		for turn: int in 8:
			var from := box.spot + Vector2(0.0, distance).rotated(turn * PI / 4.0)
			if not _standable(from) or not GameRoot._no_wall_between(_grid, from, box.spot):
				continue
			await _aim(from, Vector3(box.spot.x, top, box.spot.y))
			if _hands.aim.box != null and _hands.aim.box.spot == box.spot:
				return true
	return false


## Room for the body, indoors or out.
func _standable(spot: Vector2) -> bool:
	for x: float in [-0.35, 0.35]:
		for y: float in [-0.35, 0.35]:
			var cell := BuildGrid.cell_at(spot + Vector2(x, y))
			var object_id := _grid.get_object_at(0, cell)
			if object_id != -1 and _world.defs[_grid.get_object(object_id).def_id].blocks_walking:
				return false
	return true


func _aim_display(object_id: int) -> void:
	var object := _grid.get_object(object_id)
	var middle := BuildGrid.rect_of(object.footprint()).get_center()
	await _aim(middle + Vector2(0.0, 1.5), Vector3(middle.x, _world.defs[object.def_id].height * 0.6, middle.y))
	if _hands.aim.display == null or _hands.aim.display.id != object_id:
		_check("aims at %s" % object.def_id, false)


func _walk_to_desk(desk: int) -> void:
	var area := BuildGrid.rect_of(_grid.get_object(desk).footprint())
	var at := Vector2(area.get_center().x - 0.2, area.end.y + 1.5)
	await _aim(at, Vector3(at.x, 1.0, area.get_center().y))
	_key(KEY_W, true)
	await _seconds(0.15)
	_key(KEY_W, false)
	await _seconds(0.4)
	_turn_to(Vector3(area.get_center().x - 0.2, 0.95, area.get_center().y))
	await _frames(3)


func _take_any(hand: Stock.Hand) -> void:
	await _aim_box(_floor_boxes()[0])
	await _click(MOUSE_BUTTON_LEFT if hand == LEFT else MOUSE_BUTTON_RIGHT)
	_check("took a box", _stock.held(hand) != null)


func _empty_hand(hand: Stock.Hand) -> void:
	if _stock.held(hand) == null:
		return
	for x: float in [23.0, 22.0, 21.0, 20.0]:
		await _aim(Vector2(x, 22.6), Vector3(x, 0.0, 21.3))
		await _click(MOUSE_BUTTON_LEFT if hand == LEFT else MOUSE_BUTTON_RIGHT)
		if _stock.held(hand) == null:
			return


func _empty_hands() -> void:
	await _empty_hand(LEFT)
	await _empty_hand(RIGHT)


func _targets() -> String:
	return _game._hud._targets.text.strip_edges().trim_prefix("> ")


func _down(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = get_viewport().get_final_transform() * (get_viewport().get_visible_rect().size * 0.5)
	event.global_position = event.position
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _click(button: MouseButton) -> void:
	_down(button, true)
	await _frames(2)
	_down(button, false)
	await _frames(3)


func _screen_button(at: Vector2, button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = at
	event.global_position = at
	get_viewport().push_input(event, true)


## A left click on a point of the computer's desktop, through the window as the mouse does.
func _screen_click(point: Vector2) -> void:
	var at := _game._computers.screen_to_window(point)
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	get_viewport().push_input(motion, true)
	_screen_button(at, MOUSE_BUTTON_LEFT, true)
	_screen_button(at, MOUSE_BUTTON_LEFT, false)
	await _frames(3)


func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(code: Key) -> void:
	_key(code, true)
	await _frames(2)
	_key(code, false)
	await _frames(2)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
		await get_tree().process_frame


func _seconds(seconds: float) -> void:
	await _frames(roundi(seconds * 60.0))


func _check(what: String, ok: bool) -> void:
	if not ok:
		_failures += 1
	print("%s %s" % ["ok  " if ok else "FAIL", what])
