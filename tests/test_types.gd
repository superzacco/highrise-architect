extends "res://tests/sim_case.gd"
## Types of walls, floors, doors and windows: prices, swapping and openings wider than one edge.


func _init() -> void:
	# The cells these tests are written around.
	lot = Rect2i(18, 18, 12, 12)

const WALL := BuildGrid.EdgeKind.WALL
const DOOR := BuildGrid.EdgeKind.DOOR
const NONE := BuildGrid.EdgeKind.NONE


func _price(world: World, id: StringName) -> int:
	return world.structures[id].unit_price()


## A lot with a plaster wall along the north side of row 24, from x = 20 to 28.
func _walled_world() -> World:
	var world: World = empty_world()
	world.build.place_walls(0, 0, Builder.line_edges(Vector2i(20, 24), Vector2i(28, 24)))
	return world


func _at(x: int) -> Vector3i:
	return Vector3i(x, 24, Edges.NORTH)


func _refused(world: World, result: BuildCheck, reason: String, before: String, what: String) -> void:
	eq(result.ok, false, what + " refused")
	eq(result.reason, reason, what)
	eq(snapshot(world), before, what + " changes nothing")


func test_types_are_kept_and_the_old_kinds_still_read() -> void:
	var world: World = empty_world()
	var grid: BuildGrid = world.get_grid(0)
	var cost: int = world.build.place_room(0, 0, Rect2i(20, 20, 2, 2), &"brick_wall", &"wood_floor").cost
	eq(cost, 4 * _price(world, &"wood_floor") + 8 * _price(world, &"brick_wall"), "priced by type")
	var edge: Vector3i = Edges.north(Vector2i(20, 20))
	eq([grid.get_wall_id(0, edge), grid.get_floor_id(0, Vector2i(20, 20))], [&"brick_wall", &"wood_floor"], "ids")
	eq([grid.get_edge(0, edge), grid.get_floor(0, Vector2i(20, 20))], [WALL, BuildGrid.FloorKind.BASIC], "kinds")
	eq(grid.get_opening(0, edge), null, "no opening")
	world.build.place_opening_type(0, 0, edge, &"staff_door")
	eq([grid.get_edge(0, edge), grid.get_wall_id(0, edge)], [DOOR, &"brick_wall"], "a door, on brick")
	eq(grid.get_opening(0, edge).def_id, &"staff_door", "which door")
	eq([grid.get_wall_id(0, Edges.north(Vector2i(25, 25))), grid.get_floor_id(0, Vector2i(25, 25))], [&"", &""], "nothing there")


func test_swapping_charges_the_difference_and_restarts_the_age() -> void:
	for late: bool in [false, true]:
		var world: World = _walled_world()
		world.build.place_floor(0, 0, Rect2i(20, 20, 2, 1))
		if late:
			pass_ticks(world, 7000)
		var line: Array[Vector3i] = [_at(20), _at(21)]
		var old_wall: int = _price(world, &"plaster_wall") / (2 if late else 1)
		# Two cells at once, so that nothing is lost to rounding.
		var old_floors: int = 2 * _price(world, &"tile_floor") / (2 if late else 1)
		var walls: BuildCheck = world.build.place_walls(0, 0, line, &"metal_wall")
		eq(walls.cost, 2 * (_price(world, &"metal_wall") - old_wall), "walls, late=%s" % late)
		var floors: BuildCheck = world.build.place_floor(0, 0, Rect2i(20, 20, 3, 1), &"carpet_floor")
		eq(floors.cost, 3 * _price(world, &"carpet_floor") - old_floors, "two swapped and one new, late=%s" % late)
		eq(world.get_grid(0).wall_tick(0, _at(20)), world.clock.ticks, "new age")
		eq(world.get_grid(0).floor_tick(0, Vector2i(20, 20)), world.clock.ticks, "new floor age")
		eq(world.build.place_walls(0, 0, line, &"metal_wall").cost, 0, "same type again")
		eq(world.build.place_floor(0, 0, Rect2i(20, 20, 3, 1), &"carpet_floor").cost, 0, "same floor again")


