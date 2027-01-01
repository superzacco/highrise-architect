extends Node
## Headless checks of the people and the till in the real game, driven with real input events:
##   godot --headless --fixed-fps 60 --path . res://view/till_test.tscn
## Prints a line per check and exits with code 1 if any failed.

const GAME := preload("res://view/game.tscn")
const LEFT := Stock.Hand.LEFT
const RIGHT := Stock.Hand.RIGHT
## Behind the starting till, and a place in the shop away from it. Grid meters.
const BEHIND := Vector2(26.3, 23.55)
const AWAY := Vector2(21.0, 22.5)

var _game: GameRoot
var _world: World
var _grid: BuildGrid
var _shop: Shop
var _work: TillWork
var _view: TillView
var _people: PeopleView
var _till := -1
var _failures := 0


func _ready() -> void:
	get_tree().create_timer(600.0, true, false, true).timeout.connect(get_tree().quit.bind(1))
	_game = GAME.instantiate()
	_game.settings_path = ""
	add_child(_game)
	_world = _game.world
	_world.rng.seed = 7
	_grid = _world.grids[0]
	_shop = _world.shop
	_shop.arrivals = false
	if _game.get(&"_till_work") == null:
		print("FAIL the people and till views are not wired into view/game.gd, so nothing was tested")
		get_tree().quit(1)
		return
	_work = _game._till_work
	_view = _game._till_view
	_people = _game._people_view
	for object: PlacedObject in _grid.get_objects_in(0, Rect2i(Vector2i.ZERO, _grid.size)):
		if object.def_id == &"till":
			_till = object.id
	get_tree().root.size = Vector2i(1280, 720)
	_run.call_deferred()


func _run() -> void:
	await _frames(10)
	_stock_up()
	await _test_people()
	await _test_card()
	await _test_boxes_in_hands()
	await _test_cash()
	await _test_walk_away()
	await _test_build_and_computer()
	await _test_fast()
	await _test_sold_mid_sale()
	await _test_far_behind()
	await _test_carried_till()
	await _test_long_names()
	await _test_walls()
	await _test_two_tills()
	await _test_many_items()
	await _test_moved_till()
	await _test_turning()
	await _test_small_things()
	await _test_resize_at_computer()
	await _test_far_grid()
	await _test_many()
	print("RESULT: %s (%d failed)" % ["PASS" if _failures == 0 else "FAIL", _failures])
	get_tree().quit(1 if _failures > 0 else 0)


## The starting shelf with crisps and a fridge with cola beside it.
func _stock_up() -> void:
	var stock := _world.stock
	var shelf := _find(&"dry_shelf")
	var crisps: Stock.Box = stock.boxes()[0]
	stock.take(LEFT, crisps.id)
	stock.fill(LEFT, shelf, 60.0)
	_world.money.earn(100000, &"test")
	_world.build.place_object(0, 0, &"drinks_fridge", BuildGrid.cell_at(Vector2(20.0, 19.1)), 0)
	var fridge := _find(&"drinks_fridge")
	stock.set_product(fridge, &"cola")
	stock.order(&"cola", 1)
	for i: int in 300:
		_world.tick()
	for box: Stock.Box in stock.boxes():
		if box.product_id == &"cola":
			stock.take(LEFT, box.id)
			break
	stock.fill(LEFT, fridge, 60.0)
	_check("the shop is stocked", stock.shelf(shelf).units > 0 and stock.shelf(fridge).units > 0)


