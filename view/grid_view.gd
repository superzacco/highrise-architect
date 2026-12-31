class_name GridView
extends Node3D
## Draws one BuildGrid in its own space: floors, walls, openings and objects, as MultiMeshes in
## chunks. Only the parts of the chunks touched by a change are rebuilt. Walls are built at both
## heights, so the cutaway and view switches only show and hide them. Also draws the land overlay.

enum WallView { AUTO, LOW, FULL }

const CHUNK := 8
const LEVEL_HEIGHT := WallMeshes.HEIGHT
## How far the camera must be turned towards a wall before the automatic cutaway drops it.
const CUT_THRESHOLD := 0.3
## Which parts of a chunk need rebuilding.
const FLOORS := 1
const WALLS := 2
const OBJECTS := 4
const EVERYTHING := FLOORS | WALLS | OBJECTS


## How near the player has to be for a sliding door to open, and how fast it goes.
const DOOR_REACH := 2.2
const DOOR_SPEED := 4.0
## How much of a leaf is still showing when the door is open.
const DOOR_PARKED := 0.1


class Chunk:
	var floors := Node3D.new()
	var walls := Node3D.new()
	var objects := Node3D.new()
	## Sliding doors drawn in this chunk.
	var sliders: Array[DoorSlider] = []


## One sliding door: where it is and which instances are its two leaves.
class DoorSlider:
	var key: Vector4i
	var middle: Vector2
	var level: int
	var at: Transform3D
	var index: int
	var leaves: Array[MultiMesh] = []

var grid: BuildGrid
var wall_view := WallView.AUTO
## First person always shows full walls.
var force_full := true
## Chunk parts rebuilt so far, for tests.
var rebuilds := 0

var _defs: Dictionary[StringName, ObjectDef]
var _walls: WallMeshes
var _objects: ObjectMeshes
var _chunks: Dictionary[Vector3i, Chunk] = {}
var _dirty: Dictionary[Vector3i, int] = {}
var _levels: Dictionary[int, bool] = {0: true}
## Grid-space direction the camera looks along, as signs; drives the cutaway.
var _cut := Vector2i(0, -1)
var _hidden_object := -1
var _hidden_chunk := Vector3i.ZERO
## The player's position in the world, for sliding doors.
var _viewer: Variant = null
## How far each sliding door is open, 0 to 1. Kept across rebuilds.
var _openness: Dictionary[Vector4i, float] = {}
## Doors not fully closed, so they close even when the player is suddenly far away.
var _ajar: Dictionary[Vector4i, DoorSlider] = {}
var _land: MeshInstance3D
var _land_built: Array[Rect2i] = []
var _land_visible := false


func setup(build_grid: BuildGrid, defs: Dictionary[StringName, ObjectDef], walls: WallMeshes,
		objects: ObjectMeshes) -> void:
	grid = build_grid
	_defs = defs
	_walls = walls
	_objects = objects
	transform = grid.get_transform()
	grid.changed.connect(_on_changed)
	_land = MeshInstance3D.new()
	_land.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_land.visible = false
	add_child(_land)
	mark_all()


func mark_all() -> void:
	for level: int in _levels:
		# Edges and posts exist one past the last cell.
		_mark(level, Rect2i(Vector2i.ZERO, grid.size + Vector2i.ONE), EVERYTHING)


func set_land_visible(value: bool) -> void:
	_land_visible = value
	_land.visible = value


## Hides one object, while the player is carrying it around.
func set_hidden_object(object_id: int) -> void:
	if object_id == _hidden_object:
		return
	if _hidden_object != -1:
		_dirty[_hidden_chunk] = _dirty.get(_hidden_chunk, 0) | OBJECTS
	_hidden_object = object_id
	var object := grid.get_object(object_id) if object_id != -1 else null
	if object != null:
		_hidden_chunk = Vector3i(object.cell.x / CHUNK, object.cell.y / CHUNK, object.level)
		_dirty[_hidden_chunk] = _dirty.get(_hidden_chunk, 0) | OBJECTS


func set_force_full(value: bool) -> void:
	if value != force_full:
		force_full = value
		_show_walls()