func test_rooms_never_swap() -> void:
	var world: World = empty_world()
	var grid: BuildGrid = world.get_grid(0)
	world.build.place_room(0, 0, Rect2i(20, 20, 2, 2))
	var bigger: BuildCheck = world.build.place_room(0, 0, Rect2i(20, 20, 3, 2), &"brick_wall", &"wood_floor")
	# 2 new floors, 1 north, 1 south and 2 new east walls.
	eq(bigger.cost, 2 * _price(world, &"wood_floor") + 4 * _price(world, &"brick_wall"), "only new parts")
	eq(grid.get_wall_id(0, Edges.west(Vector2i(20, 20))), &"plaster_wall", "old wall stays")
	eq(grid.get_floor_id(0, Vector2i(20, 20)), &"tile_floor", "old floor stays")


func test_swapped_walls_keep_their_openings_and_their_age() -> void:
	var world: World = _walled_world()
	var grid: BuildGrid = world.get_grid(0)
	world.build.place_opening_type(0, 0, _at(21), &"door")
	var placed: int = world.clock.ticks
	pass_ticks(world, 10)
	var line: Array[Vector3i] = Builder.line_edges(Vector2i(20, 24), Vector2i(24, 24))
	var half: BuildCheck = world.build.place_walls(0, 0, line, &"half_wall")
	eq(half.cost, 2 * (_price(world, &"half_wall") - _price(world, &"plaster_wall")), "only the two free edges")
	eq([grid.get_wall_id(0, _at(20)), grid.get_wall_id(0, _at(21))], [&"half_wall", &"plaster_wall"], "door edges skipped")
	world.build.place_walls(0, 0, [_at(22)], &"glass_wall")
	eq(grid.get_wall_id(0, _at(22)), &"glass_wall", "glass holds openings")
	eq([grid.get_opening(0, _at(22)).def_id, grid.get_opening(0, _at(22)).first], [&"door", _at(21)], "door stays")
	eq(grid.opening_tick(0, _at(22)), placed, "door keeps its age")


func test_a_swap_that_cannot_be_paid_changes_nothing() -> void:
	# Enough for the two walls, one cent short of swapping them.
	var cash: int = 2 * wall_price + 2 * (price_of(&"glass_wall") - wall_price) - 1
	var world: World = empty_world(cash)
	world.build.place_walls(0, 0, [_at(20), _at(21)])
	var before: String = snapshot(world)
	_refused(world, world.build.place_walls(0, 0, [_at(20), _at(21)], &"glass_wall"), Builder.NO_MONEY, before, "swap")


func test_wide_openings_run_toward_higher_x_or_y() -> void:
	eq(Builder.opening_edges(Vector3i(3, 4, Edges.NORTH), 2),
			[Vector3i(3, 4, 0), Vector3i(4, 4, 0)] as Array[Vector3i], "north edges")
	eq(Builder.opening_edges(Vector3i(3, 4, Edges.WEST), 2),
			[Vector3i(3, 4, 1), Vector3i(3, 5, 1)] as Array[Vector3i], "west edges")
	var world: World = empty_world()
	var grid: BuildGrid = world.get_grid(0)
	world.build.place_walls(0, 0, Builder.line_edges(Vector2i(22, 20), Vector2i(22, 26)))
	var first := Vector3i(22, 21, Edges.WEST)
	eq(world.build.place_opening_type(0, 0, first, &"shop_window").cost, _price(world, &"shop_window"), "one price")
	var opening: GridOpening = grid.get_opening(0, Vector3i(22, 24, Edges.WEST))
	eq([opening.first, opening.width, opening.def_id], [first, 4, &"shop_window"], "seen from its far edge")
	eq(grid.get_edge(0, Vector3i(22, 24, Edges.WEST)), BuildGrid.EdgeKind.WINDOW, "all of it is window")


