extends "res://tests/sim_case.gd"

const HERE := Builder.IN_THE_WAY_YOURSELF
const DOOR := BuildGrid.EdgeKind.DOOR


func test_nothing_is_refused_before_the_spot_is_known() -> void:
	var world: World = empty_world()
	eq(world.build.place_object(0, 0, &"crate", Vector2i(20, 20), 0).ok, true, "object")
	eq(world.build.place_room(0, 0, Rect2i(18, 18, 3, 3)).ok, true, "room")


func test_objects_and_moves_keep_off_the_owner() -> void:
	var world: World = empty_world()
	var crate: int = world.build.place_object(0, 0, &"crate", Vector2i(26, 26), 0).object_id
	world.set_owner_spot(0, 0, Vector2(22.5, 22.5))
	var before: String = snapshot(world)
	_refused(world.build.check_place_object(0, 0, &"crate", Vector2i(22, 22), 0), "check place")
	_refused(world.build.place_object(0, 0, &"crate", Vector2i(22, 22), 0), "place")
	_refused(world.build.check_move_object(0, crate, 0, Vector2i(22, 22), 0), "check move")
	_refused(world.build.move_object(0, crate, 0, Vector2i(22, 22), 0), "move")
	eq(snapshot(world), before, "nothing changed")
	eq(world.build.place_object(0, 0, &"crate", Vector2i(23, 22), 0).ok, true, "next cell over")


func test_body_is_a_circle_and_flush_is_allowed() -> void:
	var cases: Array = [
		[Vector2(23.3, 22.5), true, "flush against its side"],
		[Vector2(23.28, 22.5), true, "leaning on it, as physics allows"],
		[Vector2(23.25, 22.5), false, "further into it"],
		[Vector2(23.17, 23.17), false, "close to its corner"],
		[Vector2(23.25, 23.25), true, "past its corner, inside the square around the circle"],
	]
	for case: Array in cases:
		var world: World = empty_world()
		world.set_owner_spot(0, 0, case[0])
		eq(world.build.check_place_object(0, 0, &"crate", Vector2i(22, 22), 0).ok, case[1], case[2])


func test_rotated_footprint() -> void:
	var world: World = empty_world()
	world.set_owner_spot(0, 0, Vector2(22.5, 23.5))
	_refused(world.build.place_object(0, 0, &"dry_shelf", Vector2i(22, 22), 1), "turned shelf reaches them")
	var shelf: BuildCheck = world.build.place_object(0, 0, &"dry_shelf", Vector2i(22, 22), 0)
	eq(shelf.ok, true, "unturned shelf doesn't")
	_refused(world.build.move_object(0, shelf.object_id, 0, Vector2i(22, 22), 3), "turning it onto them")


func test_only_new_walls_count() -> void:
	for turned: bool in [false, true]:
		# Half the wall plus the body, less the slack, is 0.31 from the line at 22.
		for near: bool in [true, false]:
			var world: World = empty_world()
			var off: float = 22.30 if near else 22.32
			world.set_owner_spot(0, 0, Vector2(off, 22.5) if turned else Vector2(22.5, off))
			var edge: Vector3i = Edges.west(Vector2i(22, 22)) if turned else Edges.north(Vector2i(22, 22))
			eq(world.build.place_walls(0, 0, [edge]).ok, not near, "wall turned=%s near=%s" % [turned, near])

	var world: World = empty_world()
	var wall: Vector3i = Edges.north(Vector2i(22, 22))
	world.build.place_walls(0, 0, [wall])
	world.set_owner_spot(0, 0, Vector2(22.5, 22.3))
	eq(world.build.place_floor(0, 0, Rect2i(22, 22, 1, 1)).ok, true, "floor under them")
	eq(world.build.place_room(0, 0, Rect2i(22, 22, 2, 2)).ok, true, "room using the wall beside them")
	eq(world.build.place_opening(0, 0, wall, DOOR).ok, true, "door beside them")
	eq(world.build.remove_edges(0, 0, [wall]).ok, true, "removal")
	_refused(world.build.place_walls(0, 0, [wall]), "putting it back")
	_refused(world.build.check_place_room(0, 0, Rect2i(22, 22, 1, 1)), "room needing that wall")
	eq(world.build.bulldoze(0, 0, Rect2i(22, 22, 2, 2)).ok, true, "bulldoze")


func test_a_doorway_never_closes_on_the_owner() -> void:
	# A double door over edges 21 and 22 of the line at y = 24, with the owner in the far half.
	var cases: Array = [
		[&"door", 21, false, "narrower door leaves wall on them"],
		[&"window", 22, false, "window where they stand"],
		[&"shop_window", 21, false, "wide window"],
		[&"door", 22, true, "door where they stand"],
		[&"sliding_door", 21, true, "another door over both"],
		[&"sliding_door", 22, true, "door moved along, wall only behind them"],
	]
	for case: Array in cases:
		var world: World = empty_world()
		world.build.place_walls(0, 0, Builder.line_edges(Vector2i(20, 24), Vector2i(26, 24)))
		world.build.place_opening_type(0, 0, Vector3i(21, 24, 0), &"double_door")
		world.set_owner_spot(0, 0, Vector2(22.5, 24.0))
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
	world.build.place_walls(0, 0, [Vector3i(21, 24, 0)])
	world.set_owner_spot(0, 0, Vector2(21.5, 24.2))
	eq(world.build.place_opening_type(0, 0, Vector3i(21, 24, 0), &"window").ok, true, "window in the wall beside them")


func test_other_grids_and_levels_are_free() -> void:
	var world: World = empty_world()
	var other := BuildGrid.new(1, World.GRID_SIZE)
	other.owned.append(World.START_LOT)
	world.grids.append(other)
	world.set_owner_spot(0, 0, Vector2(22.5, 22.5))
	eq(world.build.place_object(0, 1, &"crate", Vector2i(22, 22), 0).ok, true, "level above")
	eq(world.build.place_object(1, 0, &"crate", Vector2i(22, 22), 0).ok, true, "other grid")
	world.set_owner_spot(1, 1, Vector2(24.5, 24.5))
	_refused(world.build.place_object(1, 1, &"crate", Vector2i(24, 24), 0), "they moved there")
	eq(world.build.place_object(0, 0, &"crate", Vector2i(22, 22), 0).ok, true, "and left here")


func _refused(result: BuildCheck, what: String) -> void:
	eq(result.ok, false, what + " refused")
	eq(result.reason, HERE, what)
