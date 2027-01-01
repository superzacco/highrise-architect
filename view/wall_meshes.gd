class_name WallMeshes
extends RefCounted
## What every wall, door and window looks like, written into the caller's MeshKit, and the floor
## materials. The kit is in grid space, so patterns run on from one half meter to the next.

const HEIGHT := BuildGrid.LEVEL_HEIGHT
const LOW := 0.3
const THICK := SimTuning.WALL_THICKNESS
const DOOR_HEIGHT := 2.2
const SILL := 0.9
const HEAD := 2.2
const SHOP_SILL := 0.4
const SHOP_HEAD := 2.45
## Doors and windows that open by themselves. Looks only.
const SLIDING: StringName = &"sliding_door"
## Meters of floor that one texture covers.
const FLOOR_REPEAT := 1.0
const PLASTER_CAP := Color(0.36, 0.27, 0.22)
const HALF_CAP := Color(0.5, 0.3, 0.17)
const METAL := Color(0.45, 0.49, 0.55)
const GLASS_EDGE := Color(0.45, 0.75, 0.9)
const SIGN := Color(1.0, 0.82, 0.1)
const SIGN_DARK := Color(0.12, 0.12, 0.14)

var structures: Dictionary[StringName, StructureDef] = {}

var _cache: Dictionary[StringName, ArrayMesh] = {}
var _floors: Dictionary[StringName, StandardMaterial3D] = {}
var _materials: Dictionary[StringName, StandardMaterial3D] = {}


func _init(defs: Dictionary[StringName, StructureDef] = {}) -> void:
	structures = defs
	if structures.is_empty():
		for def: StructureDef in StructureDef.load_all():
			structures[def.id] = def


## Height a wall of this type stands at.
func full_height(wall_id: StringName) -> float:
	var def: StructureDef = structures.get(wall_id)
	return def.height if def != null and def.height > 0.0 else HEIGHT


## Height it is drawn at. Cutting a wall away never makes it taller.
func shown_height(wall_id: StringName, low: bool) -> float:
	return minf(full_height(wall_id), LOW) if low else full_height(wall_id)


## A stretch of plain wall along the kit's X axis, centered on its origin.
func wall(kit: MeshKit, wall_id: StringName, low: bool, length: float) -> void:
	var def: StructureDef = structures[wall_id]
	var height := shown_height(wall_id, low)
	if def.height > 0.0 and not low:
		_half_wall(kit, def, length, height)
		return
	_infill(kit, def, 0.0, length, 0.0, height, true)
	if def.see_through and def.height == 0.0 and not low:
		kit.slab(0.0, 0.0, 0.0, length, 0.12, THICK, METAL)


## The piece where walls end, turn or meet. `thin` hides it inside a taller post on the same corner.
func post(kit: MeshKit, wall_id: StringName, low: bool, thin: bool = false) -> void:
	var def: StructureDef = structures[wall_id]
	var width := THICK - 0.004 if thin else THICK
	var height := shown_height(wall_id, low)
	if def.height > 0.0 and not low:
		# Square, so that a free end has as wide a cap as the wall running into it from either way.
		# The cap stands a hair higher, to lie cleanly over the wall's.
		kit.slab(0.0, 0.0, 0.0, width, height - 0.08, width, def.color, _wall_material(wall_id))
		kit.slab(0.0, height - 0.08, 0.0, width + 0.08, 0.082, width + 0.08, HALF_CAP)
	elif def.see_through and def.height == 0.0:
		kit.slab(0.0, 0.0, 0.0, width, height - 0.04, width, METAL)
		kit.slab(0.0, height - 0.04, 0.0, width, 0.04, width, GLASS_EDGE)
	else:
		kit.slab(0.0, 0.0, 0.0, width, height - 0.04, width, def.color, _wall_material(wall_id))
		kit.slab(0.0, height - 0.04, 0.0, width, 0.04, width, _cap_color(def))


## A door or window with the wall around it, given the wall type of each edge it covers. It runs
## along the kit's X axis, centered on the whole run, so nothing stands in the middle of it.
func opening(kit: MeshKit, opening_id: StringName, wall_ids: PackedStringArray, low: bool) -> void:
	var def: StructureDef = structures[opening_id]
	var around: Array[StructureDef] = []
	for wall_id: String in wall_ids:
		around.append(structures[StringName(wall_id)])
	var span := def.width * BuildGrid.CELL - THICK
	var height := shown_height(around[0].id, low)
	if def.kind == StructureDef.Kind.WINDOW:
		_window(kit, def, around, span, height)
	else:
		_door(kit, def, around, span, height)