func test_openings_need_walls_that_hold_them_on_your_land() -> void:
	var world: World = _walled_world()
	world.build.place_walls(0, 0, [_at(26)], &"half_wall")
	world.build.place_walls(0, 0, Builder.line_edges(Vector2i(28, 22), Vector2i(30, 22)))
	var before: String = snapshot(world)
	_refused(world, world.build.place_opening_type(0, 0, _at(19), &"double_door"), Builder.NEEDS_WALL, before, "half on air")
	_refused(world, world.build.place_opening_type(0, 0, _at(25), &"double_door"), Builder.NO_OPENINGS_HERE, before, "half wall")
	_refused(world, world.build.place_opening_type(0, 0, Vector3i(29, 22, 0), &"double_door"), Builder.NOT_YOURS, before, "off the lot")
	_refused(world, world.build.place_opening_type(0, 0, _at(20), &"brick_wall"), Builder.NOT_AN_OPENING, before, "not a door")
	_refused(world, world.build.place_walls(0, 0, [_at(20)], &"tile_floor"), Builder.UNKNOWN_ITEM, before, "floor as wall")


func test_no_side_wall_can_meet_a_wide_opening_halfway() -> void:
	# The wall runs along x in one pass and along y in the other.
	for turned: bool in [false, true]:
		var turn := func(edge: Vector3i) -> Vector3i:
			return Vector3i(edge.y, edge.x, 1 - edge.z) if turned else edge
		# Side walls meeting the corner at x = 22 from either side.
		for side: Vector3i in [Vector3i(22, 24, Edges.WEST), Vector3i(22, 23, Edges.WEST)]:
			var world: World = empty_world()
			var line: Array[Vector3i] = []
			for x: int in range(20, 26):
				line.append(turn.call(_at(x)))
			world.build.place_walls(0, 0, line)
			var wall: Vector3i = turn.call(side)
			var door: Vector3i = turn.call(_at(21))
			world.build.place_walls(0, 0, [wall])
			var before: String = snapshot(world)
			_refused(world, world.build.place_opening_type(0, 0, door, &"double_door"), Builder.WALL_IN_WAY, before,
					"door onto side wall %s" % wall)
			world.build.remove_edges(0, 0, [wall])
			is_true(world.build.place_opening_type(0, 0, door, &"double_door").ok, "door without it")
			before = snapshot(world)
			_refused(world, world.build.place_walls(0, 0, [wall]), Builder.WALL_IN_WAY, before, "side wall %s" % wall)
			_refused(world, world.build.check_place_walls(0, 0, [wall]), Builder.WALL_IN_WAY, before, "its check")
		# At the outer corners side walls are fine.
		var free: World = empty_world()
		free.build.place_walls(0, 0, [turn.call(_at(21)), turn.call(_at(22)), turn.call(_at(23)), turn.call(_at(24))])
		free.build.place_opening_type(0, 0, turn.call(_at(21)), &"double_door")
		is_true(free.build.place_walls(0, 0, [turn.call(Vector3i(21, 24, 1)), turn.call(Vector3i(25, 23, 1))]).ok, "ends")


func test_a_room_cannot_end_on_a_wide_opening() -> void:
	var world: World = _walled_world()
	world.build.place_opening_type(0, 0, _at(21), &"sliding_door")
	var before: String = snapshot(world)
	_refused(world, world.build.place_room(0, 0, Rect2i(22, 24, 3, 2)), Builder.WALL_IN_WAY, before, "room below")
	is_true(world.build.place_room(0, 0, Rect2i(21, 24, 4, 2)).ok, "a room the width of the door")


func test_removing_any_edge_takes_the_whole_opening() -> void:
	for how: String in ["remove", "bulldoze"]:
		var world: World = _walled_world()
		var grid: BuildGrid = world.get_grid(0)
		world.build.place_opening_type(0, 0, _at(21), &"double_door")
		var expected: int = -(4 * _price(world, &"plaster_wall") + _price(world, &"double_door"))
		var areas: Array[Rect2i] = []
		grid.changed.connect(func(_level: int, area: Rect2i) -> void: areas.append(area))
		var result: BuildCheck = (world.build.remove_edges(0, 0, [_at(23), _at(21)]) if how == "remove"
				else world.build.bulldoze(0, 0, Rect2i(22, 24, 1, 1)))
		eq(result.cost, expected, how + " refunds both walls and one door")
		eq(range(21, 25).map(func(x: int) -> int: return grid.get_edge(0, _at(x))), [NONE, NONE, NONE, NONE], how + " takes all of it")
		eq([grid.get_edge(0, _at(20)), grid.get_edge(0, _at(25))], [WALL, WALL], how + " leaves the rest")
		is_true(areas.size() == 1 and areas[0].encloses(Rect2i(21, 23, 4, 2)), "%s reports %s" % [how, areas])


