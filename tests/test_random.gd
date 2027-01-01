extends "res://tests/sim_case.gd"

const ACTIONS := 300
## 24 game hours in ticks.
const DAY_TICKS := 6000
## The lot lies over a storage chunk border both ways and reaches the far edges of the grid.
const GRID := Vector2i(40, 40)
const LOT := Rect2i(28, 28, 12, 12)


## The test's own record of what has been built, used to price every action without asking the sim.
class Books:
	extends RefCounted
	## Cell to [type, tick].
	var floors: Dictionary[Vector2i, Array] = {}
	## Edge to [type, tick]. Floors are the same by cell.
	var walls: Dictionary[Vector3i, Array] = {}
	## First edge of each door or window to [type, tick].
	var openings: Dictionary[Vector3i, Array] = {}
	## Every edge of a door or window to its first edge.
	var covered: Dictionary[Vector3i, Vector3i] = {}
	var types: Dictionary[StringName, StructureDef] = {}
	## Object id to [def id, cell, rotation, tick].
	var objects: Dictionary[int, Array] = {}
	var prices: Dictionary[StringName, int] = {}
	var sizes: Dictionary[StringName, Vector2i] = {}

	## Prices of what the current action gives back, in full or at the late rate.
	var back_full: int = 0
	var back_late: int = 0

	## What an accepted action should cost, recording its effect. Call with the tick it happened on.
	## Late refunds are rounded once, on the action's total.
	func apply(method: String, args: Array, now: int, new_id: int) -> int:
		var cost: int = 0
		back_full = 0
		back_late = 0
		match method:
			"place_room":
				var area: Rect2i = args[2]
				for cell: Vector2i in _cells(area):
					if not floors.has(cell):
						floors[cell] = [args[4], now]
						cost += types[args[4]].unit_price()
				for edge: Vector3i in Edges.border(area):
					if not walls.has(edge):
						walls[edge] = [args[3], now]
						cost += types[args[3]].unit_price()
			"place_floor":
				for cell: Vector2i in _cells(args[2]):
					cost += _lay(floors, cell, args[3], now)
			"place_walls":
				var holds: bool = types[args[3]].holds_openings
				for edge: Vector3i in args[2]:
					if holds or not covered.has(edge):
						cost += _lay(walls, edge, args[3], now)
			"place_opening_type":
				cost = _open(args[2], args[3], now)
			"place_opening":
				cost = _open(args[2], &"door" if args[3] == BuildGrid.EdgeKind.DOOR else &"window", now)
			"place_object":
				var def_id: StringName = args[2]
				objects[new_id] = [def_id, args[3], args[4], now]
				cost = prices[def_id]
			"move_object":
				var object_id: int = args[1]
				objects[object_id] = [objects[object_id][0], args[3], args[4], objects[object_id][3]]
			"remove_object":
				_take_object(args[1], now)
			"remove_edges":
				for edge: Vector3i in args[2]:
					_take_wall(edge, now)
			"bulldoze":
				var area: Rect2i = args[2]
				for object_id: int in objects.keys():
					if footprint(object_id).intersects(area):
						_take_object(object_id, now)
				for cell: Vector2i in _cells(area):
					if floors.has(cell):
						_refund_of(floors[cell], now)
						floors.erase(cell)
				for edge: Vector3i in Edges.border(area) + Edges.inside(area):
					_take_wall(edge, now)
		return cost - back_full - floori(back_late * BuildPrices.LATE_REFUND)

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

	## Builds or swaps the floor or wall at this place, returning what it costs.
	func _lay(book: Dictionary, at: Variant, type: StringName, now: int) -> int:
		if book.has(at) and book[at][0] == type:
			return 0
		var cost: int = types[type].unit_price()
		if book.has(at):
			_refund_of(book[at], now)
		book[at] = [type, now]
		return cost

	func _open(first: Vector3i, type: StringName, now: int) -> int:
		if openings.has(first) and openings[first][0] == type:
			return 0
		var edges: Array[Vector3i] = Builder.opening_edges(first, types[type].width)
		var cost: int = types[type].unit_price()
		for edge: Vector3i in edges:
			_take_opening(edge, now)
		openings[first] = [type, now]
		for edge: Vector3i in edges:
			covered[edge] = first
		return cost

	func _refund(price: int, built: int, now: int) -> void:
		if now - built <= DAY_TICKS:
			back_full += price
		else:
			back_late += price

	## For a [type, tick] record.
	func _refund_of(record: Array, now: int) -> void:
		_refund(types[record[0]].unit_price(), record[1], now)

	## Removes the whole door or window over this edge, if any.
	func _take_opening(edge: Vector3i, now: int) -> void:
		if not covered.has(edge):
			return
		var first: Vector3i = covered[edge]
		_refund_of(openings[first], now)
		for part: Vector3i in Builder.opening_edges(first, types[openings[first][0]].width):
			covered.erase(part)
		openings.erase(first)

	## Removes the wall here. With a door or window, all the walls under it go too.
	func _take_wall(edge: Vector3i, now: int) -> void:
		if not walls.has(edge):
			return
		var edges: Array[Vector3i] = [edge]
		if covered.has(edge):
			edges = Builder.opening_edges(covered[edge], types[openings[covered[edge]][0]].width)
		_take_opening(edge, now)
		for part: Vector3i in edges:
			_refund_of(walls[part], now)
			walls.erase(part)

	func _take_object(object_id: int, now: int) -> void:
		_refund(prices[objects[object_id][0]], objects[object_id][3], now)
		objects.erase(object_id)