## How many edges the widest door or window covers.
func widest_opening() -> int:
	var widest := 1
	for def: StructureDef in structures.values():
		widest = maxi(widest, def.width)
	return widest


## The wall around an opening, split where one edge's wall ends and the next begins.
func _around(kit: MeshKit, walls: Array[StructureDef], span: float, bottom: float, top: float,
		capped: bool) -> void:
	for i: int in walls.size():
		var from := maxf((i - walls.size() * 0.5) * BuildGrid.CELL, -span * 0.5)
		var to := minf((i + 1 - walls.size() * 0.5) * BuildGrid.CELL, span * 0.5)
		_infill(kit, walls[i], (from + to) * 0.5, to - from, bottom, top, capped)


## One leaf of a sliding door
func panel(low: bool) -> ArrayMesh:
	var key := StringName("panel %s" % low)
	if not _cache.has(key):
		var kit := MeshKit.new()
		var width := panel_width()
		var height := LOW if low else DOOR_HEIGHT
		for x: float in [-width * 0.5 + 0.025, width * 0.5 - 0.025]:
			kit.slab(x, 0.02, 0.0, 0.05, height - 0.02, 0.045, METAL.lightened(0.45))
		kit.slab(0.0, 0.02, 0.0, width, 0.08, 0.045, METAL.lightened(0.45))
		kit.slab(0.0, height - 0.08, 0.0, width, 0.08, 0.045, METAL.lightened(0.45))
		if not low:
			kit.slab(0.0, 1.05, 0.0, width - 0.1, 0.07, 0.047, GLASS_EDGE)
			kit.glass(Vector3(0.0, height * 0.5, 0.0), Vector3(width - 0.08, height - 0.14, 0.02))
		_cache[key] = kit.commit()
	return _cache[key]


func panel_width() -> float:
	return (structures[SLIDING].width * BuildGrid.CELL - THICK - 0.14) * 0.5


## One texture covers FLOOR_REPEAT meters; the mesh's UVs say where on it each corner falls.
func floor_material(floor_id: StringName) -> StandardMaterial3D:
	if not _floors.has(floor_id):
		var def: StructureDef = structures[floor_id]
		var texture: ImageTexture
		var color := def.color
		match floor_id:
			&"wood_floor":
				texture = PixelTextures.floor_boards(3)
			&"carpet_floor":
				texture = PixelTextures.noise(9, 0.72, 1.0)
			&"concrete_floor":
				texture = PixelTextures.slab_joints(4)
			&"checker_floor":
				texture = PixelTextures.checker()
				color = Color(0.9, 0.9, 0.86)
			_:
				texture = PixelTextures.tiles(5)
		_floors[floor_id] = PixelTextures.material(texture, color, false)
	return _floors[floor_id]


func _wall_material(wall_id: StringName) -> StandardMaterial3D:
	if not _materials.has(wall_id):
		var texture: ImageTexture = null
		match wall_id:
			&"brick_wall":
				texture = PixelTextures.bricks(2)
			&"wood_wall":
				texture = PixelTextures.planks(7)
			&"metal_wall":
				texture = PixelTextures.panels(8)
		if texture == null:
			_materials[wall_id] = MeshKit.solid_material()
		else:
			var made := PixelTextures.material(texture)
			# One repeat per meter of the grid.
			made.uv1_scale = Vector3.ONE
			_materials[wall_id] = made
	return _materials[wall_id]


static func _cap_color(def: StructureDef) -> Color:
	if def.height > 0.0:
		return HALF_CAP
	return PLASTER_CAP if def.id == StructureDef.DEFAULT_WALL else def.color.darkened(0.45)


## A part of a wall from `bottom` to `top`, in that wall's material. `capped` marks the top edge.
func _infill(kit: MeshKit, around: StructureDef, x: float, length: float, bottom: float, top: float,
		capped: bool) -> void:
	var cap := 0.04 if capped else 0.0
	if around.see_through and around.height == 0.0:
		kit.glass(Vector3(x, (bottom + top - cap) * 0.5, 0.0), Vector3(length, top - cap - bottom, 0.02))
		if capped:
			kit.slab(x, top - 0.08, 0.0, length, 0.08, THICK * 0.7, GLASS_EDGE)
		# Cut low, a pane alone would be hard to see.
		if top <= LOW + 0.001:
			kit.slab(x, 0.0, 0.0, length, top - 0.08, THICK * 0.7, METAL)
		return
	kit.slab(x, bottom, 0.0, length, top - cap - bottom, THICK, around.color, _wall_material(around.id))
	if capped:
		kit.slab(x, top - cap, 0.0, length, cap, THICK, _cap_color(around))


