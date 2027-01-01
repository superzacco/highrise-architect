extends "res://tests/sim_case.gd"
## The starting shop, with the furniture at its real sizes: a 1 m body can get everywhere it must.

## On the sidewalk south of the street door.
const STREET := Vector2i(49, 56)


func _world() -> World:
	var world := World.new(real_defs(), 1)
	world.start_shop()
	return world


func _find(world: World, def_id: StringName) -> PlacedObject:
	for object: PlacedObject in world.get_grid(0).get_objects_in(0, World.START_LOT):
		if object.def_id == def_id:
			return object
	return null


func _can_use(world: World, def_id: StringName, staff: bool) -> bool:
	var object: PlacedObject = _find(world, def_id)
	if object == null:
		return false
	return world.paths.can_reach(0, 0, STREET, world.paths.stand_cells(0, object, staff), staff)


func test_everything_is_where_it_should_be_and_can_be_used() -> void:
	var world: World = _world()
	eq(world.get_grid(0).get_objects_in(0, World.START_LOT).size(), 5, "desk, shelf, till, delivery spot and dumpster")
	for def_id: StringName in [&"till", &"dry_shelf", &"computer_desk", &"dumpster"]:
		is_true(_can_use(world, def_id, true), "staff can use the %s" % def_id)
	is_true(_can_use(world, &"till", false) and _can_use(world, &"dry_shelf", false), "customers: till and shelf")
	# Both sides of the till: the customers' along the street wall, and the one behind it.
	var spots: Array[Vector2i] = world.paths.stand_cells(0, _find(world, &"till"))
	is_true(spots.has(Vector2i(53, 51)), "in front of the till: %s" % [spots])
	is_true(world.paths.can_reach(0, 0, STREET, [Vector2i(53, 47)] as Array[Vector2i]), "behind the till")


func test_doors_have_a_way_through() -> void:
	var world: World = _world()
	var grid: BuildGrid = world.get_grid(0)
	var found: Dictionary[StringName, int] = {}
	for edge: Vector3i in Edges.border(World.SHOP) + Edges.border(World.BACK_ROOM):
		var opening: GridOpening = grid.get_opening(0, edge)
		if opening == null:
			continue
		eq(opening.width, 2, "1 m wide %s" % opening.def_id)
		if edge == opening.first:
			found[opening.def_id] = found.get(opening.def_id, 0) + (2 if World.SHOP.has_point(Vector2i(edge.x, edge.y)) else 1)
			if grid.get_edge(0, edge) == BuildGrid.EdgeKind.DOOR:
				var middle: Vector2i = Vector2i(edge.x, edge.y) + (Vector2i(1, 0) if edge.z == Edges.NORTH else Vector2i(0, 1))
				var staff_only: bool = world.structures[opening.def_id].staff_only
				eq(world.paths.is_walkable(0, 0, middle), not staff_only, "doorway of %s" % opening.def_id)
				is_true(world.paths.can_reach(0, 0, STREET, [middle] as Array[Vector2i], true), "staff reach it")
	eq(found.keys().size(), 3, "street door, staff doors and window: %s" % found)


func test_the_back_room_is_only_for_staff() -> void:
	var world: World = _world()
	var desk: Array[Vector2i] = world.paths.stand_cells(0, _find(world, &"computer_desk"), true)
	for from: Vector2i in [STREET, Vector2i(49, 50)]:
		is_true(not world.paths.can_reach(0, 0, from, desk), "customers stay out, from %s" % from)
		is_true(world.paths.can_reach(0, 0, from, desk, true), "staff walk in, from %s" % from)
	# With either door walled up, staff still use the other.
	var back: Array[Vector3i] = Builder.opening_edges(Edges.west(Vector2i(56, 40)), 2)
	eq(world.get_grid(0).get_opening(0, back[0]).def_id, &"staff_door", "back door")
	world.build.remove_edges(0, 0, back)
	world.build.place_walls(0, 0, back)
	is_true(world.paths.can_reach(0, 0, Vector2i(49, 50), desk, true), "through the shop")


func test_the_back_door_leads_to_the_delivery_spot() -> void:
	var world: World = _world()
	var spot: Rect2i = _find(world, &"delivery_spot").footprint()
	eq(BuildGrid.rect_of(spot).size, Vector2(2, 2), "2 x 2 m")
	var from := Vector2i(53, 41)
	var on_it: Array[Vector2i] = [spot.position + spot.size / 2]
	# Out through the back room's own door, a few steps and not round the whole shop.
	is_true(world.paths.distance(0, 0, from, on_it, true) < 4.0, "short way out")


func test_three_boxes_of_crisps_wait_in_the_back_room() -> void:
	var boxes: Array = _world().stock.boxes()
	eq(boxes.size(), 3, "boxes")
	for box: Stock.Box in boxes:
		eq(box.product_id, &"crisps", "crisps")
		is_true(BuildGrid.rect_of(World.BACK_ROOM).has_point(box.spot), "in the back room: %s" % box.spot)


func test_missing_defs_are_skipped() -> void:
	var world := World.new([make_def(&"till", Vector2i(4, 2), 100)], 1)
	world.start_shop()
	eq(world.get_grid(0).get_objects_in(0, World.START_LOT).size(), 1, "only the till")


func test_lot_is_12_meters_and_centered_on_the_world() -> void:
	var grid: BuildGrid = _world().get_grid(0)
	var area: Rect2 = BuildGrid.rect_of(World.START_LOT)
	eq(area.size, Vector2(12, 12), "size")
	eq(grid.get_transform() * Vector3(area.get_center().x, 0, area.get_center().y), Vector3.ZERO, "lot center")
	eq(Vector2(World.GRID_SIZE) * BuildGrid.CELL, Vector2(48, 48), "grid")
	eq(BuildGrid.rect_of(World.SHOP), Rect2(area.position + Vector2(1, 1), Vector2(9, 7)), "shop")
	eq(BuildGrid.rect_of(World.BACK_ROOM), Rect2(area.position + Vector2(7, 1), Vector2(3, 3)), "back room")
