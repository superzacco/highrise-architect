class_name MeshKit
extends RefCounted
## Builds one mesh out of colored boxes. Solid boxes and glass boxes become separate surfaces.

static var _solid_material: StandardMaterial3D
static var _glass_material: StandardMaterial3D

## Applied to every box added from now on. Quarter turns and moves only, as boxes stay boxes.
var transform := Transform3D.IDENTITY

var _solid := SurfaceTool.new()
var _glass := SurfaceTool.new()
var _solid_count := 0
var _glass_count := 0
## Boxes with a material of their own, and how many vertices each holds.
var _extra: Dictionary[Material, SurfaceTool] = {}
var _extra_count: Dictionary[Material, int] = {}


func _init() -> void:
	_solid.begin(Mesh.PRIMITIVE_TRIANGLES)
	_glass.begin(Mesh.PRIMITIVE_TRIANGLES)


static func solid_material() -> StandardMaterial3D:
	if _solid_material == null:
		_solid_material = PixelTextures.material(PixelTextures.noise(11, 0.91, 1.0))
	return _solid_material


static func glass_material() -> StandardMaterial3D:
	if _glass_material == null:
		_glass_material = StandardMaterial3D.new()
		_glass_material.albedo_color = Color(0.62, 0.84, 0.95, 0.28)
		_glass_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass_material.roughness = 0.1
		_glass_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _glass_material


## Box from its center and full size.
func box(center: Vector3, size: Vector3, color: Color, material: Material = null) -> void:
	center = transform * center
	size = (transform.basis * size).abs()
	if material == null or material == solid_material():
		_add(_solid, _solid_count, center, size, color)
		_solid_count += 24
		return
	if not _extra.has(material):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_extra[material] = st
		_extra_count[material] = 0
	_add(_extra[material], _extra_count[material], center, size, color)
	_extra_count[material] += 24


func glass(center: Vector3, size: Vector3) -> void:
	_add(_glass, _glass_count, transform * center, (transform.basis * size).abs(), Color.WHITE)
	_glass_count += 24


## Box standing on height `bottom`, placed by x and z.
func slab(x: float, bottom: float, z: float, width: float, height: float, depth: float, color: Color,
		material: Material = null) -> void:
	box(Vector3(x, bottom + height * 0.5, z), Vector3(width, height, depth), color, material)


func commit() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if _solid_count > 0:
		_solid.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, solid_material())
	for material: Material in _extra:
		_extra[material].commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	if _glass_count > 0:
		_glass.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, glass_material())
	return mesh


static func _add(st: SurfaceTool, base: int, center: Vector3, size: Vector3, color: Color) -> void:
	var half := size * 0.5
	# Normal, then the two axes of the face with u x v = normal.
	var faces: Array[Array] = [
		[Vector3.RIGHT, Vector3.FORWARD, Vector3.UP],
		[Vector3.LEFT, Vector3.BACK, Vector3.UP],
		[Vector3.UP, Vector3.RIGHT, Vector3.FORWARD],
		[Vector3.DOWN, Vector3.RIGHT, Vector3.BACK],
		[Vector3.BACK, Vector3.RIGHT, Vector3.UP],
		[Vector3.FORWARD, Vector3.LEFT, Vector3.UP],
	]
	var index := base
	for face: Array in faces:
		var n: Vector3 = face[0]
		var u: Vector3 = face[1] * half
		var v: Vector3 = face[2] * half
		var c: Vector3 = center + n * half
		for point: Vector3 in [c - u - v, c - u + v, c + u + v, c + u - v]:
			st.set_color(color)
			st.set_normal(n)
			st.add_vertex(point)
		for offset: int in [0, 1, 2, 0, 2, 3]:
			st.add_index(index + offset)
		index += 4
