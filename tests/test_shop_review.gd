extends "res://tests/shop_case.gd"
## Where lines stand, who may leave a closed room, what can be reached, and how long people wait.

## Ticks of patience.
var _wait: int = ceili(CustomerTuning.PATIENCE_MINUTES / Clock.MINUTES_PER_TICK)


func _lines_with(extra: Array) -> void:
	var world: World = real_shop()
	world.money.earn(1000000, &"test")
	for entry: Array in extra:
		world.build.place_object(0, 0, entry[0], entry[1], 0)
	to_morning(world)
	world.tick()
	var grid: BuildGrid = world.get_grid(0)
	var at: Shop.Till = world.shop.till(first_of(world, &"till").id)
	var line: QueueLine = at._spots
	eq(line.places.size(), CustomerTuning.QUEUE_PLACES, "all places")
	var outside := 0
	var in_doorway := 0
	var longest := 0
	for i: int in line.places.size():
		var corner: Vector2i = line.chain[line.places[i]]
		for dy: int in [-1, 0]:
			for dx: int in [-1, 0]:
				if grid.get_floor(0, corner + Vector2i(dx, dy)) == BuildGrid.FloorKind.NONE:
					outside += 1
		for edge: Vector3i in [Edges.west(corner), Edges.west(corner + Vector2i(0, -1)), Edges.north(corner),
				Edges.north(corner + Vector2i(-1, 0))]:
			if grid.get_edge(0, edge) == BuildGrid.EdgeKind.DOOR:
				in_doorway += 1
		if i > 0 and i < 8:
			longest = maxi(longest, line.places[i] - line.places[i - 1])
	eq(outside, 0, "places outside")
	eq(in_doorway, 0, "places in a doorway")
	is_true(longest <= 10, "front places close together, longest walk %d steps" % longest)


func test_line_stays_indoors_with_a_rack_and_a_shelf() -> void:
	_lines_with([[&"impulse_rack", Vector2i(49, 46)], [&"dry_shelf", Vector2i(42, 45)]])


func test_line_stays_indoors_with_a_fridge_a_case_and_a_rack() -> void:
	_lines_with([[&"drinks_fridge", Vector2i(40, 38)], [&"bakery_case", Vector2i(39, 44)],
			[&"impulse_rack", Vector2i(47, 47)]])


func test_line_stays_indoors_in_narrow_aisles() -> void:
	var extra: Array = []
	for x: int in [40, 44]:
		for y: int in [43, 46, 49]:
			extra.append([&"dry_shelf", Vector2i(x, y)])
	_lines_with(extra)


func test_line_keeps_clear_of_the_door() -> void:
	var world: World = real_shop()
	to_morning(world)
	world.tick()
	var line: QueueLine = world.shop.till(first_of(world, &"till").id)._spots
	var door := Vector2(49.0, 52.0)
	for i: int in 8:
		var corner := Vector2(line.chain[line.places[i]])
		is_true(maxf(absf(corner.x - door.x), absf(corner.y - door.y)) > 2.0, "place %d at %s" % [i, corner])


## A customer at the till, the till sold and a small room shut around them.
func _shut_in(cover: bool, through: bool) -> void:
	var world: World = real_shop()
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world)
	var customer: Shop.Customer = send(world, [&"crisps"])
	is_true(run_until(world, 400, func() -> bool: return customer.state == Shop.State.AT_TILL), "at the till")
	var cell := Vector2i((world.people.spots[world.people.row_of(customer.id)] * 2.0).round())
	world.build.remove_object(0, first_of(world, &"till").id)
	var room := Rect2i(cell - Vector2i(3, 2), Vector2i(6, 4))
	if through:
		# The wall runs right through where they stand.
		room = Rect2i(cell - Vector2i(0, 2), Vector2i(4, 4))
	is_true(world.build.place_room(0, 0, room).ok, "room")
	if cover:
		is_true(world.build.place_object(0, 0, &"flower_stand", cell - Vector2i.ONE, 0).ok, "furniture on them")
	var inside: Rect2 = BuildGrid.rect_of(room)
	pass_ticks(world, 2)
	var row: int = world.people.row_of(customer.id)
	if not inside.has_point(world.people.spots[row]):
		# Nudged to the outer side of a wall through them: nothing to wait for.
		is_true(through, "left at once")
		return
	var wait: int = ceili(CustomerTuning.TRAPPED_MINUTES / Clock.MINUTES_PER_TICK)
	var out: int = 0
	while out < wait * 3 and world.people.row_of(customer.id) >= 0:
		world.tick()
		out += 1
		row = world.people.row_of(customer.id)
		if row >= 0 and not inside.grow(0.01).has_point(world.people.spots[row]):
			break
	is_true(out >= wait - 5, "waited %d ticks of %d" % [out, wait])
	is_true(out < wait + 60, "and then left, after %d" % out)


