extends "res://tests/sim_case.gd"
## Walking routes for a 1 m body on half-meter cells: what blocks, what edits change, and agreement
## with a brute-force search. Vector2i here is a corner, except where something is built.

## In cells: 8 x 7 m.
const LOT := Rect2i(0, 0, 16, 14)
const RICH := 1000000000
const DOOR := BuildGrid.EdgeKind.DOOR
const C := BuildGrid.CELL

## Whether the brute-force search below may use staff doors, and what it knows of the current map.
var _staff: bool = false
var _fits_at: Dictionary[Vector2i, bool] = {}
var _near_of: Dictionary[Vector2i, Array] = {}


## One owned, bare grid of this many cells on level 0.
func _open_world(size: Vector2i = LOT.size) -> World:
	var world := World.new(make_defs(), 1)
	var grid := BuildGrid.new(0, size)
	grid.owned.append(Rect2i(Vector2i.ZERO, size))
	world.grids.append(grid)
	world.money.earn(RICH, &"test")
	return world


## A wall along the west side of cell column x, over the whole height of the grid.
func _wall_column(world: World, x: int, level: int = 0) -> void:
	var height: int = world.get_grid(0).size.y
	world.build.place_walls(0, level, Builder.line_edges(Vector2i(x, 0), Vector2i(x, height)))


func _goals(corners: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(corners)
	return result


func _at(x: int, y: int) -> Vector2:
	return BuildGrid.corner(Vector2i(x, y))


func _near(actual: float, expected: float, what: String) -> void:
	checks += 1
	if not (actual == expected or absf(actual - expected) < 0.01):
		failures.append("%s: expected %s, actual %s" % [what, expected, actual])


## The corners of this column that someone can be at.
func _lanes(world: World, x: int) -> Array:
	return range(world.get_grid(0).size.y).filter(func(y: int) -> bool: return world.paths.is_walkable(0, 0, Vector2i(x, y)))


func test_open_ground_is_shortest_by_real_distance() -> void:
	var world: World = _open_world()
	var goal: Array[Vector2i] = _goals([Vector2i(10, 6)])
	var path: PackedVector2Array = world.paths.find_path(0, 0, Vector2i(2, 2), goal)
	eq(path.size(), 8, "four diagonals and four straights")
	eq(path[path.size() - 1], Vector2(5, 3), "ends at the goal corner, in meters")
	_near(world.paths.distance(0, 0, Vector2i(2, 2), goal), 2.0 + 2.0 * sqrt(2.0), "meters")
	eq(world.paths.find_path(0, 0, Vector2i(10, 6), goal).size(), 0, "already there")
	is_true(world.paths.can_reach(0, 0, Vector2i(10, 6), goal), "already there counts as reachable")
	_near(world.paths.distance(0, 0, Vector2i(10, 6), goal), 0.0, "no distance")


func test_the_body_keeps_off_the_edges_of_the_grid() -> void:
	var world: World = _open_world()
	eq(_lanes(world, 0), [], "no corner on the west edge")
	eq(_lanes(world, 1), range(1, 14), "half a meter in")
	eq(_lanes(world, 15), range(1, 14), "half a meter from the east edge")


func test_walls_windows_and_doors() -> void:
	var world: World = _open_world()
	var from := Vector2i(3, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(13, 3)])
	_near(world.paths.distance(0, 0, from, goal), 5.0, "straight across")
	_wall_column(world, 8)
	is_true(not world.paths.can_reach(0, 0, from, goal), "walled off")
	eq(world.paths.find_path(0, 0, from, goal).size(), 0, "no path")
	eq(world.paths.distance(0, 0, from, goal), INF, "no distance")
	var gap: Vector3i = Edges.west(Vector2i(8, 8))
	world.build.place_opening(0, 0, gap, BuildGrid.EdgeKind.WINDOW)
	is_true(not world.paths.can_reach(0, 0, from, goal), "a window is no way through")
	world.build.place_opening(0, 0, gap, DOOR)
	is_true(world.paths.can_reach(0, 0, from, goal), "a door is")
	var path: PackedVector2Array = world.paths.find_path(0, 0, from, goal)
	var through: int = path.find(_at(8, 9))
	is_true(through > 0 and path[through - 1] == _at(7, 9) and path[through + 1] == _at(9, 9),
			"straight through the middle of the door: %s" % path)
	world.build.remove_edges(0, 0, [gap] as Array[Vector3i])
	_near(world.paths.distance(0, 0, from, goal), _brute(world, 0, from, goal), "gap left by the removed door")
	world.build.remove_edges(0, 0, Builder.line_edges(Vector2i(8, 0), Vector2i(8, 14)))
	_near(world.paths.distance(0, 0, from, goal), 5.0, "wall gone")


func test_half_a_meter_is_too_narrow_and_one_meter_is_one_lane() -> void:
	var from := Vector2i(3, 7)
	var goal: Array[Vector2i] = _goals([Vector2i(13, 7)])
	# A gap of this many cells in a wall, and between furniture and furniture.
	for gap: int in [1, 2, 3]:
		var walled: World = _open_world()
		_wall_column(walled, 8)
		var out: Array[Vector3i] = []
		for i: int in gap:
			out.append(Edges.west(Vector2i(8, 6 + i)))
		walled.build.remove_edges(0, 0, out)
		var crated: World = _open_world()
		for y: int in 14:
			if y < 6 or y >= 6 + gap:
				crated.build.place_object(0, 0, &"crate", Vector2i(8, y), 0)
		eq(_lanes(walled, 8), range(7, 6 + gap), "lanes through a wall gap of %d" % gap)
		for world: World in [walled, crated]:
			eq(world.paths.can_reach(0, 0, from, goal), gap > 1, "through a gap of %d" % gap)
		if gap > 1:
			eq(_lanes(crated, 8).size(), gap - 1, "lanes between furniture, gap %d" % gap)
	# Between furniture and a wall.
	for gap: int in [1, 2]:
		var world: World = _open_world()
		world.build.place_walls(0, 0, Builder.line_edges(Vector2i(0, 7), Vector2i(16, 7)))
		world.build.remove_edges(0, 0, [Edges.north(Vector2i(2, 7)), Edges.north(Vector2i(3, 7))] as Array[Vector3i])
		for x: int in range(0, 16):
			world.build.place_object(0, 0, &"crate", Vector2i(x, 7 - gap - 1), 0)
		eq(world.paths.can_reach(0, 0, Vector2i(2, 7), _goals([Vector2i(14, 7 - 1)])), gap > 1,
				"%d cells between a shelf row and a wall" % gap)


