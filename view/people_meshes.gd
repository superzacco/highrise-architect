class_name PeopleMeshes
extends RefCounted
## The one shape every person is drawn with: boxes for legs, body, arms and head, and a basket with
## up to three goods in the right hand. Standing on y = 0, facing +Z. Each vertex says in UV which
## limb it belongs to (x) and which color it takes (y), and the shader of PeopleView does the rest.
## Swap this for a model by keeping those two numbers.

enum Limb { BODY, LEG_LEFT, LEG_RIGHT, ARM_LEFT, ARM_RIGHT, BASKET }
enum Paint { SKIN, SHIRT, TROUSERS, SHOES, BASKET, GOODS_1, GOODS_2, GOODS_3 }

## Heights the shader turns the limbs around.
const HIP := 0.8
const SHOULDER := 1.36

static var _mesh: ArrayMesh


static func person() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# +X is the person's left, as they face +Z.
	for side: int in [1, -1]:
		var leg := Limb.LEG_LEFT if side > 0 else Limb.LEG_RIGHT
		_box(st, Vector3(0.11 * side, 0.45, 0.0), Vector3(0.17, 0.72, 0.18), leg, Paint.TROUSERS)
		_box(st, Vector3(0.11 * side, 0.045, 0.03), Vector3(0.18, 0.09, 0.26), leg, Paint.SHOES)
		var arm := Limb.ARM_LEFT if side > 0 else Limb.ARM_RIGHT
		_box(st, Vector3(0.295 * side, 1.16, 0.0), Vector3(0.11, 0.42, 0.14), arm, Paint.SHIRT)
		_box(st, Vector3(0.295 * side, 0.86, 0.0), Vector3(0.095, 0.18, 0.11), arm, Paint.SKIN)
	_box(st, Vector3(0.0, 1.12, 0.0), Vector3(0.46, 0.64, 0.25), Limb.BODY, Paint.SHIRT)
	_box(st, Vector3(0.0, 1.6, 0.0), Vector3(0.29, 0.29, 0.28), Limb.BODY, Paint.SKIN)
	# Shows which way they face.
	_box(st, Vector3(0.0, 1.57, 0.165), Vector3(0.07, 0.07, 0.05), Limb.BODY, Paint.SKIN)

	# The basket: a tray with a handle, hanging from the right hand.
	_box(st, Vector3(-0.38, 0.6, 0.04), Vector3(0.26, 0.15, 0.32), Limb.BASKET, Paint.BASKET)
	for z: float in [-0.1, 0.18]:
		_box(st, Vector3(-0.34, 0.73, z), Vector3(0.03, 0.14, 0.03), Limb.BASKET, Paint.BASKET)
	_box(st, Vector3(-0.34, 0.8, 0.04), Vector3(0.035, 0.03, 0.31), Limb.BASKET, Paint.BASKET)
	_box(st, Vector3(-0.41, 0.73, 0.1), Vector3(0.13, 0.14, 0.1), Limb.BASKET, Paint.GOODS_1)
	_box(st, Vector3(-0.42, 0.72, -0.04), Vector3(0.1, 0.12, 0.11), Limb.BASKET, Paint.GOODS_2)
	_box(st, Vector3(-0.32, 0.71, 0.03), Vector3(0.09, 0.1, 0.09), Limb.BASKET, Paint.GOODS_3)
	_mesh = st.commit()
	return _mesh


static func _box(st: SurfaceTool, center: Vector3, size: Vector3, limb: Limb, paint: Paint) -> void:
	var half := size * 0.5
	for face: Array in [
		[Vector3.RIGHT, Vector3.FORWARD, Vector3.UP],
		[Vector3.LEFT, Vector3.BACK, Vector3.UP],
		[Vector3.UP, Vector3.RIGHT, Vector3.FORWARD],
		[Vector3.DOWN, Vector3.RIGHT, Vector3.BACK],
		[Vector3.BACK, Vector3.RIGHT, Vector3.UP],
		[Vector3.FORWARD, Vector3.LEFT, Vector3.UP],
	]:
		var n: Vector3 = face[0]
		var u: Vector3 = face[1] * half
		var v: Vector3 = face[2] * half
		var c: Vector3 = center + n * half
		var corners: Array[Vector3] = [c - u - v, c - u + v, c + u + v, c + u - v]
		for i: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(n)
			st.set_uv(Vector2(limb, paint))
			st.add_vertex(corners[i])
