class_name TillView
extends Node3D
## What lies on each till's counter: the goods still to scan, the customer's bag, the display facing
## whoever serves, and goods sliding into the bag. scan() is the one way the view rings something up,
## by hand now and by a key per item or a sweep later.

## Height of the counter top, in the till's own space. The till faces +Z, towards the customer.
const TOP := 0.986
const COLUMNS := 6
const ROWS := 3
## Columns in the order they fill: the middle of the mat first.
const COLUMN_ORDER: Array[int] = [2, 3, 1, 4, 0, 5]
const FIRST := Vector2(-0.83, -0.21)
const SPACING := Vector2(0.19, 0.2)
## Near the server's edge, past the register, so that the display doesn't hide it.
const BAG_AT := Vector3(0.84, TOP, -0.11)
const SLIDE_SECONDS := 0.22
## The register's screen in meters, how much of it text may take, and the largest pixel size.
const SCREEN := Vector2(0.46, 0.28)
const MARGIN := 0.9
const PIXEL := 0.001
## Size on the counter by goods shape; anything else uses USUAL_SIZE.
const USUAL_SIZE := Vector3(0.15, 0.17, 0.13)
const SIZES: Dictionary[GoodsMeshes.Shape, Vector3] = {
	GoodsMeshes.Shape.CAN: Vector3(0.11, 0.19, 0.11),
	GoodsMeshes.Shape.BALL: Vector3(0.15, 0.13, 0.15),
	GoodsMeshes.Shape.GARMENT: Vector3(0.11, 0.2, 0.17),
	GoodsMeshes.Shape.CHAIR: Vector3(0.17, 0.22, 0.17),
	GoodsMeshes.Shape.FLOWER: Vector3(0.11, 0.25, 0.11),
	GoodsMeshes.Shape.PHONE: Vector3(0.13, 0.09, 0.18),
	GoodsMeshes.Shape.TABLE: Vector3(0.17, 0.18, 0.17),
	GoodsMeshes.Shape.LAMP: Vector3(0.14, 0.24, 0.14),
}


## One item lying on a counter.
class Item:
	extends RefCounted
	var product_id: StringName
	## Place on the counter, -1 while there is no room for it.
	var slot := -1


class Counter:
	extends RefCounted
	var object_id := -1
	var grid: BuildGrid
	var node: Node3D
	var customer_id := -1
	## In the order of Shop.Till.items, so an item keeps its place while others are scanned.
	var items: Array[Item] = []
	var goods: Dictionary[GoodsMeshes.Shape, MultiMeshInstance3D] = {}
	## The sale on the display was finished, so it stays up after the customer has gone.
	var paid := false
	var bag: MeshInstance3D
	var label: Label3D


## Goods on their way into a bag.
class Flight:
	extends RefCounted
	var node: MultiMeshInstance3D
	var from: Vector3
	var age := 0.0


var _world: World
var _counters: Dictionary[int, Counter] = {}
## The till being carried around, -1 for none.
var _hidden_object := -1
var _flights: Array[Flight] = []
var _beep: AudioStreamPlayer
var _shapes: Dictionary[StringName, GoodsMeshes.Shape] = {}
## Beeps so far, for tests.
var beeps := 0


func setup(world: World) -> void:
	_world = world
	_beep = AudioStreamPlayer.new()
	_beep.stream = _tone(1350.0, 0.07)
	_beep.volume_db = -12.0
	_beep.max_polyphony = 6
	add_child(_beep)
	world.build.object_placed.connect(func(grid_id: int, object: PlacedObject) -> void: _add(grid_id, object))
	for grid: BuildGrid in world.grids:
		for level: int in StockView.LEVELS:
			for object: PlacedObject in grid.get_objects_in(level, Rect2i(Vector2i.ZERO, grid.size)):
				_add(grid.id, object)
	sync()


## Rings up one item of the till's `items`, with its slide, sound and display.
func scan(till_id: int, index: int) -> ShopCheck:
	var checked := _world.shop.check_scan(till_id, index)
	if not checked.ok:
		return checked
	sync()
	var counter: Counter = _counters.get(till_id)
	var till := _world.shop.till(till_id)
	var item: Item = counter.items[index]
	var total := till.total + checked.cents
	var customer_id := till.customer_id
	var card := not _world.shop.customer(till.customer_id).pays_cash
	var result := _world.shop.scan(till_id, index)
	if not result.ok:
		return result
	counter.items.remove_at(index)
	# One that had no room comes out on the place just freed.
	_fill_slots(counter)
	if item.slot >= 0:
		_fly(counter, item)
	var text := "%s\n%s\nTotal %s" % [_world.stock.products[item.product_id].display_name,
			BuildPlan.money_text(result.cents), BuildPlan.money_text(total)]
	if card and counter.items.is_empty():
		text += "\nPaid by card"
	_write(counter, text)
	# The sim finishes a sale by itself when nothing is left to do.
	counter.paid = till.customer_id != customer_id
	beeps += 1
	_beep.play()
	sync()
	_draw_goods(counter)
	return result