func test_doors_are_crossed_in_the_middle() -> void:
	var world: World = _open_world()
	_wall_column(world, 8)
	world.build.place_opening_type(0, 0, Edges.west(Vector2i(8, 8)), &"door")
	eq(_lanes(world, 8), [9], "one lane through a 1 m door")
	# A second door right beside it: there are two posts between them.
	world.build.place_opening_type(0, 0, Edges.west(Vector2i(8, 10)), &"door")
	eq(_lanes(world, 8), [9, 11], "not between two doors")
	world.build.place_opening_type(0, 0, Edges.west(Vector2i(8, 8)), &"double_door")
	eq(_lanes(world, 8), [9, 10, 11], "any inner corner of a double door")
	_near(world.paths.distance(0, 0, Vector2i(7, 9), _goals([Vector2i(9, 11)])), sqrt(2.0), "aslant through a double door")
	# A staff door beside a plain one is a wall to the public.
	world.build.place_opening_type(0, 0, Edges.west(Vector2i(8, 8)), &"staff_door")
	world.build.place_opening_type(0, 0, Edges.west(Vector2i(8, 10)), &"door")
	eq(_lanes(world, 8), [11], "public")


func test_diagonals_never_cut_a_door_post() -> void:
	var world: World = _open_world()
	_wall_column(world, 8)
	world.build.place_opening_type(0, 0, Edges.west(Vector2i(8, 8)), &"door")
	for aslant: Vector2i in [Vector2i(9, 8), Vector2i(9, 10)]:
		_near(world.paths.distance(0, 0, Vector2i(8, 9), _goals([aslant])), 2.0 * C, "out of the doorway to %s" % aslant)
	# A door at the free end of a wall: the post is still there.
	world = _open_world()
	world.build.place_walls(0, 0, Builder.line_edges(Vector2i(8, 0), Vector2i(8, 8)))
	world.build.place_opening_type(0, 0, Edges.west(Vector2i(8, 6)), &"door")
	eq(_lanes(world, 8), [7, 9, 10, 11, 12, 13], "not at the end post, and clear of it half a meter on")


func test_corners_are_never_cut() -> void:
	var from := Vector2i(3, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(4, 4)])
	var world: World = _open_world()
	_near(world.paths.distance(0, 0, from, goal), sqrt(2.0) * C, "aslant when free")
	world.build.place_object(0, 0, &"crate", Vector2i(4, 2), 0)
	_near(world.paths.distance(0, 0, from, goal), 2.0 * C, "round a blocked corner")
	eq(world.paths.find_path(0, 0, from, goal)[0], _at(3, 4), "by the free side")
	for case: Array in [[Edges.north(Vector2i(4, 3)), _at(3, 4)], [Edges.west(Vector2i(3, 4)), _at(4, 3)]]:
		world = _open_world()
		world.build.place_walls(0, 0, [case[0]] as Array[Vector3i])
		eq(world.paths.find_path(0, 0, from, goal)[0], case[1], "past the end of the wall %s" % case[0])


func test_a_door_beside_a_shelf() -> void:
	var from := Vector2i(3, 9)
	var goal: Array[Vector2i] = _goals([Vector2i(13, 9)])
	# Where a 1 m deep, half-meter wide shelf stands by a door over rows 8 and 9, and if one gets through.
	for case: Array in [[Vector2i(7, 6), true, "up to the jamb"], [Vector2i(7, 7), false, "into the doorway"],
			[Vector2i(6, 8), false, "half a meter in front"], [Vector2i(5, 8), true, "a meter in front"]]:
		var world: World = _open_world()
		_wall_column(world, 8)
		world.build.place_opening_type(0, 0, Edges.west(Vector2i(8, 8)), &"door")
		is_true(world.build.place_object(0, 0, &"dry_shelf", case[0], 1).ok, "shelf")
		eq(world.paths.can_reach(0, 0, from, goal), case[1], "shelf %s" % case[2])


func test_back_to_back_shelves_are_used_from_their_own_side() -> void:
	var world: World = _open_world()
	var grid: BuildGrid = world.get_grid(0)
	var north: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(6, 6), 2).object_id
	var south: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(6, 7), 0).object_id
	eq(world.paths.stand_cells(0, grid.get_object(north)), _goals([Vector2i(6, 5), Vector2i(7, 5), Vector2i(8, 5)]), "north")
	eq(world.paths.stand_cells(0, grid.get_object(south)), _goals([Vector2i(6, 9), Vector2i(7, 9), Vector2i(8, 9)]), "south")
	_near(world.paths.distance(0, 0, Vector2i(7, 5), _goals([Vector2i(7, 9)])), _brute(world, 0, Vector2i(7, 5), _goals([Vector2i(7, 9)])), "round the island")
	for y: int in [6, 7, 8]:
		is_true(not world.paths.is_walkable(0, 0, Vector2i(7, y)), "no way between at %d" % y)


func test_furniture_blocks_and_removing_it_frees() -> void:
	var world: World = _open_world(Vector2i(12, 6))
	var from := Vector2i(2, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(10, 3)])
	_near(world.paths.distance(0, 0, from, goal), 4.0, "clear")
	var id: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(5, 2), 1).object_id
	is_true(not world.paths.is_walkable(0, 0, Vector2i(6, 3)), "against the shelf")
	_near(world.paths.distance(0, 0, from, goal), _brute(world, 0, from, goal), "round it")
	for y: int in [0, 1, 4, 5]:
		world.build.place_object(0, 0, &"crate", Vector2i(5, y), 0)
	is_true(not world.paths.can_reach(0, 0, from, goal), "aisle closed")
	eq(world.paths.distance(0, 0, from, goal), INF, "no distance")
	world.build.remove_object(0, id)
	_near(world.paths.distance(0, 0, from, goal), 4.0, "open again")


