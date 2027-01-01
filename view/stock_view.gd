class_name StockView
extends Node3D
## Draws one grid's goods: the boxes on its floors and what stands on its displays. Boxes are two
## MultiMeshes, redrawn only when one moves. What stands on displays is one MultiMesh for each shape in
## each square of each level, in which every display has instances of its own: a unit more rewrites
## only those, and the number of nodes doesn't grow with the number of displays.

## Side of the squares displays are grouped by, in cells.
const CHUNK := 16
## How far up displays are looked for when a view is set up. The sim doesn't say which levels are in use.
const LEVELS := 128


## One display's goods.
class Display:
	extends RefCounted
	var id := -1
	## The shape of the furniture's own goods, and where they stand on it.
	var usual: GoodsMeshes.Shape
	var slots: Array[Transform3D] = []
	## The furniture, in grid space.
	var at := Transform3D.IDENTITY
	var shown := 0
	## The last product it held, which gives the shape and color.
	var product: StringName = &""
	## The group it is in, (level, square x, square y, shape), and its first instance there.
	var group := Vector4i(-1, -1, -1, -1)
	var first := 0
	## Where the goods last written stand, in grid space. Kept as a MultiMesh can't be read back
	## without a renderer.
	var drawn := PackedVector3Array()


class Group:
	extends RefCounted
	var instance: MultiMeshInstance3D
	var ids: Array[int] = []


var grid: BuildGrid

var _world: World
var _bodies: MultiMeshInstance3D
var _labels: MultiMeshInstance3D
var _displays: Dictionary[int, Display] = {}
var _groups: Dictionary[Vector4i, Group] = {}
var _layouts: Dictionary[StringName, GoodsMeshes.Layout] = {}
## While setting up, groups are built once at the end.
var _gathering := false
var _box_state: Array = []
var _hidden_object := -1
## Box redraws so far, for tests.
var box_redraws := 0


func setup(world: World, build_grid: BuildGrid) -> void:
	_world = world
	grid = build_grid
	transform = grid.get_transform()
	_bodies = _box_instance(GoodsMeshes.box_body())
	_labels = _box_instance(GoodsMeshes.box_label())
	world.stock.boxes_changed.connect(_redraw_boxes)
	world.stock.shelf_changed.connect(_update_display)
	world.build.object_placed.connect(func(grid_id: int, object: PlacedObject) -> void: _on_object(grid_id, object))
	world.build.object_moved.connect(func(grid_id: int, object: PlacedObject) -> void: _on_object(grid_id, object))
	world.build.object_removed.connect(func(grid_id: int, object: PlacedObject) -> void: _on_object(grid_id, object))
	_gathering = true
	var everywhere := Rect2i(Vector2i.ZERO, grid.size)
	for level: int in LEVELS:
		for object: PlacedObject in grid.get_objects_in(level, everywhere):
			_update_display(object.id)
	_gathering = false
	for key: Vector4i in _groups:
		_rebuild(key)
	_redraw_boxes()


## Hides the goods of a display that is being carried around.
func set_hidden_object(object_id: int) -> void:
	if object_id == _hidden_object:
		return
	var before := _hidden_object
	_hidden_object = object_id
	for id: int in [before, object_id]:
		if _displays.has(id):
			_write(_displays[id])


## How many slots a display has, and how many show goods; 0 for one that has never held any.
func goods_slots(object_id: int) -> int:
	var display: Display = _displays.get(object_id)
	return 0 if display == null else display.slots.size()


func goods_shown(object_id: int) -> int:
	return goods_spots(object_id).size()


## Where the goods drawn on a display stand, in grid space.
func goods_spots(object_id: int) -> PackedVector3Array:
	var display: Display = _displays.get(object_id)
	return PackedVector3Array() if display == null else display.drawn.duplicate()


func goods_mesh(object_id: int) -> Mesh:
	var display: Display = _displays.get(object_id)
	return null if display == null else _groups[display.group].instance.multimesh.mesh


func box_count() -> int:
	return _bodies.multimesh.instance_count


## One box by itself, for the hands. Stands on y = 0.
static func make_box() -> Node3D:
	var root := Node3D.new()
	for mesh: ArrayMesh in [GoodsMeshes.box_body(), GoodsMeshes.box_label()]:
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.mesh = mesh
		multimesh.instance_count = 1
		multimesh.set_instance_transform(0, Transform3D.IDENTITY)
		multimesh.set_instance_color(0, Color.WHITE)
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = multimesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(instance)
	return root


static func tint_box(node: Node3D, product: ProductDef) -> void:
	(node.get_child(0) as MultiMeshInstance3D).multimesh.set_instance_color(0, GoodsMeshes.box_color(product))