func _half_wall(kit: MeshKit, def: StructureDef, length: float, height: float) -> void:
	kit.slab(0.0, 0.0, 0.0, length, height - 0.08, THICK, def.color, _wall_material(def.id))
	# A wide wooden top, so it reads as a counter-high wall from above.
	kit.slab(0.0, height - 0.08, 0.0, length, 0.08, THICK + 0.08, HALF_CAP)


func _door(kit: MeshKit, def: StructureDef, around: Array[StructureDef], span: float, height: float) -> void:
	var staff := def.staff_only
	var sliding := def.id == SLIDING
	var frame := METAL if sliding else def.color
	var jamb := 0.14 if staff else 0.07
	var post_height := minf(height, DOOR_HEIGHT)
	for side: float in [-1.0, 1.0]:
		kit.slab(side * (span * 0.5 - jamb * 0.5), 0.0, 0.0, jamb, post_height, THICK + 0.07, frame)
	if height > DOOR_HEIGHT:
		var head := 0.28 if sliding else 0.08
		kit.slab(0.0, DOOR_HEIGHT, 0.0, span, head, THICK + 0.08, frame)
		var above := DOOR_HEIGHT + head
		if staff:
			# The sign strip over the doorway, on both faces.
			kit.slab(0.0, above, 0.0, span, 0.3, THICK + 0.09, SIGN)
			for x: float in [-0.24, -0.08, 0.08, 0.24]:
				kit.slab(x, above + 0.09, 0.0, 0.1, 0.12, THICK + 0.11, SIGN_DARK)
			above += 0.3
		_around(kit, around, span, above, height, true)
	if staff:
		# Black and yellow across the floor, which shows from straight above.
		var stripes := 6
		var width := (span - jamb * 2.0) / stripes
		for i: int in stripes:
			kit.slab(-span * 0.5 + jamb + width * (i + 0.5), 0.0, 0.0, width, 0.025, THICK + 0.22,
					SIGN if i % 2 == 0 else SIGN_DARK)
	elif sliding:
		kit.slab(0.0, 0.0, 0.0, span - jamb * 2.0, 0.02, THICK + 0.2, METAL.darkened(0.25))
	else:
		kit.slab(0.0, 0.0, 0.0, span - jamb * 2.0, 0.02, THICK + 0.02, frame.lightened(0.25))
	if def.width * BuildGrid.CELL > 1.0 and not sliding:
		# Two leaves folded flat into the frame, kept close to the wall line so furniture stays clear.
		for side: float in [-1.0, 1.0]:
			var x := side * (span * 0.5 - jamb - 0.09)
			kit.slab(x, 0.02, 0.0, 0.18, post_height - 0.05, 0.2, def.color.lightened(0.18))
			if height > DOOR_HEIGHT:
				kit.slab(x, 1.25, 0.0, 0.1, 0.65, 0.22, GLASS_EDGE)
			# Half of the mat for each leaf, with a dark seam down the middle.
			kit.slab(side * (span * 0.25 - jamb * 0.5 + 0.008), 0.0, 0.0, span * 0.5 - jamb - 0.016, 0.028, 0.2,
					def.color.darkened(0.25))


func _window(kit: MeshKit, def: StructureDef, around: Array[StructureDef], span: float, height: float) -> void:
	var shop := def.width * BuildGrid.CELL > 1.0
	var sill := SHOP_SILL if shop else SILL
	var head := SHOP_HEAD if shop else HEAD
	if height <= sill:
		_around(kit, around, span, 0.0, height - 0.04, false)
		kit.slab(0.0, height - 0.04, 0.0, span, 0.04, THICK + 0.02, GLASS_EDGE)
		return
	_around(kit, around, span, 0.0, sill, false)
	kit.slab(0.0, sill, 0.0, span, 0.06, THICK + (0.14 if shop else 0.08), def.color)
	_around(kit, around, span, head, height, true)
	kit.slab(0.0, head - 0.06, 0.0, span, 0.06, THICK * 0.8, def.color)
	var frames: Array[float] = [-span * 0.5 + 0.03, span * 0.5 - 0.03]
	# A small window is divided down the middle; a shop window is one pane.
	if not shop:
		frames.append(0.0)
	for x: float in frames:
		kit.slab(x, sill + 0.06, 0.0, 0.06, head - sill - 0.12, THICK * 0.7, def.color)
	kit.glass(Vector3(0.0, (sill + head) * 0.5, 0.0), Vector3(span - 0.04, head - sill - 0.04, 0.02))
