extends SceneTree
## Path benchmark, not part of the tests. Run with:
## godot --headless --path . --script res://tests/bench_paths.gd

## Cells along each side: 48 m.
const SIZE := 96
const PEOPLE := 5000
const PER_TICK := 200
const DESTINATIONS := 60

var _world: World
var _rng := RandomNumberGenerator.new()
var _starts: Array[Vector2i] = []
var _goal_sets: Array = []
## Whether every other request comes from staff.
var _mixed: bool = false


func _initialize() -> void:
	_rng.seed = 1
	_build_floor()
	_pick_requests()
	var paths: Paths = _world.paths

	var start: int = Time.get_ticks_usec()
	paths.version(0, 0)
	print("level built: %.2f ms" % _ms(start))

	_run("first pass, fields built as asked", PEOPLE)
	_run("all fields cached, steps filling in", PEOPLE)
	_run("warm", PEOPLE)

	start = Time.get_ticks_usec()
	for i: int in PEOPLE:
		paths.can_reach(0, 0, _starts[i], _goal_sets[i % DESTINATIONS])
	print("can_reach: %.2f us each" % (_ms(start) * 1000.0 / PEOPLE))

	var aisle: Array[Vector3i] = Builder.line_edges(Vector2i(48, 20), Vector2i(48, 60))
	_edit("wall across the middle aisles", func() -> BuildCheck: return _world.build.place_walls(0, 0, aisle))
	_edit("that wall removed", func() -> BuildCheck: return _world.build.remove_edges(0, 0, aisle))
	_edit("one crate in an aisle", func() -> BuildCheck: return _world.build.place_object(0, 0, &"crate", Vector2i(46, 36), 0))
	_edit("a door in a room wall", func() -> BuildCheck: return _world.build.place_opening(0, 0, Edges.south(Vector2i(26, 17)), BuildGrid.EdgeKind.DOOR))

	_edit("a staff door in another room wall", func() -> BuildCheck:
		return _world.build.place_opening_type(0, 0, Edges.south(Vector2i(38, 17)), &"staff_door"))
	_mixed = true
	start = Time.get_ticks_usec()
	paths.version(0, 0)
	paths.can_reach(0, 0, _starts[0], _goal_sets[0], true)
	print("staff copy of the level built: %.2f ms" % _ms(start))
	_run("staff door, half staff, fields built as asked", PEOPLE)
	_run("staff door, half staff, warm", PEOPLE)
	_edit("staff door on the level, one more crate", func() -> BuildCheck: return _world.build.place_object(0, 0, &"crate", Vector2i(46, 42), 0))

	var bytes: int = 0
	var fields: int = 0
	for state: Variant in paths.get("_levels").values():
		for field: Variant in state.fields.values():
			fields += 1
			bytes += field.dist.size() * 4 + field.next.size() + field.goals.size() * 4
	print("cache: %d fields, %.0f KB of arrays (limit %d fields)" % [fields, bytes / 1024.0, paths.max_fields])
	quit()


## Shelf rows in aisles with a few walled rooms along the top and bottom. The same building in meters as
## on the old 1 m cells, with today's 0.5 m deep shelves.
func _build_floor() -> void:
	_world = World.new(_defs(), 1)
	var grid := BuildGrid.new(0, Vector2i(SIZE, SIZE))
	grid.owned.append(Rect2i(0, 0, SIZE, SIZE))
	_world.grids.append(grid)
	_world.money.earn(1000000000, &"bench")
	var rooms: int = 0
	for x: int in range(0, SIZE, 16):
		for y: int in [4, 78]:
			_world.build.place_room(0, 0, Rect2i(x, y, 16, 14))
			_world.build.place_opening(0, 0, Edges.south(Vector2i(x + 6, y + 13)) if y < 40 else Edges.north(Vector2i(x + 6, y)),
					BuildGrid.EdgeKind.DOOR)
			rooms += 1
	var rows: int = 0
	for y: int in range(22, 74, 6):
		for x: int in [4, 26, 52, 74]:
			for i: int in 4:
				_world.build.place_object(0, 0, &"dry_shelf", Vector2i(x + i * 4, y), 0)
			rows += 1
	print("floor: %d x %d cells, %d rooms and shelf rows" % [SIZE, SIZE, rooms + rows])


func _pick_requests() -> void:
	var shelves: Array[PlacedObject] = _world.get_grid(0).get_objects_in(0, Rect2i(0, 0, SIZE, SIZE))
	# A separate Paths, so that picking the goals doesn't warm the one measured.
	var picker := Paths.new(_world.grids, _world.defs)
	while _goal_sets.size() < DESTINATIONS:
		var cells: Array[Vector2i] = picker.stand_cells(0, shelves[_rng.randi_range(0, shelves.size() - 1)])
		if not cells.is_empty() and not _goal_sets.has(cells):
			_goal_sets.append(cells)
	while _starts.size() < PEOPLE:
		var cell := Vector2i(_rng.randi_range(0, SIZE - 1), _rng.randi_range(0, SIZE - 1))
		if picker.is_walkable(0, 0, cell):
			_starts.append(cell)


func _run(label: String, count: int) -> void:
	var total: int = 0
	var worst: int = 0
	var worst_tick: int = 0
	var tick: int = 0
	var steps: int = 0
	var found: int = 0
	for i: int in count:
		var goals: Array[Vector2i] = _goal_sets[_rng.randi_range(0, DESTINATIONS - 1)]
		var start: int = Time.get_ticks_usec()
		var path: PackedVector2Array = _world.paths.find_path(0, 0, _starts[i], goals, _mixed and i % 2 == 1)
		var took: int = Time.get_ticks_usec() - start
		total += took
		tick += took
		worst = maxi(worst, took)
		steps += path.size()
		found += 0 if path.is_empty() else 1
		if (i + 1) % PER_TICK == 0:
			worst_tick = maxi(worst_tick, tick)
			tick = 0
	print("%s: %d requests, %d found, %.1f steps on average; average %.2f us, worst %.2f ms; per tick of %d: average %.2f ms, worst %.2f ms" % [
			label, count, found, float(steps) / count, float(total) / count, worst / 1000.0, PER_TICK,
			total / 1000.0 / (count / PER_TICK), worst_tick / 1000.0])


## Times an edit, then the next two ticks' worth of requests, which have the repairs to do.
func _edit(label: String, action: Callable) -> void:
	var start: int = Time.get_ticks_usec()
	var result: BuildCheck = action.call()
	var edit_ms: float = _ms(start)
	if not result.ok:
		print("edit refused: %s %s" % [label, result.reason])
		return
	print("edit: %s; build and update %.2f ms" % [label, edit_ms])
	_run("  next tick", PER_TICK)
	_run("  tick after", PER_TICK)


func _ms(start: int) -> float:
	return (Time.get_ticks_usec() - start) / 1000.0


func _defs() -> Array[ObjectDef]:
	var result: Array[ObjectDef] = []
	for pair: Array in [[&"dry_shelf", Vector2i(4, 1)], [&"crate", Vector2i(2, 2)]]:
		var def := ObjectDef.new()
		def.id = pair[0]
		def.size = pair[1]
		result.append(def)
	return result
