extends "res://tests/sim_case.gd"
## Walking routes: what blocks, what edits change, and agreement with a brute-force search.

const LOT := Rect2i(0, 0, 10, 8)
const RICH := 1000000000

## Whether the brute-force search below may use staff doors.
var _staff: bool = false


## One owned, bare grid of this size on level 0.
func _open_world(size: Vector2i = LOT.size) -> World:
	var world := World.new(make_defs(), 1)
	var grid := BuildGrid.new(0, size)
	grid.owned.append(Rect2i(Vector2i.ZERO, size))
	world.grids.append(grid)
	world.money.earn(RICH, &"test")
	return world


## A wall along the west side of column x, over the whole height of the grid.
func _wall_column(world: World, x: int, level: int = 0) -> void:
	var height: int = world.get_grid(0).size.y
	world.build.place_walls(0, level, Builder.line_edges(Vector2i(x, 0), Vector2i(x, height)))


func _goals(cells: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(cells)
	return result


func _near(actual: float, expected: float, what: String) -> void:
	checks += 1
	if not (actual == expected or absf(actual - expected) < 0.01):
		failures.append("%s: expected %s, actual %s" % [what, expected, actual])


func test_open_ground_is_shortest_by_real_distance() -> void:
	var world: World = _open_world()
	var goal: Array[Vector2i] = _goals([Vector2i(5, 3)])
	var path: PackedVector2Array = world.paths.find_path(0, 0, Vector2i(1, 1), goal)
	eq(path.size(), 4, "two diagonals and two straights")
	eq(path[path.size() - 1], Vector2(5.5, 3.5), "ends at the goal's center")
	_near(world.paths.distance(0, 0, Vector2i(1, 1), goal), 2.0 + 2.0 * sqrt(2.0), "meters")
	eq(world.paths.find_path(0, 0, Vector2i(5, 3), goal).size(), 0, "already there")
	is_true(world.paths.can_reach(0, 0, Vector2i(5, 3), goal), "already there counts as reachable")
	_near(world.paths.distance(0, 0, Vector2i(5, 3), goal), 0.0, "no distance")


func test_walls_windows_and_doors() -> void:
	var world: World = _open_world()
	var from := Vector2i(1, 1)
	var goal: Array[Vector2i] = _goals([Vector2i(8, 1)])
	_near(world.paths.distance(0, 0, from, goal), 7.0, "straight across")
	_wall_column(world, 5)
	is_true(not world.paths.can_reach(0, 0, from, goal), "walled off")
	eq(world.paths.find_path(0, 0, from, goal).size(), 0, "no path")
	eq(world.paths.distance(0, 0, from, goal), INF, "no distance")
	world.build.place_opening(0, 0, Edges.west(Vector2i(5, 6)), BuildGrid.EdgeKind.WINDOW)
	is_true(not world.paths.can_reach(0, 0, from, goal), "a window is no way through")
	world.build.place_opening(0, 0, Edges.west(Vector2i(5, 6)), BuildGrid.EdgeKind.DOOR)
	is_true(world.paths.can_reach(0, 0, from, goal), "a door is")
	var path: PackedVector2Array = world.paths.find_path(0, 0, from, goal)
	var through: int = path.find(Vector2(4.5, 6.5))
	is_true(through >= 0 and path[through + 1] == Vector2(5.5, 6.5), "straight through the doorway: %s" % path)
	world.build.remove_edges(0, 0, [Edges.west(Vector2i(5, 6))] as Array[Vector3i])
	_near(world.paths.distance(0, 0, from, goal), _brute(world, 0, from, goal), "gap left by the removed door")
	world.build.remove_edges(0, 0, Builder.line_edges(Vector2i(5, 0), Vector2i(5, 8)))
	_near(world.paths.distance(0, 0, from, goal), 7.0, "wall gone")


func test_corners_are_never_cut() -> void:
	var from := Vector2i(1, 1)
	var goal: Array[Vector2i] = _goals([Vector2i(2, 2)])
	var world: World = _open_world()
	world.build.place_object(0, 0, &"crate", Vector2i(2, 1), 0)
	_near(world.paths.distance(0, 0, from, goal), 2.0, "round a blocked cell")
	eq(world.paths.find_path(0, 0, from, goal)[0], Vector2(1.5, 2.5), "by the free side")
	# A single wall piece that ends at the corner the diagonal would cross.
	for edge: Vector3i in [Edges.east(from), Edges.south(from), Edges.north(Vector2i(2, 2)), Edges.west(Vector2i(2, 2))]:
		world = _open_world()
		world.build.place_walls(0, 0, [edge] as Array[Vector3i])
		_near(world.paths.distance(0, 0, from, goal), 2.0, "past the end of the wall %s" % edge)


func test_furniture_blocks_and_removing_it_frees() -> void:
	var world: World = _open_world(Vector2i(6, 3))
	var from := Vector2i(0, 1)
	var goal: Array[Vector2i] = _goals([Vector2i(5, 1)])
	_near(world.paths.distance(0, 0, from, goal), 5.0, "clear")
	var id: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(2, 1), 0).object_id
	is_true(not world.paths.is_walkable(0, 0, Vector2i(3, 1)), "under the shelf")
	_near(world.paths.distance(0, 0, from, goal), _brute(world, 0, from, goal), "round it")
	world.build.place_object(0, 0, &"crate", Vector2i(2, 0), 0)
	world.build.place_object(0, 0, &"crate", Vector2i(2, 2), 0)
	is_true(not world.paths.can_reach(0, 0, from, goal), "aisle closed")
	eq(world.paths.distance(0, 0, from, goal), INF, "no distance")
	world.build.remove_object(0, id)
	_near(world.paths.distance(0, 0, from, goal), 5.0, "open again")