func _test_people() -> void:
	_check("there is one till", _till >= 0 and _view.till_ids() == ([_till] as Array[int]))
	var id := _customer(false, [&"crisps", &"cola"])
	await _frames(3)
	_check("a new customer is drawn", _people.drawn_count() == 1)
	_game.world.clock.set_speed(1)
	var row := _world.people.row_of(id)
	await _frames(30)
	var walked: Vector2 = _people.image(&"spots").get_pixel(row, 0).r * Vector2.RIGHT \
			+ _people.image(&"spots").get_pixel(row, 0).g * Vector2.DOWN
	_check("the picture follows the sim", walked.distance_to(_world.people.spots[row]) < 0.001)
	var blends: Array[float] = []
	for i: int in 8:
		await _frames(1)
		blends.append(_people.blend)
	_check("blends between ticks: %s" % [blends.slice(0, 4)], blends.max() - blends.min() > 0.3)
	_world.clock.toggle_pause()
	await _frames(2)
	var frozen := _people.blend
	var uploads := _people.uploads
	await _frames(20)
	_check("still while paused", _people.blend == frozen and _people.uploads == uploads)
	_world.clock.toggle_pause()
	_people.top_level_shown = -1
	_check("hidden levels aren't drawn", _people.drawn_count() == 0)
	_people.top_level_shown = PeopleView.ALL_LEVELS
	_check("nothing carried yet", _people.carried(id) == 0)
	await _until(func() -> bool: return not _shop.customer(id).basket.is_empty(), 3000)
	_check("goods in hand once taken: %d" % _people.carried(id), _people.carried(id) > 0)
	await _serve_all()


func _test_card() -> void:
	await _stand(BEHIND)
	var id := _customer(false, [&"crisps", &"cola"])
	await _until(func() -> bool: return _shop.till(_till).customer_id == id, 4000)
	await _frames(3)
	var till := _shop.till(_till)
	var count := till.items.size()
	_check("items lie on the counter: %d" % count, count >= 2 and _view.counter(_till).items.size() == count)
	_check("the hint says so: " + _work.hint, _work.hint == "Click each item to scan it")
	_check("no waiting line while serving", _work.overlay.waiting_text() == "")
	var money := _world.money.balance
	var expected := 0
	var beeps := _view.beeps
	var shown: Array[String] = []
	var clicks := 0
	while _shop.till(_till).customer_id == id and clicks < 20:
		var aim := _view.item_center(_till, 0)
		# Well off the middle still counts.
		await _look_at(aim + Vector3(0.05, 0.03, 0.0))
		_check_quiet("an item is aimed at", _work.aimed_item >= 0)
		var index := _work.aimed_item
		var price := _shop.check_scan(_till, index).cents
		expected += price
		if clicks == 0:
			_check("named at the crosshair: " + _work.overlay.aimed_text(),
					_work.overlay.aimed_text().contains(BuildPlan.money_text(price)))
			_check("the furniture under it isn't a target", _game.player.interaction.get_selected() == Interaction.NOTHING)
		await _click(MOUSE_BUTTON_LEFT if clicks % 2 == 0 else MOUSE_BUTTON_RIGHT)
		shown.append(_view.display_text(_till))
		clicks += 1
	_check("every click scans one item (%d of %d)" % [clicks, count], clicks == count and _view.beeps == beeps + count)
	_check("card pays by itself", _world.money.balance == money + expected and not _work.overlay.cash_shown())
	_check("the display had name, price and total: %s" % shown[-1].replace("\n", " / "),
			shown[-1].contains("Total " + BuildPlan.money_text(expected)) and shown[-1].contains("Paid by card"))
	await _frames(30)
	_check("nothing left sliding", _view.flights() == 0)
	await _serve_all()


func _test_boxes_in_hands() -> void:
	var stock := _world.stock
	for box: Stock.Box in stock.boxes():
		if stock.held(LEFT) == null:
			stock.take(LEFT, box.id)
		elif stock.held(RIGHT) == null:
			stock.take(RIGHT, box.id)
	_check("both hands full", stock.held(LEFT) != null and stock.held(RIGHT) != null)
	await _stand(BEHIND)
	var id := _customer(false, [&"crisps", &"cola"])
	await _until(func() -> bool: return _shop.till(_till).customer_id == id, 4000)
	await _frames(3)
	var count := _shop.till(_till).items.size()
	await _look_at(_view.item_center(_till, 0))
	await _click(MOUSE_BUTTON_RIGHT)
	_check("right click with a box doesn't scan", _shop.till(_till).items.size() == count)
	if stock.held(RIGHT) == null:
		for box: Stock.Box in stock.boxes():
			if box.hand == Stock.NO_HAND:
				stock.take(RIGHT, box.id)
				break
	await _look_at(_view.item_center(_till, 0))
	await _click(MOUSE_BUTTON_LEFT)
	_check("left click with a box does", _shop.till(_till).items.size() == count - 1
			or _shop.till(_till).customer_id != id)
	_check("and the box stays in the hand", stock.held(LEFT) != null)
	await _serve_all()
	for hand: int in 2:
		if stock.held(hand as Stock.Hand) != null:
			stock.drop(hand as Stock.Hand, 0, 0, Vector2(23.0, 21.0))
	_restock()