func test_shut_in_they_wait() -> void:
	_shut_in(false, false)


func test_shut_in_with_furniture_on_them_they_still_wait() -> void:
	_shut_in(true, false)


func test_a_wall_through_them_is_no_way_out() -> void:
	_shut_in(false, true)


## Shows a walker standing at a point the displays nearby, over and over, and counts what they take.
func _tries_from(world: World, point: Vector2) -> int:
	var customer: Shop.Customer = send(world, [&"batteries"])
	var taken: int = 0
	for i: int in 300:
		world.people.spots[world.people.row_of(customer.id)] = point
		customer._seen.clear()
		customer._target = -1
		customer.basket.clear()
		customer._items.clear()
		customer._prices.clear()
		world.shop._pass_displays(customer)
		taken += customer.basket.get(&"tulips", 0)
		for shelf_id: int in world.shop._displays:
			if world.stock.shelf(shelf_id).product_id == &"tulips":
				world.stock.shelf(shelf_id).units = 12
	return taken


func _by_the_window(x: int) -> int:
	var world: World = real_shop()
	var stand: int = world.build.place_object(0, 0, &"flower_stand", Vector2i(x, 50), 0).object_id
	stock_display(world, stand, &"tulips")
	to_morning(world)
	world.tick()
	is_true(_tries_from(world, Vector2(x / 2.0 + 0.5, 24.8)) > 0, "taken from inside")
	return _tries_from(world, Vector2(x / 2.0 + 0.5, 26.4))


func test_nothing_is_taken_through_a_window() -> void:
	eq(_by_the_window(42), 0, "through the window")


func test_nothing_is_taken_through_a_wall() -> void:
	eq(_by_the_window(39), 0, "through the wall")


func test_patience_runs_from_joining_the_line_even_when_called() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world)
	var first: Shop.Customer = send(world, [&"crisps"])
	pass_ticks(world, 10)
	var second: Shop.Customer = send(world, [&"crisps"])
	is_true(run_until(world, 500, func() -> bool: return (second.joined_queue_tick >= 0
			and first.state == Shop.State.AT_TILL)), "both in line")
	var joined: int = second.joined_queue_tick
	# The first is served late, so the second is called shortly before their patience is over.
	pass_ticks(world, joined + _wait - 40 - world.clock.ticks)
	serve_out(world, till_id, first.id)
	is_true(run_until(world, 30, func() -> bool: return second.state == Shop.State.AT_TILL), "called")
	is_true(run_until(world, 400, func() -> bool: return second.state == Shop.State.LEAVING), "gives up")
	eq(world.clock.ticks - joined, _wait, "ticks since joining")


func test_someone_waiting_gives_up_while_the_front_is_served() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world)
	var first: Shop.Customer = send(world, [&"crisps"])
	pass_ticks(world, 10)
	var second: Shop.Customer = send(world, [&"crisps"])
	is_true(run_until(world, 500, func() -> bool: return (second.joined_queue_tick >= 0
			and first.state == Shop.State.AT_TILL)), "both in line")
	var joined: int = second.joined_queue_tick
	# One of the first's two things is rung up, which renews their patience and nobody else's.
	var at: Shop.Till = world.shop.till(till_id)
	at.items.append(&"crisps")
	at._prices.append(100)
	pass_ticks(world, joined + _wait - 120 - world.clock.ticks)
	world.shop.scan(till_id, 0)
	var stars: float = world.shop.reputation()
	pass_ticks(world, 119)
	eq(second.state, Shop.State.QUEUING, "still waiting")
	pass_ticks(world, 1)
	eq(second.state, Shop.State.LEAVING, "gave up on time")
	is_true(world.shop.reputation() < stars, "thought less of")