func test_objects_that_do_not_block() -> void:
	var defs: Array[ObjectDef] = make_defs()
	var rug: ObjectDef = make_def(&"rug", Vector2i(1, 1), 10)
	rug.blocks_walking = false
	defs.append(rug)
	var world := World.new(defs, 1)
	world.start_shop()
	is_true(world.build.place_object(0, 0, &"rug", Vector2i(23, 22), 0).ok, "rug placed")
	is_true(world.paths.is_walkable(0, 0, Vector2i(23, 22)), "walk over it")


func test_bulldoze_opens_the_way() -> void:
	var world: World = _open_world()
	var from := Vector2i(1, 1)
	var goal: Array[Vector2i] = _goals([Vector2i(8, 1)])
	_wall_column(world, 5)
	is_true(not world.paths.can_reach(0, 0, from, goal), "walled off")
	eq(world.paths.distance(0, 0, from, goal), INF, "no distance")
	world.build.bulldoze(0, 0, Rect2i(4, 3, 2, 2))
	is_true(world.paths.can_reach(0, 0, from, goal), "through the hole")
	_near(world.paths.distance(0, 0, from, goal), _brute(world, 0, from, goal), "by way of the hole")


func test_ground_needs_no_floor_and_upper_levels_do() -> void:
	var world: World = _open_world()
	var goal: Array[Vector2i] = _goals([Vector2i(6, 2)])
	is_true(world.paths.is_walkable(0, 0, Vector2i(2, 2)), "bare ground")
	is_true(not world.paths.is_walkable(0, 1, Vector2i(2, 2)), "thin air")
	world.build.place_floor(0, 1, Rect2i(1, 2, 3, 1))
	world.build.place_floor(0, 1, Rect2i(5, 2, 3, 1))
	is_true(world.paths.is_walkable(0, 1, Vector2i(2, 2)), "floor")
	is_true(not world.paths.can_reach(0, 1, Vector2i(2, 2), goal), "gap in the floor")
	var before: int = world.paths.version(0, 1)
	var ground: int = world.paths.version(0, 0)
	world.build.place_floor(0, 1, Rect2i(4, 2, 1, 1))
	is_true(world.paths.version(0, 1) > before, "upper level changed")
	eq(world.paths.version(0, 0), ground, "ground did not")
	_near(world.paths.distance(0, 1, Vector2i(2, 2), goal), 4.0, "bridged")
	world.build.bulldoze(0, 1, Rect2i(4, 2, 1, 1))
	eq(world.paths.distance(0, 1, Vector2i(2, 2), goal), INF, "bridge gone")


func test_outside_the_grid_and_unknown_places() -> void:
	var world: World = _open_world()
	var goal: Array[Vector2i] = _goals([Vector2i(2, 2)])
	is_true(not world.paths.is_walkable(0, 0, Vector2i(-1, 0)), "off the grid")
	is_true(not world.paths.is_walkable(7, 0, Vector2i(1, 1)), "no such grid")
	is_true(not world.paths.is_walkable(0, -1, Vector2i(1, 1)), "below ground")
	is_true(not world.paths.can_reach(0, 0, Vector2i(1, 1), _goals([])), "no goals")
	is_true(not world.paths.can_reach(0, 0, Vector2i(1, 1), _goals([Vector2i(99, 0)])), "goal off the grid")
	eq(world.paths.distance(7, 0, Vector2i(1, 1), goal), INF, "distance on no grid")
	eq(world.paths.find_path(0, 0, Vector2i(-1, 1), goal).size(), 0, "path from off the grid")


func test_grids_added_later_work_and_are_separate() -> void:
	var world: World = shop_world()
	var goal: Array[Vector2i] = _goals([Vector2i(5, 1)])
	eq(world.paths.distance(3, 0, Vector2i(0, 1), goal), INF, "not there yet")
	var grid := BuildGrid.new(3, Vector2i(8, 4))
	grid.owned.append(Rect2i(0, 0, 8, 4))
	world.grids.append(grid)
	_near(world.paths.distance(3, 0, Vector2i(0, 1), goal), 5.0, "new grid")
	var shop: int = world.paths.version(0, 0)
	world.build.place_walls(3, 0, Builder.line_edges(Vector2i(3, 0), Vector2i(3, 4)))
	is_true(not world.paths.can_reach(3, 0, Vector2i(0, 1), goal), "hears of its edits")
	eq(world.paths.version(0, 0), shop, "the other grid is untouched")


func test_version_moves_only_when_walking_can_change() -> void:
	var world: World = _open_world()
	var before: int = world.paths.version(0, 0)
	world.build.place_floor(0, 0, Rect2i(1, 1, 2, 2))
	eq(world.paths.version(0, 0), before, "ground floor tiles change nothing")
	world.build.place_walls(0, 0, [Edges.west(Vector2i(4, 4))] as Array[Vector3i])
	var walled: int = world.paths.version(0, 0)
	is_true(walled > before, "wall")
	world.build.place_opening(0, 0, Edges.west(Vector2i(4, 4)), BuildGrid.EdgeKind.DOOR)
	is_true(world.paths.version(0, 0) > walled, "door")


