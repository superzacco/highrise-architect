class_name GoodsMeshes
extends RefCounted
## Goods on displays and the boxes they come in. Every kind of display has a list of slots, filled in
## order as units rise, and one item shape drawn in all of them with a MultiMesh. Items are 1 x 1 x 1
## standing on y = 0, scaled by their slot, and tinted with the product's color.

enum Shape { PACK, CAN, BALL, GARMENT, CHAIR, FLOWER, TABLE, LAMP, HAMMER, SCREWS, TAPE,
		WATCH, PERFUME, CAMERA, HEADPHONES, BATTERIES, PHONE }

## Products that don't look like the rest of their display. The others use the display's shape.
const PRODUCT_SHAPES: Dictionary[StringName, Shape] = {
	&"chair": Shape.CHAIR, &"side_table": Shape.TABLE, &"lamp": Shape.LAMP,
	&"hammer": Shape.HAMMER, &"screws": Shape.SCREWS, &"duct_tape": Shape.TAPE,
	&"watch": Shape.WATCH, &"perfume": Shape.PERFUME, &"camera": Shape.CAMERA,
	&"headphones": Shape.HEADPHONES, &"batteries": Shape.BATTERIES, &"smartphone": Shape.PHONE,
}

const BOX := Vector3(0.44, 0.34, 0.44)
const CARDBOARD := Color(0.72, 0.55, 0.33)

static var _items: Dictionary[int, ArrayMesh] = {}
static var _box_body: ArrayMesh
static var _box_label: ArrayMesh


class Layout:
	extends RefCounted
	var shape := Shape.PACK
	## In the display's own space: centered on its footprint, facing +Z.
	var slots: Array[Transform3D] = []


## How many slots show goods: none when empty, at least one with any unit, all when full.
static func shown(units: int, capacity: int, slots: int) -> int:
	if units <= 0 or capacity <= 0:
		return 0
	return clampi(ceili(float(units) * slots / capacity), 1, slots)