func _test_cash() -> void:
	await _stand(BEHIND)
	var id := _customer(true, [&"crisps", &"cola"])
	await _until(func() -> bool: return _shop.till(_till).customer_id == id, 4000)
	await _scan_by_clicks()
	var till := _shop.till(_till)
	_check("change is asked for: %d from %d" % [till.change_due, till.cash_given],
			till.customer_id == id and till.change_due > 0 and _work.overlay.cash_shown())
	_check("hint: " + _work.hint, _work.hint == "1-7 give change    Backspace take back")
	_check("the till under the money is not a target", _game.player.interaction.get_selected() == Interaction.NOTHING)
	_shop.customer(id)._deadline = _world.clock.ticks + 40
	await _key(KEY_7)
	await _key(KEY_7)
	_check("each press adds one", _work.counted() == 10)
	_check("counting keeps them waiting", _shop.customer(id)._deadline > _world.clock.ticks + 40)
	await _key(KEY_BACKSPACE)
	_check("Backspace takes the last back", _work.counted() == 5)
	await _click(MOUSE_BUTTON_RIGHT)
	_check("so does right click", _work.counted() == 0)
	await _key(KEY_1)
	while _work.counted() <= till.change_due and till.customer_id == id:
		await _key(KEY_1)
	_check("too much is shown, not handed over (%d)" % _work.counted(), till.customer_id == id
			and _work.counted() > till.change_due)
	while _work.counted() > 0:
		await _key(KEY_BACKSPACE)
	var money := _world.money.balance
	var total := till.total
	var presses := await _give(till.change_due)
	_check("handed over the moment it is exact, after %d presses" % presses, _shop.customer(id) == null
			or _shop.customer(id).state == Shop.State.LEAVING)
	_check("and paid for", _world.money.balance == money + total and not _work.overlay.cash_shown())
	_check("the display says paid: " + _view.display_text(_till).replace("\n", " / "),
			_view.display_text(_till).ends_with("Paid"))
	await _serve_all()


func _test_walk_away() -> void:
	await _stand(BEHIND)
	var id := _customer(true, [&"crisps", &"cola"])
	await _until(func() -> bool: return _shop.till(_till).customer_id == id, 4000)
	await _frames(3)
	await _look_at(_view.item_center(_till, 0))
	var before := _shop.till(_till).items.size()
	await _click(MOUSE_BUTTON_LEFT)
	await _stand(AWAY)
	_check("away, the waiting line shows: " + _work.overlay.waiting_text(),
			_work.overlay.waiting_text() == "Till: 1 waiting")
	await _stand(BEHIND)
	_check("back, the rest still lie there", _shop.till(_till).items.size() == before - 1
			and _view.counter(_till).items.size() == before - 1)
	await _scan_by_clicks()
	var till := _shop.till(_till)
	await _key(KEY_4)
	var counted := _work.counted()
	await _stand(AWAY)
	_check("away, no money on screen", not _work.overlay.cash_shown())
	await _key(KEY_4)
	_check("and the number keys do nothing", till.customer_id == id)
	await _stand(BEHIND)
	_check("back, what was counted is still there", _work.counted() == counted and counted == 100)
	# From the customer's side of the counter.
	await _stand(Vector2(26.3, 25.5))
	_check("the wrong side doesn't serve", _work.at_till == -1 and not _work.overlay.cash_shown())
	await _stand(BEHIND)
	await _key(KEY_BACKSPACE)
	await _give(till.change_due)
	await _serve_all()