func test_starting_on_a_blocked_cell() -> void:
	var world: World = _open_world()
	var goal: Array[Vector2i] = _goals([Vector2i(8, 1)])
	var from := Vector2i(2, 1)
	_near(world.paths.distance(0, 0, from, goal), 6.0, "before")
	world.build.place_object(0, 0, &"crate", from, 0)
	is_true(world.paths.can_reach(0, 0, from, goal), "not stuck")
	var path: PackedVector2Array = world.paths.find_path(0, 0, from, goal)
	is_true(not path.is_empty(), "gets a path")
	_near(path[0].distance_to(Vector2(2.5, 1.5)), 1.0, "first steps next door")
	eq(path[path.size() - 1], Vector2(8.5, 1.5), "and arrives")
	is_true(world.paths.distance(0, 0, from, goal) < INF, "has a distance")
	# The nearest free cell may be the goal itself.
	eq(world.paths.find_path(0, 0, from, _goals([Vector2i(3, 1)])), PackedVector2Array([Vector2(3.5, 1.5)]),
			"one step onto the goal")


func test_blocked_start_steps_to_the_side_that_leads_on() -> void:
	# A crate with a wall on its east side: the cell beyond that wall is not a way out.
	var world: World = _open_world()
	var from := Vector2i(4, 1)
	_wall_column(world, 5)
	world.build.place_object(0, 0, &"crate", from, 0)
	var goal: Array[Vector2i] = _goals([Vector2i(1, 1)])
	eq(world.paths.find_path(0, 0, from, goal)[0], Vector2(3.5, 1.5), "out to the west")
	# Boxed in by furniture as well: still gets out to where the goal is.
	for cell: Vector2i in [Vector2i(3, 1), Vector2i(4, 0), Vector2i(4, 2)]:
		world.build.place_object(0, 0, &"crate", cell, 0)
	is_true(world.paths.can_reach(0, 0, from, goal), "through the furniture")
	eq(world.paths.find_path(0, 0, from, goal)[0].x < 5.0, true, "on the right side of the wall")


func test_a_field_left_behind_by_many_edits_catches_up() -> void:
	var world: World = _open_world()
	var from := Vector2i(1, 1)
	var goal: Array[Vector2i] = _goals([Vector2i(8, 1)])
	_near(world.paths.distance(0, 0, from, goal), 7.0, "before")
	_wall_column(world, 5)
	for i: int in Paths.EDIT_LOG + 2:
		world.build.place_object(0, 0, &"crate", Vector2i(0, 7), 0)
		world.build.bulldoze(0, 0, Rect2i(0, 7, 1, 1))
	eq(world.paths.distance(0, 0, from, goal), INF, "knows about the wall")


func test_paths_are_current_when_others_hear_of_a_change() -> void:
	var world: World = shop_world()
	var from := Vector2i(20, 20)
	var street: Array[Vector2i] = _goals([Vector2i(24, 28)])
	is_true(world.paths.can_reach(0, 0, from, street), "out through both doors")
	var heard: Array = []
	world.get_grid(0).changed.connect(func(_level: int, _area: Rect2i) -> void:
		heard.append(world.paths.can_reach(0, 0, from, street)))
	world.build.remove_edges(0, 0, [Edges.west(Vector2i(22, 20))] as Array[Vector3i])
	world.build.place_walls(0, 0, [Edges.west(Vector2i(22, 20))] as Array[Vector3i])
	eq(heard, [true, false], "during the change")


func test_nearest_of_several_goals() -> void:
	var world: World = _open_world()
	var goals: Array[Vector2i] = _goals([Vector2i(9, 7), Vector2i(3, 1)])
	var path: PackedVector2Array = world.paths.find_path(0, 0, Vector2i(1, 1), goals)
	eq(path[path.size() - 1], Vector2(3.5, 1.5), "the closer one")
	world.build.place_object(0, 0, &"crate", Vector2i(3, 1), 0)
	path = world.paths.find_path(0, 0, Vector2i(1, 1), goals)
	eq(path[path.size() - 1], Vector2(9.5, 7.5), "the other once the first is built over")
	# Walking distance counts, not straight line.
	world = _open_world()
	_wall_column(world, 3)
	world.build.place_opening(0, 0, Edges.west(Vector2i(3, 7)), BuildGrid.EdgeKind.DOOR)
	path = world.paths.find_path(0, 0, Vector2i(2, 0), _goals([Vector2i(3, 0), Vector2i(0, 3)]))
	eq(path[path.size() - 1], Vector2(0.5, 3.5), "the one not behind the wall")


func test_stand_cells_in_every_rotation() -> void:
	var at := Vector2i(4, 3)
	var expected: Array = [
		[Vector2i(4, 4), Vector2i(5, 4)],
		[Vector2i(3, 3), Vector2i(3, 4)],
		[Vector2i(4, 2), Vector2i(5, 2)],
		[Vector2i(5, 3), Vector2i(5, 4)],
	]
	for turn: int in 4:
		var world: World = _open_world()
		var id: int = world.build.place_object(0, 0, &"dry_shelf", at, turn).object_id
		var shelf: PlacedObject = world.get_grid(0).get_object(id)
		eq(world.paths.stand_cells(0, shelf), _goals(expected[turn]), "front at turn %d" % turn)


func test_stand_cells_fall_back_when_the_front_is_cut_off() -> void:
	var world: World = _open_world()
	var id: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(4, 3), 0).object_id
	var shelf: PlacedObject = world.get_grid(0).get_object(id)
	world.build.place_walls(0, 0, [Edges.south(Vector2i(4, 3))] as Array[Vector3i])
	eq(world.paths.stand_cells(0, shelf), _goals([Vector2i(5, 4)]), "only the unwalled half of the front")
	world.build.place_object(0, 0, &"crate", Vector2i(5, 4), 0)
	var cells: Array[Vector2i] = world.paths.stand_cells(0, shelf)
	eq(cells, _goals([Vector2i(3, 3), Vector2i(4, 2), Vector2i(5, 2), Vector2i(6, 3)]), "any open side")
	world.build.place_room(0, 0, Rect2i(4, 3, 2, 1))
	eq(world.paths.stand_cells(0, shelf), _goals([]), "sealed in")


