extends RefCounted
## Base for test files: checks and ready-made worlds. Defs are built here, not read from data/.

var failures := PackedStringArray()
var checks: int = 0
## The owned lot that layout() and snapshot() look at.
var lot: Rect2i = World.START_LOT
## Unit prices of the default types, from data/ so that tuning them breaks nothing.
var floor_price: int = price_of(StructureDef.DEFAULT_FLOOR)
var wall_price: int = price_of(StructureDef.DEFAULT_WALL)
var door_price: int = price_of(&"door")
var window_price: int = price_of(&"window")


## What one edge, cell or opening of this type costs.
func price_of(id: StringName) -> int:
	for def: StructureDef in StructureDef.load_all():
		if def.id == id:
			return def.unit_price()
	return 0


## What comes back for something once it is older than a day.
func late_refund(price: int) -> int:
	return floori(price * BuildPrices.LATE_REFUND)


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


## The furniture as the game has it, from data/.
func real_defs() -> Array[ObjectDef]:
	var result: Array[ObjectDef] = []
	for file: String in ResourceLoader.list_directory("res://data/objects/"):
		if file.ends_with(".tres"):
			result.append(load("res://data/objects/" + file) as ObjectDef)
	return result


func shop_world() -> World:
	var world := World.new(make_defs(), 1)
	world.start_shop()
	return world


## One owned but bare lot: `lot`, the starting one unless a test file picks another.
func empty_world(cash: int = SimTuning.START_MONEY, seed_value: int = 1) -> World:
	var world := World.new(make_defs(), seed_value)
	var grid := BuildGrid.new(0, World.GRID_SIZE)
	grid.owned.append(lot)
	world.grids.append(grid)
	world.money.earn(cash, &"test")
	return world


func pass_ticks(world: World, count: int) -> void:
	for i: int in count:
		world.tick()


## What is in each cell and on each of its north and west edges, on and just around the starting lot.
## Keys are Vector4i(x, y, part, level), with part 0 the floor, 1 and 2 the edges, 3 the object.
## Empty places have no entry.
func layout(world: World) -> Dictionary[Vector4i, String]:
	var result: Dictionary[Vector4i, String] = {}
	var grid: BuildGrid = world.get_grid(0)
	var area: Rect2i = lot.grow(2)
	for level: int in 2:
		for y: int in range(area.position.y, area.end.y):
			for x: int in range(area.position.x, area.end.x):
				var cell := Vector2i(x, y)
				if grid.get_floor(level, cell) != BuildGrid.FloorKind.NONE:
					result[Vector4i(x, y, 0, level)] = "%s %d" % [grid.get_floor_id(level, cell), grid.floor_tick(level, cell)]
				for edge: Vector3i in [Edges.north(cell), Edges.west(cell)]:
					var kind: int = grid.get_edge(level, edge)
					if kind == BuildGrid.EdgeKind.NONE:
						continue
					var text: String = "%d %s %d" % [kind, grid.get_wall_id(level, edge), grid.wall_tick(level, edge)]
					var opening: GridOpening = grid.get_opening(level, edge)
					if opening != null:
						text += " %s %s %d" % [opening.def_id, opening.first, grid.opening_tick(level, edge)]
					result[Vector4i(x, y, 1 + edge.z, level)] = text
				if grid.get_object_at(level, cell) != -1:
					result[Vector4i(x, y, 3, level)] = str(grid.get_object_at(level, cell))
	return result


## Everything on and just around the starting lot, as text, to compare two states.
func snapshot(world: World) -> String:
	var parts := PackedStringArray([str(world.money.balance), str(world.clock.ticks), str(layout(world))])
	var grid: BuildGrid = world.get_grid(0)
	for level: int in 2:
		for object: PlacedObject in grid.get_objects_in(level, lot.grow(2)):
			parts.append("%d %s %s %d %d" % [object.id, object.def_id, object.cell, object.rotation, object.placed_tick])
	return "|".join(parts)