func test_objects_that_do_not_block() -> void:
	var defs: Array[ObjectDef] = make_defs()
	var rug: ObjectDef = make_def(&"rug", Vector2i(2, 2), 10)
	rug.blocks_walking = false
	defs.append(rug)
	var world := World.new(defs, 1)
	world.start_shop()
	is_true(world.build.place_object(0, 0, &"rug", Vector2i(44, 44), 0).ok, "rug placed")
	is_true(world.paths.is_walkable(0, 0, Vector2i(45, 45)), "walk over it")


func test_bulldoze_opens_the_way() -> void:
	var world: World = _open_world()
	var from := Vector2i(3, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(13, 3)])
	_wall_column(world, 8)
	is_true(not world.paths.can_reach(0, 0, from, goal), "walled off")
	world.build.bulldoze(0, 0, Rect2i(7, 6, 2, 2))
	is_true(world.paths.can_reach(0, 0, from, goal), "through the hole")
	_near(world.paths.distance(0, 0, from, goal), _brute(world, 0, from, goal), "by way of the hole")


func test_ground_needs_no_floor_and_upper_levels_do() -> void:
	var world: World = _open_world()
	var goal: Array[Vector2i] = _goals([Vector2i(12, 5)])
	var from := Vector2i(4, 5)
	is_true(world.paths.is_walkable(0, 0, from), "bare ground")
	is_true(not world.paths.is_walkable(0, 1, from), "thin air")
	world.build.place_floor(0, 1, Rect2i(2, 4, 6, 2))
	world.build.place_floor(0, 1, Rect2i(10, 4, 6, 2))
	is_true(world.paths.is_walkable(0, 1, from), "floor")
	is_true(not world.paths.can_reach(0, 1, from, goal), "gap in the floor")
	var before: int = world.paths.version(0, 1)
	var ground: int = world.paths.version(0, 0)
	world.build.place_floor(0, 1, Rect2i(8, 4, 2, 2))
	is_true(world.paths.version(0, 1) > before, "upper level changed")
	eq(world.paths.version(0, 0), ground, "ground did not")
	_near(world.paths.distance(0, 1, from, goal), 4.0, "bridged")
	world.build.bulldoze(0, 1, Rect2i(8, 4, 2, 2))
	eq(world.paths.distance(0, 1, from, goal), INF, "bridge gone")


func test_outside_the_grid_and_unknown_places() -> void:
	var world: World = _open_world()
	var goal: Array[Vector2i] = _goals([Vector2i(4, 4)])
	is_true(not world.paths.is_walkable(0, 0, Vector2i(-1, 1)), "off the grid")
	is_true(not world.paths.is_walkable(7, 0, Vector2i(2, 2)), "no such grid")
	is_true(not world.paths.is_walkable(0, -1, Vector2i(2, 2)), "below ground")
	is_true(not world.paths.can_reach(0, 0, Vector2i(2, 2), _goals([])), "no goals")
	is_true(not world.paths.can_reach(0, 0, Vector2i(2, 2), _goals([Vector2i(99, 0)])), "goal off the grid")
	eq(world.paths.distance(7, 0, Vector2i(2, 2), goal), INF, "distance on no grid")
	eq(world.paths.find_path(0, 0, Vector2i(-1, 2), goal).size(), 0, "path from off the grid")


func test_grids_added_later_work_and_are_separate() -> void:
	var world: World = shop_world()
	var from := Vector2i(1, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(11, 3)])
	eq(world.paths.distance(3, 0, from, goal), INF, "not there yet")
	var grid := BuildGrid.new(3, Vector2i(16, 8))
	grid.owned.append(Rect2i(0, 0, 16, 8))
	world.grids.append(grid)
	_near(world.paths.distance(3, 0, from, goal), 5.0, "new grid")
	var shop: int = world.paths.version(0, 0)
	world.build.place_walls(3, 0, Builder.line_edges(Vector2i(6, 0), Vector2i(6, 8)))
	is_true(not world.paths.can_reach(3, 0, from, goal), "hears of its edits")
	eq(world.paths.version(0, 0), shop, "the other grid is untouched")


func test_version_moves_only_when_walking_can_change() -> void:
	var world: World = _open_world()
	var before: int = world.paths.version(0, 0)
	world.build.place_floor(0, 0, Rect2i(1, 1, 2, 2))
	eq(world.paths.version(0, 0), before, "ground floor tiles change nothing")
	var wall: Array[Vector3i] = [Edges.west(Vector2i(8, 8)), Edges.west(Vector2i(8, 9))]
	world.build.place_walls(0, 0, wall)
	var walled: int = world.paths.version(0, 0)
	is_true(walled > before, "wall")
	world.build.place_opening(0, 0, wall[0], DOOR)
	var doored: int = world.paths.version(0, 0)
	is_true(doored > walled, "door")
	world.build.place_walls(0, 0, wall, &"brick_wall")
	eq(world.paths.version(0, 0), doored, "another kind of wall")


func test_version_moves_when_only_the_stand_corners_change() -> void:
	var world: World = _open_world()
	var id: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(6, 6), 0).object_id
	var shelf: PlacedObject = world.get_grid(0).get_object(id)
	# A wall along its front line, all but the last cell of the front.
	var walls: Array[Vector3i] = []
	for x: int in [3, 4, 5, 6, 8, 9, 10]:
		walls.append(Edges.north(Vector2i(x, 7)))
	world.build.place_walls(0, 0, walls)
	eq(world.paths.stand_cells(0, shelf), _goals([Vector2i(8, 8)]), "one place left in front")
	var before: int = world.paths.version(0, 0)
	world.build.place_walls(0, 0, [Edges.north(Vector2i(7, 7))] as Array[Vector3i])
	is_true(not world.paths.stand_cells(0, shelf).has(Vector2i(8, 8)), "closed")
	is_true(world.paths.version(0, 0) > before, "closing the gap")
	# Turned where it stands: the same places are taken, but the front is elsewhere.
	world = _open_world()
	id = world.build.place_object(0, 0, &"crate", Vector2i(6, 6), 0).object_id
	var crate: PlacedObject = world.get_grid(0).get_object(id)
	var front: Array[Vector2i] = world.paths.stand_cells(0, crate)
	before = world.paths.version(0, 0)
	world.build.move_object(0, id, 0, Vector2i(6, 6), 1)
	is_true(world.paths.stand_cells(0, crate) != front, "faces another way")
	is_true(world.paths.version(0, 0) > before, "turning it")


