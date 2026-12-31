class_name World
extends RefCounted
## The whole simulation. Make one, call start_shop(), then advance() every frame.

const GRID_SIZE := Vector2i(48, 48)
## The starting corner lot, 12 x 12 m, centered on the world origin.
const START_LOT := Rect2i(18, 18, 12, 12)
const SHOP := Rect2i(19, 19, 9, 7)
const BACK_ROOM := Rect2i(19, 19, 3, 3)

var clock: Clock
var money: Money
var build: Builder
var paths: Paths
var stock: Stock
var prices: Prices
var grids: Array[BuildGrid] = []
var rng := RandomNumberGenerator.new()
var defs: Dictionary[StringName, ObjectDef] = {}
## Wall, floor, door and window types by id.
var structures: Dictionary[StringName, StructureDef] = {}
var products: Dictionary[StringName, ProductDef] = {}

## Part of a tick carried over between frames.
var _pending_ticks: float = 0.0


func _init(object_defs: Array[ObjectDef], seed_value: int) -> void:
	for def: ObjectDef in object_defs:
		defs[def.id] = def
	for def: StructureDef in StructureDef.load_all():
		structures[def.id] = def
	rng.seed = seed_value
	clock = Clock.new()
	money = Money.new()
	build = Builder.new(grids, money, clock, defs, structures)
	for product: ProductDef in ProductDef.load_all():
		products[product.id] = product
	paths = Paths.new(grids, defs)
	prices = Prices.new(products)
	stock = Stock.new(grids, build, money, clock, defs, products)


## The corner lot with the run-down shop. Call once on a new world.
func start_shop() -> void:
	var types: Array[StructureDef] = []
	types.assign(structures.values())
	var grid := BuildGrid.new(0, GRID_SIZE, Vector3(-24.0, 0.0, -24.0), 0.0, types)
	grid.owned.append(START_LOT)
	grids.append(grid)

	var old: int = Builder.OLD_TICK
	for y: int in range(SHOP.position.y, SHOP.end.y):
		for x: int in range(SHOP.position.x, SHOP.end.x):
			grid.write_floor(0, Vector2i(x, y), BuildGrid.FloorKind.BASIC, old)
	for edge: Vector3i in Edges.border(SHOP):
		grid.write_wall(0, edge, BuildGrid.EdgeKind.WALL, old)
	for edge: Vector3i in Edges.border(BACK_ROOM):
		if grid.get_edge(0, edge) == BuildGrid.EdgeKind.NONE:
			grid.write_wall(0, edge, BuildGrid.EdgeKind.WALL, old)

	# Back room door in its east wall, then the street door and window on the south side.
	grid.write_opening(0, Edges.west(Vector2i(22, 20)), BuildGrid.EdgeKind.DOOR, old)
	grid.write_opening(0, Edges.south(Vector2i(24, 25)), BuildGrid.EdgeKind.DOOR, old)
	grid.write_opening(0, Edges.south(Vector2i(21, 25)), BuildGrid.EdgeKind.WINDOW, old)

	build.add_starting_object(0, 0, &"computer_desk", Vector2i(19, 19), 0)
	build.add_starting_object(0, 0, &"dry_shelf", Vector2i(24, 19), 0)
	build.add_starting_object(0, 0, &"till", Vector2i(25, 24), 0)
	build.add_starting_object(0, 0, &"dumpster", Vector2i(29, 20), 1)
	stock.add_starting_boxes()
	# Last, as the shop above is written without signals: nothing may look at it before it's done.
	money.earn(SimTuning.START_MONEY, &"start")


## Where the player stands, in grid space. Building into that spot is refused.
func set_owner_spot(grid_id: int, level: int, point: Vector2) -> void:
	build.set_owner_spot(grid_id, level, point)


## Runs the ticks that real_delta seconds are worth at the current speed.
func advance(real_delta: float) -> void:
	if clock.paused or real_delta <= 0.0:
		return
	_pending_ticks += real_delta * Clock.TICKS_PER_SECOND * clock.speed
	# The small margin stops rounding error from leaving a whole tick behind.
	var due: int = floori(_pending_ticks + 0.000001)
	if due > SimTuning.MAX_TICKS_PER_ADVANCE:
		due = SimTuning.MAX_TICKS_PER_ADVANCE
		_pending_ticks = 0.0
	else:
		_pending_ticks -= due
	for i: int in due:
		# A listener may pause the game partway through.
		if clock.paused:
			return
		tick()


func tick() -> void:
	clock.step()
	stock.step()


func get_grid(grid_id: int) -> BuildGrid:
	for grid: BuildGrid in grids:
		if grid.id == grid_id:
			return grid
	return null