func _test_build_and_computer() -> void:
	await _stand(BEHIND)
	var id := _customer(true, [&"crisps"])
	await _until(func() -> bool: return _shop.till(_till).customer_id == id, 4000)
	await _scan_by_clicks()
	await _key(KEY_B)
	_check("build mode", _game.tool.build_mode)
	_check("no money in build mode", not _work.overlay.cash_shown() and _work.hint == "")
	await _key(KEY_3)
	_check("3 opens a build tab", _game._hud.bar.open_tab != -1 and _shop.till(_till).customer_id == id)
	_check("the waiting line shows while building", _work.overlay.waiting_text() == "Till: 1 waiting")
	await _key(KEY_B)
	_check("out of build mode, the money is back", _work.overlay.cash_shown())
	await _key(KEY_TAB)
	_check("overhead shows the line and no money", _work.overlay.waiting_text() == "Till: 1 waiting"
			and not _work.overlay.cash_shown())
	await _key(KEY_TAB)
	await _frames(40)

	var desk := _find(&"computer_desk")
	_game._computers.try_enter(0, desk)
	# A desk out of reach can still be sat at through the call; only the till's answer matters here.
	await _frames(20)
	_check("at the computer", _game._computers.is_in_use())
	await _key(KEY_1)
	_check("keys don't count money there", _work.counted() == 0 and not _work.overlay.cash_shown())
	_check("the waiting line shows there", _work.overlay.waiting_text() == "Till: 1 waiting")
	_check("inside the desktop, off its buttons", _work.overlay._waiting.position.x > 200.0
			and _work.overlay._waiting.position.y < 60.0)
	_game._computers.leave()
	await _frames(20)
	await _serve_all()


func _test_fast() -> void:
	await _stand(BEHIND)
	_restock()
	var ids: Array[int] = []
	for i: int in 4:
		var wants: Array[StringName] = [&"crisps" if i % 2 == 0 else &"cola"]
		ids.append(_customer(i == 1, wants))
	_world.clock.set_speed(8)
	var served := 0
	var longest := 0
	for step: int in 4000:
		var till := _shop.till(_till)
		if till.customer_id >= 0:
			if not till.items.is_empty():
				await _look_at(_view.item_center(_till, 0))
				await _click(MOUSE_BUTTON_LEFT)
			elif till.cash_given > 0:
				await _give(till.change_due)
		longest = maxi(longest, till.queue.size())
		served = 0
		for id: int in ids:
			var c := _shop.customer(id)
			served += 1 if c == null or c.state == Shop.State.LEAVING else 0
		if served == ids.size():
			break
		await _frames(1)
	_check("four served at 8x (%d, longest line %d)" % [served, longest], served == 4)
	_world.clock.set_speed(1)
	await _serve_all()


func _test_sold_mid_sale() -> void:
	_restock()
	await _stand(BEHIND)
	var id := _customer(true, [&"crisps", &"cola"])
	await _until(func() -> bool: return _shop.till(_till).customer_id == id, 4000)
	await _frames(3)
	await _look_at(_view.item_center(_till, 0))
	await _click(MOUSE_BUTTON_LEFT)
	_world.build.bulldoze(0, 0, _grid.get_object(_till).footprint())
	await _frames(10)
	_check("the counter is cleared away", _view.till_ids().is_empty() and _work.at_till == -1)
	_check("nothing left on screen", not _work.overlay.cash_shown() and _work.overlay.waiting_text() == ""
			and _work.hint == "" and _work.overlay.aimed_text() == "")
	await _click(MOUSE_BUTTON_LEFT)
	await _key(KEY_1)
	_world.build.place_object(0, 0, &"till", Vector2i(51, 48), 0)
	_till = _find(&"till")
	await _frames(5)
	_check("a new till gets a counter", _view.till_ids() == ([_till] as Array[int]))


func _test_many() -> void:
	var people := _world.people
	var random := RandomNumberGenerator.new()
	random.seed = 1
	_shop.arrivals = false
	for i: int in 5000:
		var corner := Vector2i(random.randi_range(80, 112), random.randi_range(80, 100))
		var id := people.add(People.Kind.CUSTOMER, 0, 0, corner, 1.4)
		people.follow(id, PackedVector2Array([BuildGrid.corner(corner + Vector2i(random.randi_range(-30, 30), 0))]))
	_world.clock.set_speed(1)
	await _frames(2)
	var worst := 0
	var sum := 0
	const FRAMES := 120
	for i: int in FRAMES:
		# A tick every frame: the dearest case, as at 8x.
		_world.tick()
		var start := Time.get_ticks_usec()
		_people.refresh()
		var took := Time.get_ticks_usec() - start
		worst = maxi(worst, took)
		sum += took
	var mean := sum / float(FRAMES) / 1000.0
	_check("5000 people drawn: %d, refresh %.2f ms mean, %.2f ms worst" % [_people.drawn_count(), mean,
			worst / 1000.0], _people.drawn_count() >= 5000 and mean < 3.0)


