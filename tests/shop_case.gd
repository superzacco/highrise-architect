extends "res://tests/sim_case.gd"
## The starting shop with the real furniture, and a scripted owner for it.

const L := Stock.Hand.LEFT
## Ticks between two of the owner's clicks: 1 second at 1x.
const CLICK := 10

## The owner's own tally.
var rung_up: int = 0
var units_sold: Dictionary[StringName, int] = {}
var spent_on_stock: int = 0


func real_shop(seed_value: int = 1) -> World:
	var world := World.new(real_defs(), seed_value)
	world.start_shop()
	watch(world)
	return world


func watch(world: World) -> void:
	world.shop.sold.connect(func(product_id: StringName, units: int, cents: int) -> void:
		units_sold[product_id] = units_sold.get(product_id, 0) + units
		rung_up += cents)


func first_of(world: World, def_id: StringName) -> PlacedObject:
	for object: PlacedObject in world.get_grid(0).get_objects_in(0, Rect2i(Vector2i.ZERO, World.GRID_SIZE)):
		if object.def_id == def_id:
			return object
	return null


## Fills the display from boxes on the floor, ordering and waiting for more if needed.
func stock_display(world: World, object_id: int, product_id: StringName) -> void:
	var box_id: int = find_box(world, product_id)
	if box_id < 0:
		var order: StockCheck = world.stock.order(product_id, 1)
		spent_on_stock += order.cost
		for i: int in 260:
			world.tick()
		box_id = find_box(world, product_id)
	world.stock.take(L, box_id)
	world.stock.fill(L, object_id, StockTuning.FILL_SECONDS)


func find_box(world: World, product_id: StringName) -> int:
	for box: Stock.Box in world.stock.boxes():
		if box.product_id == product_id and box.hand < 0:
			return box.id
	return -1


## One click at the till, if there is something to do.
func serve(world: World, till_id: int) -> void:
	var at: Shop.Till = world.shop.till(till_id)
	if at == null or at.customer_id < 0:
		return
	if not at.items.is_empty():
		world.shop.scan(till_id, 0)
	else:
		world.shop.give_change(till_id, at.change_due)


## Ticks with the owner at the till.
func run_served(world: World, till_id: int, ticks: int) -> void:
	for i: int in ticks:
		world.tick()
		if i % CLICK == 0:
			serve(world, till_id)


## Ticks until no one is left, at most this many. True if everyone got out.
func run_until_empty(world: World, ticks: int, till_id: int = -1) -> bool:
	for i: int in ticks:
		if world.people.count() == 0:
			return true
		world.tick()
		if till_id >= 0 and i % CLICK == 0:
			serve(world, till_id)
	return world.people.count() == 0


## Ticks until the condition holds. False if it never did.
func run_until(world: World, ticks: int, condition: Callable) -> bool:
	for i: int in ticks:
		if condition.call():
			return true
		world.tick()
	return condition.call()


## Jumps to the middle of the morning without anyone about.
func to_morning(world: World, hour: float = 10.0) -> void:
	world.shop.arrivals = false
	world.clock.ticks = ceili((hour * 60.0 - SimTuning.START_MINUTES) / Clock.MINUTES_PER_TICK)


## A customer who wants exactly this, can afford it and pays by card.
func send(world: World, wants: Array[StringName], cash: bool = false) -> Shop.Customer:
	var id: int = world.shop.add_customer(wants)
	var customer: Shop.Customer = world.shop.customer(id)
	customer.budget = 1000000
	customer.pays_cash = cash
	return customer


func baskets(world: World, product_id: StringName) -> int:
	var total: int = 0
	for row: int in world.people.rows():
		var customer: Shop.Customer = world.shop.customer(world.people.ids[row])
		if customer != null:
			total += customer.basket.get(product_id, 0)
	return total


## Units in every place but the customers' hands, counted from outside.
func stocked(world: World, product_id: StringName) -> int:
	var total: int = 0
	for box: Stock.Box in world.stock.boxes():
		if box.product_id == product_id:
			total += box.units
	for object: PlacedObject in world.get_grid(0).get_objects_in(0, Rect2i(Vector2i.ZERO, World.GRID_SIZE)):
		var shelf: Stock.Shelf = world.stock.shelf(object.id)
		if shelf != null and shelf.product_id == product_id:
			total += shelf.units
	for order: Stock.Order in world.stock.orders():
		if order.product_id == product_id:
			total += order.boxes * world.products[product_id].box_units
	return total


## Clicks until this customer is done at the till, without letting time pass.
func serve_out(world: World, till_id: int, customer_id: int) -> void:
	for i: int in 200:
		if world.shop.till(till_id).customer_id != customer_id:
			return
		serve(world, till_id)
	is_true(false, "customer %d never got done" % customer_id)