func test_starting_on_a_blocked_corner() -> void:

	var world: World = _open_world()
	var goal: Array[Vector2i] = _goals([Vector2i(14, 3)])
	var from := Vector2i(4, 3)
	_near(world.paths.distance(0, 0, from, goal), 5.0, "before")
	world.build.place_object(0, 0, &"crate", from, 0)
	is_true(world.paths.can_reach(0, 0, from, goal), "not stuck")
	var path: PackedVector2Array = world.paths.find_path(0, 0, from, goal)
	is_true(not path.is_empty(), "gets a path")
	_near(path[0].distance_to(_at(4, 3)), C, "first steps next door")
	eq(path[path.size() - 1], _at(14, 3), "and arrives")
	_near(world.paths.distance(0, 0, from, goal), C + _brute(world, 0, Vector2i((path[0] / C).round()), goal), "meters")


func test_blocked_start_steps_to_the_side_that_leads_on() -> void:
	# A crate against a wall: the way out never crosses it.
	var world: World = _open_world()
	var from := Vector2i(7, 4)
	_wall_column(world, 8)
	world.build.place_object(0, 0, &"crate", Vector2i(7, 3), 0)
	var goal: Array[Vector2i] = _goals([Vector2i(2, 4)])
	eq(world.paths.find_path(0, 0, from, goal)[0], _at(6, 4), "out to the west")
	# Boxed in by furniture as well: still gets out on the side where the goal is.
	for cell: Vector2i in [Vector2i(5, 3), Vector2i(5, 4), Vector2i(7, 4), Vector2i(6, 2), Vector2i(6, 5)]:
		world.build.place_object(0, 0, &"crate", cell, 0)
	is_true(world.paths.can_reach(0, 0, from, goal), "through the furniture")
	var path: PackedVector2Array = world.paths.find_path(0, 0, from, goal)
	is_true(not path.is_empty() and Array(path).all(func(p: Vector2) -> bool: return p.x < 4.0), "west of the wall: %s" % path)
	# Someone caught in a wall can leave by either side.
	eq(world.paths.find_path(0, 0, Vector2i(8, 8), goal)[0], _at(7, 8), "out to the west")
	eq(world.paths.find_path(0, 0, Vector2i(8, 8), _goals([Vector2i(13, 8)]))[0], _at(9, 8), "out to the east")


func test_a_field_left_behind_by_many_edits_catches_up() -> void:
	var world: World = _open_world()
	var from := Vector2i(3, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(13, 3)])
	_near(world.paths.distance(0, 0, from, goal), 5.0, "before")
	_wall_column(world, 8)
	for i: int in Paths.EDIT_LOG + 2:
		world.build.place_object(0, 0, &"crate", Vector2i(1, 12), 0)
		world.build.bulldoze(0, 0, Rect2i(1, 12, 1, 1))
	eq(world.paths.distance(0, 0, from, goal), INF, "knows about the wall")


func test_paths_are_current_when_others_hear_of_a_change() -> void:
	var world: World = _open_world()
	_wall_column(world, 8)
	var door: Vector3i = Edges.west(Vector2i(8, 8))
	world.build.place_opening(0, 0, door, DOOR)
	var from := Vector2i(3, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(13, 3)])
	is_true(world.paths.can_reach(0, 0, from, goal), "through the door")
	var heard: Array = []
	world.get_grid(0).changed.connect(func(_level: int, _area: Rect2i) -> void:
		heard.append(world.paths.can_reach(0, 0, from, goal)))
	var edges: Array[Vector3i] = Builder.opening_edges(door, 2)
	world.build.remove_edges(0, 0, edges)
	world.build.place_walls(0, 0, edges)
	eq(heard, [true, false], "during the change")


func test_nearest_of_several_goals() -> void:
	var world: World = _open_world()
	var goals: Array[Vector2i] = _goals([Vector2i(14, 12), Vector2i(7, 3)])
	var path: PackedVector2Array = world.paths.find_path(0, 0, Vector2i(3, 3), goals)
	eq(path[path.size() - 1], _at(7, 3), "the closer one")
	world.build.place_object(0, 0, &"crate", Vector2i(7, 3), 0)
	path = world.paths.find_path(0, 0, Vector2i(3, 3), goals)
	eq(path[path.size() - 1], _at(14, 12), "the other once the first is built over")
	# Walking distance counts, not straight line.
	world = _open_world()
	_wall_column(world, 6)
	world.build.place_opening(0, 0, Edges.west(Vector2i(6, 12)), DOOR)
	path = world.paths.find_path(0, 0, Vector2i(4, 1), _goals([Vector2i(7, 1), Vector2i(1, 7)]))
	eq(path[path.size() - 1], _at(1, 7), "the one not behind the wall")


func test_stand_cells_in_every_rotation() -> void:
	var expected: Array = [
		[Vector2i(8, 8), Vector2i(9, 8), Vector2i(10, 8)],
		[Vector2i(7, 6), Vector2i(7, 7), Vector2i(7, 8)],
		[Vector2i(8, 5), Vector2i(9, 5), Vector2i(10, 5)],
		[Vector2i(10, 6), Vector2i(10, 7), Vector2i(10, 8)],
	]
	for turn: int in 4:
		var world: World = _open_world()
		var id: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(8, 6), turn).object_id
		var shelf: PlacedObject = world.get_grid(0).get_object(id)
		eq(world.paths.stand_cells(0, shelf), _goals(expected[turn]), "front at turn %d" % turn)


