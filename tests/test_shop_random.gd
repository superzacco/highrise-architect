extends "res://tests/shop_case.gd"
## Builds, bulldozes, stocks, orders and serves at random while customers come, with its own tally of
## money and goods.

const PRODUCTS: Array[StringName] = [&"crisps", &"cola", &"soda_can", &"gum"]
const DEFS: Array[StringName] = [&"dry_shelf", &"drinks_fridge", &"vending_machine", &"impulse_rack", &"till"]

var _rng := RandomNumberGenerator.new()
## Units there should be, per product.
var _bought_in: Dictionary[StringName, int] = {}


func test_random_day_one() -> void:
	_run(1)


func test_random_day_two() -> void:
	_run(2)


func test_random_day_three() -> void:
	_run(3)


func _run(seed_value: int) -> void:
	_rng.seed = seed_value
	var world: World = real_shop(seed_value)
	world.money.earn(2000000, &"test")
	for product_id: StringName in PRODUCTS:
		_bought_in[product_id] = world.stock.totals(product_id)
	for i: int in DEFS.size():
		world.build.place_object(0, 0, DEFS[i], Vector2i(39 + i * 3, 43), 0)
	for product_id: StringName in PRODUCTS:
		_order(world, product_id, 3)
	pass_ticks(world, 260)
	to_morning(world, 12.0)
	world.shop.arrivals = true
	var spent_before: int = spent_on_stock
	var money_start: int = world.money.balance
	var building: int = 0
	var peak: int = 0
	for step: int in 300:
		for object: PlacedObject in world.get_grid(0).get_objects_in(0, World.START_LOT):
			if object.def_id == &"till":
				serve(world, object.id)
		var before: int = world.money.balance
		if _act(world):
			building += before - world.money.balance
		for i: int in 3:
			world.tick()
		if step % 8 == 0:
			world.shop.add_customer()
		peak = maxi(peak, world.people.count())
		if step % 100 == 99:
			_check(world, step)
	is_true(world.shop.today().buyers > 0, "something sold")
	is_true(peak > 5, "a crowd")
	eq(world.money.balance, money_start - building - (spent_on_stock - spent_before) + rung_up, "money")
	world.shop.arrivals = false
	var till: PlacedObject = first_of(world, &"till")
	var empty: bool = run_until_empty(world, 3000, till.id if till != null else -1)
	is_true(empty, "everyone got out, %d left" % world.people.count())
	_check(world, -1)


func _check(world: World, step: int) -> void:
	for product_id: StringName in PRODUCTS:
		eq(world.stock.totals(product_id), _bought_in[product_id], "%s counted at %d" % [product_id, step])
		eq(stocked(world, product_id) + baskets(world, product_id) + units_sold.get(product_id, 0),
				_bought_in[product_id], "%s found at %d" % [product_id, step])


func _order(world: World, product_id: StringName, boxes: int) -> void:
	var order: StockCheck = world.stock.order(product_id, boxes)
	if order.ok:
		spent_on_stock += order.cost
		_bought_in[product_id] += order.units


## One random action. True if it built or removed something.
func _act(world: World) -> bool:
	var tills: Array[PlacedObject] = []
	var objects: Array[PlacedObject] = world.get_grid(0).get_objects_in(0, World.START_LOT)
	for object: PlacedObject in objects:
		if object.def_id == &"till":
			tills.append(object)
	var cell := Vector2i(_rng.randi_range(38, 54), _rng.randi_range(38, 54))
	match _rng.randi_range(0, 11):
		0:
			_order(world, PRODUCTS[_rng.randi_range(0, 3)], 1)
		1, 2, 3:
			_fill_something(world, objects)
		4:
			return world.build.place_object(0, 0, DEFS[_rng.randi_range(0, 4)], cell, _rng.randi_range(0, 3)).ok
		5:
			if not objects.is_empty() and _rng.randf() < 0.5:
				return world.build.remove_object(0, objects[_rng.randi_range(0, objects.size() - 1)].id).ok
		6:
			if not objects.is_empty():
				return world.build.move_object(0, objects[_rng.randi_range(0, objects.size() - 1)].id, 0, cell,
						_rng.randi_range(0, 3)).ok
		7:
			var end: Vector2i = cell + (Vector2i(_rng.randi_range(2, 8), 0) if _rng.randf() < 0.5
					else Vector2i(0, _rng.randi_range(2, 8)))
			return world.build.place_walls(0, 0, Builder.line_edges(cell, end)).ok
		8:
			if _rng.randf() < 0.5:
				return world.build.bulldoze(0, 0, Rect2i(cell, Vector2i(3, 3))).ok
		9:
			return world.build.place_opening(0, 0, Edges.north(cell), BuildGrid.EdgeKind.DOOR).ok
		10:
			world.prices.set_markup(_rng.randf_range(0.8, 1.4))
		11:
			if tills.is_empty():
				return world.build.place_object(0, 0, &"till", cell, _rng.randi_range(0, 3)).ok
	return false


func _fill_something(world: World, objects: Array[PlacedObject]) -> void:
	var boxes: Array[Stock.Box] = world.stock.boxes()
	if boxes.is_empty():
		return
	var box: Stock.Box = boxes[_rng.randi_range(0, boxes.size() - 1)]
	if not world.stock.take(L, box.id).ok:
		return
	for object: PlacedObject in objects:
		if world.stock.fill(L, object.id, StockTuning.FILL_SECONDS).units > 0:
			break
	if world.stock.held(L) != null:
		var row: int = 40 + _rng.randi_range(0, 10)
		if not world.stock.drop(L, 0, 0, BuildGrid.corner(Vector2i(_rng.randi_range(40, 54), row))).ok:
			world.stock.drop(L, 0, 0, BuildGrid.corner(Vector2i(45, 57)))
