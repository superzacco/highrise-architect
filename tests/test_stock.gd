extends "res://tests/sim_case.gd"

const L := Stock.Hand.LEFT
const R := Stock.Hand.RIGHT


func test_random_actions_never_make_or_lose_goods() -> void:
	var seen: Dictionary[String, int] = {}
	for seed_value: int in [1, 2, 3]:
		_random_run(seed_value, 450, seen)
	for action: String in ["order", "arrive", "take", "drop", "fill", "sell", "swap", "remove_full", "move_full",
			"bulldoze", "build", "drop_up", "fall"]:
		is_true(seen.get(action, 0) > 0, "the random run did %s" % action)


func test_same_seed_and_actions_give_the_same_boxes() -> void:
	var first: String = _describe(_random_run(5, 350, {}))
	var second: String = _describe(_random_run(5, 350, {}))
	eq(second, first, "replay")


func test_order_refusals_cost_nothing() -> void:
	var world: World = _world()
	var box_cost: int = world.products[&"crisps"].box_cost()
	eq(world.stock.order(&"crisps", 0).reason, Stock.NO_BOXES, "no boxes")
	eq(world.stock.order(&"crisps", -3).reason, Stock.NO_BOXES, "negative")
	eq(world.stock.order(&"moon_rock", 1).reason, Stock.UNKNOWN_PRODUCT, "unknown")
	world.money.pay(world.money.balance - box_cost * 2 + 1, &"test")
	eq(world.stock.order(&"crisps", 2).reason, Builder.NO_MONEY, "one cent short")
	eq(world.stock.orders().size(), 0, "nothing ordered")
	eq(world.money.balance, box_cost * 2 - 1, "nothing paid")
	eq(world.stock.order(&"crisps", 1).cost, box_cost, "cost")
	eq(world.money.balance, box_cost - 1, "paid")


func test_box_and_shelf_refusals() -> void:
	var world: World = _world()
	var shelf: int = _place(world, &"dry_shelf")
	var fridge: int = _place(world, &"drinks_fridge")
	var crate: int = _place(world, &"crate")
	var crisps: Array[int] = _deliver(world, &"crisps", 2)
	var cola: Array[int] = _deliver(world, &"cola", 1)
	eq(world.stock.fill(L, shelf, 1.0).reason, Stock.HAND_EMPTY, "fill with nothing")
	eq(world.stock.drop(L, 0, 0, _inside()).reason, Stock.HAND_EMPTY, "drop nothing")
	eq(world.stock.take(L, 999).reason, Builder.GONE, "no such box")
	is_true(world.stock.take(L, crisps[0]).ok, "take")
	eq(world.stock.take(L, crisps[1]).reason, Stock.HAND_FULL, "hand full")
	eq(world.stock.take(R, crisps[0]).reason, Builder.GONE, "box in the other hand")
	eq(world.stock.drop(L, 7, 0, _inside()).reason, Builder.NO_GRID, "no grid")
	eq(world.stock.drop(L, 0, -1, _inside()).reason, Builder.BELOW_GROUND, "below ground")
	eq(world.stock.drop(L, 0, 1, _inside()).reason, Stock.NO_ROOM, "no floor up there")
	eq(world.stock.fill(L, crate, 1.0).reason, Stock.NOT_A_DISPLAY, "crate")
	eq(world.stock.fill(L, 999, 1.0).reason, Stock.NOT_A_DISPLAY, "nothing there")
	eq(world.stock.fill(L, fridge, 1.0).reason, "Goes on a Dry Shelf", "wrong furniture")
	eq(world.stock.set_product(fridge, &"crisps").reason, "Goes on a Dry Shelf", "wrong product")
	eq(world.stock.set_product(crate, &"crisps").reason, Stock.NOT_A_DISPLAY, "crate product")
	eq(world.stock.set_product(shelf, &"moon_rock").reason, Stock.UNKNOWN_PRODUCT, "unknown product")
	is_true(world.stock.take(R, cola[0]).ok, "take cola")
	var other: StringName = _other_shelf_product(world)
	is_true(world.stock.set_product(shelf, other).ok, "assign")
	eq(world.stock.fill(L, shelf, 1.0).reason, "This holds " + world.products[other].display_name, "other product")
	eq(world.stock.shelf(shelf).units, 0, "nothing moved")
	is_true(world.stock.set_product(shelf, &"").ok, "clear")
	world.stock.fill(L, shelf, 100.0)
	eq(world.stock.held(L), null, "emptied box is gone")
	world.stock.take(L, crisps[1])
	eq(world.stock.fill(L, shelf, 1.0).reason, Stock.SHELF_FULL, "full")


func test_filling_takes_five_seconds_at_any_frame_rate() -> void:
	for rate: int in [7, 30, 60, 144, 1000]:
		var world: World = _world()
		var shelf: int = _place(world, &"dry_shelf")
		world.stock.take(L, _deliver(world, &"crisps", 1)[0])
		var full: int = world.products[&"crisps"].box_units
		var frames: int = 0
		var half: int = -1
		while world.stock.held(L) != null and frames < rate * 10:
			world.stock.fill(L, shelf, 1.0 / rate)
			frames += 1
			if frames == roundi(rate * 2.5):
				half = world.stock.shelf(shelf).units
		eq(frames, ceili(rate * StockTuning.FILL_SECONDS), "frames at %d fps" % rate)
		is_true(absi(half - full / 2) <= 1, "half full half way at %d fps" % rate)
		eq(world.stock.shelf(shelf).units, full, "all in at %d fps" % rate)