func test_staff_doors_let_only_staff_through() -> void:
	var world: World = _open_world()
	_wall_column(world, 5)
	var paths: Paths = world.paths
	var from := Vector2i(1, 1)
	var goal: Array[Vector2i] = _goals([Vector2i(8, 1)])
	var edge: Vector3i = Edges.west(Vector2i(5, 1))
	var seen: Array[int] = [paths.version(0, 0)]
	var changed := func(what: String) -> void:
		var now: int = paths.version(0, 0)
		is_true(now > seen[0], what + " bumps the version")
		seen[0] = now

	is_true(world.build.place_opening_type(0, 0, edge, &"staff_door").ok, "placed")
	changed.call("a staff door in a wall")
	is_true(not paths.can_reach(0, 0, from, goal), "closed to the public")
	eq(paths.find_path(0, 0, from, goal).size(), 0, "no public path")
	eq(paths.distance(0, 0, from, goal), INF, "no public distance")
	is_true(paths.can_reach(0, 0, from, goal, true), "open to staff")
	eq(paths.find_path(0, 0, from, goal, true).size(), 7, "straight through")
	_near(paths.distance(0, 0, from, goal, true), 7.0, "staff distance")

	world.build.place_opening_type(0, 0, edge, &"door")
	changed.call("staff to plain door")
	_near(paths.distance(0, 0, from, goal), 7.0, "public through a plain door")
	_near(paths.distance(0, 0, from, goal, true), 7.0, "staff too")
	world.build.place_opening_type(0, 0, edge, &"staff_door")
	changed.call("plain to staff door")
	is_true(not paths.can_reach(0, 0, from, goal), "closed again")
	is_true(paths.can_reach(0, 0, from, goal, true), "staff still through")
	world.build.remove_edges(0, 0, [edge])
	changed.call("removing the staff door")
	_near(paths.distance(0, 0, from, goal), 7.0, "public through the gap")
	_near(paths.distance(0, 0, from, goal, true), 7.0, "staff through the gap")
	# A change the staff door's wall copy sees only as staff: the door goes back to plain wall.
	world.build.place_walls(0, 0, [edge])
	world.build.place_opening_type(0, 0, edge, &"staff_door")
	is_true(paths.can_reach(0, 0, from, goal, true), "a new staff door")
	seen[0] = paths.version(0, 0)
	world.build.remove_edges(0, 0, [edge])
	world.build.place_walls(0, 0, [edge])
	changed.call("a staff door turned into wall")
	is_true(not paths.can_reach(0, 0, from, goal, true), "no way for staff either")


func test_only_levels_with_staff_doors_are_kept_twice() -> void:
	var world: World = _open_world()
	_wall_column(world, 5)
	var from := Vector2i(1, 1)
	var goal: Array[Vector2i] = _goals([Vector2i(8, 1)])
	var edge: Vector3i = Edges.west(Vector2i(5, 1))
	world.build.place_opening_type(0, 0, edge, &"door")
	world.paths.distance(0, 0, from, goal)
	world.paths.distance(0, 0, from, goal, true)
	eq(_cached(world), 1, "staff share the public field")
	world.build.place_opening_type(0, 0, edge, &"staff_door")
	world.paths.distance(0, 0, from, goal)
	world.paths.distance(0, 0, from, goal, true)
	eq(_cached(world), 2, "one each")
	world.build.place_opening_type(0, 0, edge, &"door")
	eq(world.paths.get("_field_count"), 1, "the dropped copy's field is no longer counted")
	world.paths.distance(0, 0, from, goal, true)
	eq(_cached(world), 1, "shared again")


func test_a_shelf_behind_a_staff_door_is_not_served_from_the_shop() -> void:
	var world: World = _open_world()
	world.build.place_room(0, 0, Rect2i(0, 0, 4, 4))
	world.build.place_opening_type(0, 0, Edges.west(Vector2i(4, 1)), &"staff_door")
	# In the back room, facing east at the door.
	var id: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(3, 1), 3).object_id
	var shelf: PlacedObject = world.get_grid(0).get_object(id)
	eq(world.paths.stand_cells(0, shelf), _goals([Vector2i(3, 3), Vector2i(2, 1), Vector2i(2, 2), Vector2i(3, 0)]),
			"only from inside the back room")
	eq(world.paths.stand_cells(0, shelf, true), _goals([Vector2i(4, 1)]), "staff use the front")


func test_a_shelf_facing_a_staff_door_falls_back_to_its_free_sides() -> void:
	var world: World = _open_world()
	world.build.place_room(0, 0, Rect2i(0, 0, 4, 4))
	world.build.place_opening_type(0, 0, Edges.west(Vector2i(4, 1)), &"staff_door")
	# In the shop, facing west at the door.
	var id: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(4, 1), 1).object_id
	var shelf: PlacedObject = world.get_grid(0).get_object(id)
	eq(world.paths.stand_cells(0, shelf), _goals([Vector2i(4, 0), Vector2i(5, 1), Vector2i(5, 2), Vector2i(4, 3)]),
			"the public go to the other sides")
	eq(world.paths.stand_cells(0, shelf, true), _goals([Vector2i(3, 1)]), "staff stand beyond the door")