## Shows a finished sale.
func set_paid(till_id: int, text: String) -> void:
	if _counters.has(till_id):
		_counters[till_id].paid = true
		_write(_counters[till_id], text)


## Hides everything on a till that is being carried around.
func set_hidden_object(object_id: int) -> void:
	_hidden_object = object_id
	for till_id: int in _counters:
		_counters[till_id].node.visible = till_id != object_id


func set_display(till_id: int, text: String) -> void:
	if _counters.has(till_id):
		_write(_counters[till_id], text)


func display_text(till_id: int) -> String:
	return _counters[till_id].label.text if _counters.has(till_id) else ""


## The tills there are, by object id.
func till_ids() -> Array[int]:
	return _counters.keys()


func counter(till_id: int) -> Counter:
	return _counters.get(till_id)


func flights() -> int:
	return _flights.size()


func size_of(product_id: StringName) -> Vector3:
	return SIZES.get(_shape_of(product_id), USUAL_SIZE)


## The middle of an item on a counter, in world space.
func item_center(till_id: int, index: int) -> Vector3:
	var found: Counter = _counters[till_id]
	var item := found.items[index]
	return found.node.global_transform * (slot_spot(item.slot) + Vector3(0.0, size_of(item.product_id).y * 0.5, 0.0))


## Where something stands on a counter, in the till's space. The row nearest the server fills first.
static func slot_spot(slot: int) -> Vector3:
	return Vector3(FIRST.x + COLUMN_ORDER[slot % COLUMNS] * SPACING.x, TOP, FIRST.y + (slot / COLUMNS) * SPACING.y)


func _process(delta: float) -> void:
	if _world == null:
		return
	sync()
	for i: int in range(_flights.size() - 1, -1, -1):
		var flight := _flights[i]
		flight.age += delta
		var t := flight.age / SLIDE_SECONDS
		if t >= 1.0 or not is_instance_valid(flight.node):
			if is_instance_valid(flight.node):
				flight.node.queue_free()
			_flights.remove_at(i)
			continue
		# Over the register and down into the bag.
		var at := flight.from.lerp(BAG_AT + Vector3(0.0, 0.1, 0.0), t)
		at.y += sin(t * PI) * 0.3
		at.z = lerpf(flight.from.z, BAG_AT.z, t) + sin(t * PI) * 0.12
		flight.node.position = at


## Brings the counters up to the sim. Cheap: a shop has a few tills.
func sync() -> void:
	for till_id: int in _counters.keys():
		var found: Counter = _counters[till_id]
		var object := found.grid.get_object(till_id)
		var till := _world.shop.till(till_id)
		if object == null:
			# Sold, with anything sliding on it.
			found.node.free()
			_counters.erase(till_id)
			continue
		var wanted := found.grid.get_transform() * GridView.object_transform(object.footprint(), object.rotation,
				object.level * BuildGrid.LEVEL_HEIGHT)
		if found.node.transform != wanted:
			found.node.transform = wanted
		if till == null:
			continue
		var customer_id := till.customer_id
		var changed := customer_id != found.customer_id
		if changed:
			found.customer_id = customer_id
			found.items.clear()
			found.bag.visible = customer_id >= 0
			if customer_id >= 0:
				found.paid = false
				_write(found, "Total $0")
			elif not found.paid:
				# They left without paying: their totals go with them.
				_write(found, "")
		# Something else scanned, or the sim took the counter back: drop what is gone, by product.
		var index := 0
		while index < found.items.size():
			if index >= till.items.size() or found.items[index].product_id != till.items[index]:
				found.items.remove_at(index)
				changed = true
			else:
				index += 1
		while found.items.size() < till.items.size():
			var item := Item.new()
			item.product_id = till.items[found.items.size()]
			found.items.append(item)
			changed = true
		if changed:
			_fill_slots(found)
			_draw_goods(found)


## Puts text on the register, as large as fits its screen.
func _write(found: Counter, text: String) -> void:
	var label := found.label
	var size := ThemeDB.fallback_font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, label.width,
			label.font_size, -1, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND)
	label.pixel_size = minf(PIXEL, minf(SCREEN.x * MARGIN / maxf(size.x, 1.0), SCREEN.y * MARGIN / maxf(size.y, 1.0)))
	label.text = text


func _fill_slots(found: Counter) -> void:
	var taken: Dictionary[int, bool] = {}
	for item: Item in found.items:
		taken[item.slot] = true
	var next := 0
	for item: Item in found.items:
		if item.slot >= 0:
			continue
		while next < COLUMNS * ROWS and taken.has(next):
			next += 1
		if next >= COLUMNS * ROWS:
			return
		item.slot = next
		taken[next] = true