func test_replacing_openings_refunds_them_whole() -> void:
	var world: World = _walled_world()
	var grid: BuildGrid = world.get_grid(0)
	world.build.place_opening_type(0, 0, _at(21), &"double_door")
	eq(world.build.place_opening_type(0, 0, _at(21), &"double_door").cost, 0, "same again")
	var single: BuildCheck = world.build.place_opening_type(0, 0, _at(23), &"window")
	eq(single.cost, _price(world, &"window") - _price(world, &"double_door"), "the whole double door back")
	eq([grid.get_edge(0, _at(21)), grid.get_opening(0, _at(21))], [WALL, null], "plain wall remains")
	world.build.place_opening_type(0, 0, _at(21), &"door")
	var double: BuildCheck = world.build.place_opening_type(0, 0, _at(21), &"shop_window")
	eq(double.cost, _price(world, &"shop_window") - _price(world, &"door") - _price(world, &"window"), "both singles back")
	var shifted: BuildCheck = world.build.place_opening_type(0, 0, _at(22), &"shop_window")
	eq(shifted.cost, 0, "moving it along one edge costs nothing on the day")
	eq([grid.get_opening(0, _at(21)), grid.get_opening(0, _at(25)).first], [null, _at(22)], "moved")


func test_neighboring_wide_openings_stay_apart() -> void:
	var world: World = _walled_world()
	var grid: BuildGrid = world.get_grid(0)
	world.build.place_opening_type(0, 0, _at(20), &"door")
	world.build.place_opening_type(0, 0, _at(22), &"door")
	eq([grid.get_opening(0, _at(21)).first, grid.get_opening(0, _at(22)).first], [_at(20), _at(22)], "two doors")
	world.build.remove_edges(0, 0, [_at(21)])
	eq([grid.get_edge(0, _at(20)), grid.get_edge(0, _at(22))], [NONE, DOOR], "only one removed")


func test_the_old_opening_call_places_the_plain_ones() -> void:
	var world: World = _walled_world()
	world.build.place_opening(0, 0, _at(20), DOOR)
	world.build.place_opening(0, 0, _at(22), BuildGrid.EdgeKind.WINDOW)
	eq([world.get_grid(0).get_opening(0, _at(20)).def_id, world.get_grid(0).get_opening(0, _at(22)).def_id],
			[&"door", &"window"], "ids")
	eq(world.build.check_place_opening(0, 0, _at(24), WALL).reason, Builder.NOT_AN_OPENING, "not a wall")


func test_prices_are_per_meter_and_square_meter() -> void:
	var world: World = empty_world()
	# 4 x 3 m of room: 8 by 6 cells, and 14 m of wall around it.
	var cost: int = world.build.place_room(0, 0, Rect2i(20, 20, 8, 6)).cost
	eq(cost, 12 * world.structures[&"tile_floor"].price + 14 * world.structures[&"plaster_wall"].price, "room")
	eq(world.build.place_opening_type(0, 0, Edges.north(Vector2i(22, 20)), &"double_door").cost,
			world.structures[&"double_door"].price, "a door has one price")
	for def: StructureDef in world.structures.values():
		if def.kind == StructureDef.Kind.WALL:
			eq(def.unit_price() * roundi(1.0 / BuildGrid.CELL), def.price, "%s divides evenly" % def.id)
		elif def.kind == StructureDef.Kind.FLOOR:
			eq(def.unit_price() * roundi(1.0 / BuildGrid.CELL / BuildGrid.CELL), def.price, "%s divides evenly" % def.id)