func test_diagonals_never_cut_a_door_post() -> void:
	var from := Vector2i(4, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(5, 4)])
	# A double door.
	var world: World = _open_world()
	_wall_column(world, 5)
	for y: int in [3, 4]:
		world.build.place_opening(0, 0, Edges.west(Vector2i(5, y)), BuildGrid.EdgeKind.DOOR)
	_near(world.paths.distance(0, 0, from, goal), 2.0, "through a double door")
	eq(world.paths.find_path(0, 0, from, goal).size(), 2, "two straight steps")
	# A door at the free end of a wall.
	world = _open_world()
	world.build.place_walls(0, 0, Builder.line_edges(Vector2i(5, 0), Vector2i(5, 4)))
	_near(world.paths.distance(0, 0, from, goal), 2.0, "past the free end of the wall")
	world.build.place_opening(0, 0, Edges.west(Vector2i(5, 3)), BuildGrid.EdgeKind.DOOR)
	_near(world.paths.distance(0, 0, from, goal), 2.0, "past the post of the door at the end")
	# The corner of a room, with a door on both of its sides.
	world = _open_world()
	world.build.place_room(0, 0, Rect2i(2, 2, 3, 3))
	world.build.place_opening(0, 0, Edges.east(Vector2i(4, 4)), BuildGrid.EdgeKind.DOOR)
	world.build.place_opening(0, 0, Edges.south(Vector2i(4, 4)), BuildGrid.EdgeKind.DOOR)
	_near(world.paths.distance(0, 0, Vector2i(4, 4), _goals([Vector2i(5, 5)])), 2.0, "round the corner post")


## A dead end one cell wide, full of shelves, with a crate across its mouth.
func test_the_way_out_of_a_blocked_cell_goes_round_walls() -> void:
	# Once closed to the north with the way out south, once the other way about.
	for flip: bool in [false, true]:
		var world: World = _open_world()
		var rows := Vector2i(2, 6) if flip else Vector2i(1, 5)
		for x: int in [4, 5]:
			world.build.place_walls(0, 0, Builder.line_edges(Vector2i(x, rows.x), Vector2i(x, rows.y)))
		var closed: int = rows.y if flip else rows.x
		world.build.place_walls(0, 0, [Edges.north(Vector2i(4, closed))] as Array[Vector3i])
		for y: int in [rows.x, rows.x + 2]:
			is_true(world.build.place_object(0, 0, &"dry_shelf", Vector2i(4, y), 1).ok, "shelf")
		var mouth := Vector2i(4, 1 if flip else 5)
		is_true(world.build.place_object(0, 0, &"crate", mouth, 0).ok, "crate")
		var from := Vector2i(4, 5 if flip else 1)
		var goal: Array[Vector2i] = _goals([Vector2i(1, 6 if flip else 1)])
		var out := Vector2i(3, mouth.y)
		var path: PackedVector2Array = world.paths.find_path(0, 0, from, goal)
		var way := PackedVector2Array()
		for i: int in range(1, 5):
			way.append(Vector2(4.5, from.y + 0.5 + (-i if flip else i)))
		way.append(Vector2(out) + Vector2(0.5, 0.5))
		eq(path.slice(0, way.size()), way, "out by the mouth, flip %s" % flip)
		_near(world.paths.distance(0, 0, from, goal), 5.0 + _brute(world, 0, out, goal), "counting those steps")


func test_walled_in_on_a_blocked_cell() -> void:
	var world: World = _open_world()
	var from := Vector2i(4, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(1, 3)])
	world.build.place_object(0, 0, &"crate", from, 0)
	world.build.place_walls(0, 0, Edges.border(Rect2i(from, Vector2i.ONE)))
	is_true(world.paths.can_reach(0, 0, from, goal), "not stuck for good")
	var path: PackedVector2Array = world.paths.find_path(0, 0, from, goal)
	is_true(not path.is_empty(), "gets a path")
	if path.is_empty():
		return
	_near(path[0].distance_to(Vector2(from) + Vector2(0.5, 0.5)), 1.0, "through one wall")
	eq(path[path.size() - 1], Vector2(1.5, 3.5), "and arrives")
	_near(world.paths.distance(0, 0, from, goal), 1.0 + _brute(world, 0, Vector2i(path[0].floor()), goal), "meters")


func test_moved_objects_free_one_cell_and_block_another() -> void:
	var world: World = _open_world()
	var from := Vector2i(1, 1)
	var goal: Array[Vector2i] = _goals([Vector2i(8, 1)])
	var id: int = world.build.place_object(0, 0, &"crate", Vector2i(4, 1), 0).object_id
	_near(world.paths.distance(0, 0, from, goal), _brute(world, 0, from, goal), "round the crate")
	is_true(world.build.move_object(0, id, 0, Vector2i(6, 6), 0).ok, "moved")
	is_true(world.paths.is_walkable(0, 0, Vector2i(4, 1)), "old cell")
	is_true(not world.paths.is_walkable(0, 0, Vector2i(6, 6)), "new cell")
	_near(world.paths.distance(0, 0, from, goal), 7.0, "straight again")


func test_a_move_between_levels_is_current_on_both_when_heard() -> void:
	var world: World = _open_world()
	var old := Vector2i(2, 2)
	var new := Vector2i(5, 5)
	world.build.place_floor(0, 1, Rect2i(0, 0, 8, 8))
	var id: int = world.build.place_object(0, 0, &"crate", old, 0).object_id
	is_true(not world.paths.is_walkable(0, 0, old), "there now")
	is_true(world.paths.is_walkable(0, 1, new), "free upstairs")
	var heard: Array = []
	world.get_grid(0).changed.connect(func(_level: int, _area: Rect2i) -> void:
		heard.append([world.paths.is_walkable(0, 0, old), world.paths.is_walkable(0, 1, new)]))
	is_true(world.build.move_object(0, id, 1, new, 0).ok, "moved up")
	eq(heard, [[true, false], [true, false]], "both levels during both signals")