func test_partial_work_is_kept_per_shelf_across_hands() -> void:
	var world: World = _world()
	var first: int = _place(world, &"dry_shelf")
	var second: int = _place(world, &"dry_shelf")
	var boxes: Array[int] = _deliver(world, &"crisps", 2)
	world.stock.take(L, boxes[0])
	world.stock.take(R, boxes[1])
	var full: int = world.products[&"crisps"].box_units
	var unit: float = StockTuning.FILL_SECONDS / full
	# 0.6 of a unit each: nothing moves yet.
	eq(world.stock.fill(L, first, unit * 0.6).units, 0, "part of a unit")
	eq(world.stock.fill(L, second, unit * 0.6).units, 0, "the other shelf starts from zero")
	eq(world.stock.check_fill(R, first, unit * 0.6).units, 1, "asking")
	eq(world.stock.check_fill(R, first, unit * 0.6).units, 1, "asking changes nothing")
	eq(world.stock.fill(R, first, unit * 0.6).units, 1, "the other hand finishes it")
	eq(world.stock.fill(R, first, unit * 0.7).units, 0, "0.9 of the next")
	eq(world.stock.fill(R, first, unit * 0.2).units, 1, "and it is done")


func test_both_hands_fill_one_shelf_twice_as_fast() -> void:
	var world: World = _world()
	var shelf: int = _place(world, &"dry_shelf")
	var boxes: Array[int] = _deliver(world, &"crisps", 2)
	world.stock.take(L, boxes[0])
	world.stock.take(R, boxes[1])
	var frames: int = 0
	while world.stock.shelf(shelf).units < world.products[&"crisps"].box_units:
		world.stock.fill(L, shelf, 1.0 / 60.0)
		world.stock.fill(R, shelf, 1.0 / 60.0)
		frames += 1
		if frames > 600:
			break
	eq(frames, ceili(30.0 * StockTuning.FILL_SECONDS), "half the time")
	eq(world.stock.held(L).units + world.stock.held(R).units, world.products[&"crisps"].box_units, "one box used")


func test_delivery_comes_after_an_hour_and_without_a_spot_lands_on_the_sidewalk() -> void:
	var world: World = _world()
	world.stock.order(&"crisps", 6)
	pass_ticks(world, _delivery_ticks() - 1)
	eq(world.stock.boxes().size(), 0, "not yet")
	pass_ticks(world, 1)
	eq(world.stock.boxes().size(), 6, "arrived")
	eq(world.stock.orders().size(), 0, "order done")
	var south: float = BuildGrid.rect_of(World.START_LOT).end.y
	for box: Stock.Box in world.stock.boxes():
		is_true(box.spot.y > south and box.spot.y < south + StockTuning.SIDEWALK_DEPTH, "south of the lot")
		is_true(box.stack < StockTuning.STACK_HEIGHT, "neat")


func test_delivery_fills_the_first_spot_then_the_next_then_the_sidewalk() -> void:
	var world: World = _world()
	var first: int = _place(world, &"delivery_spot")
	var second: int = _place(world, &"delivery_spot")
	var per_spot: int = 4 * StockTuning.STACK_HEIGHT
	_deliver(world, &"crisps", per_spot - 1)
	eq(_count_in(world, first), per_spot - 1, "all on the first")
	eq(_count_in(world, second), 0, "none on the second")
	_deliver(world, &"crisps", per_spot + 4)
	eq(_count_in(world, first), per_spot, "first full")
	eq(_count_in(world, second), per_spot, "second full")
	eq(world.stock.boxes().size(), per_spot * 2 + 3, "the rest are somewhere")


func test_stacks_come_down_and_stop_at_four() -> void:
	var world: World = _world()
	var spot: int = _place(world, &"delivery_spot")
	var ids: Array[int] = _deliver(world, &"crisps", 5)
	var base: Vector2 = _box(world, ids[0]).spot
	eq(_box(world, ids[3]).stack, 3, "four high")
	is_true(_box(world, ids[4]).spot != base, "fifth starts a new stack")
	world.stock.take(L, ids[1])
	eq(_box(world, ids[0]).stack, 0, "bottom stays")
	eq(_box(world, ids[2]).stack, 1, "comes down")
	eq(_box(world, ids[3]).stack, 2, "comes down too")
	var landing: StockCheck = world.stock.check_drop(L, 0, 0, base)
	eq([landing.spot, landing.stack], [base, 3], "says where it will land")
	world.stock.drop(L, 0, 0, base)
	eq(_box(world, ids[1]).spot, base, "back on the stack")
	eq(_box(world, ids[1]).stack, 3, "on top")
	world.stock.take(L, ids[4])
	landing = world.stock.check_drop(L, 0, 0, base)
	world.stock.drop(L, 0, 0, base)
	var moved: Stock.Box = _box(world, ids[4])
	eq([landing.spot, landing.stack], [moved.spot, moved.stack], "also when it has to move over")
	is_true(moved.spot != base and moved.spot.distance_to(base) <= StockTuning.DROP_REACH, "beside a full stack")
	is_true(world.stock.shelf(spot) == null, "a delivery spot is not a shelf")


