extends "res://tests/sim_case.gd"


func _init() -> void:
	# The cells these tests are written around.
	lot = Rect2i(18, 18, 12, 12)

const WALL := BuildGrid.EdgeKind.WALL
const DOOR := BuildGrid.EdgeKind.DOOR
const WINDOW := BuildGrid.EdgeKind.WINDOW


func test_neighboring_cells_share_one_edge() -> void:
	var world: World = empty_world()
	var grid: BuildGrid = world.get_grid(0)
	world.build.place_room(0, 0, Rect2i(20, 20, 1, 1))
	eq(grid.get_edge(0, Edges.west(Vector2i(21, 20))), WALL, "east wall is the next cell's west edge")
	eq(grid.get_edge(0, Edges.north(Vector2i(20, 21))), WALL, "south wall is the next cell's north edge")
	var second: BuildCheck = world.build.place_room(0, 0, Rect2i(21, 20, 1, 1))
	eq(second.cost, floor_price + 3 * wall_price, "shared wall isn't charged twice")
	eq(Builder.line_edges(Vector2i(20, 20), Vector2i(23, 21)),
			[Vector3i(20, 20, 0), Vector3i(21, 20, 0), Vector3i(22, 20, 0)] as Array[Vector3i], "line along x")
	eq(Builder.line_edges(Vector2i(20, 23), Vector2i(21, 21)),
			[Vector3i(20, 21, 1), Vector3i(20, 22, 1)] as Array[Vector3i], "line along y, dragged backwards")


func test_room_charges_only_new_parts_and_keeps_openings() -> void:
	var world: World = empty_world()
	var first: BuildCheck = world.build.place_room(0, 0, Rect2i(20, 20, 3, 3))
	eq(first.cost, 9 * floor_price + 12 * wall_price, "new room")
	var door: Vector3i = Edges.north(Vector2i(21, 20))
	world.build.place_opening(0, 0, door, DOOR)
	var before: int = world.money.balance
	var bigger: BuildCheck = world.build.place_room(0, 0, Rect2i(20, 20, 4, 3))
	# 3 new floors, 1 north, 1 south and 3 new east walls.
	eq(bigger.cost, 3 * floor_price + 5 * wall_price, "only new parts")
	eq(before - world.money.balance, bigger.cost, "paid what it said")
	eq(world.get_grid(0).get_edge(0, door), DOOR, "door stays")
	eq(world.build.place_room(0, 0, Rect2i(20, 20, 3, 3)).cost, 0, "nothing new")


func test_refusals() -> void:
	var world: World = empty_world()
	var build: Builder = world.build
	var shelf: int = build.place_object(0, 0, &"dry_shelf", Vector2i(20, 20), 0).object_id
	build.place_walls(0, 0, Builder.line_edges(Vector2i(24, 24), Vector2i(27, 24)))
	var before: String = snapshot(world)

	_refused(build.place_room(0, 0, Rect2i(28, 28, 3, 1)), Builder.NOT_YOURS, "room off the lot")
	_refused(build.place_floor(0, 0, Rect2i(17, 18, 2, 1)), Builder.NOT_YOURS, "floor off the lot")
	_refused(build.place_walls(0, 0, Builder.line_edges(Vector2i(28, 20), Vector2i(32, 20))), Builder.NOT_YOURS, "wall leaving the lot")
	_refused(build.place_object(0, 0, &"dry_shelf", Vector2i(29, 20), 0), Builder.NOT_YOURS, "object half off the lot")
	_refused(build.bulldoze(0, 0, Rect2i(16, 16, 4, 4)), Builder.NOT_YOURS, "bulldoze off the lot")
	_refused(build.place_object(0, 0, &"crate", Vector2i(21, 20), 0), Builder.OCCUPIED, "overlap")
	_refused(build.move_object(0, shelf, 0, Vector2i(29, 29), 0), Builder.NOT_YOURS, "move off the lot")
	_refused(build.place_walls(0, 0, [Edges.west(Vector2i(21, 20))]), Builder.OBJECT_IN_WAY, "wall through a shelf")
	_refused(build.place_room(0, 0, Rect2i(21, 20, 2, 2)), Builder.OBJECT_IN_WAY, "room wall through a shelf")
	_refused(build.place_object(0, 0, &"dry_shelf", Vector2i(25, 23), 1), Builder.WALL_IN_WAY, "object across a wall")
	_refused(build.place_opening(0, 0, Edges.north(Vector2i(20, 26)), DOOR), Builder.NEEDS_WALL, "door without wall")
	_refused(build.place_object(0, 0, &"nope", Vector2i(22, 22), 0), Builder.UNKNOWN_ITEM, "unknown def")
	_refused(build.remove_object(0, 999), Builder.GONE, "missing object")
	_refused(build.remove_edges(0, 0, [Edges.north(Vector2i(20, 27))]), Builder.NOTHING_TO_REMOVE, "no wall")
	_refused(build.place_floor(7, 0, Rect2i(20, 20, 1, 1)), Builder.NO_GRID, "wrong grid")
	eq(snapshot(world), before, "refusals change nothing")

	eq(build.place_walls(0, 0, [Edges.north(Vector2i(18, 18))]).ok, true, "wall on the lot border")


