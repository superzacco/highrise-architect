class_name OutlineMesh
extends RefCounted
## The twelve edges of a box standing on y = 0, to show what is aimed at or about to be put down.


## Made hidden and top level: the caller adds it, places it and shows it.
static func make(size: Vector3, thick: float, color: Color) -> MeshInstance3D:
	var k := MeshKit.new()
	var half := size * 0.5
	for a: float in [-1.0, 1.0]:
		for b: float in [-1.0, 1.0]:
			k.box(Vector3(0.0, half.y + a * half.y, b * half.z), Vector3(size.x, thick, thick), Color.WHITE)
			k.box(Vector3(a * half.x, half.y, b * half.z), Vector3(thick, size.y, thick), Color.WHITE)
			k.box(Vector3(a * half.x, half.y + b * half.y, 0.0), Vector3(thick, thick, size.z), Color.WHITE)
	var instance := MeshInstance3D.new()
	instance.mesh = k.commit()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.top_level = true
	instance.visible = false
	return instance