func test_building_over_boxes_pushes_them_and_keeps_the_room() -> void:
	var world: World = _world()
	# A walled room, 2 m square.
	var side: int = roundi(2.0 / BuildGrid.CELL)
	var room := Rect2i(World.START_LOT.position + Vector2i.ONE, Vector2i(side, side))
	is_true(world.build.place_room(0, 0, room).ok, "room")
	var inside: Rect2 = BuildGrid.rect_of(room)
	var corner: Vector2 = inside.position + Vector2(0.1, 0.1)
	var ids: Array[int] = _deliver(world, &"crisps", 3)
	for id: int in ids:
		world.stock.take(L, id)
		world.stock.drop(L, 0, 0, corner)
	var emitted: Array[int] = [0]
	world.stock.boxes_changed.connect(func() -> void: emitted[0] += 1)
	var built: BuildCheck = world.build.place_object(0, 0, &"crate", room.position, 0)
	is_true(built.ok, "built over the boxes")
	eq(emitted[0], 1, "one signal")
	for id: int in ids:
		var box: Stock.Box = _box(world, id)
		is_true(inside.has_point(box.spot), "still in the room")
		eq(world.get_grid(0).get_object_at(0, BuildGrid.cell_at(box.spot)), -1, "not inside the crate")
		eq(box.units, world.products[&"crisps"].box_units, "untouched")


func test_removing_moving_and_clearing_displays_keeps_goods() -> void:
	var world: World = _world()
	var shelf: int = _place(world, &"dry_shelf")
	var full: int = world.products[&"crisps"].box_units
	world.stock.take(L, _deliver(world, &"crisps", 1)[0])
	world.stock.fill(L, shelf, 100.0)
	var object: PlacedObject = world.get_grid(0).get_object(shelf)
	var free: Vector2i = _free_cell(world, &"dry_shelf")
	is_true(world.build.move_object(0, shelf, 0, free, 0).ok, "move")
	eq(world.stock.shelf(shelf).units, full, "goods move with it")
	world.stock.set_product(shelf, &"")
	eq(world.stock.shelf(shelf).units, 0, "cleared")
	var out: Stock.Box = world.stock.boxes()[0]
	eq([out.product_id, out.units], [&"crisps", full], "goods in a box")
	is_true(out.spot.distance_to(BuildGrid.rect_of(object.footprint()).get_center()) < 1.5, "beside it")
	world.stock.take(L, out.id)
	world.stock.fill(L, shelf, 100.0)
	var where: Rect2 = BuildGrid.rect_of(object.footprint())
	is_true(world.build.remove_object(0, shelf).ok, "remove")
	eq(world.stock.shelf(shelf), null, "shelf gone")
	eq(world.stock.boxes().size(), 1, "one box")
	eq(world.stock.boxes()[0].units, full, "with everything")
	is_true(where.has_point(world.stock.boxes()[0].spot), "where it stood")


func test_signals_come_once_after_the_state_is_complete() -> void:
	var world: World = _world()
	var shelf: int = _place(world, &"dry_shelf")
	var log: Array[String] = []
	var stock: Stock = world.stock
	stock.orders_changed.connect(func() -> void: log.append("orders %d %d" % [stock.orders().size(), stock.boxes().size()]))
	stock.boxes_changed.connect(func() -> void: log.append("boxes %d" % stock.boxes().size()))
	stock.shelf_changed.connect(func(id: int) -> void: log.append("shelf %d" % (stock.shelf(id).units if stock.shelf(id) != null else -1)))
	stock.delivered.connect(func(count: int) -> void: log.append("delivered %d" % count))
	var full: int = world.products[&"crisps"].box_units
	stock.order(&"crisps", 2)
	pass_ticks(world, _delivery_ticks())
	eq(log, ["orders 1 0", "boxes 2", "orders 0 2", "delivered 2"] as Array[String], "ordering and delivery")
	log.clear()
	stock.take(L, stock.boxes()[0].id)
	stock.fill(L, shelf, 100.0)
	eq(log, ["boxes 2", "shelf %d" % full, "boxes 1"] as Array[String], "take and fill")
	log.clear()
	world.build.bulldoze(0, 0, World.START_LOT)
	eq(log, ["boxes 2", "shelf -1"] as Array[String], "bulldoze")
	# The callables hold the stock, which would keep it alive forever.
	for made: Signal in [stock.orders_changed, stock.boxes_changed, stock.shelf_changed, stock.delivered]:
		for connection: Dictionary in made.get_connections():
			made.disconnect(connection["callable"])


