class_name Stock
extends RefCounted
## Goods: orders, boxes, and what is on the shelves. Every unit is always in exactly one place.
##
## Boxes on the floor stand on a lattice of spots, StockTuning.BOX_SPOT apart in grid space. They
## don't block anything; building over one moves it.

## A box appeared, moved, changed hands or went.
signal boxes_changed
## Only the units in a box changed.
signal box_changed(box_id: int)
## A display's goods or product changed. shelf() is null if the display itself is gone.
signal shelf_changed(object_id: int)
signal orders_changed
## A delivery has landed, with this many boxes in all.
signal delivered(boxes: int)

enum Hand { LEFT, RIGHT }

const NO_HAND := -1

const HAND_FULL := "That hand is full"
const HAND_EMPTY := "Nothing in that hand"
const NO_ROOM := "No room there"
const NOT_A_DISPLAY := "That doesn't hold goods"
const SHELF_FULL := "It's full"
const UNKNOWN_PRODUCT := "Unknown product"
const NO_BOXES := "Order at least one box"
const TOO_MANY_BOXES := "At most %d boxes at a time"

## Room for rounding errors, so that many small steps of hand time add up to whole units.
const SLACK := 0.000001
const STEPS: Array[Vector2i] = [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]
## Stands for "no spot found".
const NOWHERE := Vector2i.MIN


class Box:
	extends RefCounted
	var id: int = -1
	var product_id: StringName
	var units: int = 0
	## Where it stands. Means nothing while it is in a hand.
	var grid_id: int = 0
	var level: int = 0
	## In grid space, meters.
	var spot: Vector2
	## 0 at the bottom of its stack.
	var stack: int = 0
	## A Hand, or -1 on the floor.
	var hand: int = -1


class Shelf:
	extends RefCounted
	var object_id: int = -1
	## &"" for none.
	var product_id: StringName
	var units: int = 0
	var grid_id: int = 0
	## Part of the next unit already filled.
	var progress: float = 0.0
	var object: PlacedObject


class Order:
	extends RefCounted
	var product_id: StringName
	var boxes: int = 0
	var arrives_tick: int = 0


var products: Dictionary[StringName, ProductDef]


## Where deliveries can go, listed a stage at a time and only as far as needed. One is used for all the
## boxes of a delivery, so that no spot is looked at twice.
class Cursor:
	extends RefCounted
	## Vector4i(grid id, level, spot x, spot y), the best first.
	var spots: Array[Vector4i] = []
	var at: int = 0
	## 0 delivery spots, 1 ground outside owned land, 2 owned ground.
	var stage: int = -1
	## The spot that takes more than STACK_HEIGHT once all are full.
	var overflow: int = -1

var _grids: Array[BuildGrid]
var _money: Money
var _clock: Clock
var _defs: Dictionary[StringName, ObjectDef]
## Object ids that are displays: those that some product goes on.
var _display_defs: Dictionary[StringName, bool] = {}
## By id, which is also the order they were added in.
var _boxes: Dictionary[int, Box] = {}
var _next_box_id: int = 1
## Box ids from the bottom up, by Vector4i(grid id, level, spot x, spot y).
var _stacks: Dictionary[Vector4i, Array] = {}
## Box id in each hand, -1 for none.
var _hands: Array[int] = [-1, -1]
var _shelves: Dictionary[int, Shelf] = {}
var _orders: Array[Order] = []
## Grid id by object id, in the order they were placed.
var _delivery_spots: Dictionary[int, int] = {}
var _desks: Dictionary[int, int] = {}
## Units per product that have left the shelves with customers.
var _taken: Dictionary[StringName, int] = {}
## The last box of goods given back, by Vector3i(grid id, level, 0) and product, to top up.
var _returns: Dictionary[Vector3i, Dictionary] = {}
var _watched: Dictionary[int, bool] = {}
## Signals that wait until a build action is complete.
var _boxes_dirty: bool = false
var _dirty_shelves: Array[int] = []
## A build action has happened since shelves were last checked against their objects.
var _may_have_gone: bool = false


func _init(world_grids: Array[BuildGrid], build: Builder, money: Money, clock: Clock,
		defs: Dictionary[StringName, ObjectDef], product_defs: Dictionary[StringName, ProductDef]) -> void:
	_grids = world_grids
	_money = money
	_clock = clock
	_defs = defs
	products = product_defs
	for product: ProductDef in products.values():
		_display_defs[product.display] = true
	build.object_placed.connect(_on_object_placed)
	build.object_removed.connect(_on_object_removed)