func _test_far_behind() -> void:
	_morning()
	var id := await _with(3, false)
	# Back to the wall, as far from the counter as the shop allows.
	await _stand(Vector2(26.3, 22.4))
	await _look_at(_view.item_center(_till, 0))
	_check("1: no tip from far behind: '%s'" % _work.overlay.tip_text(), _work.overlay.tip_text() == "")
	await _click(MOUSE_BUTTON_LEFT)
	_check("1: and the click scans", _shop.till(_till).items.size() == 2)
	await _serve_all()


func _test_carried_till() -> void:
	_morning()
	var id := await _with(3, false)
	await _stand(BEHIND)
	await _key(KEY_B)
	await _look_at(_grid.get_transform() * Vector3(27.2, 0.6, 24.05))
	await _click(MOUSE_BUTTON_LEFT)
	await _frames(3)
	_check("2: the till is picked up", _game.tool.is_holding())
	_check("2: its screen, goods and bag go with it", not _view.counter(_till).node.is_visible_in_tree())
	await _click(MOUSE_BUTTON_RIGHT)
	await _frames(3)
	_check("2: and are back once it is put back", not _game.tool.is_holding()
			and _view.counter(_till).node.is_visible_in_tree())
	await _key(KEY_B)
	await _serve_all()


func _test_long_names() -> void:
	_morning()
	var counter := _view.counter(_till)
	var screen := Vector3.ZERO
	for child: Node in counter.node.get_children():
		var mesh := child as MeshInstance3D
		if mesh != null and mesh != counter.bag:
			screen = mesh.mesh.get_aabb().size
	var spilled: Array[String] = []
	var smallest := 1.0
	for product: ProductDef in _world.stock.products.values():
		_view.set_display(_till, "%s\n$359.00\nTotal $1,359.95\nPaid by card" % product.display_name)
		await _frames(2)
		var text := counter.label.get_aabb().size
		smallest = minf(smallest, counter.label.pixel_size)
		if text.x > screen.x or text.y > screen.y:
			spilled.append("%s %.2f x %.2f" % [product.display_name, text.x, text.y])
	_check("3: every name fits the %.2f x %.2f screen, smallest pixel %.2f mm; spilled %d %s" % [screen.x, screen.y,
			smallest * 1000.0, spilled.size(), spilled.slice(0, 2)], spilled.is_empty() and screen.x > 0.0)


func _test_walls() -> void:
	_morning()
	_world.money.earn(10000000, &"test")
	var id := await _with(3, false)
	var edges: Array[Vector3i] = []
	for x: int in range(50, 56):
		edges.append(Edges.north(Vector2i(x, 47)))
	await _stand(Vector2(26.3, 22.9))
	_check("4: a wall goes up behind the server", _world.build.place_walls(0, 0, edges).ok)
	await _frames(5)
	await _look_at(_view.item_center(_till, 0))
	await _click(MOUSE_BUTTON_LEFT)
	_check("4: nothing is scanned through it", _shop.till(_till).items.size() == 3)
	_world.build.remove_edges(0, 0, edges)
	await _serve_all()
	# A second till with its back to the back room's wall.
	await _stand(AWAY)
	_check("4: a till goes against the wall", _world.build.place_object(0, 0, &"till", Vector2i(51, 44), 0).ok)
	await _frames(3)
	_world.tick()
	var other := _other_till()
	await _stand(Vector2(26.3, 23.5))
	await _look_at(_view.counter(other).node.global_transform * Vector3(0.0, 0.9, 0.3))
	_check("4: and says why it can't be served: '%s'" % _work.overlay.tip_text(),
			_work.overlay.tip_text() == "No room to stand behind this till")
	await _stand(BEHIND)
	await _look_at(_view.counter(_till).node.global_transform * Vector3(0.0, 0.9, 0.0))
	_check("4: a till with room says nothing", _work.overlay.tip_text() == "")
	_world.build.remove_object(0, other)
	await _serve_all()


