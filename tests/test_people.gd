extends "res://tests/sim_case.gd"
## Bodies that walk, on the bare starting lot.

const FROM := Vector2i(38, 38)
const TO := Vector2i(56, 38)
const SPEED := 1.4


func _goals(corner: Vector2i) -> Array[Vector2i]:
	return [corner]


## Ticks until they stop walking, at most this many.
func _walk(world: World, id: int, ticks: int) -> int:
	for i: int in ticks:
		if not world.people.is_walking(id):
			return i
		world.tick()
	return ticks


func _spot(world: World, id: int) -> Vector2:
	return world.people.spots[world.people.row_of(id)]


func test_walking_takes_distance_over_speed_and_standing_is_still() -> void:
	var world: World = empty_world()
	var id: int = world.people.add(People.Kind.CUSTOMER, 0, 0, FROM, SPEED)
	world.people.walk_to(id, _goals(TO))
	var ticks: int = _walk(world, id, 400)
	# 9 m at 1.4 m a second, 10 ticks a second.
	is_true(absi(ticks - 65) <= 2, "took %d ticks" % ticks)
	eq(_spot(world, id), BuildGrid.corner(TO), "there")
	is_true(not world.people.is_stuck(id), "not stuck")
	world.tick()
	eq(world.people.last_spots[world.people.row_of(id)], _spot(world, id), "standing")


func test_rows_are_used_again_and_ids_are_not() -> void:
	var world: World = empty_world()
	var first: int = world.people.add(People.Kind.CUSTOMER, 0, 0, FROM, SPEED)
	var second: int = world.people.add(People.Kind.STAFF, 0, 0, TO, SPEED)
	var gone: Array[int] = []
	world.people.removed.connect(func(id: int) -> void: gone.append(id))
	world.people.remove(first)
	var third: int = world.people.add(People.Kind.CUSTOMER, 0, 0, FROM, SPEED)
	eq(gone, [first] as Array[int], "signal")
	eq(world.people.count(), 2, "two")
	eq(world.people.ids.size(), 2, "row used again")
	is_true(third != first and third > second, "new id")
	eq(world.people.rows().size(), 2, "rows")


func test_nobody_walks_through_a_wall_built_in_the_way() -> void:
	var world: World = empty_world()
	var walkers: Array[int] = []
	for i: int in 250:
		var id: int = world.people.add(People.Kind.CUSTOMER, 0, 0, FROM + Vector2i(0, i % 5), SPEED)
		world.people.walk_to(id, _goals(TO))
		walkers.append(id)
	pass_ticks(world, 30)
	var wall: Array[Vector3i] = Builder.line_edges(Vector2i(48, 36), Vector2i(48, 52))
	is_true(world.build.place_walls(0, 0, wall).ok, "wall")
	var crossed: int = 0
	for tick: int in 500:
		world.tick()
		for id: int in walkers:
			var row: int = world.people.row_of(id)
			var a: Vector2 = world.people.last_spots[row]
			var b: Vector2 = world.people.spots[row]
			if (a.x - 24.0) * (b.x - 24.0) < 0.0 and minf(a.y, b.y) > 18.0 and maxf(a.y, b.y) < 26.0:
				crossed += 1
	eq(crossed, 0, "through the wall")
	var there: int = walkers.filter(func(id: int) -> bool: return _spot(world, id) == BuildGrid.corner(TO)).size()
	eq(there, walkers.size(), "all got round it")


func test_walled_in_they_wait_then_step_out() -> void:
	var world: World = empty_world()
	is_true(world.build.place_room(0, 0, Rect2i(38, 38, 6, 6)).ok, "room")
	var id: int = world.people.add(People.Kind.CUSTOMER, 0, 0, Vector2i(40, 40), SPEED)
	world.people.walk_to(id, _goals(TO))
	world.tick()
	is_true(world.people.is_stuck(id), "stuck")
	var wait: int = ceili(CustomerTuning.TRAPPED_MINUTES / Clock.MINUTES_PER_TICK)
	var start: Vector2 = _spot(world, id)
	pass_ticks(world, wait - 5)
	eq(_spot(world, id), start, "still waiting")
	pass_ticks(world, 10)
	_walk(world, id, 300)
	eq(_spot(world, id), BuildGrid.corner(TO), "got out")


func test_no_goal_at_all_is_stuck_until_there_is_one() -> void:
	var world: World = empty_world()
	var id: int = world.people.add(People.Kind.CUSTOMER, 0, 0, FROM, SPEED)
	world.people.walk_to(id, [] as Array[Vector2i])
	pass_ticks(world, 400)
	is_true(world.people.is_stuck(id), "nowhere to go")
	eq(_spot(world, id), BuildGrid.corner(FROM), "stays")
	world.people.walk_to(id, _goals(TO))
	_walk(world, id, 300)
	eq(_spot(world, id), BuildGrid.corner(TO), "goes when told")


func test_follow_walks_the_points_given() -> void:
	var world: World = empty_world()
	var id: int = world.people.add(People.Kind.CUSTOMER, 0, 0, FROM, SPEED)
	world.people.follow(id, PackedVector2Array([BuildGrid.corner(FROM + Vector2i(2, 0))]))
	pass_ticks(world, 2)
	world.people.follow(id, PackedVector2Array([BuildGrid.corner(FROM + Vector2i(2, 2))]))
	_walk(world, id, 60)
	eq(_spot(world, id), BuildGrid.corner(FROM + Vector2i(2, 2)), "one after the other")