func test_stand_cells_fall_back_when_the_front_is_cut_off() -> void:
	var world: World = _open_world()
	var id: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(8, 6), 0).object_id
	var shelf: PlacedObject = world.get_grid(0).get_object(id)
	world.build.place_walls(0, 0, [Edges.south(Vector2i(8, 6))] as Array[Vector3i])
	eq(world.paths.stand_cells(0, shelf), _goals([Vector2i(10, 8)]), "only clear of the walled half of the front")
	world.build.place_object(0, 0, &"crate", Vector2i(10, 7), 0)
	eq(world.paths.stand_cells(0, shelf), _goals([Vector2i(7, 6), Vector2i(7, 7), Vector2i(8, 5), Vector2i(9, 5),
			Vector2i(10, 5), Vector2i(11, 6)]), "any open side")
	world.build.place_room(0, 0, Rect2i(8, 6, 2, 1))
	eq(world.paths.stand_cells(0, shelf), _goals([]), "sealed in")


func test_staff_doors_let_only_staff_through() -> void:
	var world: World = _open_world()
	_wall_column(world, 8)
	var paths: Paths = world.paths
	var from := Vector2i(3, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(13, 3)])
	var edge: Vector3i = Edges.west(Vector2i(8, 2))
	var pair: Array[Vector3i] = Builder.opening_edges(edge, 2)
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
	eq(paths.find_path(0, 0, from, goal, true).size(), 10, "straight through")
	_near(paths.distance(0, 0, from, goal, true), 5.0, "staff distance")

	world.build.place_opening_type(0, 0, edge, &"door")
	changed.call("staff to plain door")
	_near(paths.distance(0, 0, from, goal), 5.0, "public through a plain door")
	_near(paths.distance(0, 0, from, goal, true), 5.0, "staff too")
	world.build.place_opening_type(0, 0, edge, &"staff_door")
	changed.call("plain to staff door")
	is_true(not paths.can_reach(0, 0, from, goal), "closed again")
	is_true(paths.can_reach(0, 0, from, goal, true), "staff still through")
	world.build.remove_edges(0, 0, pair)
	changed.call("removing the staff door")
	_near(paths.distance(0, 0, from, goal), 5.0, "public through the gap")
	_near(paths.distance(0, 0, from, goal, true), 5.0, "staff through the gap")
	# A change the staff copy sees and the public doesn't: the door goes back to plain wall.
	world.build.place_walls(0, 0, pair)
	world.build.place_opening_type(0, 0, edge, &"staff_door")
	is_true(paths.can_reach(0, 0, from, goal, true), "a new staff door")
	seen[0] = paths.version(0, 0)
	world.build.remove_edges(0, 0, pair)
	world.build.place_walls(0, 0, pair)
	changed.call("a staff door turned into wall")
	is_true(not paths.can_reach(0, 0, from, goal, true), "no way for staff either")


func test_only_levels_with_staff_doors_are_kept_twice() -> void:
	var world: World = _open_world()
	_wall_column(world, 8)
	var from := Vector2i(3, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(13, 3)])
	var edge: Vector3i = Edges.west(Vector2i(8, 2))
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
	_wall_column(world, 8)
	world.build.place_opening_type(0, 0, Edges.west(Vector2i(8, 2)), &"staff_door")
	# West of the door, facing east at it.
	var id: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(7, 2), 3).object_id
	var shelf: PlacedObject = world.get_grid(0).get_object(id)
	eq(world.paths.stand_cells(0, shelf), _goals([Vector2i(7, 5), Vector2i(6, 2), Vector2i(6, 3), Vector2i(6, 4),
			Vector2i(7, 1)]), "only from its own side")
	eq(world.paths.stand_cells(0, shelf, true), _goals([Vector2i(9, 2), Vector2i(9, 3), Vector2i(9, 4)]), "staff use the front")


func test_a_shelf_facing_a_staff_door_falls_back_to_its_free_sides() -> void:
	var world: World = _open_world()
	_wall_column(world, 8)
	world.build.place_opening_type(0, 0, Edges.west(Vector2i(8, 2)), &"staff_door")
	# East of the door, facing west at it.
	var id: int = world.build.place_object(0, 0, &"dry_shelf", Vector2i(8, 2), 1).object_id
	var shelf: PlacedObject = world.get_grid(0).get_object(id)
	eq(world.paths.stand_cells(0, shelf), _goals([Vector2i(9, 1), Vector2i(10, 2), Vector2i(10, 3), Vector2i(10, 4),
			Vector2i(9, 5)]), "the public go to the other sides")
	eq(world.paths.stand_cells(0, shelf, true), _goals([Vector2i(7, 2), Vector2i(7, 3), Vector2i(7, 4)]),
			"staff stand beyond the door")


## A dead end one meter wide with shelves across it, and a crate across its mouth.
func test_the_way_out_of_a_blocked_corner_goes_round_walls() -> void:
	# Once closed to the north with the way out south, once the other way about.
	for flip: bool in [false, true]:
		var world: World = _open_world(Vector2i(16, 16))
		var rows := Vector2i(4, 12) if flip else Vector2i(2, 10)
		for x: int in [8, 10]:
			world.build.place_walls(0, 0, Builder.line_edges(Vector2i(x, rows.x), Vector2i(x, rows.y)))
		var closed: int = rows.y if flip else rows.x
		world.build.place_walls(0, 0, [Edges.north(Vector2i(8, closed)), Edges.north(Vector2i(9, closed))] as Array[Vector3i])
		for y: int in ([11, 8] if flip else [2, 5]):
			is_true(world.build.place_object(0, 0, &"dry_shelf", Vector2i(8, y), 0).ok, "shelf")
		is_true(world.build.place_object(0, 0, &"crate", Vector2i(8, 4 if flip else 9), 0).ok, "crate")
		var from := Vector2i(9, 11 if flip else 3)
		var goal: Array[Vector2i] = _goals([Vector2i(2, 12 if flip else 2)])
		var path: PackedVector2Array = world.paths.find_path(0, 0, from, goal)
		var way := PackedVector2Array()
		for i: int in range(1, 9):
			way.append(_at(9, from.y + (-i if flip else i)))
		eq(path.slice(0, way.size()), way, "out by the mouth, flip %s" % flip)
		var out := Vector2i(9, 3 if flip else 11)
		_near(world.paths.distance(0, 0, from, goal), 8 * C + _brute(world, 0, out, goal), "counting those steps")