static func layout(def: ObjectDef) -> Layout:
	var made := Layout.new()
	var w := def.size.x * BuildGrid.CELL - 0.12
	var d := def.size.y * BuildGrid.CELL - 0.16
	var h := def.height
	match def.id:
		&"dry_shelf", &"toy_shelf":
			var columns := 8 if def.id == &"dry_shelf" else 7
			var tall := 0.3 if def.id == &"dry_shelf" else 0.24
			for i: int in 3:
				var depth := d * (1.0 - i * 0.17)
				_row(made, columns, w - 0.16, 0.12 + i * (h - 0.16) / 3.0 + 0.04, -d * 0.5 + depth * 0.5,
						Vector3((w - 0.16) / columns * 0.82, tall, depth * 0.75))
		&"drinks_fridge":
			made.shape = Shape.CAN
			for i: int in 3:
				for z: float in [0.14, -0.1]:
					_row(made, 5, w - 0.16, 0.58 + i * 0.42, z, Vector3(0.11, 0.28, 0.11))
		&"freezer":
			# Back row first, so that half full doesn't look full from above.
			for z: float in [-0.18, 0.18]:
				for layer: int in 2:
					_row(made, 5, w - 0.16, h - 0.27 + layer * 0.11, z, Vector3(0.3, 0.1, 0.3))
		&"produce_bins":
			made.shape = Shape.BALL
			for z: int in 4:
				_row(made, 10, w - 0.06, h * 0.6 + 0.08, 0.28 - z * 0.19, Vector3(0.16, 0.15, 0.16))
		&"bargain_bin":
			for layer: int in 2:
				for z: int in 4:
					for x: int in 4:
						var n := layer * 16 + z * 4 + x
						var at := Vector3((x - 1.5) * (w - 0.1) / 4.0, h * 0.6 + 0.1 + layer * 0.08, (1.5 - z) * (d - 0.1) / 4.0)
						made.slots.append(Transform3D(Basis(Vector3.UP, (n % 5 - 2) * 0.35) * Basis.from_scale(
								Vector3(0.17, 0.09, 0.13)), at))
		&"bakery_case":
			made.shape = Shape.BALL
			for z: float in [0.17, -0.17]:
				_row(made, 10, w - 0.1, h * 0.5 + 0.04, z, Vector3(0.14, 0.12, 0.24))
		&"glass_case":
			for z: float in [0.16, -0.16]:
				_row(made, 4, w - 0.1, h * 0.5 + 0.04, z, Vector3(0.2, 0.18, 0.16))
		&"clothes_rack":
			made.shape = Shape.GARMENT
			_row(made, 16, w - 0.2, h - 0.93, 0.0, Vector3(0.08, 0.82, 0.54))
		&"electronics_table":
			for z: float in [0.17, -0.17]:
				_row(made, 5, w - 0.08, h * 0.75 + 0.07, z, Vector3(0.22, 0.16, 0.18))
		&"magazine_stand":
			for i: int in 3:
				_row(made, 7, w - 0.1, h * (0.75 - i * 0.25), -d * 0.3 + i * d * 0.28 + 0.05, Vector3(0.09, 0.22, 0.03))
		&"impulse_rack":
			for i: int in 3:
				var z := -d * 0.3 + i * d * 0.28 + 0.05
				for back: float in [0.06, -0.06]:
					_row(made, 5, w - 0.1, h * (0.75 - i * 0.25), z + back, Vector3(0.13, 0.11, 0.1))
		&"furniture_display":
			made.shape = Shape.CHAIR
			for z: float in [0.45, -0.45]:
				_row(made, 2, w, 0.08, z, Vector3(0.55, 0.9, 0.55))
		&"flower_stand":
			made.shape = Shape.FLOWER
			for stem: int in 2:
				for n: int in 6:
					var back := n < 3
					var at := Vector3(-w * 0.5 + 0.15 + (n % 3) * (w - 0.3) / 2.0 + (stem - 0.5) * 0.11,
							0.71 if back else 0.26, -0.17 if back else 0.22)
					made.slots.append(Transform3D(Basis.from_scale(Vector3(0.14, 0.36 - stem * 0.05, 0.14)), at))
		&"shoe_wall":
			for i: int in 3:
				var depth := (d - 0.1) * (0.85 - i * 0.15)
				_row(made, 4, w - 0.1, 0.59 + i * 0.45, -d * 0.5 + 0.1 + depth * 0.5, Vector3(0.3, 0.14, depth))
		&"tool_wall":
			for i: int in 2:
				_row(made, 8, w - 0.1, 0.55 + i * 0.6, -d * 0.5 + 0.14, Vector3(0.14, 0.4, 0.08))
		&"vending_machine":
			made.shape = Shape.CAN
			for i: int in 5:
				for n: int in 4:
					made.slots.append(Transform3D(Basis.from_scale(Vector3(0.09, 0.16, 0.05)),
							Vector3(-0.29 + n * 0.12, 0.66 + i * 0.23, d * 0.5 - 0.02)))
		&"coffee_machine":
			made.shape = Shape.CAN
			for z: float in [0.1, 0.26]:
				for layer: int in 2:
					_row(made, 5, w - 0.16, 0.94 + layer * 0.11, z, Vector3(0.1, 0.1, 0.1))
		_:
			_row(made, 6, w - 0.1, h, 0.0, Vector3(0.14, 0.14, 0.14))
	return made


## Slots side by side along x, centered, over this span.
static func _row(made: Layout, columns: int, span: float, y: float, z: float, size: Vector3) -> void:
	for i: int in columns:
		made.slots.append(Transform3D(Basis.from_scale(size), Vector3(-span * 0.5 + span * (i + 0.5) / columns, y, z)))


## The shape to draw a product with, on a display whose own shape is `usual`.
static func shape_of(product_id: StringName, usual: Shape) -> Shape:
	return PRODUCT_SHAPES.get(product_id, usual)


