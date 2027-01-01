class_name CameraGlide
extends Camera3D
## Flies from wherever the view is to another camera, then hands over to it. Purely visual: input
## already belongs to the destination while it flies.

const DURATION := 0.3

var _from: Transform3D
var _from_fov := 75.0
var _to: Camera3D
var _time := 0.0


func _ready() -> void:
	near = 0.05
	far = 600.0
	set_process(false)
	process_priority = 10


func fly(from: Camera3D, to: Camera3D) -> void:
	if from == null or from == to:
		to.make_current()
		return
	_from = from.global_transform
	_from_fov = from.fov
	_to = to
	_time = 0.0
	global_transform = _from
	fov = _from_fov
	# Also hides the player's own body while flying into their eyes.
	cull_mask = to.cull_mask
	make_current()
	set_process(true)


func is_flying() -> bool:
	return is_processing()


func _process(delta: float) -> void:
	# A newer camera move has taken the view: this one is over, and must not take it back.
	if get_viewport().get_camera_3d() != self:
		set_process(false)
		return
	_time += delta
	var t := smoothstep(0.0, 1.0, _time / DURATION)
	global_transform = _from.interpolate_with(_to.global_transform, t)
	fov = lerpf(_from_fov, _to.fov, t)
	if _time >= DURATION:
		set_process(false)
		_to.make_current()
