extends "res://tests/sim_case.gd"
## Building across the borders of the 16-cell storage chunks.


func _init() -> void:
	# The cells these tests are written around.
	lot = Rect2i(18, 18, 12, 12)


func test_building_across_chunk_borders() -> void:
	for border: int in [0, 16, 32]:
		var world: World = empty_world()
		var grid: BuildGrid = world.get_grid(0)
		grid.owned.append(Rect2i(border - 4, border - 4, 8, 8))
		var corner := Vector2i(border - 2, border - 2)
		var room := Rect2i(corner, Vector2i(4, 4))
		var cost: int = world.build.place_room(0, 0, room).cost
		eq(cost, 16 * floor_price + 16 * wall_price, "room over %d" % border)
		for edge: Vector3i in Edges.border(room):
			eq(grid.get_edge(0, edge), BuildGrid.EdgeKind.WALL, "wall %s" % edge)
		var at := Vector2i(border - 1, border - 1)
		var wide: int = world.build.place_object(0, 0, &"dry_shelf", at, 0).object_id
		var deep: int = world.build.place_object(0, 0, &"dry_shelf", at + Vector2i.DOWN, 0).object_id
		eq(grid.get_object_at(0, at + Vector2i.RIGHT), wide, "far half, past %d" % border)
		var found: Array[PlacedObject] = grid.get_objects_in(0, room)
		eq(found.map(func(o: PlacedObject) -> int: return o.id), [wide, deep], "each object once, in order")
		eq(grid.get_objects_in(0, Rect2i(at + Vector2i.RIGHT, Vector2i.ONE)).size(), 1, "found by its far half")
		eq(world.build.check_place_walls(0, 0, [Edges.west(at + Vector2i.RIGHT)]).reason,
				Builder.OBJECT_IN_WAY, "wall through an object on the border")
		world.build.bulldoze(0, 0, room)
		eq(world.money.balance, SimTuning.START_MONEY, "all refunded at %d" % border)
		eq(grid.get_objects_in(0, room).size(), 0, "cleared")
		for edge: Vector3i in Edges.border(room):
			eq(grid.get_edge(0, edge), BuildGrid.EdgeKind.NONE, "gone %s" % edge)
