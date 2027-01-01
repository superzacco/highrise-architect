class_name Shop
extends RefCounted
## Customers: arriving, shopping, queueing, paying and leaving. Their bodies are in People.
##
## A customer only does something when their own tick comes up (_wake) or People says they arrived,
## found no way or moved on. Changes to the floor are noticed once a tick, from the grids' change
## notices, and only what they touch is worked out again. So a build while the game is paused changes
## nothing until it runs again. Deciding what to do next and working out lines are rationed per tick.

## State, thought, basket or place in the queue.
signal customer_changed(id: int)
signal till_changed(till_id: int)
signal sold(product_id: StringName, units: int, cents: int)

enum State { TO_SHOP, BROWSING, PICKING, TO_QUEUE, QUEUING, AT_TILL, LEAVING }
enum Thought { NONE, NOT_STOCKED, SOLD_OUT, TOO_EXPENSIVE, WAITED_TOO_LONG, CANT_REACH, HAPPY }

const NO_TILL := "No such till"
const NOBODY := "No one is waiting"
const NO_ITEM := "No such item"
const SCAN_FIRST := "Scan everything first"
const BY_CARD := "They pay by card"
const TOO_LITTLE := "That's too little"
const TOO_MUCH := "That's too much"


class Customer:
	extends RefCounted
	var id: int = -1
	var state: State = State.TO_SHOP
	var wants: Array[StringName] = []
	## Units taken and not yet paid for or put back.
	var basket: Dictionary[StringName, int] = {}
	## Cents they are ready to spend.
	var budget: int = 0
	var pays_cash: bool = false
	var thought: Thought = Thought.NONE
	var thought_product: StringName
	var joined_queue_tick: int = -1
	var grid_id: int = 0
	var level: int = 0
	var arrived_tick: int = 0

	var _todo: Array[StringName] = []
	## One entry per unit in the basket, with its price when it was taken.
	var _items: Array[StringName] = []
	var _prices: Array[int] = []
	var _spent: int = 0
	var _bought: int = 0
	var _complaints: int = 0
	var _wake: int = -1
	## Display walked to or looked at, -1 for none; and what for.
	var _target: int = -1
	var _want: StringName
	var _goals: Array = []
	var _looked: bool = false
	## Till whose line they are in or heading for, -1 for none.
	var _till: int = -1
	var _joined: bool = false
	var _place: int = -1
	## Where in the line's chain they are or are walking to, -1 while still walking to the line.
	var _chain_at: int = -1
	## Tick their patience runs out, -1 before they join a line.
	var _deadline: int = -1
	## Waiting for their turn to decide what to do next.
	var _pending: bool = false
	var _seen: Dictionary[int, bool] = {}


class Till:
	extends RefCounted
	var object_id: int = -1
	## Those waiting, the next first. Not the one being served.
	var queue := PackedInt32Array()
	## Who stands at the till, -1 for none.
	var customer_id: int = -1
	## Still to scan, one entry per unit, and already scanned.
	var items: Array[StringName] = []
	var scanned: Array[StringName] = []
	## Cents rung up so far.
	var total: int = 0
	## 0 for card, and until everything is scanned.
	var cash_given: int = 0
	var change_due: int = 0

	var _object: PlacedObject
	var _prices: Array[int] = []
	## Everyone in the line, the front first, including the one being served.
	var _line: Array[int] = []
	## Those walking to the line and not yet in it.
	var _heading: Dictionary[int, bool] = {}
	## Moved since its line was worked out.
	var _moved: bool = false
	var _spots: QueueLine
	var _goals: Array[Vector2i] = []


class DayTally:
	extends RefCounted
	var day: int = 1
	var customers: int = 0
	## Those who paid for something.
	var buyers: int = 0
	## Cents.
	var sales: int = 0
	## By product: how often each Thought lost a sale.
	var lost: Dictionary[StringName, Dictionary] = {}
	var left: int = 0
	## Ticks spent by those who left.
	var visit_ticks: int = 0


var _grids: Array[BuildGrid]
var _build: Builder
var _paths: Paths
var _people: People
var _stock: Stock
var _prices_of: Prices
var _money: Money
var _clock: Clock
var _rng: RandomNumberGenerator
var _products: Dictionary[StringName, ProductDef]

## Off, nobody comes by themselves: for tests and benchmarks.
var arrivals: bool = true

var _customers: Dictionary[int, Customer] = {}
var _tills: Dictionary[int, Till] = {}
var _displays: Dictionary[int, PlacedObject] = {}
var _display_goals: Dictionary[int, Array] = {}
## Displays holding each product, in the order they were placed.
var _holders: Dictionary[StringName, Array] = {}
var _shelf_products: Dictionary[int, StringName] = {}
## Day each product was last seen on a shelf.
var _known: Dictionary[StringName, int] = {}
## Displays near each square meter, by Vector4i(grid id, level, x, y).
var _near: Dictionary[Vector4i, Array] = {}
var _rects: Dictionary[int, Rect2] = {}
## Where each display was last seen: [floor key, footprint].
var _display_places: Dictionary[int, Array] = {}
## By floor, Vector3i(grid id, level, 0): how many doors or displays each corner is close to, and
## which edges are doors.
var _door_edges: Dictionary[Vector3i, Dictionary] = {}
var _door_corners: Dictionary[Vector3i, Dictionary] = {}
var _display_corners: Dictionary[Vector3i, Dictionary] = {}
var _exit_goals: Dictionary[int, Array] = {}
var _look_goals: Dictionary[int, Array] = {}
## Grids whose change notices we get.
var _listening: Dictionary[int, bool] = {}
## Since the last look: [grid id, level, area] of every change, displays placed or moved, and removed.
var _changes: Array[Array] = []
var _moved_displays: Dictionary[int, bool] = {}
var _removed_displays: Dictionary[int, bool] = {}
## Tills whose line has to be worked out again, oldest first.
var _lines_due: Array[int] = []
var _deciding: Array[int] = []
var _decisions_left: int = CustomerTuning.DECISIONS_PER_TICK
var _lines_left: int = CustomerTuning.LINES_PER_TICK
var _waking: Dictionary[int, Array] = {}
var _reputation: float = CustomerTuning.REPUTATION_START
var _today := DayTally.new()
var _holders_dirty: bool = true
var _was_open: bool = false
var _arrival_due: float = 0.0
var _arrival_next: float = CustomerTuning.FIRST_ARRIVAL