func _add(grid_id: int, object: PlacedObject) -> void:
	if object.def_id != CustomerTuning.TILL_ID or _counters.has(object.id):
		return
	var found := Counter.new()
	found.object_id = object.id
	found.grid = _world.get_grid(grid_id)
	found.node = Node3D.new()
	add_child(found.node)
	found.node.visible = object.id != _hidden_object
	found.node.transform = found.grid.get_transform() * GridView.object_transform(object.footprint(),
			object.rotation, object.level * BuildGrid.LEVEL_HEIGHT)

	var bag := MeshKit.new()
	var paper := Color(0.74, 0.58, 0.37)
	bag.slab(0.0, 0.0, 0.0, 0.24, 0.015, 0.2, paper.darkened(0.3))
	for x: float in [-0.115, 0.115]:
		bag.slab(x, 0.0, 0.0, 0.012, 0.22, 0.2, paper)
	for z: float in [-0.095, 0.095]:
		bag.slab(0.0, 0.0, z, 0.22, 0.22, 0.012, paper.lightened(0.08))
	found.bag = MeshInstance3D.new()
	found.bag.mesh = bag.commit()
	found.bag.position = BAG_AT
	found.bag.visible = false
	found.node.add_child(found.bag)

	# The display, on the back of the register so that it faces whoever serves.
	var screen := MeshKit.new()
	screen.box(Vector3(0.0, 0.0, 0.0), Vector3(SCREEN.x, SCREEN.y, 0.02), Color(0.07, 0.09, 0.08))
	var panel := MeshInstance3D.new()
	panel.mesh = screen.commit()
	panel.position = Vector3(0.43, 1.3, -0.215)
	found.node.add_child(panel)
	found.label = Label3D.new()
	found.label.font_size = 40
	found.label.pixel_size = PIXEL
	found.label.outline_size = 0
	found.label.modulate = Color(0.6, 1.0, 0.68)
	found.label.double_sided = false
	found.label.width = 440.0
	found.label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	found.label.position = Vector3(0.43, 1.3, -0.227)
	found.label.rotation.y = PI
	found.node.add_child(found.label)
	_counters[object.id] = found


func _draw_goods(found: Counter) -> void:
	var by_shape: Dictionary[GoodsMeshes.Shape, Array] = {}
	for item: Item in found.items:
		if item.slot < 0:
			continue
		var shape := _shape_of(item.product_id)
		if not by_shape.has(shape):
			by_shape[shape] = []
		by_shape[shape].append(item)
	for shape: GoodsMeshes.Shape in found.goods:
		if not by_shape.has(shape):
			found.goods[shape].multimesh.instance_count = 0
	for shape: GoodsMeshes.Shape in by_shape:
		if not found.goods.has(shape):
			found.goods[shape] = _goods_instance(shape)
			found.node.add_child(found.goods[shape])
		var multimesh := found.goods[shape].multimesh
		var list: Array = by_shape[shape]
		multimesh.instance_count = list.size()
		for i: int in list.size():
			var item: Item = list[i]
			multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(size_of(item.product_id)),
					slot_spot(item.slot)))
			multimesh.set_instance_color(i, _color(item))


func _fly(found: Counter, item: Item) -> void:
	var flight := Flight.new()
	flight.node = _goods_instance(_shape_of(item.product_id))
	flight.node.multimesh.instance_count = 1
	flight.node.multimesh.set_instance_transform(0, Transform3D(Basis.from_scale(size_of(item.product_id)),
			Vector3.ZERO))
	flight.node.multimesh.set_instance_color(0, _color(item))
	flight.from = slot_spot(item.slot)
	flight.node.position = flight.from
	found.node.add_child(flight.node)
	_flights.append(flight)


static func _goods_instance(shape: GoodsMeshes.Shape) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = GoodsMeshes.item(shape)
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	return instance


## Neighbors differ a little in shade, so they read as separate items.
func _color(item: Item) -> Color:
	return _world.stock.products[item.product_id].color.darkened(0.16 * ((item.slot + item.slot / COLUMNS) % 2))


func _shape_of(product_id: StringName) -> GoodsMeshes.Shape:
	if not _shapes.has(product_id):
		var def: ObjectDef = _world.defs.get(_world.stock.products[product_id].display)
		var usual := GoodsMeshes.Shape.PACK if def == null else GoodsMeshes.layout(def).shape
		_shapes[product_id] = GoodsMeshes.shape_of(product_id, usual)
	return _shapes[product_id]


## A short tone with a soft start and end, so it doesn't click.
static func _tone(hertz: float, seconds: float) -> AudioStreamWAV:
	const RATE := 22050
	var samples := roundi(seconds * RATE)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i: int in samples:
		var fade := minf(minf(i / (RATE * 0.005), (samples - i) / (RATE * 0.02)), 1.0)
		data.encode_s16(i * 2, roundi(sin(TAU * hertz * i / RATE) * fade * 16000.0))
	var made := AudioStreamWAV.new()
	made.format = AudioStreamWAV.FORMAT_16_BITS
	made.mix_rate = RATE
	made.data = data
	return made