## One tick, called by World after the clock has moved.
func step() -> void:
	if _orders.is_empty() or _orders[0].arrives_tick > _clock.ticks or _home_grid() == null:
		return
	var cursor := Cursor.new()
	var landed: int = 0
	# Every order takes equally long, so the first is always the next to arrive.
	while not _orders.is_empty() and _orders[0].arrives_tick <= _clock.ticks:
		var order_due: Order = _orders.pop_front()
		var product: ProductDef = products[order_due.product_id]
		for i: int in order_due.boxes:
			_deliver(_new_box(product.id, product.box_units), cursor)
		landed += order_due.boxes
	boxes_changed.emit()
	orders_changed.emit()
	delivered.emit(landed)


## Goods the shop starts with. World calls this at the end of start_shop().
func add_starting_boxes() -> void:
	var product: ProductDef = products.get(StockTuning.STARTING_PRODUCT)
	if product == null or _home_grid() == null:
		return
	var cursor := Cursor.new()
	for i: int in StockTuning.STARTING_BOXES:
		var box: Box = _new_box(product.id, product.box_units)
		if not _place_by_desk(box):
			_deliver(box, cursor)
	boxes_changed.emit()


# Orders

## Pays now; the boxes arrive after DELIVERY_MINUTES of game time.
func order(product_id: StringName, box_count: int) -> StockCheck:
	var result: StockCheck = check_order(product_id, box_count)
	if not result.ok:
		return result
	var added := Order.new()
	added.product_id = product_id
	added.boxes = box_count
	added.arrives_tick = _clock.ticks + ceili(StockTuning.DELIVERY_MINUTES / Clock.MINUTES_PER_TICK - SLACK)
	_orders.append(added)
	_money.pay(result.cost, &"stock")
	orders_changed.emit()
	return result


func check_order(product_id: StringName, box_count: int) -> StockCheck:
	var product: ProductDef = products.get(product_id)
	if product == null:
		return StockCheck.refused(UNKNOWN_PRODUCT)
	if box_count < 1:
		return StockCheck.refused(NO_BOXES)
	if box_count > StockTuning.ORDER_MAX_BOXES:
		return StockCheck.refused(TOO_MANY_BOXES % StockTuning.ORDER_MAX_BOXES)
	var result := StockCheck.new()
	result.cost = product.box_cost() * box_count
	result.units = product.box_units * box_count
	if not _money.can_pay(result.cost):
		result.ok = false
		result.reason = Builder.NO_MONEY
	return result


## Orders on the way, oldest first.
func orders() -> Array[Order]:
	return _orders.duplicate()


# Boxes and hands

## Every box, on the floor and in hands, in id order.
func boxes() -> Array[Box]:
	var result: Array[Box] = []
	result.assign(_boxes.values())
	return result


## The box in this hand, or null.
func held(hand: Hand) -> Box:
	return _boxes.get(_hands[hand])


func take(hand: Hand, box_id: int) -> StockCheck:
	var result: StockCheck = check_take(hand, box_id)
	if not result.ok:
		return result
	var box: Box = _boxes[box_id]
	_unplace(box)
	box.hand = hand
	_hands[hand] = box_id
	boxes_changed.emit()
	return result


func check_take(hand: Hand, box_id: int) -> StockCheck:
	if _hands[hand] != -1:
		return StockCheck.refused(HAND_FULL)
	var box: Box = _boxes.get(box_id)
	if box == null or box.hand != NO_HAND:
		return StockCheck.refused(Builder.GONE)
	var problem: String = _reach_problem(box.grid_id, box.level, box.spot)
	if problem != "":
		return StockCheck.refused(problem)
	var result := StockCheck.new()
	result.units = box.units
	return result


## Puts the box down at the free spot or stack nearest to the point, no further than DROP_REACH.
## The answer, also of check_drop(), says where that is.
func drop(hand: Hand, grid_id: int, level: int, spot: Vector2) -> StockCheck:
	var result: StockCheck = check_drop(hand, grid_id, level, spot)
	if not result.ok:
		return result
	var box: Box = held(hand)
	var grid: BuildGrid = _grid(grid_id)
	_hands[hand] = -1
	_place(box, grid, level, _spot_index(result.spot))
	boxes_changed.emit()
	return result