func _init(world_grids: Array[BuildGrid], build: Builder, paths: Paths, people: People, stock: Stock,
		prices: Prices, money: Money, clock: Clock, rng: RandomNumberGenerator,
		products: Dictionary[StringName, ProductDef]) -> void:
	_grids = world_grids
	_build = build
	_paths = paths
	_people = people
	_stock = stock
	_prices_of = prices
	_money = money
	_clock = clock
	_rng = rng
	_products = products
	build.object_placed.connect(_on_object_placed)
	build.object_moved.connect(_on_object_moved)
	build.object_removed.connect(_on_object_removed)
	stock.shelf_changed.connect(_on_shelf_changed)


## One tick, before People moves. World calls this.
func step() -> void:
	if _grids.is_empty():
		return
	if _clock.day() != _today.day:
		_today = DayTally.new()
		_today.day = _clock.day()
	_decisions_left = CustomerTuning.DECISIONS_PER_TICK
	_lines_left = CustomerTuning.LINES_PER_TICK
	_check_layout()
	_decide_waiting()
	var open: bool = is_open()
	if _was_open and not open:
		_close()
	_was_open = open
	if open and arrivals:
		_let_in()
	_wake_due()


## One tick, after People moved. World calls this.
func react() -> void:
	for id: int in _people.arrived:
		var c: Customer = _customers.get(id)
		if c != null:
			_on_arrived(c)
	for id: int in _people.got_stuck:
		var c: Customer = _customers.get(id)
		if c != null:
			_on_stuck(c)
	for id: int in _people.crossed:
		var c: Customer = _customers.get(id)
		if c != null and (c.state == State.TO_SHOP or c.state == State.TO_QUEUE):
			_pass_displays(c)


func customer(id: int) -> Customer:
	return _customers.get(id)


## Null if this isn't a till.
func till(object_id: int) -> Till:
	var found: Till = _tills.get(object_id)
	return found if found != null and _exists(found._object) else null


## Rings up one item from Till.items.
func scan(till_id: int, index: int) -> ShopCheck:
	var result: ShopCheck = check_scan(till_id, index)
	if not result.ok:
		return result
	var at: Till = _tills[till_id]
	var c: Customer = _customers[at.customer_id]
	at.scanned.append(at.items[index])
	at.items.remove_at(index)
	at._prices.remove_at(index)
	at.total += result.cents
	_renew(c)
	if at.items.is_empty():
		if c.pays_cash:
			at.cash_given = _cash_for(at.total)
			at.change_due = at.cash_given - at.total
			if at.change_due == 0:
				_complete(at, c)
				return result
		else:
			_complete(at, c)
			return result
	till_changed.emit(till_id)
	return result


func check_scan(till_id: int, index: int) -> ShopCheck:
	var at: Till = till(till_id)
	if at == null:
		return ShopCheck.refused(NO_TILL)
	if at.customer_id < 0:
		return ShopCheck.refused(NOBODY)
	if index < 0 or index >= at.items.size():
		return ShopCheck.refused(NO_ITEM)
	var result := ShopCheck.new()
	result.cents = at._prices[index]
	return result


## The customer being served has just seen something being done for them, so they wait afresh. For
## each key pressed while counting out change.
func keep_waiting(till_id: int) -> void:
	var at: Till = till(till_id)
	if at != null and at.customer_id >= 0:
		_renew(_customers[at.customer_id])


## Cash only, once everything is scanned. Only the exact change is accepted.
func give_change(till_id: int, cents: int) -> ShopCheck:
	var result: ShopCheck = check_give_change(till_id, cents)
	if result.ok:
		var at: Till = _tills[till_id]
		_complete(at, _customers[at.customer_id])
	return result


func check_give_change(till_id: int, cents: int) -> ShopCheck:
	var at: Till = till(till_id)
	if at == null:
		return ShopCheck.refused(NO_TILL)
	if at.customer_id < 0:
		return ShopCheck.refused(NOBODY)
	if not _customers[at.customer_id].pays_cash:
		return ShopCheck.refused(BY_CARD)
	if not at.items.is_empty():
		return ShopCheck.refused(SCAN_FIRST)
	if cents != at.change_due:
		return ShopCheck.refused(TOO_LITTLE if cents < at.change_due else TOO_MUCH)
	var result := ShopCheck.new()
	result.cents = cents
	return result


## 0 to 5 stars.
func reputation() -> float:
	return _reputation


func is_open() -> bool:
	var hour: int = _clock.hour()
	return hour >= CustomerTuning.OPEN_HOUR and hour < CustomerTuning.CLOSE_HOUR


func today() -> DayTally:
	return _today


## Someone appears at the edge of the sidewalk, open or not. Returns their id, or -1 if there is
## nowhere to appear. Arrivals use this; tests can say what they want.
func add_customer(wanting: Array[StringName] = []) -> int:
	var grid: BuildGrid = _home_grid()
	if grid == null:
		return -1
	_check_layout()
	var entries: Array = _exit_goals.get(grid.id, [])
	if entries.is_empty():
		return -1
	var corner: Vector2i = entries[_rng.randi_range(0, entries.size() - 1)]
	var speed: float = CustomerTuning.WALK_SPEED + _rng.randf_range(
			-CustomerTuning.WALK_SPEED_SPREAD, CustomerTuning.WALK_SPEED_SPREAD)
	var c := Customer.new()
	c.grid_id = grid.id
	c.wants = _pick_wants() if wanting.is_empty() else wanting.duplicate()
	c._todo = c.wants.duplicate()
	var worth: int = 0
	for product_id: StringName in c.wants:
		worth += _products[product_id].price
	c.budget = roundi(worth * _rng.randf_range(CustomerTuning.BUDGET_MIN_FACTOR,
			CustomerTuning.BUDGET_MAX_FACTOR)) + CustomerTuning.BUDGET_EXTRA
	c.pays_cash = _rng.randf() < CustomerTuning.CASH_CHANCE
	c.arrived_tick = _clock.ticks
	c.id = _people.add(People.Kind.CUSTOMER, grid.id, 0, corner, speed)
	_customers[c.id] = c
	_today.customers += 1
	_decide(c)
	return c.id


# Arriving

func _let_in() -> void:
	var weights: Array[float] = CustomerTuning.HOUR_WEIGHTS
	var total: float = 0.0
	for weight: float in weights:
		total += weight
	var hour: int = clampi(_clock.hour() - CustomerTuning.OPEN_HOUR, 0, weights.size() - 1)
	var per_day: float = maxf(CustomerTuning.CUSTOMERS_PER_STAR * _reputation, CustomerTuning.CUSTOMERS_MIN)
	_arrival_due += per_day * weights[hour] / total * Clock.MINUTES_PER_TICK / 60.0
	while _arrival_due >= _arrival_next:
		_arrival_due -= _arrival_next
		_arrival_next = _rng.randf_range(CustomerTuning.ARRIVAL_SPREAD_MIN,
				CustomerTuning.ARRIVAL_SPREAD_MAX)
		add_customer()


