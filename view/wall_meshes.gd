class_name WallMeshes
extends RefCounted
## Shared wall, post, door and window meshes. A segment runs along X between two posts, so corners
## close without overlapping faces.

const HEIGHT := 3.0
const LOW := 0.3
const THICK := SimTuning.WALL_THICKNESS
const SPAN := 1.0 - THICK
const DOOR_HEIGHT := 2.2
const SILL := 0.9
const HEAD := 2.3
const PLASTER := Color(0.9, 0.84, 0.72)
const CAP := Color(0.36, 0.27, 0.22)
const WOOD := Color(0.5, 0.3, 0.17)
const TRIM := Color(0.93, 0.93, 0.9)

## Keys: wall, post, door, window; each with a "_low" variant.
var meshes: Dictionary[StringName, ArrayMesh] = {}


func _init() -> void:
	for low: bool in [false, true]:
		var suffix := "_low" if low else ""
		var height := LOW if low else HEIGHT
		meshes[StringName("wall" + suffix)] = _wall(SPAN, height)
		meshes[StringName("post" + suffix)] = _wall(THICK, height)
		meshes[StringName("door" + suffix)] = _door(height)
		meshes[StringName("window" + suffix)] = _window(height)


static func _wall(length: float, height: float) -> ArrayMesh:
	var kit := MeshKit.new()
	kit.slab(0.0, 0.0, 0.0, length, height - 0.04, THICK, PLASTER)
	kit.slab(0.0, height - 0.04, 0.0, length, 0.04, THICK, CAP)
	return kit.commit()


static func _door(height: float) -> ArrayMesh:
	var kit := MeshKit.new()
	var jamb := minf(height, DOOR_HEIGHT)
	for side: float in [-1.0, 1.0]:
		kit.slab(side * (SPAN * 0.5 - 0.035), 0.0, 0.0, 0.07, jamb, THICK + 0.06, WOOD)
	if height > DOOR_HEIGHT:
		kit.slab(0.0, DOOR_HEIGHT, 0.0, SPAN, 0.08, THICK + 0.06, WOOD)
		kit.slab(0.0, DOOR_HEIGHT + 0.08, 0.0, SPAN, height - DOOR_HEIGHT - 0.12, THICK, PLASTER)
		kit.slab(0.0, height - 0.04, 0.0, SPAN, 0.04, THICK, CAP)
	# Threshold strip, so a doorway still reads from straight above.
	kit.slab(0.0, 0.0, 0.0, SPAN - 0.14, 0.02, THICK + 0.02, WOOD.lightened(0.25))
	return kit.commit()


static func _window(height: float) -> ArrayMesh:
	var kit := MeshKit.new()
	if height <= SILL:
		kit.slab(0.0, 0.0, 0.0, SPAN, height - 0.04, THICK, PLASTER)
		kit.slab(0.0, height - 0.04, 0.0, SPAN, 0.04, THICK, Color(0.45, 0.7, 0.85))
		return kit.commit()
	kit.slab(0.0, 0.0, 0.0, SPAN, SILL, THICK, PLASTER)
	kit.slab(0.0, SILL, 0.0, SPAN, 0.05, THICK + 0.08, TRIM)
	kit.slab(0.0, HEAD, 0.0, SPAN, height - HEAD - 0.04, THICK, PLASTER)
	kit.slab(0.0, height - 0.04, 0.0, SPAN, 0.04, THICK, CAP)
	for x: float in [-SPAN * 0.5 + 0.025, 0.0, SPAN * 0.5 - 0.025]:
		kit.slab(x, SILL + 0.05, 0.0, 0.05, HEAD - SILL - 0.05, THICK * 0.6, TRIM)
	kit.glass(Vector3(0.0, (SILL + HEAD) * 0.5, 0.0), Vector3(SPAN - 0.04, HEAD - SILL - 0.04, 0.02))
	return kit.commit()
