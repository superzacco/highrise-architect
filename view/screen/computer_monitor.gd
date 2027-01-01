class_name ComputerMonitor
extends Node3D
## The monitor on one computer desk: a case and the screen itself, showing the shared desktop. It
## replaces the small placeholder monitor of the desk mesh by covering it. Faces +Z like the desk.

## Screen size in meters, 16:10 like the desktop.
const SCREEN := Vector2(0.64, 0.4)
## Middle of the screen, from the middle of the desk's footprint on the floor.
const SCREEN_AT := Vector3(-0.2, 1.025, -0.188)

var grid_id := 0
var object_id := -1
var screen: MeshInstance3D
var _notifier: VisibleOnScreenNotifier3D


func setup(material: Material) -> void:
	var case_color := StandardMaterial3D.new()
	case_color.albedo_color = Color(0.16, 0.17, 0.2)
	_add_box(Vector3(SCREEN_AT.x, SCREEN_AT.y, SCREEN_AT.z - 0.052),
			Vector3(SCREEN.x + 0.04, SCREEN.y + 0.05, 0.1), case_color)
	screen = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = SCREEN
	screen.mesh = quad
	screen.material_override = material
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	screen.position = SCREEN_AT
	add_child(screen)
	_notifier = VisibleOnScreenNotifier3D.new()
	_notifier.aabb = AABB(Vector3(-SCREEN.x * 0.5, -SCREEN.y * 0.5, -0.02), Vector3(SCREEN.x, SCREEN.y, 0.04))
	_notifier.position = SCREEN_AT
	add_child(_notifier)


## Whether the screen is in front of the camera. Walls in between are not considered.
func in_view() -> bool:
	return is_visible_in_tree() and _notifier.is_on_screen()


func _add_box(at: Vector3, size: Vector3, material: Material) -> void:
	var box := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	box.mesh = mesh
	box.material_override = material
	box.position = at
	add_child(box)
