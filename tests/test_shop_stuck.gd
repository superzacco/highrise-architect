extends "res://tests/shop_case.gd"
## Whatever is built, sold or walled off while customers use it, nobody stays for good and no goods
## are lost.

var _shelf: int
var _till: int
var _total: int
var _sent: Array[Shop.Customer] = []


func _set_up() -> World:
	var world: World = real_shop()
	_shelf = first_of(world, &"dry_shelf").id
	_till = first_of(world, &"till").id
	stock_display(world, _shelf, &"crisps")
	_total = world.stock.totals(&"crisps")
	to_morning(world)
	for i: int in 3:
		_sent.append(send(world, [&"crisps"]))
		pass_ticks(world, 15)
	return world


func _everyone_out(world: World, served: bool = true) -> void:
	is_true(run_until_empty(world, 2500, _till if served else -1), "everyone got out, %d left" % world.people.count())
	eq(world.stock.totals(&"crisps"), _total, "goods counted")
	eq(stocked(world, &"crisps") + units_sold.get(&"crisps", 0), _total, "goods found")


func _queued(world: World) -> bool:
	return _sent.all(func(c: Shop.Customer) -> bool: return (c.state == Shop.State.AT_TILL
			or c.state == Shop.State.QUEUING) and not world.people.is_walking(c.id))


func test_display_sold_while_they_walk_to_it() -> void:
	var world: World = _set_up()
	is_true(world.build.remove_object(0, _shelf).ok, "sold")
	_everyone_out(world)
	eq(units_sold.size(), 0, "nothing sold")


func test_display_moved_while_they_walk_to_it() -> void:
	var world: World = _set_up()
	is_true(world.build.move_object(0, _shelf, 0, Vector2i(39, 45), 0).ok, "moved")
	_everyone_out(world)
	is_true(units_sold.get(&"crisps", 0) >= 3, "found it again")


func test_till_sold_while_they_queue() -> void:
	var world: World = _set_up()
	is_true(run_until(world, 500, _queued.bind(world)), "queuing")
	var balance: int = world.money.balance
	is_true(world.build.remove_object(0, _till).ok, "sold")
	eq(world.shop.till(_till), null, "gone at once")
	eq(world.shop.scan(_till, 0).reason, Shop.NO_TILL, "no scanning")
	# They go at once, rather than standing there until their patience runs out.
	world.tick()
	for customer: Shop.Customer in _sent:
		eq(customer.state, Shop.State.LEAVING, "leaves")
		eq(customer.thought, Shop.Thought.CANT_REACH, "can't pay")
	balance = world.money.balance
	_everyone_out(world, false)
	eq(world.money.balance, balance, "nothing paid")


func test_till_bulldozed_and_replaced() -> void:
	var world: World = _set_up()
	is_true(run_until(world, 500, _queued.bind(world)), "queuing")
	is_true(world.build.move_object(0, _till, 0, Vector2i(40, 44), 2).ok, "moved and turned")
	is_true(run_until(world, 600, func() -> bool: return world.shop.till(_till).customer_id >= 0), "lines up again")
	_everyone_out(world)
	eq(units_sold.get(&"crisps", 0) >= 3, true, "all paid")


func test_second_till_takes_over() -> void:
	var world: World = _set_up()
	var other: int = world.build.place_object(0, 0, &"till", Vector2i(40, 45), 0).object_id
	is_true(other > 0, "second till")
	is_true(run_until(world, 500, _queued.bind(world)), "queuing")
	world.build.remove_object(0, _till)
	_till = other
	_everyone_out(world)
	eq(units_sold.get(&"crisps", 0) >= 3, true, "all paid at the other")


func test_two_tills_share_the_customers() -> void:
	var world: World = _set_up()
	var other: int = world.build.place_object(0, 0, &"till", Vector2i(40, 45), 0).object_id
	for i: int in 3:
		send(world, [&"crisps"])
	pass_ticks(world, 250)
	var first: Shop.Till = world.shop.till(_till)
	var second: Shop.Till = world.shop.till(other)
	is_true(first.customer_id >= 0 and second.customer_id >= 0, "both busy")


func test_till_walled_in() -> void:
	var world: World = _set_up()
	# A wall from the west side of the shop to the east, with the till behind it.
	is_true(world.build.place_walls(0, 0, Builder.line_edges(Vector2i(38, 46), Vector2i(56, 46))).ok, "wall")
	_everyone_out(world)
	eq(units_sold.size(), 0, "no way to pay")
	eq(_sent[0].thought, Shop.Thought.CANT_REACH, "says so")


func test_no_till_at_all() -> void:
	var world: World = real_shop()
	_till = -1
	_shelf = first_of(world, &"dry_shelf").id
	stock_display(world, _shelf, &"crisps")
	_total = world.stock.totals(&"crisps")
	world.build.remove_object(0, first_of(world, &"till").id)
	to_morning(world)
	var customer: Shop.Customer = send(world, [&"crisps"])
	_everyone_out(world, false)
	eq(customer.thought, Shop.Thought.CANT_REACH, "can't pay")
	eq(world.stock.shelf(_shelf).units, 24, "took nothing")


func test_no_door() -> void:
	var world: World = real_shop()
	_till = first_of(world, &"till").id
	_shelf = first_of(world, &"dry_shelf").id
	stock_display(world, _shelf, &"crisps")
	_total = world.stock.totals(&"crisps")
	var door: Array[Vector3i] = Edges.run(Edges.north(Vector2i(48, 52)), 2)
	is_true(world.build.remove_edges(0, 0, door).ok and world.build.place_walls(0, 0, door).ok, "bricked up")
	to_morning(world)
	var customer: Shop.Customer = send(world, [&"crisps"])
	_everyone_out(world, false)
	eq(customer.thought, Shop.Thought.CANT_REACH, "says so")


func test_door_blocked_with_people_inside() -> void:
	var world: World = _set_up()
	is_true(run_until(world, 500, _queued.bind(world)), "queuing")
	# Just outside the street door.
	is_true(world.build.place_object(0, 0, &"vending_machine", Vector2i(48, 52), 0).ok, "blocked")
	_everyone_out(world)
	is_true(units_sold.get(&"crisps", 0) >= 3, "served, then out through the wall")


func test_walled_across_the_only_route() -> void:
	var world: World = _set_up()
	pass_ticks(world, 60)
	is_true(world.build.place_walls(0, 0, Builder.line_edges(Vector2i(38, 45), Vector2i(56, 45))).ok, "wall")
	_everyone_out(world)


func test_after_closing_everyone_gets_out() -> void:
	var world: World = real_shop()
	_till = first_of(world, &"till").id
	_shelf = first_of(world, &"dry_shelf").id
	stock_display(world, _shelf, &"crisps")
	_total = world.stock.totals(&"crisps")
	to_morning(world, 19.7)
	for i: int in 6:
		send(world, [&"crisps"])
		pass_ticks(world, 8)
	# Nobody at the till.
	_everyone_out(world, false)
	is_true(world.clock.hour() >= 20, "closed by then")
	eq(units_sold.size(), 0, "nothing sold")


func test_everything_bulldozed_around_them() -> void:
	var world: World = _set_up()
	pass_ticks(world, 100)
	is_true(world.build.bulldoze(0, 0, World.START_LOT).ok, "flattened")
	_everyone_out(world, false)