func test_a_display_moved_while_they_pick_sells_only_where_it_now_stands() -> void:
	var world: World = real_shop()
	var shelf: int = first_of(world, &"dry_shelf").id
	stock_display(world, shelf, &"crisps")
	to_morning(world)
	var customer: Shop.Customer = send(world, [&"crisps"])
	is_true(run_until(world, 400, func() -> bool: return customer.state == Shop.State.PICKING), "picking")
	is_true(world.build.move_object(0, shelf, 0, Vector2i(39, 50), 2).ok, "moved")
	pass_ticks(world, 20)
	eq(customer.basket.size(), 0, "nothing taken from across the room")
	is_true(run_until(world, 600, func() -> bool: return not customer.basket.is_empty()), "walks over and takes it")
	var spot: Vector2 = world.people.spots[world.people.row_of(customer.id)]
	is_true(spot.distance_to(Vector2(20.5, 25.25)) < 2.0, "there, at %s" % spot)


func test_at_closing_they_stop_shopping_and_pay() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world, 19.9)
	var customers: Array[Shop.Customer] = []
	for i: int in 3:
		customers.append(send(world, [&"crisps", &"batteries"]))
	is_true(run_until(world, 400, func() -> bool: return world.clock.hour() >= 20), "closed")
	pass_ticks(world, 5)
	for customer: Shop.Customer in customers:
		is_true(customer.state != Shop.State.TO_SHOP and customer.state != Shop.State.PICKING
				and customer.state != Shop.State.BROWSING, "done shopping, state %d" % customer.state)
	is_true(run_until_empty(world, 900, till_id), "all out")


func test_nobody_is_still_counted_as_heading_to_a_till() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	var other: int = world.build.place_object(0, 0, &"till", Vector2i(40, 45), 0).object_id
	to_morning(world)
	for i: int in 6:
		send(world, [&"crisps"])
		pass_ticks(world, 8)
	# Some are still on their way to a line when it is walled off and opened again.
	is_true(run_until(world, 500, func() -> bool:
			return world.shop.till(till_id)._heading.size() + world.shop.till(other)._heading.size() >= 2), "on their way")
	var wall: Array[Vector3i] = Builder.line_edges(Vector2i(38, 43), Vector2i(50, 43))
	wall.append_array(Builder.line_edges(Vector2i(50, 44), Vector2i(56, 44)))
	wall.append(Edges.west(Vector2i(50, 43)))
	var built: BuildCheck = world.build.place_walls(0, 0, wall)
	is_true(built.ok, built.reason)
	pass_ticks(world, 30)
	world.build.remove_edges(0, 0, wall)
	is_true(run_until_empty(world, 2500, till_id), "all out")
	for id: int in [till_id, other]:
		var at: Shop.Till = world.shop.till(id)
		eq(at._heading.size(), 0, "heading")
		eq(at._line.size(), 0, "line")


func test_nobody_spends_more_than_their_budget() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	var rack: int = world.build.place_object(0, 0, &"impulse_rack", Vector2i(44, 46), 0).object_id
	stock_display(world, rack, &"gum")
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world)
	var price: int = world.prices.price_of(&"crisps")
	for i: int in 25:
		var customer: Shop.Customer = send(world, [&"crisps"])
		customer.budget = price + price / 2
		for k: int in 300:
			world.tick()
			if customer.state == Shop.State.AT_TILL:
				break
		var spent: int = 0
		for cents: int in customer._prices:
			spent += cents
		is_true(spent <= customer.budget, "spent %d of %d" % [spent, customer.budget])
		serve_out(world, till_id, customer.id)
		run_until_empty(world, 600)
		to_morning(world)
		world.stock.shelf(first_of(world, &"dry_shelf").id).units = 24