func set_wall_view(value: WallView) -> void:
	wall_view = value
	_show_walls()


func update_camera(camera: Camera3D) -> void:
	# The camera's up vector still gives a direction when it looks straight down.
	var ahead := -camera.global_basis.z + camera.global_basis.y * 0.01
	var local := global_basis.inverse() * ahead
	var flat := Vector2(local.x, local.z).normalized()
	var cut := Vector2i(
			0 if absf(flat.x) < CUT_THRESHOLD else int(signf(flat.x)),
			0 if absf(flat.y) < CUT_THRESHOLD else int(signf(flat.y)))
	if cut != _cut:
		_cut = cut
		if wall_view == WallView.AUTO and not force_full:
			_show_walls()


## Height the wall on an edge is drawn at right now, or 0 if there is none. Used for aiming.
func wall_height(level: int, edge: Vector3i) -> float:
	if grid.get_edge(level, edge) == BuildGrid.EdgeKind.NONE:
		return 0.0
	return _walls.shown_height(grid.get_wall_id(level, edge), _is_low(1 << _drawn_class(level, edge)))


## A wide door or window is one mesh, so all of it drops by its first edge.
func _drawn_class(level: int, edge: Vector3i) -> int:
	var offset := grid.opening_offset(level, edge)
	if offset > 0:
		edge -= Vector3i(offset, 0, 0) if edge.z == Edges.NORTH else Vector3i(0, offset, 0)
	return _edge_class(level, edge)


## Edges that drop together: same direction, same floors on the two sides.
func _edge_class(level: int, edge: Vector3i) -> int:
	var cell := Vector2i(edge.x, edge.y)
	var before := cell - (Vector2i(0, 1) if edge.z == 0 else Vector2i(1, 0))
	var floors := 0
	if grid.get_floor(level, before) != BuildGrid.FloorKind.NONE:
		floors |= 1
	if grid.get_floor(level, cell) != BuildGrid.FloorKind.NONE:
		floors |= 2
	return edge.z * 4 + floors


## Whether walls of all the classes in the mask are low. A post stays full beside any full wall.
func _is_low(mask: int) -> bool:
	if force_full or wall_view == WallView.FULL:
		return false
	if wall_view == WallView.LOW:
		return true
	for edge_class: int in 8:
		if not mask & (1 << edge_class):
			continue
		# Low when a floor lies right behind the wall, seen from the camera.
		var along := _cut.y if edge_class < 4 else _cut.x
		if along == 0 or not edge_class & (2 if along > 0 else 1):
			return false
	return true


func _show_walls() -> void:
	for key: Vector3i in _chunks:
		_show_chunk_walls(_chunks[key])


func _show_chunk_walls(chunk: Chunk) -> void:
	for node: Node in chunk.walls.get_children():
		(node as MultiMeshInstance3D).visible = _is_low(node.get_meta(&"mask")) == node.get_meta(&"low")


func _on_changed(level: int, area: Rect2i) -> void:
	_levels[level] = true
	# Neighbors matter too: posts and the walls that look at this floor.
	# A wide door or window is drawn by its first edge, and drops with it, posts and all.
	_mark(level, area.grow(_walls.widest_opening()), EVERYTHING)


func _mark(level: int, area: Rect2i, parts: int) -> void:
	var bounds := Rect2i(Vector2i.ZERO, grid.size + Vector2i.ONE)
	var clipped := area.intersection(bounds)
	if not clipped.has_area():
		return
	for y: int in range(clipped.position.y / CHUNK, (clipped.end.y - 1) / CHUNK + 1):
		for x: int in range(clipped.position.x / CHUNK, (clipped.end.x - 1) / CHUNK + 1):
			var key := Vector3i(x, y, level)
			_dirty[key] = _dirty.get(key, 0) | parts


func set_viewer(point: Vector3) -> void:
	_viewer = point


func _process(delta: float) -> void:
	for key: Vector3i in _dirty:
		_rebuild(key, _dirty[key])
	_dirty.clear()
	_move_doors(delta)
	# Only new land changes the overlay.
	if _land_visible and grid.owned != _land_built:
		_land_built = grid.owned.duplicate()
		_rebuild_land()


