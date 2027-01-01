extends SceneTree
## Customer benchmark, not part of the tests: 5,000 customers shopping and queueing on a 48 x 48 m
## floor with 60 displays. A tick is timed whole, with everyone who comes in during it; path finding is
## also counted by itself. Run with:
## godot --headless --path . --script res://tests/bench_people.gd

## Cells along each side: 48 m.
const SIZE := 96
const PEOPLE := 5000
const DISPLAYS := 60
const TILLS := 24
const STEADY_TICKS := 300
const EDIT_TICKS := 150


## Paths with a stopwatch.
class TimedPaths:
	extends Paths
	var spent: int = 0
	var _inside_call: int = 0
	var _since: int = 0

	func _begin() -> void:
		if _inside_call == 0:
			_since = Time.get_ticks_usec()
		_inside_call += 1

	func _end() -> void:
		_inside_call -= 1
		if _inside_call == 0:
			spent += Time.get_ticks_usec() - _since

	func find_path(grid_id: int, level: int, from: Vector2i, goals: Array[Vector2i],
			staff: bool = false) -> PackedVector2Array:
		_begin()
		var result: PackedVector2Array = super.find_path(grid_id, level, from, goals, staff)
		_end()
		return result

	func can_reach(grid_id: int, level: int, from: Vector2i, goals: Array[Vector2i], staff: bool = false) -> bool:
		_begin()
		var result: bool = super.can_reach(grid_id, level, from, goals, staff)
		_end()
		return result


var _world: World
var _paths: TimedPaths
var _tills: Array[int] = []
var _shelves: Array[int] = []
var _product: StringName = &"crisps"


func _initialize() -> void:
	_build()
	var start: int = Time.get_ticks_usec()
	for i: int in 100:
		for k: int in PEOPLE / 100:
			_world.shop.add_customer()
		_tick({})
	print("%d customers brought in over 100 ticks: %.1f s" % [PEOPLE, (Time.get_ticks_usec() - start) / 1000000.0])
	for i: int in 200:
		_tick({})
	_measure("steady", STEADY_TICKS)

	_edit("one crate in an aisle", func() -> BuildCheck:
		return _world.build.place_object(0, 0, &"flower_stand", Vector2i(45, 35), 0))
	_edit("a wall across the floor, with two gaps", func() -> BuildCheck:
		var edges: Array[Vector3i] = Builder.line_edges(Vector2i(6, 56), Vector2i(46, 56))
		edges.append_array(Builder.line_edges(Vector2i(50, 56), Vector2i(90, 56)))
		return _world.build.place_walls(0, 0, edges))
	_cover(false)
	_cover(true)
	# Closing time is 20:00.
	_world.clock.ticks = ceili((20.0 * 60.0 - SimTuning.START_MINUTES) / Clock.MINUTES_PER_TICK) - 2
	_measure("closing with %d people" % _world.people.count(), EDIT_TICKS)
	_trapped()
	quit()


func _new_world() -> World:
	var defs: Array[ObjectDef] = []
	for file: String in ResourceLoader.list_directory("res://data/objects/"):
		if file.ends_with(".tres"):
			defs.append(load("res://data/objects/" + file) as ObjectDef)
	var world := World.new(defs, 1)
	_paths = TimedPaths.new(world.grids, world.defs)
	world.paths = _paths
	world.people = People.new(_paths, world.clock, world.rng)
	world.shop = Shop.new(world.grids, world.build, _paths, world.people, world.stock, world.prices, world.money,
			world.clock, world.rng, world.products)
	var grid := BuildGrid.new(0, Vector2i(SIZE, SIZE))
	grid.owned.append(Rect2i(0, 0, SIZE, SIZE))
	world.grids.append(grid)
	world.money.earn(1000000000, &"bench")
	world.shop.arrivals = false
	return world


func _build() -> void:
	_world = _new_world()
	for i: int in DISPLAYS:
		@warning_ignore("integer_division")
		var cell := Vector2i(6 + (i % 10) * 8 + (4 if i % 10 >= 5 else 0), 8 + (i / 10) * 7)
		_shelves.append(_world.build.place_object(0, 0, &"dry_shelf", cell, 0).object_id)
	for i: int in TILLS:
		@warning_ignore("integer_division")
		var cell := Vector2i(6 + (i % 12) * 7, 62 + (i / 12) * 12)
		_tills.append(_world.build.place_object(0, 0, &"till", cell, 0).object_id)
	# Well into the morning, so that the whole run is within opening hours.
	_world.clock.ticks = ceili((9.0 * 60.0 - SimTuning.START_MINUTES) / Clock.MINUTES_PER_TICK)
	for id: int in _shelves:
		_world.stock.set_product(id, _product)
	_refill()
	print("%d displays, %d tills" % [_shelves.filter(func(id: int) -> bool: return id > 0).size(),
			_tills.filter(func(id: int) -> bool: return id > 0).size()])


