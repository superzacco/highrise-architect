extends "res://tests/sim_case.gd"

const ACTIONS := 400
## 24 game hours in ticks.
const DAY_TICKS := 6000


## The test's own record of what has been built, used to price every action without asking the sim.
class Books:
	extends RefCounted
	## Cell to the tick it was built.
	var floors: Dictionary[Vector2i, int] = {}
	## Edge to the tick it was built.
	var walls: Dictionary[Vector3i, int] = {}
	## Edge to [kind, tick].
	var openings: Dictionary[Vector3i, Array] = {}
	## Object id to [def id, cell, rotation, tick].
	var objects: Dictionary[int, Array] = {}
	var prices: Dictionary[StringName, int] = {}
	var sizes: Dictionary[StringName, Vector2i] = {}

	## What an accepted action should cost, recording its effect. Call with the tick it happened on.
	func apply(method: String, args: Array, now: int, new_id: int) -> int:
		var cost: int = 0
		match method:
			"place_room", "place_floor":
				var area: Rect2i = args[2]
				for cell: Vector2i in _cells(area):
					if not floors.has(cell):
						floors[cell] = now
						cost += BuildPrices.FLOOR
				if method == "place_room":
					cost += _build_walls(Edges.border(area), now)
			"place_walls":
				cost = _build_walls(args[2], now)
			"place_opening":
				var edge: Vector3i = args[2]
				var kind: int = args[3]
				if not openings.has(edge) or openings[edge][0] != kind:
					cost = _opening_price(kind) - _take_opening(edge, now)
					openings[edge] = [kind, now]
			"place_object":
				var def_id: StringName = args[2]
				objects[new_id] = [def_id, args[3], args[4], now]
				cost = prices[def_id]
			"move_object":
				var object_id: int = args[1]
				objects[object_id] = [objects[object_id][0], args[3], args[4], objects[object_id][3]]
			"remove_object":
				cost = -_take_object(args[1], now)
			"remove_edges":
				for edge: Vector3i in args[2]:
					cost -= _take_wall(edge, now)
			"bulldoze":
				var area: Rect2i = args[2]
				for object_id: int in objects.keys():
					if footprint(object_id).intersects(area):
						cost -= _take_object(object_id, now)
				for cell: Vector2i in _cells(area):
					if floors.has(cell):
						cost -= _refund(BuildPrices.FLOOR, floors[cell], now)
						floors.erase(cell)
				for edge: Vector3i in Edges.border(area) + Edges.inside(area):
					cost -= _take_wall(edge, now)
		return cost

	func footprint(object_id: int) -> Rect2i:
		var record: Array = objects[object_id]
		var size: Vector2i = sizes[record[0]]
		if record[2] % 2 == 1:
			size = Vector2i(size.y, size.x)
		return Rect2i(record[1], size)

	func _cells(area: Rect2i) -> Array[Vector2i]:
		var result: Array[Vector2i] = []
		for y: int in range(area.position.y, area.end.y):
			for x: int in range(area.position.x, area.end.x):
				result.append(Vector2i(x, y))
		return result

	func _build_walls(edges: Array, now: int) -> int:
		var cost: int = 0
		for edge: Vector3i in edges:
			if not walls.has(edge):
				walls[edge] = now
				cost += BuildPrices.WALL
		return cost

	func _refund(price: int, built: int, now: int) -> int:
		return price if now - built <= DAY_TICKS else int(price * BuildPrices.LATE_REFUND)

	func _opening_price(kind: int) -> int:
		return BuildPrices.DOOR if kind == BuildGrid.EdgeKind.DOOR else BuildPrices.WINDOW

	func _take_opening(edge: Vector3i, now: int) -> int:
		if not openings.has(edge):
			return 0
		var refund: int = _refund(_opening_price(openings[edge][0]), openings[edge][1], now)
		openings.erase(edge)
		return refund

	func _take_wall(edge: Vector3i, now: int) -> int:
		if not walls.has(edge):
			return 0
		var refund: int = _refund(BuildPrices.WALL, walls[edge], now) + _take_opening(edge, now)
		walls.erase(edge)
		return refund

	func _take_object(object_id: int, now: int) -> int:
		var refund: int = _refund(prices[objects[object_id][0]], objects[object_id][3], now)
		objects.erase(object_id)
		return refund


func test_money_adds_up_and_checks_change_nothing() -> void:
	var world: World = _run(1234, true)
	var everything: BuildCheck = world.build.bulldoze(0, 0, World.START_LOT)
	is_true(everything.ok, "clear the lot")
	world.build.bulldoze(0, 1, World.START_LOT)
	is_true(world.money.balance <= SimTuning.START_MONEY, "refunds never create money: %d" % world.money.balance)


func test_same_seed_gives_same_result() -> void:
	eq(snapshot(_run(99, false)), snapshot(_run(99, false)), "two runs")