func _rebuild(key: Vector3i, parts: int) -> void:
	if not _chunks.has(key):
		var made := Chunk.new()
		add_child(made.floors)
		add_child(made.walls)
		add_child(made.objects)
		_chunks[key] = made
		parts = EVERYTHING
	var chunk := _chunks[key]
	var level := key.z
	var base := level * LEVEL_HEIGHT
	var area := Rect2i(Vector2i(key.x, key.y) * CHUNK, Vector2i(CHUNK, CHUNK))
	if parts & FLOORS:
		rebuilds += 1
		_clear(chunk.floors)
		_add_floors(chunk.floors, level, area, base)
	if parts & WALLS:
		rebuilds += 1
		_clear(chunk.walls)
		chunk.sliders.clear()
		_add_walls(chunk, level, area, base)
		_show_chunk_walls(chunk)
	if parts & OBJECTS:
		rebuilds += 1
		_clear(chunk.objects)
		_add_objects(chunk.objects, level, area, base)


static func _clear(node: Node3D) -> void:
	for child: Node in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _add_floors(root: Node3D, level: int, area: Rect2i, base: float) -> void:
	var by_type: Dictionary[StringName, Array] = {}
	for y: int in range(area.position.y, mini(area.end.y, grid.size.y)):
		for x: int in range(area.position.x, mini(area.end.x, grid.size.x)):
			var id := grid.get_floor_id(level, Vector2i(x, y))
			if id != &"":
				_group(by_type, id, Transform3D(Basis.IDENTITY, Vector3(x + 0.5, base + 0.01, y + 0.5)))
	for id: StringName in by_type:
		var list: Array[Transform3D] = []
		list.assign(by_type[id])
		_add_multimesh(root, _walls.floor_mesh(id), list)


## Segments, openings and posts, grouped by mesh and by which edge classes decide their height.
func _add_walls(chunk: Chunk, level: int, area: Rect2i, base: float) -> void:
	var groups: Dictionary[Array, Array] = {}
	var sliding: Dictionary[int, Array] = {}
	for y: int in range(area.position.y, mini(area.end.y, grid.size.y + 1)):
		for x: int in range(area.position.x, mini(area.end.x, grid.size.x + 1)):
			for side: int in 2:
				var edge := Vector3i(x, y, side)
				if grid.get_edge(level, edge) == BuildGrid.EdgeKind.NONE:
					continue
				var wall_id := grid.get_wall_id(level, edge)
				var mask := 1 << _drawn_class(level, edge)
				var opening := grid.get_opening(level, edge)
				if opening == null:
					_group(groups, [&"wall", wall_id, &"", mask], edge_transform(edge, base))
				elif opening.first == edge:
					var at := edge_transform(edge, base, opening.width)
					# Each meter of a wide one is in its own edge's wall.
					var around := PackedStringArray()
					for part: Vector3i in opening.edges():
						around.append(grid.get_wall_id(level, part))
					_group(groups, [&"opening", opening.def_id, around, mask], at)
					if opening.def_id == WallMeshes.SLIDING:
						_add_slider(chunk, sliding, level, edge, mask, at)
			_add_post(groups, level, Vector2i(x, y), base)
	for key: Array in groups:
		var list: Array[Transform3D] = []
		list.assign(groups[key])
		for low: bool in [false, true]:
			var mesh: ArrayMesh
			match key[0]:
				&"wall":
					mesh = _walls.wall(key[1], low)
				&"opening":
					mesh = _walls.opening(key[1], key[2], low)
				_:
					mesh = _walls.post(key[1], low, key[0] == &"thin_post")
			var instance := _add_multimesh(chunk.walls, mesh, list)
			instance.set_meta(&"mask", key[3])
			instance.set_meta(&"low", low)
	for mask: int in sliding:
		_add_leaves(chunk, mask, sliding[mask])