func check_drop(hand: Hand, grid_id: int, level: int, spot: Vector2) -> StockCheck:
	var box: Box = held(hand)
	if box == null:
		return StockCheck.refused(HAND_EMPTY)
	var grid: BuildGrid = _grid(grid_id)
	if grid == null:
		return StockCheck.refused(Builder.NO_GRID)
	if level < 0:
		return StockCheck.refused(Builder.BELOW_GROUND)
	var problem: String = _reach_problem(grid_id, level, spot)
	if problem != "":
		return StockCheck.refused(problem)
	var index: Vector2i = _find_spot(grid, level, spot, StockTuning.DROP_REACH)
	if index == NOWHERE:
		return StockCheck.refused(NO_ROOM)
	var result := StockCheck.new()
	result.units = box.units
	result.spot = _spot_point(index)
	result.stack = _stacks.get(Vector4i(grid_id, level, index.x, index.y), []).size()
	return result


# Shelves

## The display's goods, or null if this object isn't a display.
func shelf(object_id: int) -> Shelf:
	var found: Shelf = _shelves.get(object_id)
	if found == null or _grid(found.grid_id).get_object(object_id) == null:
		return null
	return found


## How many units it can hold of its product; 0 without one.
func capacity(object_id: int) -> int:
	var found: Shelf = shelf(object_id)
	if found == null or found.product_id == &"":
		return 0
	return products[found.product_id].box_units


## Call while the button is held, with the hand time since the last call. Units move one by one, and
## the part of a unit left over stays with the shelf.
func fill(hand: Hand, object_id: int, hand_seconds: float) -> StockCheck:
	var result: StockCheck = check_fill(hand, object_id, hand_seconds)
	if not result.ok:
		return result
	var box: Box = held(hand)
	var target: Shelf = _shelves[object_id]
	var full: int = products[box.product_id].box_units
	target.progress = maxf(_progress_after(target, full, hand_seconds) - result.units, 0.0)
	# A display is only reserved for a product once some of it is really there.
	if result.units > 0:
		target.product_id = box.product_id
	target.units += result.units
	box.units -= result.units
	# Time beyond the last unit is not saved up.
	if box.units == 0 or target.units >= full:
		target.progress = 0.0
	if box.units == 0:
		_boxes.erase(box.id)
		_hands[hand] = -1
	if result.units > 0:
		shelf_changed.emit(object_id)
		if _boxes.has(box.id):
			box_changed.emit(box.id)
		else:
			boxes_changed.emit()
	return result


func check_fill(hand: Hand, object_id: int, hand_seconds: float) -> StockCheck:
	var box: Box = held(hand)
	if box == null:
		return StockCheck.refused(HAND_EMPTY)
	var target: Shelf = shelf(object_id)
	if target == null:
		return StockCheck.refused(NOT_A_DISPLAY)
	var object: PlacedObject = target.object
	var product: ProductDef = products[box.product_id]
	if product.display != object.def_id:
		return StockCheck.refused(_goes_on(product))
	if target.product_id != &"" and target.product_id != product.id:
		return StockCheck.refused("This holds %s" % products[target.product_id].display_name)
	var problem: String = _reach_problem(object.grid_id, object.level, _center_of(object))
	if problem != "":
		return StockCheck.refused(problem)
	var space: int = product.box_units - target.units
	if space <= 0:
		return StockCheck.refused(SHELF_FULL)
	var result := StockCheck.new()
	var ready: int = floori(_progress_after(target, product.box_units, hand_seconds) + SLACK)
	result.units = mini(ready, mini(box.units, space))
	return result


## Chooses what a display holds, or nothing with &"". Goods of the old product go into a box beside it.
func set_product(object_id: int, product_id: StringName) -> StockCheck:
	var result: StockCheck = check_set_product(object_id, product_id)
	if not result.ok:
		return result
	var target: Shelf = _shelves[object_id]
	if target.product_id == product_id:
		return result
	var old_product: StringName = target.product_id
	var old_units: int = target.units
	target.product_id = product_id
	target.units = 0
	target.progress = 0.0
	if old_units > 0:
		_put_out(_new_box(old_product, old_units), target.object)
	shelf_changed.emit(object_id)
	if old_units > 0:
		boxes_changed.emit()
	return result


func check_set_product(object_id: int, product_id: StringName) -> StockCheck:
	var target: Shelf = shelf(object_id)
	if target == null:
		return StockCheck.refused(NOT_A_DISPLAY)
	if product_id != &"":
		var product: ProductDef = products.get(product_id)
		if product == null:
			return StockCheck.refused(UNKNOWN_PRODUCT)
		if product.display != target.object.def_id:
			return StockCheck.refused(_goes_on(product))
	var result := StockCheck.new()
	if target.product_id != product_id:
		result.units = target.units
	return result


