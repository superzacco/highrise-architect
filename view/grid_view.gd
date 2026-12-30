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


class Chunk:
	var floors := Node3D.new()
	var walls := Node3D.new()
	var objects := Node3D.new()


static var _floor_mesh: PlaneMesh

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
	return WallMeshes.LOW if _is_low(1 << _edge_class(level, edge)) else WallMeshes.HEIGHT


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
	_mark(level, area.grow(1), EVERYTHING)


func _mark(level: int, area: Rect2i, parts: int) -> void:
	var bounds := Rect2i(Vector2i.ZERO, grid.size + Vector2i.ONE)
	var clipped := area.intersection(bounds)
	if not clipped.has_area():
		return
	for y: int in range(clipped.position.y / CHUNK, (clipped.end.y - 1) / CHUNK + 1):
		for x: int in range(clipped.position.x / CHUNK, (clipped.end.x - 1) / CHUNK + 1):
			var key := Vector3i(x, y, level)
			_dirty[key] = _dirty.get(key, 0) | parts


func _process(_delta: float) -> void:
	for key: Vector3i in _dirty:
		_rebuild(key, _dirty[key])
	_dirty.clear()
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
		_add_walls(chunk.walls, level, area, base)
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
	var floors: Array[Transform3D] = []
	for y: int in range(area.position.y, mini(area.end.y, grid.size.y)):
		for x: int in range(area.position.x, mini(area.end.x, grid.size.x)):
			if grid.get_floor(level, Vector2i(x, y)) != BuildGrid.FloorKind.NONE:
				floors.append(Transform3D(Basis.IDENTITY, Vector3(x + 0.5, base + 0.01, y + 0.5)))
	if not floors.is_empty():
		_add_multimesh(root, _get_floor_mesh(), floors)


## Segments and posts, grouped by mesh and by which edge classes decide their height.
func _add_walls(root: Node3D, level: int, area: Rect2i, base: float) -> void:
	var groups: Dictionary[Array, Array] = {}
	for y: int in range(area.position.y, mini(area.end.y, grid.size.y + 1)):
		for x: int in range(area.position.x, mini(area.end.x, grid.size.x + 1)):
			for side: int in 2:
				var edge := Vector3i(x, y, side)
				var kind := grid.get_edge(level, edge)
				if kind == BuildGrid.EdgeKind.NONE:
					continue
				var mesh_name := "wall"
				if kind == BuildGrid.EdgeKind.DOOR:
					mesh_name = "door"
				elif kind == BuildGrid.EdgeKind.WINDOW:
					mesh_name = "window"
				_group(groups, mesh_name, 1 << _edge_class(level, edge), edge_transform(edge, base))
			var mask := 0
			for edge: Vector3i in [Vector3i(x, y, 0), Vector3i(x - 1, y, 0), Vector3i(x, y, 1), Vector3i(x, y - 1, 1)]:
				if grid.get_edge(level, edge) != BuildGrid.EdgeKind.NONE:
					mask |= 1 << _edge_class(level, edge)
			if mask != 0:
				_group(groups, "post", mask, Transform3D(Basis.IDENTITY, Vector3(x, base, y)))
	for group: Array in groups:
		var list: Array[Transform3D] = []
		list.assign(groups[group])
		for low: bool in [false, true]:
			var mesh_key := StringName(str(group[0]) + ("_low" if low else ""))
			var instance := _add_multimesh(root, _walls.meshes[mesh_key], list)
			instance.set_meta(&"mask", group[1])
			instance.set_meta(&"low", low)


static func _group(groups: Dictionary[Array, Array], mesh_name: String, mask: int, at: Transform3D) -> void:
	var key: Array = [mesh_name, mask]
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


static func edge_transform(edge: Vector3i, base: float) -> Transform3D:
	if edge.z == 0:
		return Transform3D(Basis.IDENTITY, Vector3(edge.x + 0.5, base, edge.y))
	return Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(edge.x, base, edge.y + 0.5))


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


static func _get_floor_mesh() -> PlaneMesh:
	if _floor_mesh == null:
		_floor_mesh = PlaneMesh.new()
		_floor_mesh.size = Vector2.ONE
		_floor_mesh.material = PixelTextures.material(PixelTextures.tiles(5), Color(0.74, 0.66, 0.55), false)
	return _floor_mesh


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
