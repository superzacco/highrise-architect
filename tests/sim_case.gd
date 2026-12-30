extends RefCounted
## Base for test files: checks and ready-made worlds. Defs are built here, not read from data/.

var failures := PackedStringArray()
var checks: int = 0


func eq(actual: Variant, expected: Variant, what: String) -> void:
	checks += 1
	if typeof(actual) != typeof(expected) or actual != expected:
		failures.append("%s: expected %s, actual %s" % [what, expected, actual])


func is_true(value: bool, what: String) -> void:
	eq(value, true, what)


func make_def(id: StringName, size: Vector2i, price: int) -> ObjectDef:
	var def := ObjectDef.new()
	def.id = id
	def.size = size
	def.price = price
	return def


func make_defs() -> Array[ObjectDef]:
	return [
		make_def(&"dry_shelf", Vector2i(2, 1), 15000),
		make_def(&"till", Vector2i(2, 1), 20000),
		make_def(&"computer_desk", Vector2i(2, 1), 30000),
		make_def(&"dumpster", Vector2i(2, 1), 10000),
		make_def(&"crate", Vector2i(1, 1), 333),
	]


func shop_world() -> World:
	var world := World.new(make_defs(), 1)
	world.start_shop()
	return world


## One owned but bare 12 x 12 lot.
func empty_world(cash: int = SimTuning.START_MONEY, seed_value: int = 1) -> World:
	var world := World.new(make_defs(), seed_value)
	var grid := BuildGrid.new(0, World.GRID_SIZE)
	grid.owned.append(World.START_LOT)
	world.grids.append(grid)
	world.money.earn(cash, &"test")
	return world


func pass_ticks(world: World, count: int) -> void:
	for i: int in count:
		world.tick()


## Everything on and just around the starting lot, as text, to compare two states.
func snapshot(world: World) -> String:
	var parts := PackedStringArray([str(world.money.balance), str(world.clock.ticks)])
	var grid: BuildGrid = world.get_grid(0)
	var area: Rect2i = World.START_LOT.grow(2)
	for level: int in 2:
		for y: int in range(area.position.y, area.end.y):
			for x: int in range(area.position.x, area.end.x):
				var cell := Vector2i(x, y)
				var floor_kind: int = grid.get_floor(level, cell)
				var north: int = grid.get_edge(level, Edges.north(cell))
				var west: int = grid.get_edge(level, Edges.west(cell))
				var object_id: int = grid.get_object_at(level, cell)
				if floor_kind != 0 or north != 0 or west != 0 or object_id != -1:
					parts.append("%d:%d,%d:%d%d%d:%d" % [level, x, y, floor_kind, north, west, object_id])
		for object: PlacedObject in grid.get_objects_in(level, area):
			parts.append("%d %s %s %d %d" % [object.id, object.def_id, object.cell, object.rotation, object.placed_tick])
	return "|".join(parts)