func _pick_wants() -> Array[StringName]:
	_update_holders()
	var day: int = _clock.day()
	var pool: Dictionary[StringName, bool] = {}
	for product_id: StringName in _known:
		if day - _known[product_id] < CustomerTuning.KNOWN_DAYS:
			pool[product_id] = true
	for product_id: StringName in _holders:
		for display_id: int in _holders[product_id]:
			var shelf: Stock.Shelf = _stock.shelf(display_id)
			if shelf != null and shelf.units > 0:
				pool[product_id] = true
				break
	# Nothing on any shelf yet: what you have in boxes, else what your furniture could hold.
	if pool.is_empty():
		for box: Stock.Box in _stock.boxes():
			pool[box.product_id] = true
	if pool.is_empty():
		var furniture: Dictionary[StringName, bool] = {}
		for display: PlacedObject in _displays.values():
			furniture[display.def_id] = true
		for product_id: StringName in _products:
			if furniture.is_empty() or furniture.has(_products[product_id].display):
				pool[product_id] = true
	var from: Array[StringName] = pool.keys()
	from.sort_custom(_by_name)

	var wanted: int = 1
	var roll: float = _rng.randf()
	for chance: float in CustomerTuning.WANT_COUNT_CHANCES:
		if roll < chance:
			break
		roll -= chance
		wanted += 1
	wanted = mini(wanted, CustomerTuning.WANT_COUNT_CHANCES.size())
	var result: Array[StringName] = []
	while result.size() < wanted and not from.is_empty():
		var i: int = _rng.randi_range(0, from.size() - 1)
		result.append(from[i])
		from.remove_at(i)
	if _rng.randf() < CustomerTuning.UNKNOWN_WANT_CHANCE:
		var others: Array[StringName] = []
		for product_id: StringName in _products:
			if not pool.has(product_id):
				others.append(product_id)
		if not others.is_empty():
			others.sort_custom(_by_name)
			result.append(others[_rng.randi_range(0, others.size() - 1)])
	return result


static func _by_name(a: StringName, b: StringName) -> bool:
	return String(a) < String(b)


# Shopping

## Calls _next(), now if this tick still has room for it, else in a later tick.
func _decide(c: Customer) -> void:
	if _decisions_left > 0:
		_decisions_left -= 1
		c._pending = false
		_next(c)
		return
	c._wake = -1
	if not c._pending:
		c._pending = true
		_deciding.append(c.id)


func _decide_waiting() -> void:
	var taken: int = 0
	while taken < _deciding.size() and _decisions_left > 0:
		var c: Customer = _customers.get(_deciding[taken])
		taken += 1
		if c != null and c._pending:
			c._pending = false
			_decisions_left -= 1
			_next(c)
	if taken > 0:
		_deciding = _deciding.slice(taken)


## Decides what to do next: the nearest display with something wanted, else a look for what is
## missing, else the till or home.
func _next(c: Customer) -> void:
	_update_holders()
	while not c._todo.is_empty():
		# Built over, they look from where they can step to, never from beyond a wall.
		var from: Vector2i = _people.free_corner(c.id)
		var best: int = -1
		var best_want: StringName
		var best_distance: float = INF
		for want: StringName in c._todo:
			for display_id: int in _holders.get(want, []):
				var shelf: Stock.Shelf = _stock.shelf(display_id)
				if shelf == null or shelf.units == 0:
					continue
				var distance: float = _distance(c, display_id)
				if distance < best_distance and _reachable(c, from, _display_goals.get(display_id, [])):
					best = display_id
					best_want = want
					best_distance = distance
		if best >= 0:
			_go(c, best, best_want, State.TO_SHOP)
			return

		var missing: StringName = c._todo[0]
		var holders: Array = _holders.get(missing, [])
		var stocked: bool = false
		for display_id: int in holders:
			var shelf: Stock.Shelf = _stock.shelf(display_id)
			if shelf == null:
				continue
			stocked = stocked or shelf.units > 0
		if stocked:
			_lose(c, missing, Thought.CANT_REACH)
			continue
		if not holders.is_empty():
			# Look at where it should be.
			for display_id: int in holders:
				var distance: float = _distance(c, display_id)
				if distance < best_distance and _reachable(c, from, _display_goals.get(display_id, [])):
					best = display_id
					best_distance = distance
			if best < 0:
				_lose(c, missing, Thought.CANT_REACH)
				continue
			_go(c, best, missing, State.TO_SHOP)
			return
		# Not sold here: have a look round once before saying so.
		if not c._looked:
			c._looked = true
			var choices: Array[int] = []
			for display_id: int in _displays:
				if _reachable(c, from, _display_goals.get(display_id, [])):
					choices.append(display_id)
			if not choices.is_empty():
				_go(c, choices[_rng.randi_range(0, choices.size() - 1)], missing, State.TO_SHOP)
				return
			var look: Array = _look_goals.get(c.grid_id, [])
			if _reachable(c, from, look):
				_go(c, -1, missing, State.TO_SHOP)
				return
		_lose(c, missing, Thought.NOT_STOCKED)
	_checkout(c)


func _go(c: Customer, display_id: int, want: StringName, state: State) -> void:
	c._target = display_id
	c._want = want
	c._goals = _display_goals[display_id] if display_id >= 0 else _look_goals.get(c.grid_id, [])
	c.state = state
	c._wake = -1
	var goals: Array[Vector2i] = []
	goals = c._goals
	_people.walk_to(c.id, goals)
	customer_changed.emit(c.id)


## At the display (or the spot) they walked to.
func _stop_to_look(c: Customer) -> void:
	var shelf: Stock.Shelf = _stock.shelf(c._target) if c._target >= 0 else null
	var there: bool = shelf != null and shelf.product_id == c._want and shelf.units > 0
	c.state = State.PICKING if there else State.BROWSING
	var seconds: float = CustomerTuning.PICK_SECONDS if there else CustomerTuning.LOOK_SECONDS
	_schedule(c, _clock.ticks + ceili(seconds * Clock.TICKS_PER_SECOND))
	if c._target >= 0:
		c._seen[c._target] = true
	customer_changed.emit(c.id)