func test_walled_in_on_a_blocked_corner() -> void:
	var world: World = _open_world()
	var from := Vector2i(8, 6)
	var goal: Array[Vector2i] = _goals([Vector2i(2, 6)])
	world.build.place_object(0, 0, &"crate", Vector2i(7, 5), 0)
	world.build.place_walls(0, 0, Edges.border(Rect2i(7, 5, 2, 2)))
	is_true(world.paths.can_reach(0, 0, from, goal), "not stuck for good")
	var path: PackedVector2Array = world.paths.find_path(0, 0, from, goal)
	is_true(not path.is_empty(), "gets a path")
	if path.is_empty():
		return
	_near(path[0].distance_to(_at(8, 6)), 1.0, "through one wall")
	eq(path[path.size() - 1], _at(2, 6), "and arrives")
	_near(world.paths.distance(0, 0, from, goal), 1.0 + _brute(world, 0, Vector2i((path[0] / C).round()), goal), "meters")


func test_moved_objects_free_one_place_and_block_another() -> void:
	var world: World = _open_world()
	var from := Vector2i(3, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(13, 3)])
	var id: int = world.build.place_object(0, 0, &"crate", Vector2i(8, 3), 0).object_id
	_near(world.paths.distance(0, 0, from, goal), _brute(world, 0, from, goal), "round the crate")
	is_true(world.build.move_object(0, id, 0, Vector2i(11, 11), 0).ok, "moved")
	is_true(world.paths.is_walkable(0, 0, Vector2i(9, 4)), "old place")
	is_true(not world.paths.is_walkable(0, 0, Vector2i(12, 12)), "new place")
	_near(world.paths.distance(0, 0, from, goal), 5.0, "straight again")


func test_a_move_between_levels_is_current_on_both_when_heard() -> void:
	var world: World = _open_world()
	var old := Vector2i(4, 4)
	var new := Vector2i(10, 10)
	world.build.place_floor(0, 1, Rect2i(0, 0, 14, 14))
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
	var from := Vector2i(3, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(13, 3)])
	var heard: Array = []
	grid.changed.connect(func(_level: int, _area: Rect2i) -> void:
		heard.append(world.paths.can_reach(3, 0, from, goal)))
	is_true(world.paths.can_reach(3, 0, from, goal), "asked only after the listener")
	world.build.place_walls(3, 0, Builder.line_edges(Vector2i(8, 0), Vector2i(8, 14)))
	eq(heard, [false], "during the change")


func test_money_listeners_get_current_answers() -> void:
	var world: World = _open_world()
	var from := Vector2i(3, 3)
	var goal: Array[Vector2i] = _goals([Vector2i(13, 3)])
	is_true(world.paths.can_reach(0, 0, from, goal), "before")
	var heard: Array = []
	world.money.changed.connect(func(_balance: int) -> void:
		heard.append(world.paths.can_reach(0, 0, from, goal)))
	_wall_column(world, 8)
	eq(heard, [false], "while paying")


func test_shop_answers_are_right_however_early_asked() -> void:
	var world := World.new(make_defs(), 1)
	var early: Array = []
	world.money.changed.connect(func(_balance: int) -> void:
		early.append(world.paths.is_walkable(0, 0, Vector2i(52, 39))))
	world.start_shop()
	eq(early, [false], "the desk is already there when anyone first hears of the shop")


func test_cached_goals_are_the_callers_copy() -> void:
	var world: World = _open_world()
	var from := Vector2i(3, 3)
	var goals: Array[Vector2i] = _goals([Vector2i(13, 3)])
	_near(world.paths.distance(0, 0, from, goals), 5.0, "first goal")
	goals[0] = Vector2i(3, 9)
	_near(world.paths.distance(0, 0, from, goals), 3.0, "the array changed")
	_near(world.paths.distance(0, 0, from, _goals([Vector2i(13, 3)])), 5.0, "first goal again")
	eq(_cached(world), 2, "found the first field again")
	# A reused array must not leave fields that can't be dropped.
	world.paths.max_fields = 3
	for x: int in 8:
		goals[0] = Vector2i(x + 1, 11)
		world.paths.distance(0, 0, from, goals)
	eq(_cached(world), 3, "the limit holds")


func test_edits_nobody_asks_about_do_not_pile_up() -> void:
	var world: World = _open_world()
	world.paths.version(0, 0)
	for i: int in 200:
		world.build.place_object(0, 0, &"crate", Vector2i(3, 3), 0)
		world.build.bulldoze(0, 0, Rect2i(3, 3, 1, 1))
	var waiting: int = world.paths.get("_levels")[Vector3i(0, 0, 0)].relabel.size()
	is_true(waiting <= LOT.get_area(), "corners waiting: %d" % waiting)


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
		var size := Vector2i(rng.randi_range(9, 22), rng.randi_range(9, 22))
		var world: World = _open_world(size)
		# Half the maps always repair old fields, however much changed; small maps would mostly not.
		if map % 4 < 2:
			world.paths.repair_limit = 1
		if map % 3 == 2:
			world.paths.max_fields = 2
		_compare(world, rng, map % 2, size.x * size.y / 14, 8, 6, tally)
		if not failures.is_empty():
			return
	is_true(tally.get("reachable", 0) > 25 and tally.get("unreachable", 0) > 10, "both kinds tried: %s" % tally)
	is_true(tally.get("stepped out", 0) > 5 and tally.get("through a wall", 0) > 0 and tally.get("doorway", 0) > 0,
			"blocked starts and doorways tried: %s" % tally)


## Wider than a storage chunk, so walls and furniture cross chunk borders.
func test_random_wide_map_matches_brute_force() -> void:
	_random_wide_map(Vector2i(40, 24), 7, 1)


func test_random_deep_map_matches_brute_force() -> void:
	_random_wide_map(Vector2i(24, 39), 8, 16)


