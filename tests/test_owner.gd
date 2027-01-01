extends "res://tests/sim_case.gd"


func _init() -> void:
	# The cells these tests are written around.
	lot = Rect2i(18, 18, 12, 12)

const HERE := Builder.IN_THE_WAY_YOURSELF
const DOOR := BuildGrid.EdgeKind.DOOR


func test_nothing_is_refused_before_the_spot_is_known() -> void:
	var world: World = empty_world()
	eq(world.build.place_object(0, 0, &"crate", Vector2i(20, 20), 0).ok, true, "object")
	eq(world.build.place_room(0, 0, Rect2i(18, 18, 3, 3)).ok, true, "room")


func test_objects_and_moves_keep_off_the_owner() -> void:
	var world: World = empty_world()
	var crate: int = world.build.place_object(0, 0, &"crate", Vector2i(26, 26), 0).object_id
	world.set_owner_spot(0, 0, BuildGrid.cell_center(Vector2i(22, 22)))
	var before: String = snapshot(world)
	_refused(world.build.check_place_object(0, 0, &"crate", Vector2i(22, 22), 0), "check place")
	_refused(world.build.place_object(0, 0, &"crate", Vector2i(22, 22), 0), "place")
	_refused(world.build.check_move_object(0, crate, 0, Vector2i(22, 22), 0), "check move")
	_refused(world.build.move_object(0, crate, 0, Vector2i(22, 22), 0), "move")
	eq(snapshot(world), before, "nothing changed")
	eq(world.build.check_place_object(0, 0, &"crate", Vector2i(23, 22), 0).reason, HERE, "the next cell is within reach of the body")
	eq(world.build.place_object(0, 0, &"crate", Vector2i(24, 22), 0).ok, true, "two cells over")


func test_body_is_a_circle_and_flush_is_allowed() -> void:
	var cases: Array = [
		[Vector2(11.8, 11.25), true, "flush against its side"],
		[Vector2(11.78, 11.25), true, "leaning on it, as physics allows"],
		[Vector2(11.75, 11.25), false, "further into it"],
		[Vector2(11.67, 11.67), false, "close to its corner"],
		[Vector2(11.75, 11.75), true, "past its corner, inside the square around the circle"],
	]
	for case: Array in cases:
		var world: World = empty_world()
		world.set_owner_spot(0, 0, case[0])
		eq(world.build.check_place_object(0, 0, &"crate", Vector2i(22, 22), 0).ok, case[1], case[2])


func test_rotated_footprint() -> void:
	var world: World = empty_world()
	world.set_owner_spot(0, 0, Vector2(11.25, 11.85))
	_refused(world.build.place_object(0, 0, &"dry_shelf", Vector2i(22, 22), 1), "turned shelf reaches them")
	var shelf: BuildCheck = world.build.place_object(0, 0, &"dry_shelf", Vector2i(22, 22), 0)
	eq(shelf.ok, true, "unturned shelf doesn't")
	_refused(world.build.move_object(0, shelf.object_id, 0, Vector2i(22, 22), 3), "turning it onto them")


func test_only_new_walls_count() -> void:
	for turned: bool in [false, true]:
		# Half the wall plus the body, less the slack, is 0.31 from the line at 11 m, the north or west side of cell 22.
		for near: bool in [true, false]:
			var world: World = empty_world()
			var off: float = 11.30 if near else 11.32
			world.set_owner_spot(0, 0, Vector2(off, 11.25) if turned else Vector2(11.25, off))
			var edge: Vector3i = Edges.west(Vector2i(22, 22)) if turned else Edges.north(Vector2i(22, 22))
			eq(world.build.place_walls(0, 0, [edge]).ok, not near, "wall turned=%s near=%s" % [turned, near])

	var world: World = empty_world()
	var wall: Vector3i = Edges.north(Vector2i(22, 22))
	var pair: Array[Vector3i] = Builder.opening_edges(wall, 2)
	world.build.place_walls(0, 0, pair)
	world.set_owner_spot(0, 0, Vector2(11.25, 11.3))
	eq(world.build.place_floor(0, 0, Rect2i(22, 22, 1, 1)).ok, true, "floor under them")
	eq(world.build.place_room(0, 0, Rect2i(21, 22, 4, 4)).ok, true, "room using the wall beside them")
	eq(world.build.place_opening(0, 0, wall, DOOR).ok, true, "door beside them")
	eq(world.build.remove_edges(0, 0, pair).ok, true, "removal")
	_refused(world.build.place_walls(0, 0, [wall]), "putting it back")
	_refused(world.build.check_place_room(0, 0, Rect2i(22, 22, 1, 1)), "room needing that wall")
	eq(world.build.bulldoze(0, 0, Rect2i(22, 22, 2, 2)).ok, true, "bulldoze")


func test_a_doorway_never_closes_on_the_owner() -> void:
	# A double door over edges 21 to 24 of the line at row 24, with the owner in the middle of its far half.
	var cases: Array = [
		[&"door", 21, false, "narrower door leaves wall on them"],
		[&"window", 23, false, "window where they stand"],
		[&"shop_window", 21, false, "wide window"],
		[&"door", 23, true, "door where they stand"],
		[&"sliding_door", 21, true, "another door over both"],
		[&"sliding_door", 23, true, "door moved along, wall only behind them"],
	]
	for case: Array in cases:
		var world: World = empty_world()
		world.build.place_walls(0, 0, Builder.line_edges(Vector2i(20, 24), Vector2i(28, 24)))
		world.build.place_opening_type(0, 0, Vector3i(21, 24, 0), &"double_door")
		world.set_owner_spot(0, 0, Vector2(12.0, 12.0))
		var at := Vector3i(case[1], 24, 0)
		var before: String = snapshot(world)
		var check: BuildCheck = world.build.check_place_opening_type(0, 0, at, case[0])
		var result: BuildCheck = world.build.place_opening_type(0, 0, at, case[0])
		eq([check.ok, result.ok], [case[2], case[2]], case[3])
		if not case[2]:
			eq(result.reason, HERE, case[3])
			eq(snapshot(world), before, case[3] + " changes nothing")

	# Wall that was wall already is no new obstacle.
	var world: World = empty_world()
	world.build.place_walls(0, 0, Builder.opening_edges(Vector3i(21, 24, 0), 2))
	world.set_owner_spot(0, 0, Vector2(10.75, 12.2))
	eq(world.build.place_opening_type(0, 0, Vector3i(21, 24, 0), &"window").ok, true, "window in the wall beside them")


func test_other_grids_and_levels_are_free() -> void:
	var world: World = empty_world()
	var other := BuildGrid.new(1, World.GRID_SIZE)
	other.owned.append(lot)
	world.grids.append(other)
	world.set_owner_spot(0, 0, BuildGrid.cell_center(Vector2i(22, 22)))
	eq(world.build.place_object(0, 1, &"crate", Vector2i(22, 22), 0).ok, true, "level above")
	eq(world.build.place_object(1, 0, &"crate", Vector2i(22, 22), 0).ok, true, "other grid")
	world.set_owner_spot(1, 1, BuildGrid.cell_center(Vector2i(24, 24)))
	_refused(world.build.place_object(1, 1, &"crate", Vector2i(24, 24), 0), "they moved there")
	eq(world.build.place_object(0, 0, &"crate", Vector2i(22, 22), 0).ok, true, "and left here")


func _refused(result: BuildCheck, what: String) -> void:
	eq(result.ok, false, what + " refused")
	eq(result.reason, HERE, what)