func test_money_adds_up_and_checks_change_nothing() -> void:
	var world: World = _run(1234, true)
	var everything: BuildCheck = world.build.bulldoze(0, 0, LOT)
	is_true(everything.ok, "clear the lot")
	world.build.bulldoze(0, 1, LOT)
	is_true(world.money.balance <= SimTuning.START_MONEY, "refunds never create money: %d" % world.money.balance)


func test_same_seed_gives_same_result() -> void:
	eq(snapshot(_run(99, false)), snapshot(_run(99, false)), "two runs")


func _run(seed_value: int, verify: bool) -> World:
	var world: World = empty_world(SimTuning.START_MONEY, seed_value)
	var rng: RandomNumberGenerator = world.rng
	lot = LOT
	world.get_grid(0).size = GRID
	world.get_grid(0).owned.assign([LOT])
	var books := Books.new()
	for def: ObjectDef in make_defs():
		books.prices[def.id] = def.price
		books.sizes[def.id] = def.size
	books.types = world.structures
	var areas: Dictionary[int, Rect2i] = {}
	world.get_grid(0).changed.connect(func(level: int, area: Rect2i) -> void: areas[level] = area)
	var tally: Dictionary[String, int] = {}
	var expected: int = SimTuning.START_MONEY
	var accepted: int = 0
	var late: int = 0
	for i: int in ACTIONS:
		if rng.randi_range(0, 19) == 0:
			pass_ticks(world, rng.randi_range(100, 4000))
		if rng.randi_range(0, 9) == 0:
			world.set_owner_spot(0, 0, Vector2(rng.randf_range(LOT.position.x, LOT.end.x),
					rng.randf_range(LOT.position.y, LOT.end.y)) * BuildGrid.CELL)
		var action: Array = _random_action(world, rng)
		var method: String = action[0]
		var args: Array = action[1]
		var before: String = snapshot(world) if verify else ""
		var preview: BuildCheck = null
		if verify:
			preview = world.build.callv("check_" + method, args)
			eq(snapshot(world), before, "check_%s has no side effects" % method)
		var were: Dictionary[Vector4i, String] = {}
		if verify:
			were = layout(world)
		var walls_before: Dictionary[Vector3i, Array] = books.walls.duplicate()
		areas.clear()
		var result: BuildCheck = world.build.callv(method, args)
		if verify and result.ok:
			_changes_are_covered(were, layout(world), areas, "%s %d" % [method, i])
			_openings_are_whole(world, "%s %d" % [method, i])
		if verify:
			if result.reason == Builder.WALL_IN_WAY and (method == "place_opening_type" or method == "place_walls"):
				tally["side wall"] = tally.get("side wall", 0) + 1
		if result.ok:
			accepted += 1
			var cost: int = books.apply(method, args, world.clock.ticks, result.object_id)
			expected -= cost
			if method == "place_opening_type" and cost != 0 and world.structures[args[3]].width > 1:
				tally["wide"] = tally.get("wide", 0) + 1
			if method == "place_walls":
				for edge: Vector3i in walls_before:
					if books.walls.has(edge) and books.walls[edge][0] != walls_before[edge][0]:
						tally["swapped"] = tally.get("swapped", 0) + 1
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
		is_true(tally.get("wide", 0) > 5 and tally.get("swapped", 0) > 5 and tally.get("side wall", 0) > 0,
				"wide openings, swaps and side walls were all tried: %s" % tally)
		_matches(world.get_grid(0), books)
	return world


