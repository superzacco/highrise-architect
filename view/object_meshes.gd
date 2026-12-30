class_name ObjectMeshes
extends RefCounted
## Placeholder furniture, one shared mesh per definition. Each is centered on its footprint, stands
## on y = 0 and faces +Z. Replace a `_name` function (or return an imported mesh) to swap a model.

const METAL := Color(0.62, 0.64, 0.66)
const DARK := Color(0.16, 0.17, 0.2)
const LIGHT := Color(0.9, 0.9, 0.88)
const WOOD := Color(0.55, 0.37, 0.2)
const GOODS: Array[Color] = [
	Color(0.85, 0.2, 0.2), Color(0.95, 0.75, 0.1), Color(0.2, 0.55, 0.85),
	Color(0.3, 0.7, 0.3), Color(0.9, 0.45, 0.1), Color(0.6, 0.3, 0.7),
]

var _cache: Dictionary[StringName, ArrayMesh] = {}


func get_mesh(def: ObjectDef) -> ArrayMesh:
	if not _cache.has(def.id):
		_cache[def.id] = _build(def)
	return _cache[def.id]


func _build(def: ObjectDef) -> ArrayMesh:
	var k := MeshKit.new()
	var w := def.size.x - 0.12
	var d := def.size.y - 0.16
	var h := def.height
	var c := def.color
	match def.id:
		&"dry_shelf", &"toy_shelf", &"storage_rack":
			_shelf(k, w, d, h, c, def.id == &"toy_shelf")
		&"drinks_fridge":
			_fridge(k, w, d, h, c)
		&"freezer":
			_freezer(k, w, d, h, c)
		&"produce_bins", &"bargain_bin":
			_bins(k, w, d, h, c)
		&"bakery_case", &"glass_case":
			_case(k, w, d, h, c, def.id == &"glass_case")
		&"clothes_rack":
			_clothes(k, w, h)
		&"shoe_wall", &"tool_wall":
			_wall_display(k, w, d, h, c, def.id == &"tool_wall")
		&"electronics_table":
			_electronics(k, w, d, h, c)
		&"magazine_stand", &"impulse_rack":
			_stepped(k, w, d, h, c)
		&"furniture_display":
			_sofa(k, w, d, c)
		&"flower_stand":
			_flowers(k, w, d, c)
		&"vending_machine":
			_vending(k, w, d, h, c)
		&"coffee_machine":
			_coffee(k, w, d, h, c)
		&"till":
			_till(k, w, d, c)
		&"computer_desk":
			_desk(k, w, d, c)
		&"dumpster":
			_dumpster(k, w, d, h, c)
		_:
			k.slab(0.0, 0.0, 0.0, w, h, d, c)
	return k.commit()


static func _shelf(k: MeshKit, w: float, d: float, h: float, c: Color, stocked: bool) -> void:
	for x: float in [-w * 0.5 + 0.03, w * 0.5 - 0.03]:
		for z: float in [-d * 0.5 + 0.03, d * 0.5 - 0.03]:
			k.slab(x, 0.0, z, 0.06, h, 0.06, DARK)
	k.slab(0.0, 0.1, -d * 0.5 + 0.015, w - 0.08, h - 0.1, 0.03, METAL.darkened(0.25))
	for i: int in 4:
		var y := 0.12 + i * (h - 0.16) / 3.0
		# Upper boards are shallower, so every level shows from above.
		var depth := d * (1.0 - i * 0.17)
		var z := -d * 0.5 + depth * 0.5
		k.slab(0.0, y, z, w - 0.04, 0.04, depth, LIGHT.darkened(0.08))
		k.slab(0.0, y - 0.015, z + depth * 0.5, w - 0.04, 0.07, 0.02, c)
		if stocked and i < 3:
			for n: int in 6:
				var size := 0.12 + 0.03 * ((n + i) % 3)
				k.slab(-w * 0.5 + 0.2 + n * (w - 0.4) / 5.0, y + 0.04, z + depth * 0.2,
						size, size, size, GOODS[(n + i * 2) % GOODS.size()])


static func _fridge(k: MeshKit, w: float, d: float, h: float, c: Color) -> void:
	k.slab(0.0, 0.0, -d * 0.5 + 0.04, w, h, 0.08, c)
	for x: float in [-w * 0.5 + 0.035, w * 0.5 - 0.035]:
		k.slab(x, 0.0, 0.02, 0.07, h, d - 0.04, c)
	k.slab(0.0, 0.0, 0.02, w, 0.22, d - 0.04, DARK)
	k.slab(0.0, h - 0.22, 0.02, w, 0.22, d - 0.04, c.lightened(0.15))
	k.slab(0.0, h - 0.18, d * 0.5 + 0.005, w - 0.2, 0.13, 0.02, LIGHT)
	for i: int in 3:
		var y := 0.55 + i * 0.42
		k.slab(0.0, y, -0.03, w - 0.14, 0.03, d - 0.18, METAL)
	k.slab(0.0, 0.22, -d * 0.5 + 0.09, w - 0.14, h - 0.44, 0.02, LIGHT)
	k.glass(Vector3(0.0, h * 0.5, d * 0.5 - 0.01), Vector3(w - 0.14, h - 0.44, 0.02))
	k.slab(w * 0.5 - 0.13, h * 0.42, d * 0.5 + 0.03, 0.04, 0.5, 0.04, METAL)