func _test_two_tills() -> void:
	_morning()
	_world.money.earn(10000000, &"test")
	var cell := _grid.get_object(_till).cell
	_check("5: a second till beside the first", _world.build.place_object(0, 0, &"till", cell - Vector2i(4, 0), 0).ok)
	await _frames(3)
	_world.tick()
	var other := _other_till()
	var a := _customer(false, [&"crisps"])
	var b := _customer(false, [&"crisps"])
	await _until(func() -> bool: return _shop.till(_till).customer_id >= 0 and _shop.till(other).customer_id >= 0, 6000)
	await _frames(3)
	for x: float in [25.25, 25.75]:
		await _stand(Vector2(x, 23.55))
		var far := other if x > 25.5 else _till
		if _shop.till(far).items.is_empty():
			continue
		var before := _shop.till(far).items.size()
		await _look_at(_view.item_center(far, 0))
		_check("5: at x %.2f no tip on the neighbor's goods: '%s'" % [x, _work.overlay.tip_text()],
				_work.overlay.tip_text() == "")
		await _click(MOUSE_BUTTON_LEFT)
		var now := _shop.till(far)
		_check("5: and the click scans there", now.items.size() < before)
	_world.build.remove_object(0, other)
	await _serve_all()


func _test_many_items() -> void:
	for count: int in [20, 40]:
		_morning()
		var id := await _with(count, false)
		await _stand(BEHIND)
		var clicks := 0
		while _shop.till(_till).customer_id == id and clicks < count + 5:
			var aimed := false
			for i: int in _view.counter(_till).items.size():
				if _view.counter(_till).items[i].slot >= 0:
					await _look_at(_view.item_center(_till, i))
					aimed = true
					break
			if not aimed:
				break
			await _click(MOUSE_BUTTON_LEFT)
			clicks += 1
		_check("6: %d items all scanned by clicking (%d clicks)" % [count, clicks], clicks == count
				and _shop.till(_till).customer_id != id)
		await _serve_all()


func _test_moved_till() -> void:
	_morning()
	var id := await _with(1, true)
	await _stand(BEHIND)
	await _scan_by_clicks()
	await _key(KEY_7)
	_check("7: one coin counted", _work.counted() == 5)
	var cell := _grid.get_object(_till).cell
	_check("7: the till moves", _world.build.move_object(0, _till, 0, cell + Vector2i(-1, 0), 0).ok)
	# The sim takes the counter back on its next tick, and calls them up again once they stand there.
	_world.tick()
	_check("7: the counter is taken back", _shop.till(_till).customer_id != id)
	await _frames(3)
	await _until(func() -> bool: return _shop.till(_till).customer_id == id, 4000)
	await _stand(BEHIND)
	await _scan_by_clicks()
	_check("7: counting starts over (%d)" % _work.counted(), _shop.till(_till).customer_id == id
			and _work.counted() == 0)
	await _serve_all()
	_world.build.move_object(0, _till, 0, cell, 0)
	await _frames(3)


func _test_turning() -> void:
	_morning()
	var people := _world.people
	var corner := Vector2i(44, 60)
	var id := people.add(People.Kind.CUSTOMER, 0, 0, corner, 1.4)
	# East, then back to the north-west and south: turns of 135 degrees.
	var path := PackedVector2Array()
	for point: Vector2i in [Vector2i(48, 60), Vector2i(45, 57), Vector2i(45, 61)]:
		path.append(BuildGrid.corner(point))
	people.follow(id, path)
	var turn := 0.0
	var jump := 0.0
	var facing := 0.0
	var leg := 0.0
	var swung := 0.0
	for frame: int in 420:
		await get_tree().process_frame
		var now_facing := _people.shown_facing(id)
		var now_leg := _people.leg_swing(id)
		if frame > 8:
			turn = maxf(turn, absf(wrapf(now_facing - facing, -PI, PI)))
			jump = maxf(jump, absf(now_leg - leg))
			swung = maxf(swung, absf(now_leg))
		facing = now_facing
		leg = now_leg
	_check("8: turns at most %.0f degrees a frame" % rad_to_deg(turn), turn < deg_to_rad(40.0))
	_check("8: legs move at most %.0f degrees a frame" % rad_to_deg(jump), jump < deg_to_rad(15.0))
	_check("8: they do swing (%.0f degrees) and come to rest" % rad_to_deg(swung), swung > deg_to_rad(20.0)
			and absf(leg) < 0.02)
	people.remove(id)