## The post on a corner takes the look of a full wall there, or else of glass. A half wall meeting a
## full one gets a second post inside it, which shows when the full wall is cut away.
func _add_post(groups: Dictionary[Array, Array], level: int, corner: Vector2i, base: float) -> void:
	# Nothing stands in the middle of a wide opening.
	if grid.opening_offset(level, Vector3i(corner.x, corner.y, Edges.NORTH)) > 0 \
			or grid.opening_offset(level, Vector3i(corner.x, corner.y, Edges.WEST)) > 0:
		return
	var tall: StringName = &""
	var tall_mask := 0
	var short: StringName = &""
	var short_mask := 0
	for edge: Vector3i in [Vector3i(corner.x, corner.y, 0), Vector3i(corner.x - 1, corner.y, 0),
			Vector3i(corner.x, corner.y, 1), Vector3i(corner.x, corner.y - 1, 1)]:
		if grid.get_edge(level, edge) == BuildGrid.EdgeKind.NONE:
			continue
		var id := grid.get_wall_id(level, edge)
		var def: StructureDef = _walls.structures[id]
		if def.height > 0.0:
			short = id
			short_mask |= 1 << _drawn_class(level, edge)
		else:
			if tall == &"" or (_walls.structures[tall].see_through and not def.see_through):
				tall = id
			tall_mask |= 1 << _drawn_class(level, edge)
	var at := Transform3D(Basis.IDENTITY, Vector3(corner.x, base, corner.y))
	if tall != &"":
		_group(groups, [&"post", tall, &"", tall_mask], at)
	if short != &"":
		_group(groups, [&"thin_post" if tall != &"" else &"post", short, &"", short_mask], at)


func _add_slider(chunk: Chunk, by_mask: Dictionary[int, Array], level: int, edge: Vector3i, mask: int,
		at: Transform3D) -> void:
	var slider := DoorSlider.new()
	slider.key = Vector4i(edge.x, edge.y, edge.z, level)
	slider.middle = Vector2(at.origin.x, at.origin.z)
	slider.level = level
	slider.at = at
	if not by_mask.has(mask):
		by_mask[mask] = []
	slider.index = by_mask[mask].size()
	by_mask[mask].append(slider)
	chunk.sliders.append(slider)


## Two instances per door, in one MultiMesh for each height.
func _add_leaves(chunk: Chunk, mask: int, sliders: Array) -> void:
	for low: bool in [false, true]:
		var list: Array[Transform3D] = []
		list.resize(sliders.size() * 2)
		var instance := _add_multimesh(chunk.walls, _walls.panel(low), list)
		instance.set_meta(&"mask", mask)
		instance.set_meta(&"low", low)
		for slider: DoorSlider in sliders:
			slider.leaves.append(instance.multimesh)
	for slider: DoorSlider in sliders:
		_place_leaves(slider, _openness.get(slider.key, 0.0))


func _place_leaves(slider: DoorSlider, open: float) -> void:
	var width := _walls.panel_width()
	var showing := lerpf(1.0, DOOR_PARKED, open)
	for side: int in 2:
		var sign := -1.0 if side == 0 else 1.0
		# Each leaf draws back into its own side of the frame.
		var offset := sign * width * (1.0 - showing * 0.5)
		var leaf: Transform3D = slider.at * Transform3D(Basis.from_scale(Vector3(showing, 1.0, 1.0)), Vector3(offset, 0.0, 0.0))
		for multimesh: MultiMesh in slider.leaves:
			multimesh.set_instance_transform(slider.index * 2 + side, leaf)


## How far the sliding door on this first edge is open, 0 to 1.
func door_openness(level: int, first: Vector3i) -> float:
	return _openness.get(Vector4i(first.x, first.y, first.z, level), 0.0)