func test_not_enough_money_builds_nothing() -> void:
	var world: World = empty_world(floor_price * 4 + wall_price * 7)
	var before: String = snapshot(world)
	var result: BuildCheck = world.build.place_room(0, 0, Rect2i(20, 20, 2, 2))
	_refused(result, Builder.NO_MONEY, "one wall short")
	eq(result.cost, floor_price * 4 + wall_price * 8, "still says the price")
	eq(snapshot(world), before, "nothing was built")
	world.money.earn(wall_price, &"test")
	eq(world.build.place_room(0, 0, Rect2i(20, 20, 2, 2)).ok, true, "exact money is enough")
	eq(world.money.balance, 0, "all spent")
	eq(world.money.pay(1, &"test"), false, "can't overdraw")
	eq(world.money.pay(-100, &"test"), false, "no negative payment")
	eq(world.money.balance, 0, "balance untouched")


func test_refund_full_for_a_day_then_half() -> void:
	var day_ticks: int = roundi(BuildPrices.FULL_REFUND_MINUTES / Clock.MINUTES_PER_TICK)
	for late: bool in [false, true]:
		var world: World = empty_world()
		var crate: int = world.build.place_object(0, 0, &"crate", Vector2i(20, 20), 0).object_id
		world.build.place_room(0, 0, Rect2i(22, 22, 2, 1))
		world.build.place_opening(0, 0, Edges.north(Vector2i(22, 22)), DOOR)
		pass_ticks(world, day_ticks + (1 if late else -1))
		world.build.move_object(0, crate, 0, Vector2i(21, 20), 0)
		var expected_crate: int = 166 if late else 333
		var expected_structure: int = 2 * floor_price + 6 * wall_price + door_price
		if late:
			expected_structure = late_refund(2 * floor_price + 6 * wall_price + door_price)
		eq(world.build.remove_object(0, crate).cost, -expected_crate, "crate, late=%s" % late)
		eq(world.build.bulldoze(0, 0, Rect2i(22, 22, 2, 1)).cost, -expected_structure, "room, late=%s" % late)


func test_bulldozing_an_old_object_refunds_half() -> void:
	var world: World = empty_world()
	world.build.place_object(0, 0, &"crate", Vector2i(20, 20), 0)
	pass_ticks(world, 7000)
	world.build.place_object(0, 0, &"crate", Vector2i(21, 20), 0)
	eq(world.build.bulldoze(0, 0, Rect2i(20, 20, 2, 1)).cost, -(166 + 333), "old one half, new one in full")


func test_starting_things_count_as_old() -> void:
	var world: World = shop_world()
	eq(world.money.balance, 200000, "placing the start costs nothing")
	var shelf: int = world.get_grid(0).get_object_at(0, Vector2i(44, 38))
	eq(world.build.remove_object(0, shelf).cost, -7500, "half price")
	eq(world.money.balance, 207500, "refunded")


func test_swapping_openings_never_creates_money() -> void:
	var world: World = empty_world()
	var edge: Vector3i = Edges.north(Vector2i(20, 20))
	world.build.place_walls(0, 0, Builder.opening_edges(edge, 2))
	eq(world.build.place_opening(0, 0, edge, DOOR).cost, door_price, "door")
	eq(world.build.place_opening(0, 0, edge, DOOR).cost, 0, "same again")
	eq(world.build.place_opening(0, 0, edge, WINDOW).cost, window_price - door_price, "door to window")
	eq(world.build.remove_edges(0, 0, [edge, edge]).cost, -(2 * wall_price + window_price), "listed twice, refunded once")
	eq(world.money.balance, SimTuning.START_MONEY, "back to the start")


func test_bulldoze_takes_touching_objects_and_border_walls() -> void:
	var world: World = empty_world()
	world.build.place_room(0, 0, Rect2i(20, 20, 4, 4))
	var shelf: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(21, 21), 0).object_id
	world.build.bulldoze(0, 0, Rect2i(20, 20, 2, 4))
	var grid: BuildGrid = world.get_grid(0)
	eq(grid.get_object(shelf), null, "object half inside is gone")
	eq(grid.get_object_at(0, Vector2i(22, 21)), -1, "its other cell is free")
	eq(grid.get_floor(0, Vector2i(21, 21)), BuildGrid.FloorKind.NONE, "floor inside")
	eq(grid.get_edge(0, Edges.west(Vector2i(20, 20))), BuildGrid.EdgeKind.NONE, "border wall")
	eq(grid.get_floor(0, Vector2i(22, 21)), BuildGrid.FloorKind.BASIC, "floor outside stays")
	eq(grid.get_edge(0, Edges.east(Vector2i(23, 20))), WALL, "far wall stays")