func _test_small_things() -> void:
	_morning()
	await _stand(BEHIND)
	await _look_at(_view.counter(_till).node.global_transform * Vector3(0.0, 0.9, 0.0))
	await _frames(3)
	_check("9: no brackets on your own till between customers",
			_game.player.interaction.get_selected() == Interaction.NOTHING)
	var id := await _with(2, false)
	_check("10: nothing left in the basket once the goods are on the counter (%d)" % _people.carried(id),
			_people.carried(id) == 0)
	var more := _customer(false, [&"crisps"])
	await _until(func() -> bool: return _shop.till(_till).queue.size() == 1, 4000)
	await _stand(BEHIND)
	_check("11: at the till, those behind are counted: '%s'" % _work.overlay.waiting_text(),
			_work.overlay.waiting_text() == "1 more waiting")
	await _look_at(_view.item_center(_till, 0))
	await _click(MOUSE_BUTTON_LEFT)
	_check("9: the display shows the total", _view.display_text(_till).contains("Total $"))
	# Nothing else happens until they give up.
	await _until(func() -> bool: return _shop.till(_till).customer_id != id, 4000)
	await _frames(3)
	var text := _view.display_text(_till)
	_check("9: and not after they gave up: '%s'" % text.replace("\n", " / "), text == "" or text == "Total $0")
	await _serve_all()


func _test_resize_at_computer() -> void:
	_morning()
	var id := await _with(1, false)
	await _stand(AWAY)
	_game._computers.try_enter(0, _find(&"computer_desk"))
	await _frames(30)
	for size: Vector2i in [Vector2i(900, 900), Vector2i(1600, 720), Vector2i(1280, 720)]:
		get_tree().root.size = size
		await _frames(6)
		var view := get_viewport().get_visible_rect().size
		var desk := Vector2(ComputerDesktop.SIZE)
		var drawn := minf(view.x / desk.x, view.y / desk.y) * ComputerScreens.FILL
		var at := (_work.overlay._waiting.position - (view - desk * drawn) * 0.5) / drawn
		# The top bar, past the button and the title.
		_check("9: at %d x %d the line is at %s on the desktop" % [size.x, size.y, at.round()],
				at.x > desk.x * 0.2 and at.x < desk.x * 0.4 and at.y > -2.0 and at.y < ComputerDesktop.TOP)
	_game._computers.leave()
	await _frames(20)
	await _serve_all()


## A grid with a high id is drawn where it is, not where another one is.
func _test_far_grid() -> void:
	var far := BuildGrid.new(40, Vector2i(16, 16), Vector3(100.0, 0.0, 7.0), 0.0, _grid._types)
	_world.grids.append(far)
	_people.refresh()
	var made := _people.image(&"grid_xforms")
	_check("12: grid 40 has its own place", made != null and made.get_height() == 41
			and is_equal_approx(made.get_pixel(3, 40).r, 100.0))
	_world.grids.erase(far)
	_people.refresh()


# Helpers

## Early enough that the shop stays open and patience doesn't run across the closing time.
func _morning() -> void:
	while _world.clock.hour() != 9:
		_world.tick()


## A card or cash customer with exactly this many items on the counter. The basket is filled by hand.
func _with(count: int, cash: bool) -> int:
	_restock()
	var id := _customer(cash, [&"crisps"])
	var c := _shop.customer(id)
	await _until(func() -> bool: return c.state == Shop.State.TO_QUEUE or c.state == Shop.State.QUEUING, 6000)
	c.basket.clear()
	c._items.clear()
	c._prices.clear()
	for i: int in count:
		var product: StringName = &"crisps" if i % 2 == 0 else &"cola"
		c.basket[product] = c.basket.get(product, 0) + 1
		c._items.append(product)
		c._prices.append(250 if i % 2 == 0 else 180)
	await _until(func() -> bool: return _shop.till(_till).customer_id == id, 4000)
	await _frames(3)
	return id