func _done_looking(c: Customer) -> void:
	_update_holders()
	var want: StringName = c._want
	var shelf: Stock.Shelf = _stock.shelf(c._target) if c._target >= 0 else null
	if shelf != null and shelf.product_id == want and shelf.units > 0:
		c._todo.erase(want)
		_take_wanted(c, c._target, want)
		_decide(c)
		return
	var holders: Array = _holders.get(want, [])
	if holders.is_empty():
		c._todo.erase(want)
		_lose(c, want, Thought.NOT_STOCKED)
	else:
		var elsewhere: bool = false
		for display_id: int in holders:
			var other: Stock.Shelf = _stock.shelf(display_id)
			elsewhere = elsewhere or (other != null and other.units > 0
					and _reachable(c, _people.free_corner(c.id), _display_goals.get(display_id, [])))
		if not elsewhere:
			c._todo.erase(want)
			_lose(c, want, Thought.SOLD_OUT)
	_decide(c)


func _take_wanted(c: Customer, display_id: int, product_id: StringName) -> void:
	var product: ProductDef = _products[product_id]
	var units: int = 1
	var roll: float = _rng.randf()
	for chance: float in CustomerTuning.UNIT_CHANCES:
		if roll < chance:
			break
		roll -= chance
		units += 1
	units = mini(units, CustomerTuning.UNIT_CHANCES.size())
	if product.price > CustomerTuning.SINGLE_UNIT_PRICE:
		units = 1
	var price: int = _prices_of.price_of(product_id)
	if _rng.randf() < _skip_chance(product_id, price) or c._spent + price > c.budget:
		_lose(c, product_id, Thought.TOO_EXPENSIVE)
		return
	@warning_ignore("integer_division")
	units = mini(units, (c.budget - c._spent) / price)
	var machine: bool = CustomerTuning.MACHINES.has(_displays[display_id].def_id)
	if not machine and _best_till(c) == null:
		_lose(c, product_id, Thought.CANT_REACH)
		return
	_take(c, display_id, product_id, units, price, machine)


## Moves goods off the shelf: paid at once at a machine, else into the basket.
func _take(c: Customer, display_id: int, product_id: StringName, units: int, price: int, machine: bool) -> void:
	var got: int = _stock.take_from_shelf(display_id, units)
	if got == 0:
		return
	c._spent += got * price
	if machine:
		_money.earn(got * price, &"sales")
		_count_sale(c, got * price)
		sold.emit(product_id, got, got * price)
	else:
		c.basket[product_id] = c.basket.get(product_id, 0) + got
		for i: int in got:
			c._items.append(product_id)
			c._prices.append(price)
	customer_changed.emit(c.id)


func _skip_chance(product_id: StringName, price: int) -> float:
	var suggested: int = _products[product_id].price
	if suggested <= 0:
		return 0.0
	return clampf((float(price) / suggested - 1.0) * CustomerTuning.EXPENSIVE_SKIP, 0.0, 1.0)


## Impulse buys from displays they walk past.
func _pass_displays(c: Customer) -> void:
	var row: int = _people.row_of(c.id)
	var spot: Vector2 = _people.spots[row]
	var near: Array = _near.get(Vector4i(c.grid_id, c.level, floori(spot.x), floori(spot.y)), [])
	var reach: float = CustomerTuning.IMPULSE_REACH * CustomerTuning.IMPULSE_REACH
	for display_id: int in near:
		if c._seen.has(display_id) or display_id == c._target:
			continue
		var rect: Rect2 = _rects[display_id]
		var closest: Vector2 = spot.clamp(rect.position, rect.end)
		if spot.distance_squared_to(closest) > reach or _wall_between(c, spot, closest.move_toward(
				rect.get_center(), 0.01)):
			continue
		c._seen[display_id] = true
		var shelf: Stock.Shelf = _stock.shelf(display_id)
		if shelf == null or shelf.units == 0 or _rng.randf() >= CustomerTuning.IMPULSE_CHANCE:
			continue
		var price: int = _prices_of.price_of(shelf.product_id)
		if _rng.randf() < _skip_chance(shelf.product_id, price) or c._spent + price > c.budget:
			continue
		var machine: bool = CustomerTuning.MACHINES.has(_displays[display_id].def_id)
		if machine or _best_till(c) != null:
			_take(c, display_id, shelf.product_id, 1, price, machine)


## Whether anything that can't be reached over lies between: a wall of any kind or a window.
func _wall_between(c: Customer, from: Vector2, to: Vector2) -> bool:
	var grid: BuildGrid = _grid(c.grid_id)
	var steps: int = maxi(ceili(from.distance_to(to) / (BuildGrid.CELL / 2.0)), 1)
	var cell: Vector2i = BuildGrid.cell_at(from)
	for i: int in range(1, steps + 1):
		var next: Vector2i = BuildGrid.cell_at(from.lerp(to, float(i) / steps))
		if next == cell:
			continue
		var between := Vector2i(next.x, cell.y)
		for pair: Array in [[cell, between], [between, next]]:
			if pair[0] == pair[1]:
				continue
			var kind: BuildGrid.EdgeKind = grid.get_edge(c.level, Edges.between(pair[0], pair[1]))
			if kind == BuildGrid.EdgeKind.WALL or kind == BuildGrid.EdgeKind.WINDOW:
				return true
		cell = next
	return false


func _lose(c: Customer, product_id: StringName, why: Thought) -> void:
	c._todo.erase(product_id)
	c.thought = why
	c.thought_product = product_id
	c._complaints += 1
	_change_reputation(CustomerTuning.REPUTATION_UNREACHABLE if why == Thought.CANT_REACH
			else CustomerTuning.REPUTATION_MISSING)
	_tally_lost(product_id, why)
	customer_changed.emit(c.id)


func _tally_lost(product_id: StringName, why: Thought) -> void:
	if not _today.lost.has(product_id):
		_today.lost[product_id] = {}
	_today.lost[product_id][why] = _today.lost[product_id].get(why, 0) + 1


# The line

func _checkout(c: Customer) -> void:
	c._target = -1
	c._pending = false
	if c._items.is_empty():
		_leave(c)
		return
	var best: Till = _best_till(c)
	if best == null:
		_give_up(c, Thought.CANT_REACH)
		return
	c._till = best.object_id
	best._heading[c.id] = true
	c.state = State.TO_QUEUE
	c._wake = -1
	c._chain_at = -1
	_people.walk_to(c.id, best._goals)
	customer_changed.emit(c.id)


## The reachable till with the shortest line, or null.
func _best_till(c: Customer) -> Till:
	var from: Vector2i = _people.free_corner(c.id)
	var best: Till = null
	var shortest: int = 0x7fffffff
	for at: Till in _tills.values():
		if at._object.grid_id != c.grid_id or at._object.level != c.level or at._goals.is_empty():
			continue
		var length: int = at._line.size() + at._heading.size()
		if length < shortest and _exists(at._object) and _reachable(c, from, at._goals):
			best = at
			shortest = length
	return best


