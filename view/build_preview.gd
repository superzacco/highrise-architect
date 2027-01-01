class_name BuildPreview
extends Node3D
## Translucent blueprint of what the build tool is about to do, drawn in the active grid's space.

const OK := Color(0.2, 1.0, 0.35, 0.5)
const REFUSED := Color(1.0, 0.18, 0.12, 0.6)
## Nothing would change.
const NEUTRAL := Color(0.85, 0.88, 0.95, 0.4)

## Walls shown as about to be removed.
var marked_edges: Array[Vector3i] = []

## Edges waiting to be drawn: positions along a line, by [side, line, base, height, thickness, color].
var _edges: Dictionary[Array, Array] = {}
var _objects: ObjectMeshes
var _defs: Dictionary[StringName, ObjectDef]
var _material: StandardMaterial3D
var _boxes: MultiMeshInstance3D
var _ghosts: Array[MeshInstance3D] = []
var _ghost_count := 0
var _transforms: Array[Transform3D] = []
var _colors: Array[Color] = []
var _ghost_materials: Dictionary[Color, StandardMaterial3D] = {}


func setup(defs: Dictionary[StringName, ObjectDef], objects: ObjectMeshes) -> void:
	_defs = defs
	_objects = objects
	_material = _ghost_material(Color.WHITE)
	var box := BoxMesh.new()
	box.material = _material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = box
	_boxes = MultiMeshInstance3D.new()
	_boxes.multimesh = multimesh
	_boxes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_boxes)


func begin() -> void:
	_transforms.clear()
	_colors.clear()
	marked_edges.clear()
	_edges.clear()
	_ghost_count = 0


func add_box(center: Vector3, size: Vector3, ok: bool) -> void:
	add_tinted_box(center, size, OK if ok else REFUSED)


func add_tinted_box(center: Vector3, size: Vector3, color: Color) -> void:
	_transforms.append(Transform3D(Basis.from_scale(size), center))
	_colors.append(color)


func add_edge(edge: Vector3i, base: float, height: float, color: Color) -> void:
	_queue_edge(edge, base, height, 0.18, color)


## A red sleeve over a wall that is about to go.
func add_removed_edge(edge: Vector3i, base: float, height: float) -> void:
	marked_edges.append(edge)
	_queue_edge(edge, base, height, 0.2, REFUSED)


func _queue_edge(edge: Vector3i, base: float, height: float, thickness: float, color: Color) -> void:
	var line := edge.y if edge.z == Edges.NORTH else edge.x
	var key: Array = [edge.z, line, base, height, thickness, color]
	if not _edges.has(key):
		_edges[key] = []
	_edges[key].append(edge.x if edge.z == Edges.NORTH else edge.y)


## One box for each unbroken run: see-through boxes end to end would show a stripe at every joint.
func _draw_edges() -> void:
	for key: Array in _edges:
		var along: Array = _edges[key]
		along.sort()
		var first: int = along[0]
		var last := first
		for i: int in range(1, along.size() + 1):
			if i < along.size() and along[i] <= last + 1:
				last = along[i]
				continue
			var north: bool = key[0] == Edges.NORTH
			var length := (last - first + 1) * BuildGrid.CELL
			var middle := (first + last + 1) * 0.5 * BuildGrid.CELL
			var across: float = key[1] * BuildGrid.CELL
			var y: float = key[2] + key[3] * 0.5
			add_tinted_box(Vector3(middle, y, across) if north else Vector3(across, y, middle),
					Vector3(length, key[3], key[4]) if north else Vector3(key[4], key[3], length), key[5])
			if i < along.size():
				first = along[i]
				last = first


## A see-through copy of a piece of furniture, with its footprint and a marker on its front.
func add_object(def_id: StringName, footprint: Rect2i, turns: int, base: float, ok: bool) -> void:
	if _ghost_count == _ghosts.size():
		var ghost := MeshInstance3D.new()
		ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ghost)
		_ghosts.append(ghost)
	var mesh_instance := _ghosts[_ghost_count]
	_ghost_count += 1
	mesh_instance.mesh = _objects.get_mesh(_defs[def_id])
	mesh_instance.transform = GridView.object_transform(footprint, turns, base)
	mesh_instance.material_override = _tinted(OK if ok else REFUSED)

	var rect := BuildGrid.rect_of(footprint)
	var center := rect.get_center()
	add_box(Vector3(center.x, base + 0.04, center.y), Vector3(rect.size.x - 0.04, 0.03, rect.size.y - 0.04), ok)
	var front := Basis(Vector3.UP, -turns * PI * 0.5)
	var depth := _defs[def_id].size.y * BuildGrid.CELL
	for i: int in 3:
		var width := 0.5 - i * 0.18
		var at := front * Vector3(0.0, 0.0, depth * 0.5 + 0.1 + i * 0.1)
		var size := (front * Vector3(width, 0.04, 0.1)).abs()
		add_box(Vector3(center.x, base + 0.05, center.y) + at, size, ok)


func finish() -> void:
	_draw_edges()
	var multimesh := _boxes.multimesh
	multimesh.instance_count = _transforms.size()
	for i: int in _transforms.size():
		multimesh.set_instance_transform(i, _transforms[i])
		multimesh.set_instance_color(i, _colors[i])
	for i: int in _ghosts.size():
		_ghosts[i].visible = i < _ghost_count



func _tinted(color: Color) -> StandardMaterial3D:
	if not _ghost_materials.has(color):
		var mat := _ghost_material(Color(color.r, color.g, color.b, 0.7))
		mat.vertex_color_use_as_albedo = false
		_ghost_materials[color] = mat
	return _ghost_materials[color]


static func _ghost_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.render_priority = 1
	return mat