static func _freezer(k: MeshKit, w: float, d: float, h: float, c: Color) -> void:
	k.slab(0.0, 0.0, 0.0, w, h - 0.3, d, LIGHT)
	k.slab(0.0, 0.18, d * 0.5 + 0.005, w, 0.16, 0.02, c)
	for x: float in [-w * 0.5 + 0.04, 0.0, w * 0.5 - 0.04]:
		k.slab(x, h - 0.3, 0.0, 0.08, 0.3, d, LIGHT)
	for z: float in [-d * 0.5 + 0.04, d * 0.5 - 0.04]:
		k.slab(0.0, h - 0.3, z, w, 0.3, 0.08, LIGHT)
	k.slab(0.0, h - 0.29, 0.0, w - 0.1, 0.02, d - 0.1, c)
	k.glass(Vector3(0.0, h, 0.0), Vector3(w - 0.1, 0.02, d - 0.1))


static func _bins(k: MeshKit, w: float, d: float, h: float, c: Color) -> void:
	var single := w < 1.0
	k.slab(0.0, 0.0, 0.0, w, h * 0.6, d, WOOD if not single else c)
	var columns := 2 if single else 5
	for i: int in columns:
		for j: int in 2:
			var x := -w * 0.5 + w * (i + 0.5) / columns
			var z := -d * 0.5 + d * (j + 0.5) / 2.0
			var tint := GOODS[(i * 2 + j) % GOODS.size()]
			k.slab(x, h * 0.6, z, w / columns - 0.07, 0.1 + 0.05 * ((i + j) % 3), d * 0.5 - 0.09, tint)
	for x: float in [-w * 0.5 + 0.02, w * 0.5 - 0.02]:
		k.slab(x, h * 0.6, 0.0, 0.04, 0.16, d, WOOD.darkened(0.2))
	for z: float in [-d * 0.5 + 0.02, 0.0, d * 0.5 - 0.02]:
		k.slab(0.0, h * 0.6, z, w, 0.16, 0.04, WOOD.darkened(0.2))
	if single:
		k.slab(0.0, h * 0.25, d * 0.5 + 0.01, w * 0.6, 0.22, 0.02, LIGHT)


static func _case(k: MeshKit, w: float, d: float, h: float, c: Color, locked: bool) -> void:
	var base := h * 0.5
	k.slab(0.0, 0.0, 0.0, w, base, d, DARK if locked else WOOD)
	k.slab(0.0, base, 0.0, w, 0.04, d, c)
	for n: int in 4:
		var x := -w * 0.5 + w * (n + 0.5) / 4.0
		var tint := c.lightened(0.3) if locked else Color(0.75, 0.48, 0.2)
		k.slab(x, base + 0.04, 0.0, w / 4.0 - 0.18, 0.14, d * 0.4, tint)
	for x: float in [-w * 0.5 + 0.02, w * 0.5 - 0.02]:
		for z: float in [-d * 0.5 + 0.02, d * 0.5 - 0.02]:
			k.slab(x, base, z, 0.04, h - base, 0.04, c)
	k.glass(Vector3(0.0, (base + h) * 0.5, 0.0), Vector3(w - 0.02, h - base - 0.02, d - 0.02))
	if locked:
		k.slab(0.0, base - 0.18, d * 0.5 + 0.02, 0.14, 0.14, 0.04, c)


static func _clothes(k: MeshKit, w: float, h: float) -> void:
	for x: float in [-w * 0.5 + 0.05, w * 0.5 - 0.05]:
		k.slab(x, 0.0, 0.0, 0.05, h, 0.05, METAL)
		k.slab(x, 0.0, 0.0, 0.07, 0.05, 0.6, METAL)
	k.slab(0.0, h - 0.05, 0.0, w, 0.05, 0.05, METAL)
	for n: int in 8:
		var x := -w * 0.5 + 0.22 + n * (w - 0.44) / 7.0
		var long := 0.65 + 0.12 * (n % 3)
		k.slab(x, h - 0.12 - long, 0.0, 0.11, long, 0.56, GOODS[n % GOODS.size()])