func _refill() -> void:
	for id: int in _shelves:
		var shelf: Stock.Shelf = _world.stock.shelf(id)
		if shelf != null:
			shelf.units = 24


## One tick: newcomers to keep up the crowd, then the world's. Serving the tills isn't counted.
func _tick(into: Dictionary) -> void:
	_refill()
	for id: int in _tills:
		var at: Shop.Till = _world.shop.till(id)
		if at != null and at.customer_id >= 0:
			while not at.items.is_empty():
				_world.shop.scan(id, 0)
			if at.customer_id >= 0 and at.change_due > 0:
				_world.shop.give_change(id, at.change_due)
	var paths_before: int = _paths.spent
	var start: int = Time.get_ticks_usec()
	var newcomers: int = 0
	while (newcomers < 5 and _world.people.count() < PEOPLE and _world.shop.is_open()
			and _world.shop.today().customers >= PEOPLE):
		_world.shop.add_customer()
		newcomers += 1
	_world.tick()
	if not into.is_empty():
		_note(into, Time.get_ticks_usec() - start, _paths.spent - paths_before)


func _note(into: Dictionary, took: int, in_paths: int) -> void:
	into["total"] += took
	into["paths"] += in_paths
	into["worst"] = maxi(into["worst"], took)
	into["worst_paths"] = maxi(into["worst_paths"], in_paths)
	into["worst_rest"] = maxi(into["worst_rest"], took - in_paths)
	into["ticks"] += 1
	into["rest"].append(took - in_paths)
	if took - in_paths > 40000:
		into["over"] += 1


func _blank() -> Dictionary:
	return {"total": 0, "paths": 0, "worst": 0, "worst_paths": 0, "worst_rest": 0, "ticks": 0, "over": 0, "rest": []}


func _report(label: String, into: Dictionary) -> void:
	var ticks: int = into["ticks"]
	var rest: Array = into["rest"]
	rest.sort()
	print("%s: average %.1f ms (paths %.1f); worst tick %.1f ms; worst without paths %.1f ms; worst paths %.1f ms; %d of %d over 40 ms without paths; 95th percentile without paths %.1f ms" % [
			label, into["total"] / 1000.0 / ticks, into["paths"] / 1000.0 / ticks, into["worst"] / 1000.0,
			into["worst_rest"] / 1000.0, into["worst_paths"] / 1000.0,
			into["over"], ticks, rest[ticks * 95 / 100] / 1000.0])


func _measure(label: String, ticks: int) -> void:
	var into: Dictionary = _blank()
	for i: int in ticks:
		_tick(into)
	_report(label, into)


func _edit(label: String, action: Callable) -> void:
	var result: BuildCheck = action.call()
	if not result.ok:
		print("refused: %s %s" % [label, result.reason])
	_measure(label, EDIT_TICKS)


## Furniture placed on someone who is picking, with or without a room's walls around them.
func _cover(walled: bool) -> void:
	var id: int = -1
	for tries: int in 300:
		for row: int in _world.people.rows():
			var c: Shop.Customer = _world.shop.customer(_world.people.ids[row])
			if c.state == Shop.State.PICKING:
				id = c.id
				break
		if id >= 0:
			break
		_tick({})
	if id < 0:
		print("no one picking")
		return
	var cell := Vector2i((_world.people.spots[_world.people.row_of(id)] * 2.0).round()) - Vector2i.ONE
	var placed: BuildCheck = _world.build.place_object(0, 0, &"flower_stand", cell, 0)
	if walled:
		_world.build.place_walls(0, 0, Edges.border(Rect2i(cell - Vector2i(1, 1), Vector2i(4, 4))))
	_measure("furniture on one shopper%s %s" % [" who is walled in" if walled else "", placed.reason], 60)


func _trapped() -> void:
	var world: World = _new_world()
	world.build.place_room(0, 0, Rect2i(20, 20, 30, 30))
	var goal: Array[Vector2i] = [Vector2i(80, 80)]
	for i: int in 200:
		@warning_ignore("integer_division")
		var id: int = world.people.add(People.Kind.CUSTOMER, 0, 0, Vector2i(25 + i % 20, 25 + i / 20), 1.4)
		world.people.walk_to(id, goal)
	var into: Dictionary = _blank()
	for i: int in 300:
		var before: int = _paths.spent
		var start: int = Time.get_ticks_usec()
		world.tick()
		_note(into, Time.get_ticks_usec() - start, _paths.spent - before)
	_report("200 walled-in people stepping out", into)