## Reached a corner of the line: joins its end, unless already in it.
func _reach_line(c: Customer) -> void:
	var at: Till = _tills[c._till]
	c._chain_at = at._spots.chain.find(_people.corner_of(c.id))
	if not c._joined:
		at._heading.erase(c.id)
		c._joined = true
		c._place = -1
		at._line.append(c.id)
		if c.joined_queue_tick < 0:
			c.joined_queue_tick = _clock.ticks
	c.state = State.QUEUING
	if c._deadline < 0:
		c._deadline = c.joined_queue_tick + _patience()
	_schedule(c, maxi(c._deadline, _clock.ticks + 1))
	_settle(at)
	customer_changed.emit(c.id)


## Sends everyone in the line to their places, and calls up the front one once they stand there.
func _settle(at: Till) -> void:
	var spots: QueueLine = at._spots
	if spots == null:
		return
	var last: int = spots.places.size() - 1
	for i: int in at._line.size():
		var c: Customer = _customers[at._line[i]]
		var place: int = mini(i, last)
		if c._chain_at < 0:
			continue
		if c._place == place and c._chain_at == spots.places[place]:
			continue
		c._place = place
		var target: int = spots.places[place]
		if target != c._chain_at:
			_people.follow(c.id, spots.points(c._chain_at, target))
			c._chain_at = target
			customer_changed.emit(c.id)
		else:
			_face(at, c, place)
	_call_up(at)
	_show_queue(at)


## Once standing in their place: the front one looks at the till, the others at the place ahead.
func _face(at: Till, c: Customer, place: int) -> void:
	var point: Vector2
	if place == 0:
		var footprint: Rect2 = BuildGrid.rect_of(at._object.footprint())
		point = _people.spots[_people.row_of(c.id)].clamp(footprint.position, footprint.end)
	else:
		point = BuildGrid.corner(at._spots.chain[at._spots.places[place - 1]])
	_people.face(c.id, point)


func _call_up(at: Till) -> void:
	if at.customer_id >= 0 or at._line.is_empty():
		return
	var c: Customer = _customers[at._line[0]]
	if c._chain_at != at._spots.places[0] or _people.is_walking(c.id):
		return
	at.customer_id = c.id
	at.items = c._items.duplicate()
	at._prices = c._prices.duplicate()
	at.scanned = []
	at.total = 0
	at.cash_given = 0
	at.change_due = 0
	c.state = State.AT_TILL
	# Being called doesn't give them more time.
	_schedule(c, maxi(c._deadline, _clock.ticks + 1))
	customer_changed.emit(c.id)


func _show_queue(at: Till) -> void:
	var waiting := PackedInt32Array()
	for id: int in at._line:
		if id != at.customer_id:
			waiting.append(id)
	at.queue = waiting
	till_changed.emit(at.object_id)


## Takes them out of their line, or off their way to it.
func _leave_line(c: Customer) -> void:
	if c._till < 0:
		return
	var at: Till = _tills.get(c._till)
	c._till = -1
	var joined: bool = c._joined
	c._joined = false
	c._place = -1
	c._chain_at = -1
	if at == null:
		return
	if not joined:
		at._heading.erase(c.id)
		return
	at._line.erase(c.id)
	if at.customer_id == c.id:
		_clear_counter(at)
	_settle(at)


func _clear_counter(at: Till) -> void:
	at.customer_id = -1
	at.items = []
	at._prices = []
	at.scanned = []
	at.total = 0
	at.cash_given = 0
	at.change_due = 0


## Their patience starts over.
func _renew(c: Customer) -> void:
	var deadline: int = _clock.ticks + _patience()
	c._deadline = deadline
	if c._wake != deadline:
		_schedule(c, deadline)


## Ticks someone waits in line.
func _patience() -> int:
	return ceili(CustomerTuning.PATIENCE_MINUTES / Clock.MINUTES_PER_TICK)


func _complete(at: Till, c: Customer) -> void:
	var total: int = at.total
	var units: Dictionary[StringName, int] = c.basket.duplicate()
	var cents: Dictionary[StringName, int] = {}
	for i: int in c._items.size():
		cents[c._items[i]] = cents.get(c._items[i], 0) + c._prices[i]
	c.basket.clear()
	c._items.clear()
	c._prices.clear()
	_money.earn(total, &"sales")
	_count_sale(c, total)
	for product_id: StringName in units:
		sold.emit(product_id, units[product_id], cents[product_id])
	_leave(c)


func _count_sale(c: Customer, cents: int) -> void:
	if c._bought == 0:
		_today.buyers += 1
	c._bought += cents
	_today.sales += cents


## Puts the basket back, by the till if there is one, and goes.
func _give_up(c: Customer, why: Thought) -> void:
	var at: Till = _tills.get(c._till) if c._till >= 0 else null
	if at == null:
		for other: Till in _tills.values():
			if other._object.grid_id == c.grid_id and other._object.level == c.level and _exists(other._object):
				at = other
				break
	var point: Vector2 = _people.spots[_people.row_of(c.id)]
	if at != null and _exists(at._object):
		point = BuildGrid.rect_of(at._object.footprint()).get_center()
	for product_id: StringName in c.basket:
		_stock.put_back(product_id, c.basket[product_id], c.grid_id, c.level, point)
		_tally_lost(product_id, why)
		c.thought_product = product_id
	c.basket.clear()
	c._items.clear()
	c._prices.clear()
	c.thought = why
	c._complaints += 1
	_change_reputation(CustomerTuning.REPUTATION_GAVE_UP if why == Thought.WAITED_TOO_LONG
			else CustomerTuning.REPUTATION_UNREACHABLE)
	_leave(c)


# Leaving

func _leave(c: Customer) -> void:
	_leave_line(c)
	c._pending = false
	c.state = State.LEAVING
	c._target = -1
	c._wake = -1
	if c._bought > 0:
		if c._complaints == 0:
			c.thought = Thought.HAPPY
			c.thought_product = &""
			_change_reputation(CustomerTuning.REPUTATION_HAPPY)
		else:
			_change_reputation(CustomerTuning.REPUTATION_BOUGHT)
	var goals: Array[Vector2i] = []
	c._goals = _exit_goals.get(c.grid_id, [])
	if not c._goals.is_empty():
		goals = c._goals
	_people.walk_to(c.id, goals)
	customer_changed.emit(c.id)


func _gone(c: Customer) -> void:
	_today.left += 1
	_today.visit_ticks += _clock.ticks - c.arrived_tick
	_customers.erase(c.id)
	_people.remove(c.id)


func _change_reputation(by: float) -> void:
	_reputation = clampf(_reputation + by, 0.0, 5.0)