func test_a_listener_older_than_paths_gets_current_answers() -> void:
	var world: World = shop_world()
	var grid := BuildGrid.new(3, LOT.size)
	grid.owned.append(LOT)
	world.grids.append(grid)
	var from := Vector2i(1, 1)
	var goal: Array[Vector2i] = _goals([Vector2i(8, 1)])
	var heard: Array = []
	grid.changed.connect(func(_level: int, _area: Rect2i) -> void:
		heard.append(world.paths.can_reach(3, 0, from, goal)))
	is_true(world.paths.can_reach(3, 0, from, goal), "asked only after the listener")
	world.build.place_walls(3, 0, Builder.line_edges(Vector2i(5, 0), Vector2i(5, 8)))
	eq(heard, [false], "during the change")


func test_money_listeners_get_current_answers() -> void:
	var world: World = _open_world()
	var from := Vector2i(1, 1)
	var goal: Array[Vector2i] = _goals([Vector2i(8, 1)])
	is_true(world.paths.can_reach(0, 0, from, goal), "before")
	var heard: Array = []
	world.money.changed.connect(func(_balance: int) -> void:
		heard.append(world.paths.can_reach(0, 0, from, goal)))
	_wall_column(world, 5)
	eq(heard, [false], "while paying")


func test_shop_answers_are_right_however_early_asked() -> void:
	var world := World.new(make_defs(), 1)
	var early: Array = []
	world.money.changed.connect(func(_balance: int) -> void:
		early.append(world.paths.is_walkable(0, 0, Vector2i(19, 19))))
	world.start_shop()
	eq(early, [false], "the desk is already there when anyone first hears of the shop")


func test_cached_goals_are_the_callers_copy() -> void:
	var world: World = _open_world()
	var from := Vector2i(1, 1)
	var goals: Array[Vector2i] = _goals([Vector2i(8, 1)])
	_near(world.paths.distance(0, 0, from, goals), 7.0, "first goal")
	goals[0] = Vector2i(1, 6)
	_near(world.paths.distance(0, 0, from, goals), 5.0, "the array changed")
	_near(world.paths.distance(0, 0, from, _goals([Vector2i(8, 1)])), 7.0, "first goal again")
	eq(_cached(world), 2, "found the first field again")
	# A reused array must not leave fields that can't be dropped.
	world.paths.max_fields = 3
	for x: int in 8:
		goals[0] = Vector2i(x, 7)
		world.paths.distance(0, 0, from, goals)
	eq(_cached(world), 3, "the limit holds")


func test_edits_nobody_asks_about_do_not_pile_up() -> void:
	var world: World = _open_world()
	world.paths.version(0, 0)
	for i: int in 200:
		world.build.place_object(0, 0, &"crate", Vector2i(3, 3), 0)
		world.build.bulldoze(0, 0, Rect2i(3, 3, 1, 1))
	var waiting: int = world.paths.get("_levels")[Vector3i(0, 0, 0)].relabel.size()
	is_true(waiting <= LOT.get_area(), "cells waiting: %d" % waiting)


func _cached(world: World) -> int:
	var total: int = 0
	for state: Variant in world.paths.get("_levels").values():
		total += state.fields.size()
	return total


## Twelve maps in four tests, so that they can run side by side.
func test_random_maps_match_brute_force_1() -> void:
	_random_maps(0, 20261230)


func test_random_maps_match_brute_force_2() -> void:
	_random_maps(3, 20261231)


func test_random_maps_match_brute_force_3() -> void:
	_random_maps(6, 20261240)


func test_random_maps_match_brute_force_4() -> void:
	_random_maps(9, 20261233)