## Takes up to this many units off a shelf, for a customer, and returns how many there were.
func take_from_shelf(object_id: int, units: int) -> int:
	var source: Shelf = shelf(object_id)
	if source == null or units <= 0 or source.units == 0:
		return 0
	var count: int = mini(units, source.units)
	source.units -= count
	_taken[source.product_id] = _taken.get(source.product_id, 0) + count
	shelf_changed.emit(object_id)
	return count


## Goods a customer took and didn't pay for, never more than was taken. Tops up the box that the last
## ones went into, if it still stands near the point with room, else makes a new box there.
func put_back(product_id: StringName, units: int, grid_id: int, level: int, point: Vector2) -> void:
	var grid: BuildGrid = _grid(grid_id)
	var count: int = mini(units, _taken.get(product_id, 0))
	if grid == null or count <= 0:
		return
	_taken[product_id] -= count
	var place := Vector3i(grid_id, level, 0)
	if not _returns.has(place):
		_returns[place] = {}
	var box: Box = _boxes.get(_returns[place].get(product_id, -1))
	if (box != null and box.hand == NO_HAND and box.grid_id == grid_id and box.level == level
			and box.product_id == product_id and box.units + count <= products[product_id].box_units
			and box.spot.distance_to(point) <= StockTuning.RETURN_REACH):
		box.units += count
		box_changed.emit(box.id)
		return
	box = _new_box(product_id, count)
	_returns[place][product_id] = box.id
	var full: Dictionary[Vector3i, bool] = {}
	_relocate([box.id], grid, level, point, full, Cursor.new())
	boxes_changed.emit()


# Counting

## Boxes to order by product, ordered by id: what that product's displays are missing, less what is
## already in boxes or on the way. Only products with a display below LOW_SHARE are listed, and never
## more than one order can hold. Looks at everything, so ask when a menu opens, not every tick.
func restock_list() -> Dictionary[StringName, int]:
	var missing: Dictionary[StringName, int] = {}
	var low: Dictionary[StringName, bool] = {}
	for object_id: int in _shelves:
		var found: Shelf = shelf(object_id)
		if found == null or found.product_id == &"":
			continue
		var full: int = products[found.product_id].box_units
		missing[found.product_id] = missing.get(found.product_id, 0) + full - found.units
		if found.units < full * StockTuning.LOW_SHARE:
			low[found.product_id] = true
	for box: Box in _boxes.values():
		if low.has(box.product_id):
			missing[box.product_id] -= box.units
	for waiting: Order in _orders:
		if low.has(waiting.product_id):
			missing[waiting.product_id] -= waiting.boxes * products[waiting.product_id].box_units
	var ids: Array[StringName] = low.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var result: Dictionary[StringName, int] = {}
	for id: StringName in ids:
		if missing[id] > 0:
			var full: int = products[id].box_units
			result[id] = mini((missing[id] + full - 1) / full, StockTuning.ORDER_MAX_BOXES)
	return result


## The products in restock_list().
func low_products() -> Array[StringName]:
	return restock_list().keys()


## Units of a product everywhere: on the way, in boxes, on shelves and gone with customers.
func totals(product_id: StringName) -> int:
	var total: int = _taken.get(product_id, 0)
	for waiting: Order in _orders:
		if waiting.product_id == product_id:
			total += waiting.boxes * products[product_id].box_units
	for box: Box in _boxes.values():
		if box.product_id == product_id:
			total += box.units
	for found: Shelf in _shelves.values():
		if found.product_id == product_id:
			total += found.units
	return total


# What Builder and the grids report

func _on_object_placed(grid_id: int, object: PlacedObject) -> void:
	if object.def_id == &"delivery_spot":
		_delivery_spots[object.id] = grid_id
	elif object.def_id == &"computer_desk":
		_desks[object.id] = grid_id
	if _display_defs.has(object.def_id):
		var added := Shelf.new()
		added.object_id = object.id
		added.grid_id = grid_id
		added.object = object
		_shelves[object.id] = added
		_watch(_grid(grid_id))


## The grid already lacks everything a build action removes when the first of these arrives, so all
## of it is dealt with at once: no listener after this one sees a shelf without its object.
func _on_object_removed(_grid_id: int, object: PlacedObject) -> void:
	_delivery_spots.erase(object.id)
	_desks.erase(object.id)
	if not _may_have_gone:
		return
	_may_have_gone = false
	var gone: Array[Shelf] = []
	for object_id: int in _shelves:
		if _grid(_shelves[object_id].grid_id).get_object(object_id) == null:
			gone.append(_shelves[object_id])
	for found: Shelf in gone:
		_shelves.erase(found.object_id)
	for found: Shelf in gone:
		if found.units > 0:
			_put_out(_new_box(found.product_id, found.units), found.object)
			_boxes_dirty = true
		if found.product_id != &"":
			_dirty_shelves.append(found.object_id)