static func item(shape: Shape) -> ArrayMesh:
	if not _items.has(shape):
		var k := MeshKit.new()
		# Vertex colors are multiplied by the product's color, so gray means a darker shade of it.
		var full := Color.WHITE
		var dark := Color(0.55, 0.55, 0.55)
		match shape:
			Shape.PACK:
				k.slab(0.0, 0.0, 0.0, 1.0, 1.0, 1.0, full)
				k.slab(0.0, 0.35, 0.0, 1.03, 0.2, 1.03, dark)
				_items[shape] = k.commit()
			Shape.GARMENT:
				k.slab(0.0, 0.0, 0.0, 0.8, 0.8, 0.8, full)
				k.slab(0.0, 0.66, 0.0, 1.0, 0.2, 1.0, full.darkened(0.15))
				k.slab(0.0, 0.86, 0.0, 0.25, 0.14, 0.1, dark)
				_items[shape] = k.commit()
			Shape.CHAIR:
				for x: float in [-0.38, 0.38]:
					for z: float in [-0.38, 0.38]:
						k.slab(x, 0.0, z, 0.12, 0.42, 0.12, dark)
				k.slab(0.0, 0.42, 0.0, 0.92, 0.12, 0.92, full)
				k.slab(0.0, 0.54, -0.39, 0.92, 0.46, 0.14, full)
				_items[shape] = k.commit()
			Shape.FLOWER:
				k.slab(0.0, 0.0, 0.0, 0.2, 0.7, 0.2, Color(0.35, 0.6, 0.35))
				k.slab(0.0, 0.66, 0.0, 1.0, 0.34, 1.0, full)
				_items[shape] = k.commit()
			Shape.TABLE:
				k.slab(0.0, 0.0, 0.0, 0.5, 0.06, 0.5, dark)
				k.slab(0.0, 0.06, 0.0, 0.14, 0.46, 0.14, dark)
				k.slab(0.0, 0.52, 0.0, 1.0, 0.1, 1.0, full)
				_items[shape] = k.commit()
			Shape.LAMP:
				k.slab(0.0, 0.0, 0.0, 0.45, 0.05, 0.45, dark)
				k.slab(0.0, 0.05, 0.0, 0.08, 0.65, 0.08, dark)
				k.slab(0.0, 0.66, 0.0, 0.75, 0.18, 0.75, full)
				k.slab(0.0, 0.84, 0.0, 0.5, 0.16, 0.5, full)
				_items[shape] = k.commit()
			Shape.HAMMER:
				k.slab(0.0, 0.0, 0.0, 0.3, 0.8, 0.6, full)
				k.slab(0.0, 0.76, 0.0, 1.0, 0.24, 1.0, dark)
				_items[shape] = k.commit()
			Shape.SCREWS:
				# A bag on a header card, with screws showing on it.
				k.slab(0.0, 0.1, 0.0, 1.0, 0.55, 0.7, full)
				k.slab(0.0, 0.65, -0.1, 1.0, 0.2, 0.3, dark)
				for x: float in [-0.28, 0.0, 0.28]:
					k.slab(x, 0.18, 0.4, 0.09, 0.3, 0.1, Color(0.35, 0.35, 0.35))
					k.slab(x, 0.48, 0.4, 0.2, 0.08, 0.1, Color(0.35, 0.35, 0.35))
				_items[shape] = k.commit()
			Shape.TAPE:
				for y: float in [0.3, 0.62]:
					k.slab(0.0, y, 0.0, 0.7, 0.14, 1.0, full)
				for x: float in [-0.38, 0.38]:
					k.slab(x, 0.38, 0.0, 0.26, 0.3, 1.0, full)
				_items[shape] = k.commit()
			Shape.WATCH:
				k.slab(0.0, 0.0, 0.0, 0.3, 0.12, 1.0, dark)
				k.slab(0.0, 0.1, 0.0, 0.62, 0.2, 0.62, full)
				k.slab(0.0, 0.3, 0.0, 0.44, 0.03, 0.44, Color.WHITE)
				_items[shape] = k.commit()
			Shape.PERFUME:
				k.slab(0.0, 0.0, 0.0, 0.6, 0.62, 0.45, full)
				k.slab(0.0, 0.62, 0.0, 0.2, 0.14, 0.2, Color.WHITE)
				k.slab(0.0, 0.76, 0.0, 0.34, 0.24, 0.34, dark)
				_items[shape] = k.commit()
			Shape.CAMERA:
				k.slab(0.0, 0.0, -0.15, 1.0, 0.6, 0.5, full)
				k.slab(-0.22, 0.6, -0.15, 0.3, 0.18, 0.4, dark)
				k.slab(0.08, 0.08, 0.25, 0.45, 0.45, 0.4, dark)
				_items[shape] = k.commit()
			Shape.HEADPHONES:
				for x: float in [-0.36, 0.36]:
					k.slab(x, 0.0, 0.0, 0.28, 0.5, 0.65, full)
					k.slab(x, 0.5, 0.0, 0.12, 0.35, 0.18, dark)
				k.slab(0.0, 0.82, 0.0, 0.84, 0.16, 0.18, dark)
				_items[shape] = k.commit()
			Shape.BATTERIES:
				for x: float in [-0.33, 0.0, 0.33]:
					k.slab(x, 0.0, 0.0, 0.26, 0.82, 0.4, full)
					k.slab(x, 0.3, 0.0, 0.27, 0.2, 0.41, dark)
					k.slab(x, 0.82, 0.0, 0.1, 0.1, 0.16, Color.WHITE)
				_items[shape] = k.commit()
			Shape.PHONE:
				k.slab(0.0, 0.0, 0.0, 0.56, 0.14, 1.0, full)
				k.slab(0.0, 0.14, 0.0, 0.46, 0.03, 0.86, Color(0.25, 0.25, 0.3))
				_items[shape] = k.commit()
			Shape.CAN:
				var can := CylinderMesh.new()
				can.top_radius = 0.5
				can.bottom_radius = 0.5
				can.height = 1.0
				can.radial_segments = 8
				can.rings = 0
				_items[shape] = _standing(can)
			Shape.BALL:
				var ball := SphereMesh.new()
				ball.radius = 0.5
				ball.height = 1.0
				ball.radial_segments = 8
				ball.rings = 4
				_items[shape] = _standing(ball)
	return _items[shape]