## Closing time: those still shopping pay for what they have.
func _close() -> void:
	for c: Customer in _customers.values():
		if c.state == State.TO_SHOP or c.state == State.BROWSING or c.state == State.PICKING:
			c._todo.clear()
			_decide(c)


# Events

func _schedule(c: Customer, tick: int) -> void:
	c._wake = tick
	if not _waking.has(tick):
		_waking[tick] = []
	_waking[tick].append(c.id)


func _wake_due() -> void:
	var now: int = _clock.ticks
	if not _waking.has(now):
		return
	var due: Array = _waking[now]
	_waking.erase(now)
	for id: int in due:
		var c: Customer = _customers.get(id)
		if c == null or c._wake != now:
			continue
		c._wake = -1
		match c.state:
			State.PICKING, State.BROWSING:
				_done_looking(c)
			State.TO_QUEUE, State.QUEUING, State.AT_TILL:
				_give_up(c, Thought.WAITED_TOO_LONG)


func _on_arrived(c: Customer) -> void:
	# Waiting to decide: where the old walk ends means nothing any more.
	if c._pending:
		return
	match c.state:
		State.TO_SHOP:
			_stop_to_look(c)
		State.TO_QUEUE:
			_reach_line(c)
		State.QUEUING:
			var at: Till = _tills.get(c._till)
			if at != null:
				if c._place >= 0:
					_face(at, c, c._place)
				_call_up(at)
				if at.customer_id == c.id:
					_show_queue(at)
		State.LEAVING:
			_gone(c)


func _on_stuck(c: Customer) -> void:
	if c._pending:
		return
	match c.state:
		State.TO_SHOP:
			c._todo.erase(c._want)
			_lose(c, c._want, Thought.CANT_REACH)
			_decide(c)
		State.TO_QUEUE, State.QUEUING, State.AT_TILL:
			# The line can't be reached any more: try another till.
			_leave_line(c)
			_decide(c)


# The layout

func _on_object_placed(grid_id: int, object: PlacedObject) -> void:
	if object.def_id == CustomerTuning.TILL_ID:
		var at := Till.new()
		at.object_id = object.id
		at._object = object
		_tills[object.id] = at
		_lines_due.append(object.id)
	for product: ProductDef in _products.values():
		if product.display == object.def_id:
			_displays[object.id] = object
			_holders_dirty = true
			_place_display(grid_id, object)
			break


func _on_object_moved(grid_id: int, object: PlacedObject) -> void:
	var at: Till = _tills.get(object.id)
	if at != null:
		at._moved = true
		if not _lines_due.has(object.id):
			_lines_due.append(object.id)
	if _displays.has(object.id):
		_lift_display(object.id)
		_place_display(grid_id, object)
		_moved_displays[object.id] = true


func _on_object_removed(_grid_id: int, object: PlacedObject) -> void:
	if _tills.has(object.id) and not _lines_due.has(object.id):
		_lines_due.append(object.id)
	if _displays.has(object.id):
		_lift_display(object.id)
		_displays.erase(object.id)
		_display_goals.erase(object.id)
		_shelf_products.erase(object.id)
		_moved_displays.erase(object.id)
		_removed_displays[object.id] = true
		_holders_dirty = true


## Notes where a display stands, for passers-by and for lines to keep off.
func _place_display(grid_id: int, object: PlacedObject) -> void:
	var key := Vector3i(grid_id, object.level, 0)
	var footprint: Rect2i = object.footprint()
	_display_places[object.id] = [key, footprint]
	_rects[object.id] = BuildGrid.rect_of(footprint)
	_mark_near(object.id, key, true)
	if not _display_corners.has(key):
		_display_corners[key] = {}
	var margin: int = roundi(CustomerTuning.QUEUE_DISPLAY_CLEARANCE / BuildGrid.CELL)
	_count_corners(_display_corners[key], footprint.position - Vector2i(margin, margin),
			footprint.end + Vector2i(margin, margin), 1)
	_moved_displays[object.id] = true


func _lift_display(display_id: int) -> void:
	var place: Array = _display_places[display_id]
	var key: Vector3i = place[0]
	var footprint: Rect2i = place[1]
	_mark_near(display_id, key, false)
	var margin: int = roundi(CustomerTuning.QUEUE_DISPLAY_CLEARANCE / BuildGrid.CELL)
	_count_corners(_display_corners[key], footprint.position - Vector2i(margin, margin),
			footprint.end + Vector2i(margin, margin), -1)
	_display_places.erase(display_id)
	_rects.erase(display_id)


func _mark_near(display_id: int, floor_key: Vector3i, there: bool) -> void:
	var reach: Rect2 = _rects[display_id].grow(CustomerTuning.IMPULSE_REACH)
	for y: int in range(floori(reach.position.y), ceili(reach.end.y)):
		for x: int in range(floori(reach.position.x), ceili(reach.end.x)):
			var key := Vector4i(floor_key.x, floor_key.y, x, y)
			if there:
				if not _near.has(key):
					_near[key] = []
				_near[key].append(display_id)
			elif _near.has(key):
				_near[key].erase(display_id)


## Adds to how many things each corner from first to last, both included, is close to.
static func _count_corners(counts: Dictionary, first: Vector2i, last: Vector2i, by: int) -> void:
	for y: int in range(first.y, last.y + 1):
		for x: int in range(first.x, last.x + 1):
			var corner := Vector2i(x, y)
			var count: int = counts.get(corner, 0) + by
			if count > 0:
				counts[corner] = count
			else:
				counts.erase(corner)


func _on_shelf_changed(object_id: int) -> void:
	var shelf: Stock.Shelf = _stock.shelf(object_id)
	var product_id: StringName = &"" if shelf == null else shelf.product_id
	if shelf != null and product_id != &"" and shelf.units > 0:
		_known[product_id] = _clock.day()
	if _shelf_products.get(object_id, &"") != product_id:
		_shelf_products[object_id] = product_id
		_holders_dirty = true


func _update_holders() -> void:
	if not _holders_dirty:
		return
	_holders_dirty = false
	_holders.clear()
	for display_id: int in _displays:
		var shelf: Stock.Shelf = _stock.shelf(display_id)
		if shelf == null or shelf.product_id == &"":
			continue
		if not _holders.has(shelf.product_id):
			_holders[shelf.product_id] = []
		_holders[shelf.product_id].append(display_id)


func _on_grid_changed(level: int, area: Rect2i, grid_id: int) -> void:
	_changes.append([grid_id, level, area])