func test_low_products() -> void:
	var world: World = _world()
	var shelf: int = _place(world, &"dry_shelf")
	var full: int = world.products[&"crisps"].box_units
	world.stock.take(L, _deliver(world, &"crisps", 1)[0])
	eq(world.stock.low_products(), [] as Array[StringName], "empty but unassigned")
	world.stock.fill(L, shelf, 100.0)
	var third: int = ceili(full / 3.0)
	eq(world.stock.take_from_shelf(shelf, full - third), full - third, "sold")
	eq(world.stock.low_products(), [] as Array[StringName], "a third left")
	world.stock.take_from_shelf(shelf, 1)
	eq(world.stock.low_products(), [&"crisps"] as Array[StringName], "below a third")
	world.stock.order(&"crisps", 1)
	eq(world.stock.low_products(), [] as Array[StringName], "enough on the way")
	pass_ticks(world, _delivery_ticks())
	eq(world.stock.low_products(), [] as Array[StringName], "enough in a box")
	eq(world.stock.take_from_shelf(shelf, 1000), third - 1, "only what is there")
	eq(world.stock.take_from_shelf(shelf, 1), 0, "empty")
	eq(world.stock.totals(&"crisps"), full * 2, "sold goods still counted")


func test_starting_boxes_are_in_the_room_with_the_computer() -> void:
	var world: World = shop_world()
	var grid: BuildGrid = world.get_grid(0)
	var boxes: Array[Stock.Box] = world.stock.boxes()
	eq(boxes.size(), StockTuning.STARTING_BOXES, "how many")
	var desk: PlacedObject = null
	for object: PlacedObject in grid.get_objects_in(0, Rect2i(Vector2i.ZERO, grid.size)):
		if object.def_id == &"computer_desk":
			desk = object
	var room: Dictionary[Vector2i, bool] = {desk.cell: true}
	var open: Array[Vector2i] = [desk.cell]
	while not open.is_empty():
		var cell: Vector2i = open.pop_back()
		for step: Vector2i in Stock.STEPS:
			var next: Vector2i = cell + step
			if (not room.has(next) and grid.is_owned(next)
					and grid.get_edge(0, Edges.between(cell, next)) == BuildGrid.EdgeKind.NONE):
				room[next] = true
				open.append(next)
	var spots: Dictionary[Vector2, bool] = {}
	for box: Stock.Box in boxes:
		var cell: Vector2i = BuildGrid.cell_at(box.spot)
		eq(box.product_id, &"crisps", "crisps")
		is_true(room.has(cell), "in the desk's room")
		eq(grid.get_object_at(0, cell), -1, "on a free cell")
		spots[box.spot] = true
	eq(spots.size(), boxes.size(), "side by side")



func test_boxes_fall_when_their_floor_goes() -> void:
	var world: World = _world()
	var area := Rect2i(World.START_LOT.position + Vector2i(2, 2), Vector2i(8, 8))
	is_true(world.build.place_floor(0, 1, area).ok, "floor on 1")
	is_true(world.build.place_floor(0, 2, area).ok, "floor on 2")
	var ids: Array[int] = _deliver(world, &"crisps", 6)
	var point: Vector2 = BuildGrid.rect_of(area).get_center()
	for i: int in ids.size():
		world.stock.take(L, ids[i])
		is_true(world.stock.drop(L, 0, 2, point).ok, "upstairs")
	is_true(world.build.bulldoze(0, 2, area).ok, "floor 2 gone")
	for id: int in ids:
		eq(_box(world, id).level, 1, "down to the next floor")
	is_true(world.build.bulldoze(0, 1, area).ok, "floor 1 gone")
	for id: int in ids:
		eq(_box(world, id).level, 0, "down to the ground")
		is_true(BuildGrid.rect_of(area).has_point(_box(world, id).spot), "about where it was")
	var emitted: Array[int] = [0]
	world.stock.boxes_changed.connect(func() -> void: emitted[0] += 1)
	is_true(world.build.place_object(0, 1, &"crate", World.START_LOT.position, 0).ok, "unrelated edit")
	eq(emitted[0], 0, "nothing to report")


func test_bulldozing_under_many_boxes_is_quick() -> void:
	var world: World = _world()
	is_true(world.build.place_floor(0, 1, World.START_LOT).ok, "floor")
	for id: int in _deliver(world, &"crisps", 200) + _deliver(world, &"crisps", 200) + _deliver(world, &"crisps", 100):
		world.stock.take(L, id)
		var spot: int = id - 1
		world.stock.drop(L, 0, 1, BuildGrid.rect_of(World.START_LOT).position
				+ Vector2(spot % 20 + 0.5, spot / 20 + 0.5) * StockTuning.BOX_SPOT)
	var started: int = Time.get_ticks_usec()
	is_true(world.build.bulldoze(0, 1, World.START_LOT).ok, "bulldoze")
	var took: float = (Time.get_ticks_usec() - started) / 1000.0
	# The aim is 20 ms; the margin is for a busy machine.
	is_true(took < 80.0, "bulldozed under 500 boxes in %.1f ms" % took)
	for box: Stock.Box in world.stock.boxes():
		if box.level != 0:
			eq(box.level, 0, "box %d left floating" % box.id)
			return


