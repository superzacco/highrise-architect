extends "res://tests/shop_case.gd"
## What happens around the till: waiting for change, where the line keeps off, which way people face and
## what they pay with.

var _wait: int = ceili(CustomerTuning.PATIENCE_MINUTES / Clock.MINUTES_PER_TICK)


func _serving() -> Array:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world)
	var customer: Shop.Customer = send(world, [&"crisps"])
	is_true(run_until(world, 500, func() -> bool: return customer.state == Shop.State.AT_TILL), "at the till")
	return [world, till_id, customer]


func test_keeping_them_waiting_renews_their_patience() -> void:
	var setup: Array = _serving()
	var world: World = setup[0]
	var customer: Shop.Customer = setup[2]
	pass_ticks(world, _wait - 60)
	eq(customer.state, Shop.State.AT_TILL, "still there")
	world.shop.call(&"keep_waiting", setup[1])
	pass_ticks(world, _wait - 1)
	eq(customer.state, Shop.State.AT_TILL, "waits afresh")
	pass_ticks(world, 1)
	eq(customer.state, Shop.State.LEAVING, "but not for ever")
	world.shop.call(&"keep_waiting", setup[1])
	world.shop.call(&"keep_waiting", 99999)
	eq(customer.state, Shop.State.LEAVING, "nothing to do with nobody there")


## No place behind a till, off its ends or on the way round them, and all places indoors. Two full lines
## fill the starting shop, so with two only the front places can be kept off those.
func _clear_of_servers(world: World, tills: Array[Rect2i], front: int = CustomerTuning.QUEUE_PLACES) -> void:
	var grid: BuildGrid = world.get_grid(0)
	var line_count: int = 0
	for at: Shop.Till in world.shop._tills.values():
		var line: QueueLine = at._spots
		line_count += 1
		var behind: Array[Vector2i] = []
		var outside: int = 0
		for i: int in line.places.size():
			var corner: Vector2i = line.chain[line.places[i]]
			for till: Rect2i in tills:
				if (i < front and corner.x >= till.position.x - 2 and corner.x <= till.end.x + 2 and corner.y <= till.end.y
						and corner.y >= till.position.y - 8):
					behind.append(corner)
			if grid.get_floor(0, corner) == BuildGrid.FloorKind.NONE:
				outside += 1
		eq(behind, [] as Array[Vector2i], "places on the server's side")
		eq(outside, 0, "places outside")
	eq(line_count, tills.size(), "lines")


func test_the_line_leaves_the_way_behind_the_till_free() -> void:
	var world: World = real_shop()
	to_morning(world)
	world.tick()
	_clear_of_servers(world, [first_of(world, &"till").footprint()])


func test_a_second_till_keeps_both_lines_indoors_and_the_servers_free() -> void:
	var world: World = real_shop()
	world.money.earn(1000000, &"test")
	var first: PlacedObject = first_of(world, &"till")
	var cell := Vector2i(first.footprint().position.x - 4, first.footprint().position.y)
	var second: BuildCheck = world.build.place_object(0, 0, &"till", cell, 0)
	is_true(second.ok, second.reason)
	to_morning(world)
	world.tick()
	_clear_of_servers(world, [first.footprint(), world.get_grid(0).get_object(second.object_id).footprint()], CustomerTuning.QUEUE_HELD_PLACES)


func test_they_face_the_till_and_the_one_ahead() -> void:
	var setup: Array = _serving()
	var world: World = setup[0]
	var first: Shop.Customer = setup[2]
	var others: Array[Shop.Customer] = []
	for i: int in 3:
		others.append(send(world, [&"crisps"]))
		pass_ticks(world, 10)
	is_true(run_until(world, 300, func() -> bool: return others.all(
			func(c: Shop.Customer) -> bool: return c.state == Shop.State.QUEUING)), "all in line")
	world.shop.keep_waiting(setup[1])
	pass_ticks(world, 80)
	var at: Shop.Till = world.shop.till(setup[1])
	eq(at._line.size(), 4, "all four")
	var ahead: Shop.Customer = first
	var footprint: Rect2 = BuildGrid.rect_of(first_of(world, &"till").footprint())
	var row: int = world.people.row_of(first.id)
	var spot: Vector2 = world.people.spots[row]
	_faces(world, first, spot.clamp(footprint.position, footprint.end), "the till")
	for id: int in at._line.slice(1):
		var customer: Shop.Customer = world.shop.customer(id)
		eq(customer.state, Shop.State.QUEUING, "in line")
		var target: Vector2 = world.people.spots[world.people.row_of(ahead.id)]
		_faces(world, customer, target, "the one ahead")
		ahead = customer


func _faces(world: World, customer: Shop.Customer, point: Vector2, label: String) -> void:
	var row: int = world.people.row_of(customer.id)
	var way: Vector2 = point - world.people.spots[row]
	var off: float = absf(angle_difference(world.people.facings[row], atan2(way.x, way.y)))
	is_true(off < 0.1, "faces %s, off by %.2f" % [label, off])


func test_cash_is_mostly_a_likely_amount() -> void:
	var world: World = real_shop()
	var big: int = 0
	var nearest: int = 0
	var tries: int = 4000
	for i: int in tries:
		var total: int = 150 + (i * 37) % 2900
		var given: int = world.shop._cash_for(total)
		is_true(given >= total, "covers it")
		if given - total > 5000:
			big += 1
		if given == ceili(total / 500.0) * 500:
			nearest += 1
	is_true(big < tries / 50, "over 50 back: %d of %d" % [big, tries])
	is_true(nearest > tries / 2, "the next round amount: %d of %d" % [nearest, tries])
	is_true(nearest < tries, "but not always")