static func box_transform(box: Stock.Box) -> Transform3D:
	var base := box.level * BuildGrid.LEVEL_HEIGHT + box.stack * GoodsMeshes.BOX.y
	return Transform3D(Basis.IDENTITY, Vector3(box.spot.x, base, box.spot.y))


func _box_instance(mesh: ArrayMesh) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	add_child(instance)
	return instance


func _redraw_boxes() -> void:
	var there: Array[Stock.Box] = []
	var state: Array = []
	for box: Stock.Box in _world.stock.boxes():
		if box.hand == Stock.NO_HAND and box.grid_id == grid.id:
			there.append(box)
			state.append([box.id, box.level, box.spot, box.stack])
	# Units leaving a box change nothing on screen.
	if state == _box_state:
		return
	_box_state = state
	box_redraws += 1
	for instance: MultiMeshInstance3D in [_bodies, _labels]:
		instance.multimesh.instance_count = there.size()
	for i: int in there.size():
		var at := box_transform(there[i])
		_bodies.multimesh.set_instance_transform(i, at)
		_bodies.multimesh.set_instance_color(i, GoodsMeshes.box_color(_world.stock.products[there[i].product_id]))
		_labels.multimesh.set_instance_transform(i, at)
		_labels.multimesh.set_instance_color(i, Color.WHITE)


func _on_object(grid_id: int, object: PlacedObject) -> void:
	if grid_id == grid.id:
		_update_display(object.id)


func _update_display(object_id: int) -> void:
	var object := grid.get_object(object_id)
	var shelf := _world.stock.shelf(object_id)
	var display: Display = _displays.get(object_id)
	if object == null or shelf == null:
		if display != null:
			_displays.erase(object_id)
			_leave(display)
		return
	if display == null:
		if shelf.units == 0:
			return
		display = Display.new()
		display.id = object_id
		var layout := _layout(_world.defs[object.def_id])
		display.usual = layout.shape
		display.slots = layout.slots
		_displays[object_id] = display
	display.at = GridView.object_transform(object.footprint(), object.rotation,
			object.level * BuildGrid.LEVEL_HEIGHT)
	display.shown = GoodsMeshes.shown(shelf.units, _world.stock.capacity(object_id), display.slots.size())
	if shelf.units > 0:
		display.product = shelf.product_id
	var square := object.cell / CHUNK
	var key := Vector4i(object.level, square.x, square.y, GoodsMeshes.shape_of(display.product, display.usual))
	if key == display.group:
		_write(display)
		return
	_leave(display)
	display.group = key
	if not _groups.has(key):
		var made := Group.new()
		made.instance = MultiMeshInstance3D.new()
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.mesh = GoodsMeshes.item(key.w as GoodsMeshes.Shape)
		made.instance.multimesh = multimesh
		add_child(made.instance)
		_groups[key] = made
	_groups[key].ids.append(object_id)
	if not _gathering:
		_rebuild(key)


func _layout(def: ObjectDef) -> GoodsMeshes.Layout:
	if not _layouts.has(def.id):
		_layouts[def.id] = GoodsMeshes.layout(def)
	return _layouts[def.id]


## Takes a display out of its group, if it is in one.
func _leave(display: Display) -> void:
	var group: Group = _groups.get(display.group)
	if group == null:
		return
	group.ids.erase(display.id)
	if group.ids.is_empty():
		_groups.erase(display.group)
		group.instance.queue_free()
	elif not _gathering:
		_rebuild(display.group)


## Deals out the instances of a group again, for when a display joins or leaves.
func _rebuild(key: Vector4i) -> void:
	var group: Group = _groups[key]
	var total := 0
	for id: int in group.ids:
		_displays[id].first = total
		total += _displays[id].slots.size()
	group.instance.multimesh.instance_count = total
	for id: int in group.ids:
		_write(_displays[id])


## Writes one display's instances. Empty slots, and a display being carried, are drawn at no size.
func _write(display: Display) -> void:
	if _gathering:
		return
	var multimesh := _groups[display.group].instance.multimesh
	var color := _world.stock.products[display.product].color
	var shown := 0 if display.id == _hidden_object else display.shown
	var nothing := Transform3D(Basis.from_scale(Vector3.ZERO), display.at.origin)
	display.drawn.resize(shown)
	for i: int in display.slots.size():
		var at := nothing
		if i < shown:
			at = display.at * display.slots[i]
			display.drawn[i] = at.origin
		multimesh.set_instance_transform(display.first + i, at)
		# Neighbors differ a little in shade, so they read as separate items.
		multimesh.set_instance_color(display.first + i, color.darkened(0.14 * (i % 2)))