func _changes_are_covered(before: Dictionary[Vector4i, String], after: Dictionary[Vector4i, String],
		areas: Dictionary[int, Rect2i], what: String) -> void:
	var keys: Dictionary = before.duplicate()
	keys.merge(after)
	for key: Vector4i in keys:
		if before.get(key, "") == after.get(key, ""):
			continue
		var cell := Vector2i(key.x, key.y)
		var cells: Array[Vector2i] = [cell]
		if key.z == 1 or key.z == 2:
			cells = Edges.cells(Vector3i(key.x, key.y, key.z - 1))
		for part: Vector2i in cells:
			if not areas.get(key.w, Rect2i()).has_point(part):
				failures.append("%s: change at %s is outside the reported area %s" % [what, key, areas])
				return
	checks += 1


## Every door and window has all of its edges, on walls that hold one, and no wall meets it halfway.
func _openings_are_whole(world: World, what: String) -> void:
	var grid: BuildGrid = world.get_grid(0)
	var area: Rect2i = LOT.grow(1)
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			for edge: Vector3i in [Vector3i(x, y, Edges.NORTH), Vector3i(x, y, Edges.WEST)]:
				var opening: GridOpening = grid.get_opening(0, edge)
				if opening == null:
					continue
				var edges: Array[Vector3i] = opening.edges()
				var whole: bool = edges.has(edge) and edges.size() == world.structures[opening.def_id].width
				for part: Vector3i in edges:
					var same: GridOpening = grid.get_opening(0, part)
					whole = whole and same != null and same.def_id == opening.def_id and same.first == opening.first \
							and grid.get_edge(0, part) > BuildGrid.EdgeKind.WALL \
							and world.structures[grid.get_wall_id(0, part)].holds_openings
				for i: int in range(1, edges.size()):
					var corner := Vector2i(edges[i].x, edges[i].y)
					var back: Vector2i = corner - (Vector2i(0, 1) if edge.z == Edges.NORTH else Vector2i(1, 0))
					for side_cell: Vector2i in [corner, back]:
						var side := Vector3i(side_cell.x, side_cell.y, 1 - edge.z)
						whole = whole and grid.get_edge(0, side) == BuildGrid.EdgeKind.NONE
				if not whole:
					failures.append("%s: broken opening at %s" % [what, edge])
					return
	checks += 1


## Walls with another wall straight after them.
func _wall_pairs(world: World) -> Array[Vector3i]:
	var grid: BuildGrid = world.get_grid(0)
	var result: Array[Vector3i] = []
	for y: int in range(LOT.position.y, LOT.end.y):
		for x: int in range(LOT.position.x, LOT.end.x):
			for edge: Vector3i in [Vector3i(x, y, Edges.NORTH), Vector3i(x, y, Edges.WEST)]:
				if grid.get_edge(0, edge) != BuildGrid.EdgeKind.NONE \
						and grid.get_edge(0, Builder.opening_edges(edge, 2)[1]) != BuildGrid.EdgeKind.NONE:
					result.append(edge)
	return result