static func _wall_display(k: MeshKit, w: float, d: float, h: float, c: Color, tools: bool) -> void:
	k.slab(0.0, 0.0, -d * 0.5 + 0.05, w, h, 0.1, c.lightened(0.25) if tools else c)
	k.slab(0.0, h, -d * 0.5 + 0.08, w, 0.06, 0.16, DARK)
	k.slab(0.0, 0.0, 0.0, w, 0.18, d, DARK)
	if tools:
		for n: int in 5:
			var x := -w * 0.5 + w * (n + 0.5) / 5.0
			k.slab(x, 0.8, -d * 0.5 + 0.13, 0.05, 0.6, 0.05, WOOD)
			k.slab(x, 1.4, -d * 0.5 + 0.13, 0.22, 0.12, 0.07, METAL if n % 2 == 0 else DARK)
		k.slab(0.0, 0.18, 0.1, w * 0.8, 0.22, d * 0.45, Color(0.85, 0.15, 0.1))
		return
	for i: int in 3:
		var y := 0.55 + i * 0.45
		var depth := d * (0.55 - i * 0.1)
		k.slab(0.0, y, -d * 0.5 + depth * 0.5, w - 0.05, 0.04, depth, LIGHT)
		for n: int in 4:
			var x := -w * 0.5 + w * (n + 0.5) / 4.0
			k.slab(x, y + 0.04, -d * 0.5 + depth * 0.6, 0.26, 0.11, 0.16, GOODS[(n + i) % GOODS.size()])


static func _electronics(k: MeshKit, w: float, d: float, h: float, c: Color) -> void:
	var top := h * 0.75
	for x: float in [-w * 0.5 + 0.08, w * 0.5 - 0.08]:
		k.slab(x, 0.0, 0.0, 0.08, top, d - 0.1, DARK)
	k.slab(0.0, top, 0.0, w, 0.07, d, LIGHT)
	for n: int in 3:
		var x := -w * 0.5 + w * (n + 0.5) / 3.0
		k.slab(x, top + 0.07, -0.18, 0.1, 0.06, 0.08, DARK)
		k.slab(x, top + 0.13, -0.18, 0.46, 0.3, 0.05, DARK)
		k.slab(x, top + 0.16, -0.15, 0.4, 0.24, 0.01, c.lightened(0.45))
		k.slab(x, top + 0.07, 0.18, 0.18, 0.03, 0.26, c)


static func _stepped(k: MeshKit, w: float, d: float, h: float, c: Color) -> void:
	for x: float in [-w * 0.5 + 0.03, w * 0.5 - 0.03]:
		k.slab(x, 0.0, -d * 0.2, 0.06, h, d * 0.6, c.darkened(0.3))
	k.slab(0.0, 0.0, -d * 0.45, w, h, 0.05, c)
	for i: int in 3:
		var y := h * (0.75 - i * 0.25)
		var z := -d * 0.3 + i * d * 0.28
		k.slab(0.0, 0.0, z, w - 0.14, y - 0.02, 0.05, c.darkened(0.15))
		k.slab(0.0, y - 0.04, z + 0.05, w - 0.1, 0.04, d * 0.28, LIGHT)
		for n: int in 4:
			var x := -w * 0.5 + 0.16 + n * (w - 0.32) / 3.0
			k.slab(x, y, z + 0.05, 0.15, 0.13, 0.12, GOODS[(n + i * 3) % GOODS.size()])


static func _sofa(k: MeshKit, w: float, d: float, c: Color) -> void:
	k.slab(0.0, 0.0, 0.0, w, 0.08, d, Color(0.55, 0.2, 0.2))
	k.slab(0.0, 0.08, -0.35, 1.5, 0.35, 0.65, c)
	k.slab(0.0, 0.08, -0.62, 1.5, 0.9, 0.2, c.darkened(0.12))
	for x: float in [-0.8, 0.8]:
		k.slab(x, 0.08, -0.38, 0.16, 0.58, 0.72, c.darkened(0.2))
	k.slab(0.0, 0.08, 0.42, 0.85, 0.32, 0.45, WOOD)
	k.slab(0.2, 0.4, 0.42, 0.16, 0.16, 0.16, LIGHT)


static func _flowers(k: MeshKit, w: float, d: float, c: Color) -> void:
	k.slab(0.0, 0.0, -0.15, w, 0.45, d * 0.45, WOOD)
	for n: int in 6:
		var x := -w * 0.5 + 0.15 + (n % 3) * (w - 0.3) / 2.0
		var back := n < 3
		var z := -0.17 if back else 0.22
		var y := 0.45 if back else 0.0
		k.slab(x, y, z, 0.2, 0.26, 0.2, METAL)
		k.slab(x, y + 0.26, z, 0.05, 0.2, 0.05, Color(0.2, 0.5, 0.2))
		var petals := c if n % 2 == 0 else GOODS[n % GOODS.size()]
		k.slab(x, y + 0.42, z, 0.24, 0.14, 0.24, petals)