func _random_maps(first: int, random_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	var tally: Dictionary[String, int] = {}
	for map: int in range(first, first + 3):
		var size := Vector2i(rng.randi_range(5, 14), rng.randi_range(5, 14))
		var world: World = _open_world(size)
		# Half the maps always repair old fields, however much changed; small maps would mostly not.
		if map % 4 < 2:
			world.paths.repair_limit = 1
		if map % 3 == 2:
			world.paths.max_fields = 2
		_compare(world, rng, map % 2, size.x * size.y / 3, 16, 6, tally)
		if not failures.is_empty():
			return
	is_true(tally.get("reachable", 0) > 45 and tally.get("unreachable", 0) > 10, "both kinds tried: %s" % tally)
	is_true(tally.get("stepped out", 0) > 5 and tally.get("through a wall", 0) > 0, "blocked starts tried: %s" % tally)


## Wider than a storage chunk, so walls and furniture cross chunk borders.
func test_random_wide_map_matches_brute_force() -> void:
	_random_wide_map(Vector2i(36, 19), 7, 1)


func test_random_deep_map_matches_brute_force() -> void:
	_random_wide_map(Vector2i(19, 35), 8, 16)


func _random_wide_map(size: Vector2i, random_seed: int, repair_limit: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	var tally: Dictionary[String, int] = {}
	var world: World = _open_world(size)
	world.paths.repair_limit = repair_limit
	_compare(world, rng, 0, size.x * size.y / 4, 6, 4, tally)
	is_true(tally.get("reachable", 0) > 10, "tried: %s" % tally)


## Edits a map over and over, comparing the answers with a brute-force search as it goes.
func _compare(world: World, rng: RandomNumberGenerator, level: int, first_edits: int, rounds: int,
		asks: int, tally: Dictionary[String, int]) -> void:
	var size: Vector2i = world.get_grid(0).size
	if level == 1:
		world.build.place_floor(0, 1, Rect2i(Vector2i.ZERO, size))
	var goal_sets: Array = []
	for i: int in 5:
		var goals: Array[Vector2i] = []
		for j: int in rng.randi_range(1, 3):
			goals.append(_random_cell(rng, size))
		goal_sets.append(goals)
	for i: int in first_edits:
		_random_edit(world, rng, level)
	for round_index: int in rounds:
		for i: int in rng.randi_range(1, 3):
			_random_edit(world, rng, level)
		for i: int in asks:
			var goals: Array[Vector2i] = goal_sets[rng.randi_range(0, goal_sets.size() - 1)]
			var from: Vector2i = _random_cell(rng, size)
			# Public and staff take turns, so both copies of a level are edited and asked.
			_staff = i % 2 == 1
			var to_go: Dictionary[Vector2i, float] = _from_goals(world, level, goals)
			var expected: float = to_go.get(from, INF)
			# How many cells of the path lead out of a blocked start.
			var out: int = 0
			if not _open_cell(world, level, from):
				var way: Array = _way_off(world, level, from, to_go)
				expected = way[0]
				out = way[1]
				if expected < INF:
					var kind: String = "stepped out" if out > 0 else "through a wall"
					tally[kind] = tally.get(kind, 0) + 1
			var actual: float = world.paths.distance(0, level, from, goals, _staff)
			var path: PackedVector2Array = world.paths.find_path(0, level, from, goals, _staff)
			var reach: bool = world.paths.can_reach(0, level, from, goals, _staff)
			var right: bool = true
			if expected == INF:
				tally["unreachable"] = tally.get("unreachable", 0) + 1
				right = actual == INF and not reach and path.is_empty()
			else:
				tally["reachable"] = tally.get("reachable", 0) + 1
				var blocked: bool = not _open_cell(world, level, from)
				var walked: float = _walk_length(world, level, from, path, goals, blocked, out)
				right = absf(actual - expected) < 0.01 and reach and absf(walked - expected) < 0.01
			# A field repaired over many edits gives exactly what a fresh one does.
			var fresh := Paths.new(world.grids, world.defs)
			if fresh.find_path(0, level, from, goals, _staff) != path \
					or fresh.distance(0, level, from, goals, _staff) != actual \
					or fresh.can_reach(0, level, from, goals, _staff) != reach:
				right = false
			if not right:
				failures.append("round %d from %s on %s: expected %s, actual %s by %s" % [round_index, from, size, expected, actual, path])
				return
			checks += 1


func test_same_seed_gives_same_paths() -> void:
	eq(_run(5), _run(5), "two runs")


func _run(seed_value: int) -> Array:
	var world: World = _open_world(Vector2i(14, 14))
	world.rng.seed = seed_value
	var results: Array = []
	var goals: Array[Vector2i] = _goals([Vector2i(12, 12), Vector2i(1, 12)])
	for i: int in 80:
		_random_edit(world, world.rng, 0)
		var from: Vector2i = _random_cell(world.rng, Vector2i(14, 14))
		results.append(world.paths.find_path(0, 0, from, goals))
		results.append(world.paths.distance(0, 0, from, goals))
		results.append(world.paths.version(0, 0))
	return results


func _random_cell(rng: RandomNumberGenerator, size: Vector2i) -> Vector2i:
	return Vector2i(rng.randi_range(0, size.x - 1), rng.randi_range(0, size.y - 1))


func _random_edit(world: World, rng: RandomNumberGenerator, level: int) -> void:
	var size: Vector2i = world.get_grid(0).size
	var cell: Vector2i = _random_cell(rng, size)
	var edge := Vector3i(cell.x, cell.y, rng.randi_range(0, 1))
	var area := Rect2i(cell, Vector2i(rng.randi_range(1, 4), rng.randi_range(1, 4))).intersection(Rect2i(Vector2i.ZERO, size))
	match rng.randi_range(0, 10):
		0, 1:
			var to: Vector2i = cell + Vector2i(rng.randi_range(-5, 5), rng.randi_range(-5, 5))
			world.build.place_walls(0, level, Builder.line_edges(cell, to.clamp(Vector2i.ZERO, size)))
		2:
			var doors: Array[StringName] = [&"door", &"staff_door", &"staff_door", &"double_door"]
			world.build.place_opening_type(0, level, edge, doors[rng.randi_range(0, doors.size() - 1)])
		3:
			world.build.place_opening(0, level, edge, BuildGrid.EdgeKind.WINDOW)
		4:
			world.build.place_object(0, level, [&"crate", &"dry_shelf"][rng.randi_range(0, 1)], cell, rng.randi_range(0, 3))
		5:
			var found: Array[PlacedObject] = world.get_grid(0).get_objects_in(level, area)
			if not found.is_empty():
				world.build.remove_object(0, found[0].id)
		6:
			world.build.remove_edges(0, level, Edges.border(area))
		7:
			world.build.bulldoze(0, level, area)
		8:
			world.build.place_floor(0, level, area)
		9:
			world.build.place_room(0, level, area)
		10:
			var found: Array[PlacedObject] = world.get_grid(0).get_objects_in(level, Rect2i(Vector2i.ZERO, size))
			if not found.is_empty():
				var which: PlacedObject = found[rng.randi_range(0, found.size() - 1)]
				world.build.move_object(0, which.id, level, cell, rng.randi_range(0, 3))


## The rules of walking, written out again from the grid itself, slowly.
func _open_cell(world: World, level: int, cell: Vector2i) -> bool:
	var grid: BuildGrid = world.get_grid(0)
	if not Rect2i(Vector2i.ZERO, grid.size).has_point(cell):
		return false
	if level > 0 and grid.get_floor(level, cell) == BuildGrid.FloorKind.NONE:
		return false
	return grid.get_object_at(level, cell) == -1


## Whether nothing on this edge stops a straight step.
func _edge_open(world: World, level: int, from: Vector2i, to: Vector2i) -> bool:
	var edge: Vector3i = Edges.between(from, to)
	var kind: int = world.get_grid(0).get_edge(level, edge)
	if kind == BuildGrid.EdgeKind.DOOR:
		return _staff or not world.structures[world.get_grid(0).get_opening(level, edge).def_id].staff_only
	return kind == BuildGrid.EdgeKind.NONE


func _can_step(world: World, level: int, from: Vector2i, to: Vector2i) -> bool:
	if not _open_cell(world, level, from) or not _open_cell(world, level, to):
		return false
	var gap: Vector2i = (to - from).abs()
	if gap.x > 1 or gap.y > 1 or gap == Vector2i.ZERO:
		return false
	if gap != Vector2i.ONE:
		return _edge_open(world, level, from, to)
	# Round the corner both ways, with no door on the way, as doors have posts.
	for side: Vector2i in [Vector2i(to.x, from.y), Vector2i(from.x, to.y)]:
		for leg: Array in [[from, side], [side, to]]:
			if not _can_step(world, level, leg[0], leg[1]) \
					or world.get_grid(0).get_edge(level, Edges.between(leg[0], leg[1])) != BuildGrid.EdgeKind.NONE:
				return false
	return true


func _brute(world: World, level: int, from: Vector2i, goals: Array[Vector2i]) -> float:
	var best: Dictionary[Vector2i, float] = {from: 0.0}
	var open: Dictionary[Vector2i, bool] = {from: true}
	while not open.is_empty():
		var at: Vector2i = open.keys()[0]
		for cell: Vector2i in open:
			if best[cell] < best[at]:
				at = cell
		open.erase(at)
		if goals.has(at):
			return best[at]
		for y: int in range(-1, 2):
			for x: int in range(-1, 2):
				var to: Vector2i = at + Vector2i(x, y)
				if not _can_step(world, level, at, to):
					continue
				var cost: float = best[at] + Vector2(x, y).length()
				if cost < best.get(to, INF):
					best[to] = cost
					open[to] = true
	return INF


## Walking meters from every cell that can reach a goal: one search outward from the goals.
func _from_goals(world: World, level: int, goals: Array[Vector2i]) -> Dictionary[Vector2i, float]:
	var best: Dictionary[Vector2i, float] = {}
	var open: Dictionary[Vector2i, bool] = {}
	for goal: Vector2i in goals:
		if _open_cell(world, level, goal):
			best[goal] = 0.0
			open[goal] = true
	while not open.is_empty():
		var at: Vector2i = open.keys()[0]
		for cell: Vector2i in open:
			if best[cell] < best[at]:
				at = cell
		open.erase(at)
		for y: int in range(-1, 2):
			for x: int in range(-1, 2):
				var to: Vector2i = at + Vector2i(x, y)
				if not _can_step(world, level, at, to):
					continue
				var cost: float = best[at] + Vector2(x, y).length()
				if cost < best.get(to, INF):
					best[to] = cost
					open[to] = true
	return best


## From a blocked cell: [meters to a goal, cells of the path spent getting out]. Rings of straight
## steps round walls; if that leads nowhere, the closest cell through them, with no steps.
func _way_off(world: World, level: int, from: Vector2i, to_go: Dictionary[Vector2i, float]) -> Array:
	var size: Vector2i = world.get_grid(0).size
	var ring: Array[Vector2i] = [from]
	var seen: Dictionary[Vector2i, bool] = {from: true}
	var depth: int = 0
	while not ring.is_empty():
		var next: Array[Vector2i] = []
		for cell: Vector2i in ring:
			for side: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
				var to: Vector2i = cell + side
				if Rect2i(Vector2i.ZERO, size).has_point(to) and not seen.has(to) and _edge_open(world, level, cell, to):
					seen[to] = true
					next.append(to)
		depth += 1
		var best: float = INF
		for cell: Vector2i in next:
			best = minf(best, to_go.get(cell, INF))
		if best < INF:
			return [depth + best, depth]
		ring = next
	var gap: float = INF
	var result: float = INF
	for y: int in size.y:
		for x: int in size.x:
			var cell := Vector2i(x, y)
			if to_go.has(cell) and Vector2(cell - from).length() < gap:
				gap = Vector2(cell - from).length()
				result = gap + to_go[cell]
	return [result, 0]


## Length of a path, or -1 if it takes a step that isn't allowed or ends off the goals. From a blocked
## cell, the first `out` points are straight steps round walls, or with none a single jump.
func _walk_length(world: World, level: int, from: Vector2i, path: PackedVector2Array, goals: Array[Vector2i],
		blocked: bool, out: int) -> float:
	var at: Vector2i = from
	var total: float = 0.0
	for i: int in path.size():
		var to := Vector2i(path[i].floor())
		if i < out:
			if (to - at).length_squared() != 1 or not _edge_open(world, level, at, to):
				return -1.0
		elif not (blocked and out == 0 and i == 0):
			if not _can_step(world, level, at, to):
				return -1.0
		total += Vector2(to - at).length()
		at = to
	return total if path.is_empty() or goals.has(at) else -1.0