## Once a tick: works out again what the changes since the last look touched, and some of the lines
## that are due.
func _check_layout() -> void:
	for grid: BuildGrid in _grids:
		if not _listening.has(grid.id):
			_listening[grid.id] = true
			grid.changed.connect(_on_grid_changed.bind(grid.id))
			_changes.append([grid.id, 0, Rect2i(Vector2i.ZERO, grid.size)])
	var changes: Array[Array] = _changes
	_changes = []
	var changed_goals: Dictionary[int, bool] = {}
	var exits_changed: bool = false
	var looked: Dictionary[int, bool] = {}
	var home: BuildGrid = _home_grid()
	for change: Array in changes:
		var grid: BuildGrid = _grid(change[0])
		if grid == null:
			continue
		var level: int = change[1]
		var area: Rect2i = change[2]
		_update_doors(grid, level, area)
		var near: Rect2i = area.grow(3)
		for display_id: int in _displays:
			var display: PlacedObject = _displays[display_id]
			if display.grid_id == grid.id and display.level == level and near.intersects(display.footprint()):
				changed_goals[display_id] = true
		_queue_lines(grid.id, level, area)
		if level == 0 and not looked.has(grid.id):
			looked[grid.id] = true
			var exits: Array[Vector2i] = _entry_corners(grid) if grid == home else ([] as Array[Vector2i])
			if _exit_goals.get(grid.id) != exits:
				_exit_goals[grid.id] = exits
				exits_changed = true
			var look: Array[Vector2i] = _middle_corners(grid)
			if _look_goals.get(grid.id) != look:
				_look_goals[grid.id] = look
				exits_changed = true

	changed_goals.merge(_moved_displays)
	for display_id: int in changed_goals.keys():
		var display: PlacedObject = _displays.get(display_id)
		if display == null:
			changed_goals.erase(display_id)
			continue
		var cells: Array[Vector2i] = _paths.stand_cells(display.grid_id, display)
		# The same array while nothing about it changed, so that routes to it are shared and kept.
		if _display_goals.get(display_id) == cells:
			changed_goals.erase(display_id)
		else:
			_display_goals[display_id] = cells
	if not _moved_displays.is_empty() or not _removed_displays.is_empty():
		_holders_dirty = true
	if exits_changed or not changed_goals.is_empty() or not _removed_displays.is_empty():
		_update_holders()
		for c: Customer in _customers.values():
			_recheck(c, changed_goals)
	_moved_displays.clear()
	_removed_displays.clear()
	_build_due_lines()


## Makes due the lines that the change could have touched.
func _queue_lines(grid_id: int, level: int, area: Rect2i) -> void:
	var near: Rect2i = area.grow(maxi(CustomerTuning.QUEUE_DOOR_CLEARANCE + 2, CustomerTuning.QUEUE_SERVER_DEPTH + 1))
	for at: Till in _tills.values():
		var object: PlacedObject = at._object
		if object.grid_id != grid_id or object.level != level or _lines_due.has(at.object_id):
			continue
		var bounds: Rect2i = object.footprint() if at._spots == null else at._spots.bounds
		if near.intersects(bounds.grow(1)):
			_lines_due.append(at.object_id)


## Lines that can't be stood in any more are done at once; of the others, a few each tick.
func _build_due_lines() -> void:
	if _lines_due.is_empty():
		return
	var later: Array[int] = []
	for till_id: int in _lines_due:
		var at: Till = _tills.get(till_id)
		if at == null:
			continue
		if not _exists(at._object):
			_drop_till(at)
		elif at._spots == null or at._moved or not _line_stands(at):
			_rebuild_line(at)
		elif _lines_left > 0:
			_lines_left -= 1
			_rebuild_line(at)
		else:
			later.append(till_id)
	_lines_due = later


func _line_stands(at: Till) -> bool:
	for corner: Vector2i in at._spots.chain:
		if not _paths.is_walkable(at._object.grid_id, at._object.level, corner):
			return false
	return true


func _drop_till(at: Till) -> void:
	_tills.erase(at.object_id)
	var waiting: Array = at._line.duplicate()
	waiting.append_array(at._heading.keys())
	for id: int in waiting:
		var c: Customer = _customers[id]
		# _leave_line() no longer finds the till, so this only forgets it on their side.
		_leave_line(c)
		_decide(c)
	at._line.clear()
	at._heading.clear()
	_clear_counter(at)


func _rebuild_line(at: Till) -> void:
	var object: PlacedObject = at._object
	at._moved = false
	var line: QueueLine = null
	var cells: Array[Vector2i] = _paths.stand_cells(object.grid_id, object)
	if not cells.is_empty():
		var forward: Vector2i = _forward(object)
		line = QueueLine.build(_room_for(at), _head(object, cells, forward), forward)
	if line != null and line.same_as(at._spots):
		at._spots.bounds = line.bounds
		return
	if line == null and at._spots == null:
		return
	at._spots = line
	at._goals = line.goals if line != null else ([] as Array[Vector2i])

	# Same order, new places: everyone walks back to the line and finds theirs.
	var waiting: Array = at._line.duplicate()
	waiting.append_array(at._heading.keys())
	if at.customer_id >= 0:
		_clear_counter(at)
	for id: int in waiting:
		var c: Customer = _customers[id]
		c._chain_at = -1
		c._place = -1
		if line == null:
			_leave_line(c)
			_decide(c)
			continue
		c.state = State.TO_QUEUE
		c._wake = -1
		_people.walk_to(c.id, at._goals)
		customer_changed.emit(c.id)
	_show_queue(at)


## What the line of this till has to keep off.
func _room_for(at: Till) -> QueueLine.Room:
	var object: PlacedObject = at._object
	var key := Vector3i(object.grid_id, object.level, 0)
	var room := QueueLine.Room.new()
	room.paths = _paths
	room.grid = _grid(object.grid_id)
	room.level = object.level
	if not _door_corners.has(key):
		_scan_doors(room.grid, object.level)
	room.doors = _door_corners[key]
	room.displays = _display_corners.get(key, {})
	for other: Till in _tills.values():
		if (other._object.grid_id != object.grid_id or other._object.level != object.level
				or not _exists(other._object)):
			continue
		room.servers.append(_server_side(other._object))
		# Only the front of other lines is held for them: two long lines share their far ends rather than
		# one of them being pushed outside or behind a till.
		if other != at and other._spots != null:
			for index: int in other._spots.places.slice(0, CustomerTuning.QUEUE_HELD_PLACES):
				room.taken[other._spots.chain[index]] = true
	return room


## The corners behind a till and off its ends, up to the line of its front.
func _server_side(object: PlacedObject) -> Rect2i:
	var forward: Vector2i = _forward(object)
	var first: Vector2i = object.footprint().position
	var last: Vector2i = object.footprint().end
	var side := Vector2i(absi(forward.y), absi(forward.x)) * CustomerTuning.QUEUE_SERVER_SIDE
	first -= side
	last += side
	var back: Vector2i = forward * CustomerTuning.QUEUE_SERVER_DEPTH
	first -= back.max(Vector2i.ZERO)
	last -= back.min(Vector2i.ZERO)
	return Rect2i(first, last - first + Vector2i.ONE)