func _matches(grid: BuildGrid, books: Books) -> void:
	var area: Rect2i = LOT.grow(1)
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			var floored: Array = books.floors.get(cell, [&"", 0])
			eq([grid.get_floor_id(0, cell), grid.floor_tick(0, cell)], floored, "floor %s" % cell)
			for edge: Vector3i in [Edges.north(cell), Edges.west(cell)]:
				var walled: Array = books.walls.get(edge, [&"", 0])
				eq(grid.get_wall_id(0, edge), walled[0], "wall %s" % edge)
				var kind: int = BuildGrid.EdgeKind.NONE
				if books.walls.has(edge):
					eq(grid.wall_tick(0, edge), walled[1], "wall age %s" % edge)
					kind = BuildGrid.EdgeKind.WALL
				var opening: GridOpening = grid.get_opening(0, edge)
				eq(opening != null, books.covered.has(edge), "opening at %s" % edge)
				if opening != null and books.covered.has(edge):
					var record: Array = books.openings[books.covered[edge]]
					eq([opening.first, opening.def_id, grid.opening_tick(0, edge)],
							[books.covered[edge], record[0], record[1]], "opening %s" % edge)
					kind = (BuildGrid.EdgeKind.DOOR if books.types[record[0]].kind == StructureDef.Kind.DOOR
							else BuildGrid.EdgeKind.WINDOW)
				eq(int(grid.get_edge(0, edge)), kind, "edge %s" % edge)
	var found: Array[PlacedObject] = grid.get_objects_in(0, area)
	eq(found.size(), books.objects.size(), "object count")
	for object: PlacedObject in found:
		is_true(books.objects.has(object.id), "object %d is on the books" % object.id)
		if books.objects.has(object.id):
			eq(object.footprint(), books.footprint(object.id), "footprint of %d" % object.id)


func _random_action(world: World, rng: RandomNumberGenerator) -> Array:
	var cell := Vector2i(rng.randi_range(LOT.position.x - 1, LOT.end.x),
			rng.randi_range(LOT.position.y - 1, LOT.end.y))
	var area := Rect2i(cell, Vector2i(rng.randi_range(1, 4), rng.randi_range(1, 4)))
	var edge := Vector3i(cell.x, cell.y, rng.randi_range(0, 1))
	var ids: Array = [&"dry_shelf", &"crate", &"till"]
	var objects: Array[PlacedObject] = world.get_grid(0).get_objects_in(0, LOT)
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
	var walls: Array[StringName] = [&"plaster_wall", &"plaster_wall", &"brick_wall", &"glass_wall", &"half_wall"]
	var floors: Array[StringName] = [&"tile_floor", &"wood_floor", &"concrete_floor"]
	var openings: Array[StringName] = [&"door", &"window", &"staff_door", &"double_door", &"sliding_door",
			&"shop_window"]
	var wall_id: StringName = walls[rng.randi_range(0, walls.size() - 1)]
	var floor_id: StringName = floors[rng.randi_range(0, floors.size() - 1)]
	match rng.randi_range(0, 12):
		0:
			return ["place_room", [0, 0, area, wall_id, floor_id]]
		1:
			return ["place_floor", [0, 0, area, floor_id]]
		2:
			var line: Array[Vector3i] = Builder.line_edges(cell, cell + Vector2i(rng.randi_range(-4, 4), rng.randi_range(-4, 4)))
			return ["place_walls", [0, 0, line, wall_id]]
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
		8, 9:
			# Mostly where two walls stand in a row, so that wide ones get a chance.
			var pairs: Array[Vector3i] = _wall_pairs(world)
			if not pairs.is_empty() and rng.randi_range(0, 2) > 0:
				edge = pairs[rng.randi_range(0, pairs.size() - 1)]
			return ["place_opening_type", [0, 0, edge, openings[rng.randi_range(0, openings.size() - 1)]]]
		10:
			return ["place_walls", [0, 0, existing, wall_id]]
		11:
			# A side wall halfway along a wide opening, if there is one.
			var halfway: Array[Vector3i] = []
			for part: Vector3i in _wall_pairs(world):
				var next: Vector3i = Builder.opening_edges(part, 2)[1]
				if world.get_grid(0).opening_offset(0, next) > 0:
					halfway.append(Vector3i(next.x, next.y, 1 - next.z))
			if not halfway.is_empty():
				var side: Array[Vector3i] = [halfway[rng.randi_range(0, halfway.size() - 1)]]
				return ["place_walls", [0, 0, side, wall_id]]
	return ["bulldoze", [0, 0, area]]