func test_footprint_in_all_rotations() -> void:
	var world: World = empty_world()
	var grid: BuildGrid = world.get_grid(0)
	var shelf: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(23, 23), 0).object_id
	for turn: int in 4:
		world.build.move_object(0, shelf, 0, Vector2i(23, 23), turn)
		var size: Vector2i = Vector2i(2, 1) if turn % 2 == 0 else Vector2i(1, 2)
		eq(grid.get_object(shelf).footprint(), Rect2i(Vector2i(23, 23), size), "rotation %d" % turn)
		eq(grid.get_object_at(0, Vector2i(24, 23)), shelf if turn % 2 == 0 else -1, "east cell, rotation %d" % turn)
		eq(grid.get_object_at(0, Vector2i(23, 24)), -1 if turn % 2 == 0 else shelf, "south cell, rotation %d" % turn)


func test_levels_are_separate() -> void:
	var world: World = empty_world()
	world.build.place_object(0, 0, &"crate", Vector2i(20, 20), 0)
	eq(world.build.place_object(0, 1, &"crate", Vector2i(20, 20), 0).ok, true, "same cell, other level")
	eq(world.get_grid(0).get_objects_in(1, lot).size(), 1, "one per level")


func test_grid_transform_uses_origin_and_yaw() -> void:
	var grid := BuildGrid.new(3, Vector2i(4, 4), Vector3(10, 0, 5), PI / 2.0)
	var point: Vector3 = grid.get_transform() * Vector3(2, 0, 0)
	is_true(point.is_equal_approx(Vector3(10, 0, 3)), "quarter turn about the origin, got %s" % point)


func _refused(result: BuildCheck, reason: String, what: String) -> void:
	eq(result.ok, false, what + " refused")
	eq(result.reason, reason, what)


func test_refund_is_still_full_at_exactly_24_hours() -> void:
	# 24 game hours are 600 real seconds at 10 ticks each.
	for extra: int in [0, 1]:
		var world: World = empty_world()
		var crate: int = world.build.place_object(0, 0, &"crate", Vector2i(20, 20), 0).object_id
		world.build.place_floor(0, 0, Rect2i(22, 22, 1, 1))
		pass_ticks(world, 6000 + extra)
		eq(world.build.remove_object(0, crate).cost, -333 if extra == 0 else -166, "object, +%d ticks" % extra)
		eq(world.build.bulldoze(0, 0, Rect2i(22, 22, 1, 1)).cost,
				-floor_price if extra == 0 else -late_refund(floor_price), "floor, +%d ticks" % extra)


func test_late_refunds_round_once_per_action() -> void:
	var world: World = empty_world()
	var tile: int = world.structures[&"tile_floor"].price
	var wood: int = world.structures[&"wood_floor"].price
	# Two square meters, so that one piece costs an odd number of cents.
	world.build.place_floor(0, 0, Rect2i(20, 20, 2, 2))
	world.build.place_floor(0, 0, Rect2i(24, 20, 2, 2))
	eq(floor_price % 2, 1, "a tile is an odd number of cents")
	pass_ticks(world, 7000)
	var swap: int = 4 * price_of(&"wood_floor") - tile / 2
	eq(world.build.check_place_floor(0, 0, Rect2i(20, 20, 2, 2), &"wood_floor").cost, swap, "check of a swap")
	eq(world.build.place_floor(0, 0, Rect2i(20, 20, 2, 2), &"wood_floor").cost, swap, "a whole square meter swapped")
	# In parts it never brings more than at once, and loses under a cent each time.
	var parts: int = 0
	for area: Rect2i in [Rect2i(24, 20, 1, 1), Rect2i(25, 20, 1, 1), Rect2i(24, 21, 2, 1)]:
		var check: int = world.build.check_bulldoze(0, 0, area).cost
		var cost: int = world.build.bulldoze(0, 0, area).cost
		eq(check, cost, "check agrees %s" % area)
		parts -= cost
	eq(parts, tile / 2 - 1, "cell, cell, then half a square meter")
	world.build.place_floor(0, 0, Rect2i(24, 20, 2, 2))
	pass_ticks(world, 7000)
	eq(world.build.bulldoze(0, 0, Rect2i(24, 20, 2, 2)).cost, -tile / 2, "a whole square meter at once")
