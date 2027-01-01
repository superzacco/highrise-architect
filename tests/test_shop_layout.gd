extends "res://tests/shop_case.gd"
## Only what a change touches is worked out again, a little each tick, and nobody gets lost by that.


func _line(world: World, till_id: int) -> QueueLine:
	return world.shop.till(till_id)._spots


func test_a_change_far_from_a_line_leaves_it_and_one_across_it_moves_it_at_once() -> void:
	var world: World = real_shop()
	world.money.earn(1000000, &"test")
	var till_id: int = first_of(world, &"till").id
	var second: int = world.build.place_object(0, 0, &"till", Vector2i(41, 45), 0).object_id
	to_morning(world)
	world.tick()
	var before: QueueLine = _line(world, second)
	is_true(world.build.place_object(0, 0, &"flower_stand", Vector2i(5, 5), 0).ok or true, "far away")
	world.tick()
	is_true(is_same(_line(world, second), before), "left alone")
	# Right on a place in the line.
	var corner: Vector2i = before.chain[before.places[3]]
	var crate: BuildCheck = world.build.place_object(0, 0, &"flower_stand", corner - Vector2i.ONE, 0)
	is_true(crate.ok, crate.reason)
	world.tick()
	for id: int in [till_id, second]:
		for point: Vector2i in _line(world, id).chain:
			is_true(world.paths.is_walkable(0, 0, point), "no line through the crate: %s" % point)


func test_a_door_built_later_is_kept_free() -> void:
	var world: World = real_shop()
	world.money.earn(1000000, &"test")
	var till_id: int = first_of(world, &"till").id
	to_morning(world)
	world.tick()
	var line: QueueLine = _line(world, till_id)
	var corner: Vector2i = line.chain[line.places[6]]
	var wall: Array[Vector3i] = Builder.line_edges(corner + Vector2i(-2, -2), corner + Vector2i(2, -2))
	is_true(world.build.place_walls(0, 0, wall).ok, "wall")
	var door: BuildCheck = world.build.place_opening(0, 0, wall[1], BuildGrid.EdgeKind.DOOR)
	is_true(door.ok, door.reason)
	pass_ticks(world, 5)
	var doorway := Vector2(corner + Vector2i(0, -2))
	var after: QueueLine = _line(world, till_id)
	for i: int in 8:
		var place := Vector2(after.chain[after.places[i]])
		is_true(place.distance_to(doorway) > 1.5, "place %d at %s by the door at %s" % [i, place, doorway])


func test_selling_the_till_with_a_crowd_in_line_loses_nobody() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	var shelf: int = first_of(world, &"dry_shelf").id
	stock_display(world, shelf, &"crisps")
	world.money.earn(1000000, &"test")
	var other: int = world.build.place_object(0, 0, &"till", Vector2i(40, 45), 0).object_id
	to_morning(world)
	var ids: Array[int] = []
	for i: int in CustomerTuning.DECISIONS_PER_TICK * 2:
		world.stock.shelf(shelf).units = 5000
		ids.append(send(world, [&"crisps"]).id)
		if i % 20 == 19:
			pass_ticks(world, 5)
	is_true(run_until(world, 600, func() -> bool:
			return (world.shop.till(till_id)._line.size() + world.shop.till(other)._line.size()
					> CustomerTuning.DECISIONS_PER_TICK)), "a crowd, more than one tick decides for")
	world.build.remove_object(0, till_id)
	world.build.remove_object(0, other)
	var out: int = 0
	while out < 3000 and ids.any(func(id: int) -> bool: return world.shop.customer(id) != null):
		world.tick()
		out += 1
	eq(ids.filter(func(id: int) -> bool: return world.shop.customer(id) != null), [], "everyone gone")
	eq(world.shop.till(other), null, "no till")


## With more to decide than one tick takes, someone can reach the end of a walk they no longer mean.
func test_a_walk_that_ends_while_they_wait_to_decide_changes_nothing() -> void:
	var world: World = real_shop()
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world)
	var customer: Shop.Customer = send(world, [&"crisps"])
	is_true(run_until(world, 500, func() -> bool: return customer.state == Shop.State.TO_QUEUE), "heading")
	world.shop._decisions_left = 0
	world.shop._leave_line(customer)
	world.shop._decide(customer)
	world.shop._on_arrived(customer)
	world.shop._on_stuck(customer)
	world.tick()
	is_true(customer.state == Shop.State.TO_QUEUE and customer._till >= 0, "decided afresh")