func _watch(grid: BuildGrid) -> void:
	if _watched.has(grid.id):
		return
	_watched[grid.id] = true
	# Bound by id: binding the grid itself would keep it alive forever.
	grid.changed_first.connect(_on_grid_changed_first.bind(grid.id))
	grid.changed.connect(_on_grid_changed)


## Moves the boxes that may no longer stand where they do. All of the change is written to the grid
## by now, and nothing outside the area can have been affected.
func _on_grid_changed_first(level: int, area: Rect2i, grid_id: int) -> void:
	_may_have_gone = true
	var grid: BuildGrid = _grid(grid_id)
	var covered: Array[Vector4i] = []
	for key: Vector4i in _stacks_in(grid_id, level, area):
		if not _is_open(grid, level, Vector2i(key.z, key.w)):
			covered.append(key)
	if covered.is_empty():
		return
	# All lifted first, so that none of them is in another's way.
	var lifted: Array[Array] = []
	for key: Vector4i in covered:
		lifted.append(_stacks[key])
		_stacks.erase(key)
	var full: Dictionary[Vector3i, bool] = {}
	var cursor := Cursor.new()
	for i: int in covered.size():
		var point: Vector2 = _spot_point(Vector2i(covered[i].z, covered[i].w))
		_relocate(lifted[i], grid, level, point, full, cursor)
	_boxes_dirty = true


## The keys of the stacks under these cells, row by row. The cost follows the smaller of the area and
## the number of stacks.
func _stacks_in(grid_id: int, level: int, area: Rect2i) -> Array[Vector4i]:
	var meters: Rect2 = BuildGrid.rect_of(area)
	var first: Vector2i = _spot_index(meters.position + Vector2(0.001, 0.001))
	var last: Vector2i = _spot_index(meters.end - Vector2(0.001, 0.001))
	var result: Array[Vector4i] = []
	if (last.x - first.x + 1) * (last.y - first.y + 1) <= _stacks.size():
		for y: int in range(first.y, last.y + 1):
			for x: int in range(first.x, last.x + 1):
				var key := Vector4i(grid_id, level, x, y)
				if _stacks.has(key):
					result.append(key)
		return result
	for key: Vector4i in _stacks:
		if (key.x == grid_id and key.y == level and key.z >= first.x and key.z <= last.x
				and key.w >= first.y and key.w <= last.y):
			result.append(key)
	result.sort_custom(func(a: Vector4i, b: Vector4i) -> bool: return a.w < b.w or (a.w == b.w and a.z < b.z))
	return result


func _on_grid_changed(_level: int, _area: Rect2i) -> void:
	if _boxes_dirty:
		_boxes_dirty = false
		boxes_changed.emit()
	var shelves: Array[int] = _dirty_shelves
	_dirty_shelves = []
	for object_id: int in shelves:
		shelf_changed.emit(object_id)


# Placing boxes

## A box that is nowhere yet: the caller has to place it.
func _new_box(product_id: StringName, units: int) -> Box:
	var box := Box.new()
	box.id = _next_box_id
	_next_box_id += 1
	box.product_id = product_id
	box.units = units
	_boxes[box.id] = box
	return box


func _place(box: Box, grid: BuildGrid, level: int, index: Vector2i) -> void:
	var key := Vector4i(grid.id, level, index.x, index.y)
	if not _stacks.has(key):
		_stacks[key] = []
	box.grid_id = grid.id
	box.level = level
	box.spot = _spot_point(index)
	box.stack = _stacks[key].size()
	box.hand = NO_HAND
	_stacks[key].append(box.id)
	_watch(grid)


## Takes a box off its stack; those above it come down.
func _unplace(box: Box) -> void:
	var index: Vector2i = _spot_index(box.spot)
	var key := Vector4i(box.grid_id, box.level, index.x, index.y)
	var ids: Array = _stacks[key]
	ids.erase(box.id)
	for i: int in ids.size():
		_boxes[ids[i]].stack = i
	if ids.is_empty():
		_stacks.erase(key)
	box.stack = 0


## Places a new box of goods by the display they came from.
func _put_out(box: Box, from: PlacedObject) -> void:
	var full: Dictionary[Vector3i, bool] = {}
	_relocate([box.id], _grid(from.grid_id), from.level, _center_of(from), full, Cursor.new())