func _other_till() -> int:
	for till_id: int in _view.till_ids():
		if till_id != _till:
			return till_id
	return -1



## Sends in a customer who buys whatever the price.
func _customer(cash: bool, wants: Array[StringName]) -> int:
	var id := _shop.add_customer(wants)
	var c := _shop.customer(id)
	c.pays_cash = cash
	c.budget = 1000000
	return id


func _restock() -> void:
	var stock := _world.stock
	for def_id: StringName in [&"dry_shelf", &"drinks_fridge"]:
		var object_id := _find(def_id)
		var shelf := stock.shelf(object_id)
		var product: StringName = &"crisps" if def_id == &"dry_shelf" else &"cola"
		if stock.shelf(object_id).units >= 12:
			continue
		stock.order(product, 1)
		for i: int in 300:
			_world.tick()
		for box: Stock.Box in stock.boxes():
			if box.product_id == product and box.hand == Stock.NO_HAND:
				stock.take(LEFT, box.id)
				break
		stock.fill(LEFT, shelf.object_id, 60.0)
		if stock.held(LEFT) != null:
			stock.drop(LEFT, 0, 0, Vector2(23.0, 21.0))


## Serves everyone through the sim and runs until the shop is empty.
func _serve_all() -> void:
	for i: int in 6000:
		var till := _shop.till(_till)
		if till != null and till.customer_id >= 0:
			if not till.items.is_empty():
				_view.scan(_till, 0)
			elif till.cash_given > 0:
				_shop.give_change(_till, till.change_due)
		if _world.people.count() == 0:
			break
		_world.tick()
	await _frames(3)


func _scan_by_clicks() -> void:
	await _frames(2)
	for i: int in 30:
		var till := _shop.till(_till)
		if till.items.is_empty():
			break
		await _look_at(_view.item_center(_till, 0))
		await _click(MOUSE_BUTTON_LEFT)
	await _frames(2)


## Counts out this much with the number keys, biggest first. Returns the presses.
func _give(cents: int) -> int:
	var left := cents - _work.counted()
	var presses := 0
	for i: int in TillWork.DENOMINATIONS.size():
		while left >= TillWork.DENOMINATIONS[i]:
			await _key(KEY_1 + i)
			left -= TillWork.DENOMINATIONS[i]
			presses += 1
	return presses


func _find(def_id: StringName) -> int:
	for object: PlacedObject in _grid.get_objects_in(0, Rect2i(Vector2i.ZERO, _grid.size)):
		if object.def_id == def_id:
			return object.id
	return -1


func _stand(spot: Vector2) -> void:
	_game.player.teleport(_grid.get_transform() * Vector3(spot.x, 0.02, spot.y), PI)
	await _frames(4)


func _look_at(at: Vector3) -> void:
	var player := _game.player
	var offset := at - player.camera.global_position
	var per_count := deg_to_rad(player.sensitivity * player.sensitivity_scale * 0.05)
	var yaw := atan2(-offset.x, -offset.z)
	var pitch := atan2(offset.y, Vector2(offset.x, offset.z).length())
	var now := player.camera.global_rotation
	player.look(Vector2(-wrapf(yaw - now.y, -PI, PI), -(pitch - now.x)) / per_count)
	await _frames(2)


func _click(button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = pressed
		event.position = get_viewport().get_final_transform() * (get_viewport().get_visible_rect().size * 0.5)
		event.global_position = event.position
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _frames(1)


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await _frames(1)


func _until(done: Callable, ticks: int) -> void:
	for i: int in ticks:
		if done.call():
			return
		_world.tick()
	_check("happened in time", false)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
		await get_tree().process_frame


func _check(what: String, ok: bool) -> void:
	if not ok:
		_failures += 1
	print("%s %s" % ["ok  " if ok else "FAIL", what])


## Only speaks up when it fails.
func _check_quiet(what: String, ok: bool) -> void:
	if not ok:
		_check(what, ok)
