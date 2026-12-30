extends "res://tests/sim_case.gd"

const STEPS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]


func test_everything_is_reachable_from_the_street() -> void:
	var world: World = shop_world()
	var grid: BuildGrid = world.get_grid(0)
	var reached: Dictionary[Vector2i, bool] = _flood(grid, Vector2i(24, 29))
	var objects: Array[PlacedObject] = grid.get_objects_in(0, World.START_LOT)
	eq(objects.size(), 4, "shelf, till, computer and dumpster")
	for object: PlacedObject in objects:
		var usable: bool = false
		var rect: Rect2i = object.footprint()
		for y: int in range(rect.position.y, rect.end.y):
			for x: int in range(rect.position.x, rect.end.x):
				for step: Vector2i in STEPS:
					var near := Vector2i(x, y) + step
					if reached.has(near) and _can_step(grid, near, Vector2i(x, y)):
						usable = true
		is_true(usable, "can walk up to %s" % object.def_id)


func test_doors_have_clear_cells_on_both_sides() -> void:
	var grid: BuildGrid = shop_world().get_grid(0)
	var doors: int = 0
	for edge: Vector3i in Edges.inside(World.START_LOT):
		if grid.get_edge(0, edge) == BuildGrid.EdgeKind.DOOR:
			doors += 1
			for cell: Vector2i in Edges.cells(edge):
				eq(grid.get_object_at(0, cell), -1, "beside door %s" % edge)
	eq(doors, 2, "street door and back room door")


func test_missing_defs_are_skipped() -> void:
	var world := World.new([make_def(&"till", Vector2i(2, 1), 100)], 1)
	world.start_shop()
	eq(world.get_grid(0).get_objects_in(0, World.START_LOT).size(), 1, "only the till")


func test_lot_is_centered_on_the_world() -> void:
	var grid: BuildGrid = shop_world().get_grid(0)
	var center: Vector2 = Vector2(World.START_LOT.position) + Vector2(World.START_LOT.size) / 2.0
	eq(grid.get_transform() * Vector3(center.x, 0, center.y), Vector3.ZERO, "lot center")


## Walking between neighbors: walls and windows block, and so does a blocking object.
func _can_step(grid: BuildGrid, from: Vector2i, to: Vector2i) -> bool:
	var kind: BuildGrid.EdgeKind = grid.get_edge(0, Edges.between(from, to))
	return kind == BuildGrid.EdgeKind.NONE or kind == BuildGrid.EdgeKind.DOOR


func _flood(grid: BuildGrid, start: Vector2i) -> Dictionary[Vector2i, bool]:
	var reached: Dictionary[Vector2i, bool] = {start: true}
	var open: Array[Vector2i] = [start]
	while not open.is_empty():
		var cell: Vector2i = open.pop_back()
		for step: Vector2i in STEPS:
			var next: Vector2i = cell + step
			if reached.has(next) or not World.START_LOT.has_point(next):
				continue
			if grid.get_object_at(0, next) != -1 or not _can_step(grid, cell, next):
				continue
			reached[next] = true
			open.append(next)
	return reached