func test_a_box_with_no_room_upstairs_goes_down_not_into_furniture() -> void:
	var world: World = _world()
	# The only floor upstairs is just what a shelf covers.
	var area := Rect2i(World.START_LOT.position + Vector2i(4, 4), world.defs[&"dry_shelf"].size)
	is_true(world.build.place_floor(0, 1, area).ok, "floor")
	var id: int = _deliver(world, &"crisps", 1)[0]
	world.stock.take(L, id)
	is_true(world.stock.drop(L, 0, 1, BuildGrid.rect_of(area).position).ok, "upstairs")
	is_true(world.build.place_object(0, 1, &"dry_shelf", area.position, 0).ok, "shelf over it")
	eq(_box(world, id).level, 0, "on the ground, not in the shelf")


func test_restock_list_counts_what_is_missing() -> void:
	var world: World = _world()
	var shelves: Array[int] = []
	for i: int in 5:
		shelves.append(_place(world, &"dry_shelf"))
		world.stock.set_product(shelves[i], &"crisps")
	var fridge: int = _place(world, &"drinks_fridge")
	world.stock.set_product(fridge, &"cola")
	eq(world.stock.restock_list(), {&"cola": 1, &"crisps": 5} as Dictionary[StringName, int], "all empty")
	eq(world.stock.low_products(), [&"cola", &"crisps"] as Array[StringName], "its keys")
	var ids: Array[int] = _deliver(world, &"crisps", 1)
	eq(world.stock.restock_list()[&"crisps"], 4, "one box waiting")
	world.stock.order(&"crisps", 3)
	eq(world.stock.restock_list()[&"crisps"], 1, "and three coming")
	world.stock.order(&"crisps", 1)
	eq(world.stock.restock_list(), {&"cola": 1} as Dictionary[StringName, int], "enough")
	world.stock.take(L, ids[0])
	world.stock.fill(L, shelves[0], 100.0)
	eq(world.stock.restock_list().has(&"crisps"), false, "still enough once one is filled")


func test_huge_hand_time_only_fills_the_shelf() -> void:
	for seconds: float in [1e17, 1e19, 1e30, INF, NAN]:
		var world: World = _world()
		var shelf: int = _place(world, &"dry_shelf")
		world.stock.take(L, _deliver(world, &"crisps", 1)[0])
		var full: int = world.products[&"crisps"].box_units
		var moved: int = world.stock.fill(L, shelf, seconds).units
		eq(moved, 0 if is_nan(seconds) else full, "moved for %s" % seconds)
		eq(world.stock.shelf(shelf).units, moved, "on the shelf for %s" % seconds)
		eq(world.stock.totals(&"crisps"), full, "none made for %s" % seconds)


func test_one_order_holds_at_most_200_boxes() -> void:
	var world: World = _world()
	world.money.earn(4000000000000, &"test")
	var before: int = world.money.balance
	eq(world.stock.order(&"crisps", 201).reason, "At most 200 boxes at a time", "one too many")
	var overflowing: int = 9223372036854775807 / world.products[&"crisps"].box_cost() * 2 + 3
	eq(world.stock.order(&"crisps", overflowing).ok, false, "overflowing")
	eq(world.money.balance, before, "nothing paid")
	eq(world.stock.orders().size(), 0, "nothing ordered")
	is_true(world.stock.order(&"crisps", 200).ok, "the most")


func test_a_thousand_boxes_arrive_quickly() -> void:
	var world: World = _world()
	_place(world, &"delivery_spot")
	for i: int in 5:
		world.stock.order(&"crisps", 200)
	pass_ticks(world, _delivery_ticks() - 1)
	var started: int = Time.get_ticks_usec()
	pass_ticks(world, 1)
	var took: float = (Time.get_ticks_usec() - started) / 1000.0
	eq(world.stock.boxes().size(), 1000, "all there")
	# The aim is 30 ms; the margin is for a busy machine.
	is_true(took < 120.0, "1000 boxes delivered in %.1f ms" % took)


func test_deliveries_stay_off_bought_land_and_inside_the_grid() -> void:
	var lot := Rect2i(World.START_LOT.position, World.START_LOT.size)
	# The lot to the south is bought and built over.
	var world: World = _world()
	var south := Rect2i(Vector2i(lot.position.x, lot.end.y), lot.size)
	world.get_grid(0).owned.append(south)
	is_true(world.build.place_room(0, 0, south).ok, "room")
	_deliver(world, &"crisps", 8)
	for box: Stock.Box in world.stock.boxes():
		is_true(not world.get_grid(0).is_owned(BuildGrid.cell_at(box.spot)), "outside owned land")
	# The lot touches the south border, then fills the grid.
	for size: Vector2i in [Vector2i(32, 24), Vector2i(24, 24)]:
		var small: World = _world_on(size, Rect2i(0, 0, 24, 24))
		_deliver(small, &"crisps", 6)
		var grid: BuildGrid = small.get_grid(0)
		for box: Stock.Box in small.stock.boxes():
			var cell: Vector2i = BuildGrid.cell_at(box.spot)
			is_true(Rect2i(Vector2i.ZERO, grid.size).has_point(cell), "inside the grid %s" % size)
			eq(grid.is_owned(cell), size == Vector2i(24, 24), "owned only if there is nothing else, %s" % size)
			is_true(box.stack < StockTuning.STACK_HEIGHT, "neat")