## Finds these boxes, which are on no stack, somewhere legal: the nearest spot with room on their
## level, else on the nearest lower level with ground or floor there, else in the delivery area.
## `full` collects the places already searched in vain, so that each is only searched once per action.
func _relocate(ids: Array, grid: BuildGrid, level: int, point: Vector2, full: Dictionary[Vector3i, bool],
		cursor: Cursor) -> void:
	var next: int = 0
	var at_level: int = level
	while next < ids.size() and at_level >= 0:
		var index: Vector2i = NOWHERE
		if at_level == level or grid.get_floor(at_level, BuildGrid.cell_at(point)) != BuildGrid.FloorKind.NONE \
				or at_level == 0:
			index = _spot_near(grid, at_level, point, full)
		if index == NOWHERE:
			at_level -= 1
			continue
		while next < ids.size() and _has_room(grid.id, at_level, index):
			_place(_boxes[ids[next]], grid, at_level, index)
			next += 1
	while next < ids.size():
		_deliver(_boxes[ids[next]], cursor)
		next += 1


## The nearest open spot with room on this level, staying on the same side of walls if possible.
func _spot_near(grid: BuildGrid, level: int, point: Vector2, full: Dictionary[Vector3i, bool]) -> Vector2i:
	var start: Vector2i = _spot_index(point)
	# Straight down, or straight back: no need to look around.
	if (point.distance_to(_spot_point(start)) < SLACK and _has_room(grid.id, level, start)
			and _is_open(grid, level, start)):
		return start
	if full.has(Vector3i(start.x, start.y, level)):
		return NOWHERE
	var reach: float = StockTuning.PUSH_REACH
	if level > 0 and not _has_floor_within(grid, level, point, reach):
		var steps: int = floori(reach / StockTuning.BOX_SPOT)
		for y: int in range(start.y - steps, start.y + steps + 1):
			for x: int in range(start.x - steps, start.x + steps + 1):
				full[Vector3i(x, y, level)] = true
		return NOWHERE
	var index: Vector2i = _find_spot(grid, level, point, reach)
	if index != NOWHERE:
		return index
	var seen: Dictionary[Vector2i, bool] = {}
	index = _find_spot(grid, level, point, reach, true, {}, seen)
	if index == NOWHERE:
		for spot: Vector2i in seen:
			full[Vector3i(spot.x, spot.y, level)] = true
	return index


func _has_floor_within(grid: BuildGrid, level: int, point: Vector2, reach: float) -> bool:
	var first: Vector2i = BuildGrid.cell_at(point - Vector2(reach, reach))
	var last: Vector2i = BuildGrid.cell_at(point + Vector2(reach, reach))
	for y: int in range(first.y, last.y + 1):
		for x: int in range(first.x, last.x + 1):
			if grid.get_floor(level, Vector2i(x, y)) != BuildGrid.FloorKind.NONE:
				return true
	return false


## The open spot with room nearest to the point, among those reachable from it within reach meters.
## With a room given, only empty spots on bare cells of that room count. `seen`, if given, ends up
## with every spot that was looked at.
func _find_spot(grid: BuildGrid, level: int, point: Vector2, reach: float, cross_walls: bool = false,
		room: Dictionary[Vector2i, bool] = {}, seen: Dictionary[Vector2i, bool] = {}) -> Vector2i:
	var start: Vector2i = _spot_index(point)
	var queue: Array[Vector2i] = [start]
	seen.clear()
	seen[start] = true
	var best: Vector2i = NOWHERE
	var best_distance: float = INF
	var head: int = 0
	var layer_end: int = 1
	var steps: int = 0
	while head < queue.size():
		# The search spreads one step at a time. Stop once further steps can't be nearer.
		if head == layer_end:
			layer_end = queue.size()
			steps += 1
			if (steps * 0.7 - 1.0) * StockTuning.BOX_SPOT > best_distance:
				break
		var index: Vector2i = queue[head]
		head += 1
		var distance: float = point.distance_to(_spot_point(index))
		var nearer: bool = distance < best_distance - SLACK or (distance < best_distance + SLACK
				and (index.y < best.y or (index.y == best.y and index.x < best.x)))
		if (nearer and _is_open(grid, level, index) and _has_room(grid.id, level, index)
				and (room.is_empty() or _is_bare(grid, level, index, room))):
			best = index
			best_distance = distance
		for step: Vector2i in STEPS:
			var next: Vector2i = index + step
			if seen.has(next) or point.distance_to(_spot_point(next)) > reach:
				continue
			if not cross_walls and _wall_between(grid, level, index, next):
				continue
			seen[next] = true
			queue.append(next)
	return best