## Only doors in the chunks around the player are looked at, and those still open.
func _move_doors(delta: float) -> void:
	if _viewer == null:
		return
	var local: Vector3 = transform.affine_inverse() * (_viewer as Vector3)
	var level := maxi(floori((local.y + 0.1) / LEVEL_HEIGHT), 0)
	var spot := Vector2(local.x, local.z)
	var here := Vector2i((spot / CHUNK).floor())
	var near: Dictionary[Vector4i, DoorSlider] = _ajar.duplicate()
	for y: int in range(here.y - 1, here.y + 2):
		for x: int in range(here.x - 1, here.x + 2):
			var chunk: Chunk = _chunks.get(Vector3i(x, y, level))
			if chunk != null:
				for slider: DoorSlider in chunk.sliders:
					near[slider.key] = slider
	for key: Vector4i in near:
		var slider := near[key]
		var wanted := 1.0 if slider.level == level and slider.middle.distance_to(spot) < DOOR_REACH else 0.0
		var open := move_toward(_openness.get(key, 0.0), wanted, delta * DOOR_SPEED)
		if open != _openness.get(key, 0.0):
			_openness[key] = open
			_place_leaves(slider, open)
		if open > 0.0:
			_ajar[key] = slider
		else:
			_ajar.erase(key)


static func _group(groups: Dictionary, key: Variant, at: Transform3D) -> void:
	if not groups.has(key):
		groups[key] = []
	groups[key].append(at)


func _add_objects(root: Node3D, level: int, area: Rect2i, base: float) -> void:
	var by_def: Dictionary[StringName, Array] = {}
	for object: PlacedObject in grid.get_objects_in(level, area):
		if not area.has_point(object.cell) or object.id == _hidden_object:
			continue
		if not by_def.has(object.def_id):
			by_def[object.def_id] = []
		by_def[object.def_id].append(object_transform(object.footprint(), object.rotation, base))
	for def_id: StringName in by_def:
		if not _defs.has(def_id):
			continue
		var list: Array[Transform3D] = []
		list.assign(by_def[def_id])
		_add_multimesh(root, _objects.get_mesh(_defs[def_id]), list)


## The middle of a run of `width` edges starting at this one, turned to lie along it.
static func edge_transform(edge: Vector3i, base: float, width: int = 1) -> Transform3D:
	if edge.z == 0:
		return Transform3D(Basis.IDENTITY, Vector3(edge.x + width * 0.5, base, edge.y))
	return Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(edge.x, base, edge.y + width * 0.5))


## Rotation is quarter turns clockwise seen from above.
static func object_transform(footprint: Rect2i, turns: int, base: float) -> Transform3D:
	var center := Vector2(footprint.position) + Vector2(footprint.size) * 0.5
	return Transform3D(Basis(Vector3.UP, -turns * PI * 0.5), Vector3(center.x, base, center.y))


static func _add_multimesh(root: Node3D, mesh: Mesh, transforms: Array[Transform3D]) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i: int in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	root.add_child(instance)
	return instance


## Owned land: a tint, faint cell lines and a bright border.
func _rebuild_land() -> void:
	var k := MeshKit.new()
	var lines := MeshKit.new()
	var line := Color(1.0, 0.95, 0.6)
	var border := Color(1.0, 0.8, 0.1)
	var any := false
	for y: int in grid.size.y:
		for x: int in grid.size.x:
			var cell := Vector2i(x, y)
			if not grid.is_owned(cell):
				continue
			any = true
			lines.slab(x + 0.5, 0.02, y, 1.0, 0.004, 0.02, line)
			lines.slab(x, 0.02, y + 0.5, 0.02, 0.004, 1.0, line)
			if not grid.is_owned(cell + Vector2i.UP):
				k.slab(x + 0.5, 0.02, y, 1.14, 0.06, 0.14, border)
			if not grid.is_owned(cell + Vector2i.DOWN):
				k.slab(x + 0.5, 0.02, y + 1, 1.14, 0.06, 0.14, border)
			if not grid.is_owned(cell + Vector2i.LEFT):
				k.slab(x, 0.02, y + 0.5, 0.14, 0.06, 1.14, border)
			if not grid.is_owned(cell + Vector2i.RIGHT):
				k.slab(x + 1, 0.02, y + 0.5, 0.14, 0.06, 1.14, border)
	if not any:
		_land.mesh = null
		return
	var mesh := lines.commit()
	var mesh_border := k.commit()
	var both := ArrayMesh.new()
	for source: ArrayMesh in [mesh, mesh_border]:
		both.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, source.surface_get_arrays(0))
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		if source == mesh:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(1, 1, 1, 0.45)
		both.surface_set_material(both.get_surface_count() - 1, mat)
	_land.mesh = both