func test_the_stack_limit_gives_way_only_when_the_delivery_area_is_full() -> void:
	var world: World = _world_on(Vector2i(8, 8), Rect2i(0, 0, 8, 8))
	var spots: int = roundi(pow(8 * BuildGrid.CELL / StockTuning.BOX_SPOT, 2.0))
	var room: int = spots * StockTuning.STACK_HEIGHT
	_deliver(world, &"crisps", mini(room, 200))
	for box: Stock.Box in world.stock.boxes():
		is_true(box.stack < StockTuning.STACK_HEIGHT, "within the limit while there is room")
	_deliver(world, &"crisps", 200)
	eq(world.stock.boxes().size(), mini(room, 200) + 200, "none lost")
	for box: Stock.Box in world.stock.boxes():
		is_true(Rect2i(0, 0, 8, 8).has_point(BuildGrid.cell_at(box.spot)), "inside the grid")


func test_listeners_of_a_bulldoze_never_see_a_shelf_without_its_object() -> void:
	var world: World = _world()
	var shelves: Array[int] = [_place(world, &"dry_shelf"), _place(world, &"dry_shelf")]
	world.stock.take(L, _deliver(world, &"crisps", 1)[0])
	var seen: Array[bool] = []
	var stock: Stock = world.stock
	var listener := func(_grid_id: int, _object: PlacedObject) -> void:
		for id: int in shelves:
			seen.append(stock.shelf(id) == null)
			seen.append(not stock.check_fill(L, id, 1.0).ok)
			seen.append(not stock.check_set_product(id, &"crisps").ok)
	world.build.object_removed.connect(listener)
	is_true(world.build.bulldoze(0, 0, World.START_LOT).ok, "bulldoze")
	world.build.object_removed.disconnect(listener)
	eq(seen.size(), 12, "asked twice")
	eq(seen.count(true), 12, "both shelves already gone")


func test_removing_an_assigned_empty_display_is_reported() -> void:
	var world: World = _world()
	var shelf: int = _place(world, &"dry_shelf")
	world.stock.set_product(shelf, &"crisps")
	var reported: Array[int] = []
	world.stock.shelf_changed.connect(func(id: int) -> void: reported.append(id))
	world.build.remove_object(0, shelf)
	eq(reported, [shelf] as Array[int], "reported")


func test_a_stray_click_does_not_reserve_an_empty_display() -> void:
	var world: World = _world()
	var shelf: int = _place(world, &"dry_shelf")
	world.stock.take(L, _deliver(world, &"crisps", 1)[0])
	var unit: float = StockTuning.FILL_SECONDS / world.products[&"crisps"].box_units
	for seconds: float in [-1.0, 0.0, unit * 0.5]:
		world.stock.fill(L, shelf, seconds)
		eq(world.stock.shelf(shelf).product_id, &"", "after %s s" % seconds)
	world.stock.fill(L, shelf, unit * 0.6)
	eq(world.stock.shelf(shelf).product_id, &"crisps", "with the first unit")


func test_a_box_that_only_loses_units_is_reported_as_changed() -> void:
	var world: World = _world()
	var shelf: int = _place(world, &"dry_shelf")
	var id: int = _deliver(world, &"crisps", 1)[0]
	world.stock.take(L, id)
	var log: Array[String] = []
	world.stock.boxes_changed.connect(func() -> void: log.append("boxes"))
	world.stock.connect("box_changed", func(box_id: int) -> void: log.append("box %d" % box_id))
	world.stock.fill(L, shelf, 1.0)
	eq(log, ["box %d" % id] as Array[String], "units only")
	log.clear()
	world.stock.fill(L, shelf, 100.0)
	eq(log, ["boxes"] as Array[String], "the box went")


# Helpers

## A lot with test furniture on a grid of its own size.
func _world_on(size: Vector2i, lot_cells: Rect2i) -> World:
	var world: World = _world()
	var grid := BuildGrid.new(0, size)
	grid.owned.append(lot_cells)
	world.grids[0] = grid
	return world


## An empty lot with money to spare, and test furniture.
func _world(seed_value: int = 1) -> World:
	var defs: Array[ObjectDef] = make_defs()
	var meter: int = roundi(1.0 / BuildGrid.CELL)
	defs.append(make_def(&"drinks_fridge", Vector2i(1, 1), 40000))
	defs.append(make_def(&"delivery_spot", Vector2i(meter, meter), 5000))
	defs[-1].blocks_walking = false
	var world := World.new(defs, seed_value)
	var grid := BuildGrid.new(0, World.GRID_SIZE)
	grid.owned.append(World.START_LOT)
	world.grids.append(grid)
	world.money.earn(100000000, &"test")
	return world


## A cell where this would stand with a meter of space around it.
func _free_cell(world: World, def_id: StringName) -> Vector2i:
	var gap: int = roundi(1.0 / BuildGrid.CELL)
	var size: Vector2i = world.defs[def_id].size
	for y: int in range(World.START_LOT.position.y + gap, World.START_LOT.end.y - size.y):
		for x: int in range(World.START_LOT.position.x + gap, World.START_LOT.end.x - size.x):
			var cell := Vector2i(x, y)
			var around: Rect2i = Rect2i(cell, size).grow(gap)
			if world.get_grid(0).get_objects_in(0, around).is_empty():
				return cell
	return Vector2i(-1, -1)