## Onto the first delivery spot with room, else ground beside the land the player owns, south first,
## else owned ground. With all of that full, one spot is stacked higher.
func _deliver(box: Box, cursor: Cursor) -> void:
	while true:
		while cursor.at < cursor.spots.size():
			var key: Vector4i = cursor.spots[cursor.at]
			var grid: BuildGrid = _grid(key.x)
			var index := Vector2i(key.z, key.w)
			if _has_room(key.x, key.y, index) and _is_open(grid, key.y, index):
				_place(box, grid, key.y, index)
				return
			cursor.at += 1
		if cursor.stage == 2:
			break
		cursor.stage += 1
		_list_spots(cursor)
	if cursor.overflow == -1:
		for i: int in cursor.spots.size():
			var key: Vector4i = cursor.spots[i]
			if _is_open(_grid(key.x), key.y, Vector2i(key.z, key.w)):
				cursor.overflow = i
				break
	if cursor.overflow != -1:
		var key: Vector4i = cursor.spots[cursor.overflow]
		_place(box, _grid(key.x), key.y, Vector2i(key.z, key.w))
		return
	# Not one open spot anywhere. It still has to be somewhere.
	var home: BuildGrid = _home_grid()
	if home == null:
		_place(box, _grids[0], 0, Vector2i.ZERO)
	else:
		_place(box, home, 0, _spot_index(BuildGrid.rect_of(home.owned[0]).get_center()))


## Adds the spots of the cursor's stage to its list.
func _list_spots(cursor: Cursor) -> void:
	var half: Vector2 = Vector2.ONE * (StockTuning.BOX_SPOT / 2.0)
	if cursor.stage == 0:
		for object_id: int in _delivery_spots:
			var grid: BuildGrid = _grid(_delivery_spots[object_id])
			var object: PlacedObject = grid.get_object(object_id)
			if object == null:
				continue
			var area: Rect2 = BuildGrid.rect_of(object.footprint())
			var first: Vector2i = _spot_index(area.position + half)
			var last: Vector2i = _spot_index(area.end - half)
			for y: int in range(first.y, last.y + 1):
				for x: int in range(first.x, last.x + 1):
					cursor.spots.append(Vector4i(grid.id, object.level, x, y))
		return
	var home: BuildGrid = _home_grid()
	if home == null:
		return
	var rows: int = ceili(StockTuning.SIDEWALK_DEPTH / StockTuning.BOX_SPOT)
	# South of each lot first, then east, west and north.
	var sides: Array[Vector2i] = [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP]
	if cursor.stage == 2:
		sides = [Vector2i.ZERO]
	for side: Vector2i in sides:
		for lot: Rect2i in home.owned:
			var area: Rect2 = BuildGrid.rect_of(lot)
			var first: Vector2i = _spot_index(area.position + half)
			var last: Vector2i = _spot_index(area.end - half)
			if cursor.stage == 2:
				for y: int in range(last.y, first.y - 1, -1):
					for x: int in range(last.x, first.x - 1, -1):
						cursor.spots.append(Vector4i(home.id, 0, x, y))
				continue
			for row: int in rows:
				var along: int = last.x - first.x if side.x == 0 else last.y - first.y
				for i: int in along + 1:
					var index: Vector2i
					if side.x == 0:
						index = Vector2i(last.x - i, last.y + 1 + row if side.y > 0 else first.y - 1 - row)
					else:
						index = Vector2i(last.x + 1 + row if side.x > 0 else first.x - 1 - row, first.y + i)
					var cell: Vector2i = BuildGrid.cell_at(_spot_point(index))
					if not home.is_owned(cell) and home.get_floor(0, cell) == BuildGrid.FloorKind.NONE:
						cursor.spots.append(Vector4i(home.id, 0, index.x, index.y))


## On the floor of the room with the computer desk, near the desk. False if there is no desk or room.
func _place_by_desk(box: Box) -> bool:
	for object_id: int in _desks:
		var grid: BuildGrid = _grid(_desks[object_id])
		var desk: PlacedObject = grid.get_object(object_id)
		var room: Dictionary[Vector2i, bool] = _room_around(grid, desk.level, desk.cell)
		var index: Vector2i = _find_spot(grid, desk.level, _center_of(desk), StockTuning.PUSH_REACH, false, room)
		if index != NOWHERE:
			_place(box, grid, desk.level, index)
			return true
	return false


