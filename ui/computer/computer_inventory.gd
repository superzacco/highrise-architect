class_name ComputerInventory
extends RefCounted
## What the shop has of each product, read from the sim. It only tracks which objects are displays.

## A display was bought or sold, or goods or orders changed.
signal changed

var stocked: Dictionary[StringName, int] = {}
var coming: Dictionary[StringName, int] = {}

const SCAN_LEVELS := 128

var _world: World
## Display def id by object id.
var _displays: Dictionary[int, StringName] = {}
var _display_defs: Dictionary[StringName, bool] = {}


func _init(world: World) -> void:
	_world = world
	for product: ProductDef in world.products.values():
		_display_defs[product.display] = true
	for grid: BuildGrid in world.grids:
		for level: int in SCAN_LEVELS:
			for object: PlacedObject in grid.get_objects_in(level, Rect2i(Vector2i.ZERO, grid.size)):
				_note(object)
	world.build.object_placed.connect(func(_grid_id: int, object: PlacedObject) -> void:
		_note(object)
		changed.emit())
	world.build.object_removed.connect(func(_grid_id: int, object: PlacedObject) -> void:
		_displays.erase(object.id)
		changed.emit())
	world.stock.boxes_changed.connect(changed.emit)
	world.stock.orders_changed.connect(changed.emit)
	world.stock.shelf_changed.connect(func(_object_id: int) -> void: changed.emit())


## Recounts `stocked` (boxes and shelves) and `coming` (ordered), in units.
func count() -> void:
	stocked.clear()
	coming.clear()
	for box: Stock.Box in _world.stock.boxes():
		stocked[box.product_id] = stocked.get(box.product_id, 0) + box.units
	for object_id: int in _displays:
		var shelf: Stock.Shelf = _world.stock.shelf(object_id)
		if shelf != null and shelf.units > 0:
			stocked[shelf.product_id] = stocked.get(shelf.product_id, 0) + shelf.units
	for order: Stock.Order in _world.stock.orders():
		coming[order.product_id] = coming.get(order.product_id, 0) \
				+ order.boxes * _world.products[order.product_id].box_units


## A display of yours holds it, or one of the right furniture is still empty of any product.
func shelves_take(product: ProductDef) -> bool:
	for object_id: int in _displays:
		if _displays[object_id] != product.display:
			continue
		var shelf: Stock.Shelf = _world.stock.shelf(object_id)
		if shelf != null and (shelf.product_id == product.id or shelf.product_id == &""):
			return true
	return false


func _note(object: PlacedObject) -> void:
	if _display_defs.has(object.def_id):
		_displays[object.id] = object.def_id
