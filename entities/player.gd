extends Node3D

@export var cam: Camera3D
@export var x: Node3D
@export var sensitivity: float 

var moveDir := Vector3.ZERO
var wishDir := Vector3.ZERO

func _ready() -> void:
		DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED)

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("quit"):
		if DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED:
			DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE)
		else: DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE)
	
	if event is InputEventMouseMotion:
		x.rotate_y(deg_to_rad(-event.relative.x * sensitivity * 0.05))
		cam.rotate_x(deg_to_rad(-event.relative.y * sensitivity * 0.05))
		cam.rotation.x = clamp(cam.rotation.x, deg_to_rad(-90), deg_to_rad(90))

func _process(delta: float) -> void:
	wishDir.z = Input.get_axis("back", "forward")
	wishDir.x = Input.get_axis("left", "right")
	wishDir.y = Input.get_axis("down", "up")

func _physics_process(delta: float) -> void:
	moveDir = x.global_basis.x * wishDir.x \
			+ x.global_basis.y * wishDir.y \
			+ -x.global_basis.z * wishDir.z
	self.global_position += (moveDir) * delta
 