static func _vending(k: MeshKit, w: float, d: float, h: float, c: Color) -> void:
	k.slab(0.0, 0.0, -0.03, w, h, d - 0.06, c)
	k.slab(-0.11, 0.6, d * 0.5 - 0.055, w - 0.38, 1.2, 0.02, DARK)
	for i: int in 4:
		for n: int in 3:
			k.slab(-0.29 + n * 0.18, 0.7 + i * 0.27, d * 0.5 - 0.035, 0.11, 0.16, 0.02, GOODS[(n + i) % GOODS.size()])
	k.slab(w * 0.5 - 0.13, 0.9, d * 0.5 - 0.05, 0.16, 0.5, 0.03, LIGHT)
	k.slab(-0.11, 0.2, d * 0.5 - 0.05, w - 0.45, 0.2, 0.03, DARK)


static func _coffee(k: MeshKit, w: float, d: float, h: float, c: Color) -> void:
	k.slab(0.0, 0.0, -0.05, w, 0.9, d - 0.1, LIGHT)
	k.slab(0.0, 0.9, -0.05, w, 0.04, d - 0.06, WOOD)
	k.slab(0.0, 0.94, -0.22, w * 0.7, h - 0.94, d * 0.4, c)
	k.slab(0.0, h - 0.18, 0.02, w * 0.7, 0.18, d * 0.3, c)
	k.slab(0.0, 1.22, -0.04, w * 0.5, 0.06, 0.04, METAL)
	k.slab(0.0, 0.94, 0.08, 0.1, 0.12, 0.1, LIGHT)
	k.slab(0.28, 0.94, 0.15, 0.12, 0.22, 0.12, Color(0.85, 0.2, 0.2))


static func _till(k: MeshKit, w: float, d: float, c: Color) -> void:
	k.slab(0.0, 0.0, 0.0, w, 0.9, d * 0.75, c)
	k.slab(0.0, 0.9, 0.0, w + 0.04, 0.07, d * 0.85, WOOD)
	k.slab(-0.35, 0.97, 0.0, 0.7, 0.015, 0.4, DARK)
	k.slab(0.45, 0.97, -0.05, 0.42, 0.17, 0.36, METAL)
	k.slab(0.45, 1.14, -0.17, 0.3, 0.22, 0.05, DARK)
	k.slab(0.45, 1.17, -0.14, 0.24, 0.16, 0.01, Color(0.45, 0.95, 0.55))


static func _desk(k: MeshKit, w: float, d: float, c: Color) -> void:
	for x: float in [-w * 0.5 + 0.05, w * 0.5 - 0.05]:
		k.slab(x, 0.0, -0.1, 0.07, 0.72, d * 0.7, c.darkened(0.25))
	k.slab(0.0, 0.72, -0.1, w, 0.06, d * 0.72, c)
	k.slab(-0.2, 0.78, -0.25, 0.12, 0.1, 0.1, DARK)
	k.slab(-0.2, 0.86, -0.25, 0.58, 0.38, 0.07, LIGHT.darkened(0.15))
	k.slab(-0.2, 0.9, -0.21, 0.48, 0.3, 0.01, Color(0.3, 0.85, 0.75))
	k.slab(-0.2, 0.78, 0.03, 0.46, 0.03, 0.18, DARK)
	k.slab(0.5, 0.78, -0.1, 0.34, 0.1, 0.26, LIGHT)
	k.slab(0.0, 0.0, 0.34, 0.12, 0.42, 0.12, DARK)
	k.slab(0.0, 0.42, 0.34, 0.42, 0.08, 0.24, Color(0.25, 0.3, 0.55))


static func _dumpster(k: MeshKit, w: float, d: float, h: float, c: Color) -> void:
	k.slab(0.0, 0.12, 0.0, w, h - 0.22, d, c)
	for x: float in [-w * 0.25, w * 0.25]:
		k.slab(x, h - 0.1, 0.0, w * 0.5 - 0.04, 0.09, d + 0.06, c.darkened(0.35))
		k.slab(x, h - 0.01, d * 0.35, 0.3, 0.05, 0.05, DARK)
	k.slab(0.0, 0.75, d * 0.5 + 0.015, w, 0.1, 0.03, c.lightened(0.2))
	for x: float in [-w * 0.4, w * 0.4]:
		for z: float in [-d * 0.35, d * 0.35]:
			k.slab(x, 0.0, z, 0.12, 0.12, 0.12, DARK)