## The way the front of a till faces.
func _forward(object: PlacedObject) -> Vector2i:
	return [Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 0)][object.rotation]


## The front corner nearest the middle of the till's front, or any side if the front has none.
func _head(object: PlacedObject, cells: Array[Vector2i], forward: Vector2i) -> Vector2i:
	var rect: Rect2i = object.footprint()
	var middle: Vector2 = Vector2(rect.position) + Vector2(rect.size) / 2.0
	var target: Vector2 = middle + Vector2(forward) * (Vector2(rect.size) / 2.0 + Vector2.ONE)
	var best: Vector2i = cells[0]
	for cell: Vector2i in cells:
		if Vector2(cell).distance_squared_to(target) < Vector2(best).distance_squared_to(target):
			best = cell
	return best


## The first look at a floor: every edge of the owned land. Change notices keep it up to date.
func _scan_doors(grid: BuildGrid, level: int) -> void:
	var key := Vector3i(grid.id, level, 0)
	_door_edges[key] = {}
	_door_corners[key] = {}
	for lot: Rect2i in grid.owned:
		_update_doors(grid, level, lot)


func _update_doors(grid: BuildGrid, level: int, area: Rect2i) -> void:
	var key := Vector3i(grid.id, level, 0)
	if not _door_edges.has(key):
		return
	var edges: Dictionary = _door_edges[key]
	var around := Vector2i(CustomerTuning.QUEUE_DOOR_CLEARANCE, CustomerTuning.QUEUE_DOOR_CLEARANCE)
	var wider: Rect2i = area.grow(1)
	for y: int in range(wider.position.y, wider.end.y):
		for x: int in range(wider.position.x, wider.end.x):
			for side: int in 2:
				var edge := Vector3i(x, y, side)
				var door: bool = grid.get_edge(level, edge) == BuildGrid.EdgeKind.DOOR
				if door == edges.has(edge):
					continue
				if door:
					edges[edge] = true
				else:
					edges.erase(edge)
				_count_corners(_door_corners[key], Vector2i(x, y) - around, Vector2i(x, y) + around, 1 if door else -1)


## After a change to where displays or the ways out are. A moved display is walked to again even by
## someone who was already picking from it.
func _recheck(c: Customer, changed_goals: Dictionary[int, bool]) -> void:
	if c._pending:
		return
	match c.state:
		State.TO_SHOP, State.PICKING, State.BROWSING:
			if c._target >= 0 and _removed_displays.has(c._target):
				_decide(c)
			elif c._target >= 0 and _moved_displays.has(c._target):
				_go(c, c._target, c._want, State.TO_SHOP)
			elif c.state == State.TO_SHOP:
				var goals: Array = (_display_goals.get(c._target, []) if c._target >= 0
						else _look_goals.get(c.grid_id, []))
				if not is_same(goals, c._goals):
					_go(c, c._target, c._want, State.TO_SHOP)
		State.LEAVING:
			var exits: Array = _exit_goals.get(c.grid_id, [])
			if not is_same(exits, c._goals):
				c._goals = exits
				var goals: Array[Vector2i] = []
				if not exits.is_empty():
					goals = exits
				_people.walk_to(c.id, goals)


## Corners at both ends of the sidewalk south of the lot.
func _entry_corners(grid: BuildGrid) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if grid.owned.is_empty():
		return result
	var land: Rect2i = grid.owned[0]
	for lot: Rect2i in grid.owned:
		land = land.merge(lot)
	var xs: Array[int] = [clampi(land.position.x - CustomerTuning.SPAWN_ALONG, 1, grid.size.x - 1),
			clampi(land.end.x + CustomerTuning.SPAWN_ALONG, 1, grid.size.x - 1)]
	for row: int in 3:
		var y: int = clampi(land.end.y + CustomerTuning.SPAWN_OUT + row * 2, 1, grid.size.y - 1)
		for x: int in xs:
			var corner := Vector2i(x, y)
			if not result.has(corner) and _paths.is_walkable(grid.id, 0, corner):
				result.append(corner)
	# Nothing open there: anywhere along the grid's south side.
	if result.is_empty():
		for x: int in range(1, grid.size.x):
			if _paths.is_walkable(grid.id, 0, Vector2i(x, grid.size.y - 1)):
				result.append(Vector2i(x, grid.size.y - 1))
				break
	return result


## A few open corners near the middle of the first lot, to look round from.
func _middle_corners(grid: BuildGrid) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if grid.owned.is_empty():
		return result
	var middle: Vector2i = grid.owned[0].position + grid.owned[0].size / 2
	for radius: int in 8:
		for y: int in range(-radius, radius + 1):
			for x: int in range(-radius, radius + 1):
				if maxi(absi(x), absi(y)) == radius and _paths.is_walkable(grid.id, 0, middle + Vector2i(x, y)):
					result.append(middle + Vector2i(x, y))
					if result.size() == 4:
						return result
	return result


# Small helpers

## Straight-line meters to a display. A walking distance would cost a route per display.
func _distance(c: Customer, display_id: int) -> float:
	var display: PlacedObject = _displays.get(display_id)
	if display == null or display.grid_id != c.grid_id or display.level != c.level:
		return INF
	return _people.spots[_people.row_of(c.id)].distance_to(BuildGrid.rect_of(display.footprint()).get_center())


func _reachable(c: Customer, from: Vector2i, goals: Array) -> bool:
	if goals.is_empty():
		return false
	var typed: Array[Vector2i] = []
	typed = goals
	return _paths.can_reach(c.grid_id, c.level, from, typed)


## What a customer hands over for this much: a round amount that covers it.
func _cash_for(total: int) -> int:
	var roll: float = _rng.randf()
	var bill: int = CustomerTuning.BILLS[0]
	for i: int in CustomerTuning.BILLS.size():
		bill = CustomerTuning.BILLS[i]
		roll -= CustomerTuning.BILL_WEIGHTS[i]
		if roll < 0.0:
			break
	return ceili(float(total) / bill) * bill


func _exists(object: PlacedObject) -> bool:
	var grid: BuildGrid = _grid(object.grid_id)
	return grid != null and grid.get_object(object.id) == object


func _grid(grid_id: int) -> BuildGrid:
	return GridList.by_id(_grids, grid_id)


## The grid with the player's first lot, where the sidewalk is.
func _home_grid() -> BuildGrid:
	return GridList.home(_grids)