## The owned cells reachable from this one without passing a wall, door or window.
func _room_around(grid: BuildGrid, level: int, start: Vector2i) -> Dictionary[Vector2i, bool]:
	var room: Dictionary[Vector2i, bool] = {start: true}
	var open: Array[Vector2i] = [start]
	while not open.is_empty():
		var cell: Vector2i = open.pop_back()
		for step: Vector2i in STEPS:
			var next: Vector2i = cell + step
			if room.has(next) or not grid.is_owned(next):
				continue
			if grid.get_edge(level, Edges.between(cell, next)) != BuildGrid.EdgeKind.NONE:
				continue
			room[next] = true
			open.append(next)
	return room


static func _spot_index(point: Vector2) -> Vector2i:
	return Vector2i((point / StockTuning.BOX_SPOT).floor())


static func _spot_point(index: Vector2i) -> Vector2:
	return (Vector2(index) + Vector2(0.5, 0.5)) * StockTuning.BOX_SPOT


## The cells under a box standing on this spot.
static func _cells_under(index: Vector2i) -> Rect2i:
	var half: Vector2 = Vector2.ONE * (StockTuning.BOX_SPOT / 2.0 - 0.001)
	var first: Vector2i = BuildGrid.cell_at(_spot_point(index) - half)
	var last: Vector2i = BuildGrid.cell_at(_spot_point(index) + half)
	return Rect2i(first, last - first + Vector2i.ONE)


## Whether a box may stand here, however many already do.
func _is_open(grid: BuildGrid, level: int, index: Vector2i) -> bool:
	var area: Rect2i = _cells_under(index)
	if not Rect2i(Vector2i.ZERO, grid.size).encloses(area):
		return false
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			if level > 0 and grid.get_floor(level, cell) == BuildGrid.FloorKind.NONE:
				return false
			var object_id: int = grid.get_object_at(level, cell)
			if object_id != -1:
				var def: ObjectDef = _defs.get(grid.get_object(object_id).def_id)
				if def != null and def.blocks_walking:
					return false
	if area.size != Vector2i.ONE:
		for edge: Vector3i in Edges.inside(area):
			if grid.get_edge(level, edge) != BuildGrid.EdgeKind.NONE:
				return false
	return true


func _has_room(grid_id: int, level: int, index: Vector2i) -> bool:
	var key := Vector4i(grid_id, level, index.x, index.y)
	return not _stacks.has(key) or _stacks[key].size() < StockTuning.STACK_HEIGHT


func _is_bare(grid: BuildGrid, level: int, index: Vector2i, room: Dictionary[Vector2i, bool]) -> bool:
	if _stacks.has(Vector4i(grid.id, level, index.x, index.y)):
		return false
	var area: Rect2i = _cells_under(index)
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			if not room.has(cell) or grid.get_object_at(level, cell) != -1:
				return false
	return true


## Whether a wall or window lies between two neighboring spots. Doorways let a box through.
func _wall_between(grid: BuildGrid, level: int, from: Vector2i, to: Vector2i) -> bool:
	var cell: Vector2i = BuildGrid.cell_at(_spot_point(from))
	var goal: Vector2i = BuildGrid.cell_at(_spot_point(to))
	while cell != goal:
		var next: Vector2i = cell + (goal - cell).sign()
		var kind: BuildGrid.EdgeKind = grid.get_edge(level, Edges.between(cell, next))
		if kind == BuildGrid.EdgeKind.WALL or kind == BuildGrid.EdgeKind.WINDOW:
			return true
		cell = next
	return false


# Small helpers

## Why the player can't work on this from where they stand, or "". No reach limit yet.
func _reach_problem(_grid_id: int, _level: int, _point: Vector2) -> String:
	return ""


## No more time counts than fills the display from empty, so that any number is safe.
func _progress_after(target: Shelf, full: int, hand_seconds: float) -> float:
	var seconds: float = 0.0 if is_nan(hand_seconds) else clampf(hand_seconds, 0.0, StockTuning.FILL_SECONDS)
	return target.progress + seconds * full / StockTuning.FILL_SECONDS


func _goes_on(product: ProductDef) -> String:
	var def: ObjectDef = _defs.get(product.display)
	var furniture: String = def.display_name if def != null else ""
	if furniture == "":
		furniture = String(product.display).capitalize()
	return "Goes on %s %s" % ["an" if "AEIOU".contains(furniture.left(1)) else "a", furniture]


func _center_of(object: PlacedObject) -> Vector2:
	return BuildGrid.rect_of(object.footprint()).get_center()


func _grid(grid_id: int) -> BuildGrid:
	return GridList.by_id(_grids, grid_id)


## The grid with the player's first lot, where the sidewalk is.
func _home_grid() -> BuildGrid:
	return GridList.home(_grids)