func _place(world: World, def_id: StringName) -> int:
	var result: BuildCheck = world.build.place_object(0, 0, def_id, _free_cell(world, def_id), 0)
	is_true(result.ok, "placing %s" % def_id)
	return result.object_id


func _delivery_ticks() -> int:
	return ceili(StockTuning.DELIVERY_MINUTES / Clock.MINUTES_PER_TICK - 0.000001)


## Orders, waits, and returns the new box ids.
func _deliver(world: World, product_id: StringName, count: int) -> Array[int]:
	var before: int = 0 if world.stock.boxes().is_empty() else world.stock.boxes()[-1].id
	is_true(world.stock.order(product_id, count).ok, "order")
	pass_ticks(world, _delivery_ticks())
	var ids: Array[int] = []
	for box: Stock.Box in world.stock.boxes():
		if box.id > before:
			ids.append(box.id)
	return ids


func _box(world: World, box_id: int) -> Stock.Box:
	for box: Stock.Box in world.stock.boxes():
		if box.id == box_id:
			return box
	return null


func _count_in(world: World, object_id: int) -> int:
	var area: Rect2 = BuildGrid.rect_of(world.get_grid(0).get_object(object_id).footprint())
	var count: int = 0
	for box: Stock.Box in world.stock.boxes():
		if box.hand == -1 and area.has_point(box.spot):
			count += 1
	return count


func _inside() -> Vector2:
	return BuildGrid.rect_of(World.START_LOT).get_center()


func _other_shelf_product(world: World) -> StringName:
	for id: StringName in world.products:
		if id != &"crisps" and world.products[id].display == &"dry_shelf":
			return id
	return &""


## Random play on one lot, checked against a tally kept here after every action.
func _random_run(seed_value: int, actions: int, seen: Dictionary[String, int]) -> World:
	var world: World = _world(seed_value)
	var random := RandomNumberGenerator.new()
	random.seed = seed_value * 977
	var stock: Stock = world.stock
	var grid: BuildGrid = world.get_grid(0)
	var other: StringName = _other_shelf_product(world)
	var ids: Array[StringName] = [&"crisps", other, &"cola"]
	var ordered: Dictionary[StringName, int] = {&"crisps": 0, other: 0, &"cola": 0}
	var sold: Dictionary[StringName, int] = ordered.duplicate()
	var area: Rect2 = BuildGrid.rect_of(World.START_LOT)
	for kind: StringName in [&"dry_shelf", &"dry_shelf", &"drinks_fridge", &"delivery_spot"]:
		_place(world, kind)

	for i: int in actions:
		var objects: Array[PlacedObject] = _all_objects(grid, World.START_LOT)
		var object: PlacedObject = null if objects.is_empty() else objects[random.randi() % objects.size()]
		var shelf: Stock.Shelf = null if object == null else stock.shelf(object.id)
		var cell: Vector2i = World.START_LOT.position + Vector2i(random.randi() % World.START_LOT.size.x,
				random.randi() % World.START_LOT.size.y)
		var hand: Stock.Hand = (random.randi() % 2) as Stock.Hand
		var level: int = maxi(random.randi_range(-2, 2), 0)
		var boxes: Array[Stock.Box] = stock.boxes()
		var done: String = ""
		match random.randi() % 13:
			0:
				var product: StringName = ids[random.randi() % ids.size()]
				var count: int = random.randi_range(1, 3)
				if boxes.size() < 40 and stock.order(product, count).ok:
					ordered[product] += count * world.products[product].box_units
					done = "order"
			1:
				var waiting: int = stock.orders().size()
				pass_ticks(world, random.randi_range(1, 120))
				done = "arrive" if stock.orders().size() < waiting else ""
			2:
				if not boxes.is_empty() and stock.take(hand, boxes[random.randi() % boxes.size()].id).ok:
					done = "take"
			3:
				var point := Vector2(random.randf_range(area.position.x, area.end.x),
						random.randf_range(area.position.y, area.end.y))
				if stock.drop(hand, 0, level, point).ok:
					done = "drop_up" if level > 0 else "drop"
			4, 5:
				# Look for a display the held box goes on, so that filling happens often.
				for target: PlacedObject in objects:
					if stock.fill(hand, target.id, random.randf_range(0.0, 3.0)).units > 0:
						done = "fill"
						break
			6:
				if shelf != null and shelf.product_id != &"":
					var product: StringName = shelf.product_id
					var count: int = stock.take_from_shelf(object.id, random.randi_range(1, 20))
					sold[product] += count
					done = "sell" if count > 0 else ""
			7:
				if shelf != null:
					var had: int = shelf.units
					var wanted: StringName = &""
					if object.def_id == &"dry_shelf" and random.randi() % 2 == 0:
						wanted = other if shelf.product_id == &"crisps" else &"crisps"
					done = "swap" if stock.set_product(object.id, wanted).ok and had > 0 else ""
			8:
				if object != null:
					var had: int = 0 if shelf == null else shelf.units
					done = "remove_full" if world.build.remove_object(0, object.id).ok and had > 0 else ""
			9:
				if object != null:
					var had: int = 0 if shelf == null else shelf.units
					done = "move_full" if world.build.move_object(0, object.id, level, cell, 0).ok and had > 0 else ""
			10:
				var side: int = random.randi_range(1, 6)
				if random.randi() % 3 == 0:
					done = "bulldoze" if world.build.bulldoze(0, level, Rect2i(cell, Vector2i(side, side))).ok else ""
				else:
					world.build.place_room(0, level, Rect2i(cell, Vector2i(side, side)))
			11:
				var kinds: Array[StringName] = [&"dry_shelf", &"drinks_fridge", &"delivery_spot", &"crate"]
				var kind: StringName = kinds[random.randi() % kinds.size()]
				done = "build" if world.build.place_object(0, level, kind, cell, 0).ok else ""
			12:
				# A floor upstairs for boxes to stand on, and later to lose.
				var part := Rect2i(cell, Vector2i(random.randi_range(4, 16), random.randi_range(4, 16)))
				var upper: int = random.randi_range(1, 2)
				if random.randi() % 2 == 0:
					world.build.place_floor(0, upper, part.intersection(World.START_LOT))
				elif not stock.boxes().is_empty():
					var before: String = _upstairs(stock)
					if world.build.bulldoze(0, upper, part).ok and _upstairs(stock) != before:
						done = "fall"
		if done != "":
			seen[done] = seen.get(done, 0) + 1
		var problem: String = _tally_problem(world, ids, ordered, sold)
		if problem != "":
			eq(problem, "", "seed %d action %d" % [seed_value, i])
			return world
	checks += 1
	return world