## A primitive moved up to stand on y = 0, in the material the other shapes use.
static func _standing(mesh: PrimitiveMesh) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.append_from(mesh, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.5, 0.0)))
	var made := st.commit()
	made.surface_set_material(0, MeshKit.solid_material())
	return made


## The tint of a box of this product.
static func box_color(product: ProductDef) -> Color:
	return product.color.lerp(CARDBOARD, 0.2)


## The cardboard itself, to be tinted. Stands on y = 0, label side toward +Z.
static func box_body() -> ArrayMesh:
	if _box_body == null:
		var k := MeshKit.new()
		k.slab(0.0, 0.0, 0.0, BOX.x, BOX.y - 0.015, BOX.z, Color.WHITE)
		# Two flaps with a seam between them.
		for x: float in [-BOX.x * 0.25, BOX.x * 0.25]:
			k.slab(x, BOX.y - 0.015, 0.0, BOX.x * 0.5 - 0.006, 0.015, BOX.z, Color(0.82, 0.82, 0.82))
		_box_body = k.commit()
	return _box_body


## What is not tinted: a white label on the front and tape over the top.
static func box_label() -> ArrayMesh:
	if _box_label == null:
		var k := MeshKit.new()
		var tape := Color(0.45, 0.33, 0.18)
		k.slab(0.0, BOX.y - 0.001, 0.0, 0.07, 0.004, BOX.z + 0.004, tape)
		k.box(Vector3(0.0, BOX.y * 0.45, BOX.z * 0.5 + 0.003), Vector3(BOX.x * 0.68, BOX.y * 0.55, 0.006), Color(0.97, 0.96, 0.92))
		for i: int in 2:
			k.box(Vector3(-0.02 * i, BOX.y * (0.56 - i * 0.2), BOX.z * 0.5 + 0.007),
					Vector3(BOX.x * (0.5 - i * 0.14), 0.025, 0.004), Color(0.15, 0.15, 0.18))
		_box_label = k.commit()
	return _box_label