func _random_wide_map(size: Vector2i, random_seed: int, repair_limit: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	var tally: Dictionary[String, int] = {}
	var world: World = _open_world(size)
	world.paths.repair_limit = repair_limit
	_compare(world, rng, 0, size.x * size.y / 20, 5, 4, tally)
	is_true(tally.get("reachable", 0) > 6, "tried: %s" % tally)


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
		for staff: bool in [false, true]:
			_staff = staff
			_forget_map()
			if not staff:
				for y: int in size.y:
					for x: int in size.x:
						var here := Vector2i(x, y)
						var fits: bool = _fits_corner(world, level, here)
						if world.paths.is_walkable(0, level, here) != fits:
							failures.append("round %d on %s: a body at %s fits: %s" % [round_index, size, here, fits])
							return
						if fits and _on_door(world, level, here):
							tally["doorway"] = tally.get("doorway", 0) + 1
			for i: int in asks / 2:
				var goals: Array[Vector2i] = goal_sets[rng.randi_range(0, goal_sets.size() - 1)]
				var from: Vector2i = _random_cell(rng, size)
				# Half from corners that are taken, which are rarer.
				for attempt: int in 8:
					if i % 2 == 0 or not _fits_corner(world, level, from):
						break
					from = _random_cell(rng, size)
				var to_go: Dictionary[Vector2i, float] = _from_goals(world, level, goals)
				var expected: float = to_go.get(from, INF)
				# How many points of the path lead out of a blocked start.
				var out: int = 0
				var blocked: bool = not _fits_corner(world, level, from)
				if blocked:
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
					var walked: float = _walk_length(world, level, from, path, goals, blocked, out)
					right = absf(actual - expected) < 0.01 and reach and absf(walked - expected) < 0.01
				# A field repaired over many edits gives exactly what a fresh one does.
				var fresh := Paths.new(world.grids, world.defs)
				if fresh.find_path(0, level, from, goals, _staff) != path \
						or fresh.distance(0, level, from, goals, _staff) != actual \
						or fresh.can_reach(0, level, from, goals, _staff) != reach:
					right = false
				if not right:
					failures.append("round %d from %s on %s staff %s: expected %s, actual %s by %s" % [round_index, from, size, _staff, expected, actual, path])
					return
				checks += 1


## Every corner has its next step cached before each edit, so none may be kept that no longer holds.
func test_repaired_fields_walk_like_fresh_ones_from_everywhere() -> void:
	var size := Vector2i(22, 18)
	var world: World = _open_world(size)
	world.paths.repair_limit = 1
	world.rng.seed = 3
	var goal_sets: Array = [_goals([Vector2i(19, 15)]), _goals([Vector2i(2, 2), Vector2i(20, 3)])]
	for round_index: int in 30:
		_random_edit(world, world.rng, 0)
		var fresh := Paths.new(world.grids, world.defs)
		for goals: Array[Vector2i] in goal_sets:
			for y: int in size.y:
				for x: int in size.x:
					var from := Vector2i(x, y)
					var path: PackedVector2Array = world.paths.find_path(0, 0, from, goals)
					if path != fresh.find_path(0, 0, from, goals):
						failures.append("round %d from %s: kept %s" % [round_index, from, path])
						return
		checks += 1


func test_same_seed_gives_same_paths() -> void:

	eq(_run(5), _run(5), "two runs")


func _run(seed_value: int) -> Array:
	var world: World = _open_world(Vector2i(24, 24))
	world.rng.seed = seed_value
	var results: Array = []
	var goals: Array[Vector2i] = _goals([Vector2i(21, 21), Vector2i(2, 21)])
	for i: int in 80:
		_random_edit(world, world.rng, 0)
		var from: Vector2i = _random_cell(world.rng, Vector2i(24, 24))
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
	var area := Rect2i(cell, Vector2i(rng.randi_range(1, 6), rng.randi_range(1, 6))).intersection(Rect2i(Vector2i.ZERO, size))
	match rng.randi_range(0, 12):
		0, 1:
			var to: Vector2i = cell + Vector2i(rng.randi_range(-8, 8), rng.randi_range(-8, 8))
			world.build.place_walls(0, level, Builder.line_edges(cell, to.clamp(Vector2i.ZERO, size)))
		2, 11:
			# Into wall that is there, if the first few tries find any.
			for attempt: int in 40:
				if world.get_grid(0).get_edge(level, edge) != BuildGrid.EdgeKind.NONE \
						and world.get_grid(0).get_edge(level, Builder.opening_edges(edge, 2)[1]) != BuildGrid.EdgeKind.NONE:
					break
				var other: Vector2i = _random_cell(rng, size)
				edge = Vector3i(other.x, other.y, rng.randi_range(0, 1))
			var doors: Array[StringName] = [&"door", &"door", &"staff_door", &"double_door"]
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
		12:
			# Something shut in a 1 m room, so that the corner in its middle is walled in.
			world.build.place_object(0, level, &"crate", cell, 0)
			world.build.place_walls(0, level, Edges.border(Rect2i(cell, Vector2i(2, 2))))


# Whether a 1 m body fits, worked out from the grid by geometry alone, slowly: a square of 1 m must not
# overlap a taken cell, a wall or a door post. Nothing here knows about corners being special.

func _forget_map() -> void:
	_fits_at.clear()
	_near_of.clear()


## The body with its middle at this many half cells from the grid's origin, so that it reaches two half
## cells each way and everything stays in whole numbers. It overlaps cells low to high, and only the
## grid lines and crossings strictly between them.
func _fits(world: World, level: int, at: Vector2i) -> bool:
	if _fits_at.has(at):
		return _fits_at[at]
	var grid: BuildGrid = world.get_grid(0)
	var result: bool = at.x >= 2 and at.y >= 2 and at.x + 2 <= grid.size.x * 2 and at.y + 2 <= grid.size.y * 2
	@warning_ignore("integer_division")
	var low := Vector2i((at.x - 2) / 2, (at.y - 2) / 2)
	@warning_ignore("integer_division")
	var high := Vector2i((at.x + 1) / 2, (at.y + 1) / 2)
	var y: int = low.y
	while result and y <= high.y:
		for x: int in range(low.x, high.x + 1):
			var cell := Vector2i(x, y)
			if grid.get_object_at(level, cell) != -1 or (level > 0 and grid.get_floor(level, cell) == BuildGrid.FloorKind.NONE):
				result = false
			if y > low.y and not _edge_clear(world, level, Edges.north(cell), at):
				result = false
			if x > low.x and not _edge_clear(world, level, Edges.west(cell), at):
				result = false
		y += 1
	_fits_at[at] = result
	return result


## Whether an edge on a line under the body is no obstacle: nothing there, or a door whose posts are
## both clear of the body.
func _edge_clear(world: World, level: int, edge: Vector3i, at: Vector2i) -> bool:
	var grid: BuildGrid = world.get_grid(0)
	if grid.get_edge(level, edge) == BuildGrid.EdgeKind.NONE:
		return true
	if _blocks(world, level, edge):
		return false
	var opening: GridOpening = grid.get_opening(level, edge)
	var along: Vector2i = Vector2i.RIGHT if edge.z == Edges.NORTH else Vector2i.DOWN
	var first := Vector2i(opening.first.x, opening.first.y)
	for post: Vector2i in [first, first + along * opening.width]:
		var from_middle: Vector2i = (post * 2 - at).abs()
		if maxi(from_middle.x, from_middle.y) < 2:
			return false
	return true


func _blocks(world: World, level: int, edge: Vector3i) -> bool:
	var kind: int = world.get_grid(0).get_edge(level, edge)
	if kind == BuildGrid.EdgeKind.DOOR:
		return not _staff and world.structures[world.get_grid(0).get_opening(level, edge).def_id].staff_only
	return kind != BuildGrid.EdgeKind.NONE


func _fits_corner(world: World, level: int, corner: Vector2i) -> bool:
	return _fits(world, level, corner * 2)


func _on_door(world: World, level: int, corner: Vector2i) -> bool:
	for edge: Vector3i in [Edges.north(corner), Edges.west(corner)]:
		if world.get_grid(0).get_edge(level, edge) == DOOR:
			return true
	return false


## The corners one step away. The body has to fit halfway there too, which covers all it sweeps.
func _steps_from(world: World, level: int, from: Vector2i) -> Array:
	if _near_of.has(from):
		return _near_of[from]
	var result: Array[Vector2i] = []
	if _fits_corner(world, level, from):
		for y: int in range(-1, 2):
			for x: int in range(-1, 2):
				var to: Vector2i = from + Vector2i(x, y)
				if to != from and _fits_corner(world, level, to) and _fits(world, level, from + to):
					result.append(to)
	_near_of[from] = result
	return result


## Walking meters from every corner that can reach a goal: one search outward from the goals.
func _from_goals(world: World, level: int, goals: Array[Vector2i]) -> Dictionary[Vector2i, float]:
	var best: Dictionary[Vector2i, float] = {}
	var open: Dictionary[Vector2i, bool] = {}
	for goal: Vector2i in goals:
		if _fits_corner(world, level, goal):
			best[goal] = 0.0
			open[goal] = true
	while not open.is_empty():
		var at: Vector2i = open.keys()[0]
		var low: float = best[at]
		for corner: Vector2i in open:
			if best[corner] < low:
				at = corner
				low = best[corner]
		open.erase(at)
		for to: Vector2i in _steps_from(world, level, at):
			var cost: float = low + Vector2(to - at).length() * C
			if cost < best.get(to, INF) - 0.0001:
				best[to] = cost
				open[to] = true
	return best


func _brute(world: World, level: int, from: Vector2i, goals: Array[Vector2i]) -> float:
	_forget_map()
	return _from_goals(world, level, goals).get(from, INF)


## Whether no wall ends at or passes through this corner.
func _wall_free(world: World, level: int, corner: Vector2i) -> bool:
	for edge: Vector3i in [Edges.north(corner), Edges.west(corner), Edges.north(corner + Vector2i.LEFT),
			Edges.west(corner + Vector2i.UP)]:
		if _blocks(world, level, edge):
			return false
	return true


## From a blocked corner: [meters to a goal, points of the path spent getting out]. Rings of straight
## steps onto corners with no wall; if that leads nowhere, the closest corner in a straight line.
func _way_off(world: World, level: int, from: Vector2i, to_go: Dictionary[Vector2i, float]) -> Array:
	var size: Vector2i = world.get_grid(0).size
	var ring: Array[Vector2i] = [from]
	var seen: Dictionary[Vector2i, bool] = {from: true}
	var depth: int = 0
	while not ring.is_empty():
		var next: Array[Vector2i] = []
		for corner: Vector2i in ring:
			for side: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
				var to: Vector2i = corner + side
				if Rect2i(Vector2i.ZERO, size).has_point(to) and not seen.has(to) and _wall_free(world, level, to):
					seen[to] = true
					next.append(to)
		depth += 1
		var best: float = INF
		for corner: Vector2i in next:
			best = minf(best, to_go.get(corner, INF))
		if best < INF:
			return [depth * C + best, depth]
		ring = next
	var gap: float = INF
	var result: float = INF
	for y: int in size.y:
		for x: int in size.x:
			var corner := Vector2i(x, y)
			if to_go.has(corner) and Vector2(corner - from).length() < gap:
				gap = Vector2(corner - from).length()
				result = gap * C + to_go[corner]
	return [result, 0]


## Length of a path in meters, or -1 if it takes a step that isn't allowed or ends off the goals. From a
## blocked corner, the first `out` points are straight steps onto wall-free corners, or with none a
## single jump.
func _walk_length(world: World, level: int, from: Vector2i, path: PackedVector2Array, goals: Array[Vector2i],
		blocked: bool, out: int) -> float:
	var at: Vector2i = from
	var total: float = 0.0
	for i: int in path.size():
		var to := Vector2i((path[i] / C).round())
		if i < out:
			if (to - at).length_squared() != 1 or not _wall_free(world, level, to):
				return -1.0
		elif not (blocked and out == 0 and i == 0):
			if not _steps_from(world, level, at).has(to):
				return -1.0
		total += Vector2(to - at).length() * C
		at = to
	return total if path.is_empty() or goals.has(at) else -1.0