## What is wrong with the goods or the boxes, or "".
func _tally_problem(world: World, ids: Array[StringName], ordered: Dictionary[StringName, int],
		sold: Dictionary[StringName, int]) -> String:
	var found: Dictionary[StringName, int] = sold.duplicate()
	for waiting: Stock.Order in world.stock.orders():
		found[waiting.product_id] += waiting.boxes * world.products[waiting.product_id].box_units
	var grid: BuildGrid = world.get_grid(0)
	var levels: Dictionary[Vector3, Array] = {}
	for box: Stock.Box in world.stock.boxes():
		found[box.product_id] += box.units
		if box.units <= 0:
			return "empty box"
		if box.hand != -1:
			if world.stock.held(box.hand as Stock.Hand) != box:
				return "box in a hand that doesn't hold it"
			continue
		var cell: Vector2i = BuildGrid.cell_at(box.spot)
		var there: int = grid.get_object_at(box.level, cell)
		if there != -1 and grid.get_object(there).def_id != &"delivery_spot":
			return "box %d is inside furniture" % box.id
		if box.level > 0 and grid.get_floor(box.level, cell) == BuildGrid.FloorKind.NONE:
			return "box %d is floating" % box.id
		if box.stack >= StockTuning.STACK_HEIGHT:
			return "box %d is stacked too high" % box.id
		var pile := Vector3(box.spot.x, box.spot.y, box.level)
		if not levels.has(pile):
			levels[pile] = []
		levels[pile].append(box.stack)
	for spot: Vector3 in levels:
		var heights: Array = levels[spot]
		heights.sort()
		for i: int in heights.size():
			if heights[i] != i:
				return "stack with a gap at %s" % spot
	for object: PlacedObject in _all_objects(grid, Rect2i(Vector2i.ZERO, grid.size)):
		var shelf: Stock.Shelf = world.stock.shelf(object.id)
		if shelf != null and shelf.units > 0:
			found[shelf.product_id] += shelf.units
			if shelf.units > world.stock.capacity(object.id):
				return "overfull shelf"
	for id: StringName in ids:
		if found[id] != ordered[id] or world.stock.totals(id) != ordered[id]:
			return "%s: ordered %d, found %d, totals %d" % [id, ordered[id], found[id], world.stock.totals(id)]
	return ""


func _all_objects(grid: BuildGrid, area: Rect2i) -> Array[PlacedObject]:
	var result: Array[PlacedObject] = []
	for level: int in 3:
		result.append_array(grid.get_objects_in(level, area))
	return result


## Where every box above the ground is.
func _upstairs(stock: Stock) -> String:
	var parts := PackedStringArray()
	for box: Stock.Box in stock.boxes():
		if box.hand == -1 and box.level > 0:
			parts.append("%d %d %s" % [box.id, box.level, box.spot])
	return "|".join(parts)


func _describe(world: World) -> String:
	var parts := PackedStringArray([str(world.money.balance)])
	for box: Stock.Box in world.stock.boxes():
		parts.append("%d %s %d %d %s %d %d" % [box.id, box.product_id, box.units, box.level, box.spot, box.stack, box.hand])
	for object: PlacedObject in _all_objects(world.get_grid(0), World.START_LOT):
		var shelf: Stock.Shelf = world.stock.shelf(object.id)
		if shelf != null:
			parts.append("%d %s %d" % [object.id, shelf.product_id, shelf.units])
	return "|".join(parts)
