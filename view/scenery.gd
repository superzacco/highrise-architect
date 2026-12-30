class_name Scenery
extends Node3D
## Everything around the lot that does nothing: sun, sky, ground, the streets on the +Z and +X
## sides meeting at the corner, and solid gray neighbor blocks that get taller with distance.

const PAVEMENT := 2.0
const ROAD := 7.0
const REACH := 90.0
const BLOCK := 10.0
## Blocks past a street are pushed this far out, to leave it room.
const STREET_SHIFT := 12.0


## `lot` is the owned land in world x and z.
func setup(lot: Rect2) -> void:
	_add_sky_and_sun()
	var center := lot.get_center()
	var grass := PixelTextures.material(PixelTextures.noise(21, 0.8, 1.0), Color(0.42, 0.4, 0.31))
	var dirt := PixelTextures.material(PixelTextures.noise(22, 0.75, 1.0), Color(0.58, 0.49, 0.36))
	var pave := PixelTextures.material(PixelTextures.tiles(23), Color(0.64, 0.63, 0.6))
	var road := PixelTextures.material(PixelTextures.noise(24, 0.7, 1.0), Color(0.24, 0.24, 0.26))
	var paint := PixelTextures.material(PixelTextures.noise(25, 0.85, 1.0), Color(0.93, 0.88, 0.6))
	_add_plane(Vector3(center.x, -0.03, center.y), Vector2(REACH * 4.0, REACH * 4.0), grass)
	_add_plane(Vector3(center.x, -0.02, center.y), lot.size, dirt)
	_add_streets(lot, pave, road, paint)
	_add_blocks(lot)


## One street along the front of the lot (+Z) and one along its side (+X), crossing at the corner.
## Pieces never overlap, so nothing flickers.
func _add_streets(lot: Rect2, pave: Material, road: Material, paint: Material) -> void:
	var far := REACH * 1.25
	var low := lot.get_center() - Vector2(far, far)
	var high := lot.get_center() + Vector2(far, far)
	# Where each road starts and ends across its width.
	var front := Vector2(lot.end.y + PAVEMENT, lot.end.y + PAVEMENT + ROAD)
	var side := Vector2(lot.end.x + PAVEMENT, lot.end.x + PAVEMENT + ROAD)
	_add_area(Rect2(low.x, front.x, high.x - low.x, ROAD), -0.014, road)
	_add_area(Rect2(side.x, low.y, ROAD, front.x - low.y), -0.014, road)
	_add_area(Rect2(side.x, front.y, ROAD, high.y - front.y), -0.014, road)
	# Pavements along the front street, stopping for the side street.
	for z: float in [front.x - PAVEMENT, front.y]:
		_add_area(Rect2(low.x, z, side.x - low.x, PAVEMENT), -0.012, pave)
		_add_area(Rect2(side.y, z, high.x - side.y, PAVEMENT), -0.012, pave)
	# And along the side street, filling in up to those.
	for x: float in [side.x - PAVEMENT, side.y]:
		_add_area(Rect2(x, low.y, PAVEMENT, front.x - PAVEMENT - low.y), -0.012, pave)
		_add_area(Rect2(x, front.y + PAVEMENT, PAVEMENT, high.y - front.y - PAVEMENT), -0.012, pave)
	# Lane markings, left out of the junction.
	var along := low.x
	while along < high.x:
		if along + 1.0 < side.x or along - 1.0 > side.y:
			_add_area(Rect2(along - 0.8, front.x + ROAD * 0.5 - 0.08, 1.6, 0.16), -0.008, paint)
		along += 3.5
	along = low.y
	while along < high.y:
		if along + 1.0 < front.x or along - 1.0 > front.y:
			_add_area(Rect2(side.x + ROAD * 0.5 - 0.08, along - 0.8, 0.16, 1.6), -0.008, paint)
		along += 3.5


func _add_area(area: Rect2, height: float, material: Material) -> void:
	var center := area.get_center()
	_add_plane(Vector3(center.x, height, center.y), area.size, material)


func _add_sky_and_sun() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.34, 0.55, 0.82)
	sky_material.sky_horizon_color = Color(0.82, 0.83, 0.82)
	sky_material.ground_horizon_color = Color(0.72, 0.7, 0.66)
	sky_material.ground_bottom_color = Color(0.45, 0.42, 0.38)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.82, 0.8, 0.8)
	env.ambient_light_energy = 0.72
	var world_environment := WorldEnvironment.new()
	world_environment.environment = env
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.9, 0.74)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.directional_shadow_max_distance = 70.0
	sun.rotation_degrees = Vector3(-52.0, 32.0, 0.0)
	add_child(sun)


func _add_plane(center: Vector3, size: Vector2, material: Material) -> void:
	var mesh := PlaneMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = center
	add_child(instance)


func _add_blocks(lot: Rect2) -> void:
	# Its own generator: looks must never disturb the sim's random numbers.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var center := lot.get_center()
	var keep_clear := lot.grow(3.0)
	var width_across := PAVEMENT * 2.0 + ROAD + 1.0
	var front := Rect2(center.x - REACH * 2.0, lot.end.y, REACH * 4.0, width_across)
	var side := Rect2(lot.end.x, center.y - REACH * 2.0, width_across, REACH * 4.0)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var steps := int(REACH / BLOCK)
	for gz: int in range(-steps, steps + 1):
		for gx: int in range(-steps, steps + 1):
			var width := rng.randf_range(6.0, 8.8)
			var depth := rng.randf_range(6.0, 8.8)
			var at := center + Vector2(gx, gz) * BLOCK
			if at.x > lot.end.x:
				at.x += STREET_SHIFT
			if at.y > lot.end.y:
				at.y += STREET_SHIFT
			var rect := Rect2(at - Vector2(width, depth) * 0.5, Vector2(width, depth))
			var height := 2.5 + maxf(at.distance_to(center) - 12.0, 0.0) * 0.28 + rng.randf_range(0.0, 3.0)
			var shade := rng.randf_range(0.46, 0.66)
			if rect.intersects(keep_clear) or rect.intersects(front) or rect.intersects(side):
				continue
			transforms.append(Transform3D(Basis.from_scale(Vector3(width, height, depth)),
					Vector3(at.x, height * 0.5, at.y)))
			colors.append(Color(shade, shade, shade * 1.03))
			var shape := BoxShape3D.new()
			shape.size = Vector3(width, height, depth)
			var solid := CollisionShape3D.new()
			solid.shape = shape
			solid.position = Vector3(at.x, height * 0.5, at.y)
			body.add_child(solid)
	var box := BoxMesh.new()
	box.material = PixelTextures.material(PixelTextures.noise(26, 0.92, 1.0), Color.WHITE, false)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = box
	multimesh.instance_count = transforms.size()
	for i: int in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
		multimesh.set_instance_color(i, colors[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	add_child(instance)