func _run(seed_value: int, verify: bool) -> World:
	var world: World = empty_world(SimTuning.START_MONEY, seed_value)
	var rng: RandomNumberGenerator = world.rng
	var books := Books.new()
	for def: ObjectDef in make_defs():
		books.prices[def.id] = def.price
		books.sizes[def.id] = def.size
	var expected: int = SimTuning.START_MONEY
	var accepted: int = 0
	var late: int = 0
	for i: int in ACTIONS:
		if rng.randi_range(0, 19) == 0:
			pass_ticks(world, rng.randi_range(100, 4000))
		if rng.randi_range(0, 9) == 0:
			world.set_owner_spot(0, 0, Vector2(rng.randf_range(18.0, 30.0), rng.randf_range(18.0, 30.0)))
		var action: Array = _random_action(world, rng)
		var method: String = action[0]
		var args: Array = action[1]
		var before: String = snapshot(world) if verify else ""
		var preview: BuildCheck = null
		if verify:
			preview = world.build.callv("check_" + method, args)
			eq(snapshot(world), before, "check_%s has no side effects" % method)
		var result: BuildCheck = world.build.callv(method, args)
		if result.ok:
			accepted += 1
			var cost: int = books.apply(method, args, world.clock.ticks, result.object_id)
			expected -= cost
			if cost < 0 and world.clock.ticks > DAY_TICKS:
				late += 1
			if verify:
				eq(result.cost, cost, "cost of %s %d" % [method, i])
		if verify:
			eq([preview.ok, preview.reason, preview.cost], [result.ok, result.reason, result.cost], "check_%s agrees" % method)
			if not result.ok:
				eq(snapshot(world), before, "refused %s changes nothing" % method)
			eq(world.money.balance, expected, "balance after %s %d" % [method, i])
		if not failures.is_empty():
			break
	is_true(accepted > ACTIONS / 4.0, "enough actions went through: %d" % accepted)
	if verify:
		is_true(late > 0, "some refunds came after a day")
		_matches(world.get_grid(0), books)
	return world


func _matches(grid: BuildGrid, books: Books) -> void:
	var area: Rect2i = World.START_LOT.grow(1)
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			eq(grid.get_floor(0, cell) != BuildGrid.FloorKind.NONE, books.floors.has(cell), "floor %s" % cell)
			for edge: Vector3i in [Edges.north(cell), Edges.west(cell)]:
				var kind: int = BuildGrid.EdgeKind.NONE
				if books.walls.has(edge):
					kind = books.openings[edge][0] if books.openings.has(edge) else BuildGrid.EdgeKind.WALL
				eq(int(grid.get_edge(0, edge)), kind, "edge %s" % edge)
	var found: Array[PlacedObject] = grid.get_objects_in(0, area)
	eq(found.size(), books.objects.size(), "object count")
	for object: PlacedObject in found:
		is_true(books.objects.has(object.id), "object %d is on the books" % object.id)
		if books.objects.has(object.id):
			eq(object.footprint(), books.footprint(object.id), "footprint of %d" % object.id)


func _random_action(world: World, rng: RandomNumberGenerator) -> Array:
	var cell := Vector2i(rng.randi_range(17, 30), rng.randi_range(17, 30))
	var area := Rect2i(cell, Vector2i(rng.randi_range(1, 4), rng.randi_range(1, 4)))
	var edge := Vector3i(cell.x, cell.y, rng.randi_range(0, 1))
	var ids: Array = [&"dry_shelf", &"crate", &"till"]
	var objects: Array[PlacedObject] = world.get_grid(0).get_objects_in(0, World.START_LOT)
	var object_id: int = -1
	if not objects.is_empty():
		object_id = objects[rng.randi_range(0, objects.size() - 1)].id
	var existing: Array[Vector3i] = []
	for candidate: Vector3i in Edges.border(area):
		if world.get_grid(0).get_edge(0, candidate) != BuildGrid.EdgeKind.NONE:
			existing.append(candidate)
	if not existing.is_empty() and rng.randi_range(0, 1) == 0:
		edge = existing[rng.randi_range(0, existing.size() - 1)]
	var turn: int = rng.randi_range(0, 3)
	match rng.randi_range(0, 8):
		0:
			return ["place_room", [0, 0, area]]
		1:
			return ["place_floor", [0, 0, area]]
		2:
			return ["place_walls", [0, 0, Builder.line_edges(cell, cell + Vector2i(rng.randi_range(-4, 4), rng.randi_range(-4, 4)))]]
		3:
			var kind: int = rng.randi_range(BuildGrid.EdgeKind.DOOR, BuildGrid.EdgeKind.WINDOW)
			return ["place_opening", [0, 0, edge, kind]]
		4:
			return ["place_object", [0, 0, ids[rng.randi_range(0, 2)], cell, turn]]
		5:
			return ["move_object", [0, object_id, 0, cell, turn]]
		6:
			return ["remove_object", [0, object_id]]
		7:
			return ["remove_edges", [0, 0, Edges.border(area)]]
	return ["bulldoze", [0, 0, area]]
