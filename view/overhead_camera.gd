class_name OverheadCamera
extends Node3D
## Free-orbit management camera. WASD pans, right-drag rotates and tilts, middle-drag pans, the
## wheel zooms towards the cursor. A right click without a drag is reported as `right_clicked`.

signal right_clicked

const MIN_DISTANCE := 3.0
const MAX_DISTANCE := 70.0
const MIN_PITCH := deg_to_rad(8.0)
const MAX_PITCH := deg_to_rad(90.0)
const ZOOM_STEP := 0.86
const ORBIT_SPEED := 0.006
const PAN_SPEED := 0.9
const SMOOTHING := 18.0
const DRAG_SLOP := 6.0
const PAN_LIMIT := 40.0

var camera: Camera3D
var active := false:
	set(value):
		active = value
		_orbiting = false
		_panning = false

var _home := Vector3.ZERO
var _target := Vector3.ZERO
var _yaw := 0.0
var _pitch := deg_to_rad(55.0)
var _distance := 18.0
var _shown_target := Vector3.ZERO
var _shown_yaw := 0.0
var _shown_pitch := deg_to_rad(55.0)
var _shown_distance := 18.0
var _orbiting := false
var _panning := false
var _drag_length := 0.0


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = 50.0
	camera.near = 0.2
	camera.far = 600.0
	add_child(camera)
	snap()


func frame_on(point: Vector3, distance: float, yaw: float = 0.0, pitch_degrees: float = 55.0) -> void:
	_home = point
	_target = point
	_distance = distance
	_yaw = yaw
	_pitch = deg_to_rad(pitch_degrees)
	snap()


func snap() -> void:
	_shown_target = _target
	_shown_yaw = _yaw
	_shown_pitch = _pitch
	_shown_distance = _distance
	_apply()


func _process(delta: float) -> void:
	if active:
		var input := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		if input != Vector2.ZERO:
			var move := Basis(Vector3.UP, _yaw) * Vector3(input.x, 0.0, input.y)
			_move_target(move * _distance * PAN_SPEED * delta)
	var weight := 1.0 - exp(-SMOOTHING * delta)
	_shown_target = _shown_target.lerp(_target, weight)
	_shown_yaw = lerp_angle(_shown_yaw, _yaw, weight)
	_shown_pitch = lerpf(_shown_pitch, _pitch, weight)
	_shown_distance = lerpf(_shown_distance, _distance, weight)
	_apply()


# While a drag is on, its motion and release are taken before the interface can have them.
func _input(event: InputEvent) -> void:
	if not active or not (_orbiting or _panning):
		return
	var button := event as InputEventMouseButton
	if event is InputEventMouseMotion:
		_drag(event as InputEventMouseMotion)
	elif button != null and not button.pressed and button.button_index == MOUSE_BUTTON_RIGHT and _orbiting:
		if _drag_length <= DRAG_SLOP:
			right_clicked.emit()
		_orbiting = false
	elif button != null and not button.pressed and button.button_index == MOUSE_BUTTON_MIDDLE and _panning:
		_panning = false
	else:
		return
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if button.pressed:
					_zoom(ZOOM_STEP, button.position)
			MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					_zoom(1.0 / ZOOM_STEP, button.position)
			MOUSE_BUTTON_RIGHT:
				if button.pressed:
					_orbiting = true
					_drag_length = 0.0
			MOUSE_BUTTON_MIDDLE:
				if button.pressed:
					_panning = true


func _drag(motion: InputEventMouseMotion) -> void:
	# A release can go missing, for instance when another window takes the mouse.
	_orbiting = _orbiting and motion.button_mask & MOUSE_BUTTON_MASK_RIGHT != 0
	_panning = _panning and motion.button_mask & MOUSE_BUTTON_MASK_MIDDLE != 0
	if _orbiting:
		_drag_length += motion.relative.length()
		if _drag_length > DRAG_SLOP:
			_yaw = wrapf(_yaw - motion.relative.x * ORBIT_SPEED, -PI, PI)
			_pitch = clampf(_pitch + motion.relative.y * ORBIT_SPEED, MIN_PITCH, MAX_PITCH)
	if _panning:
		var from: Variant = _ground_point(motion.position - motion.relative)
		var to: Variant = _ground_point(motion.position)
		if from != null and to != null:
			var move: Vector3 = from - to
			_move_target(move.limit_length(_distance * 0.25))
			_shown_target = _target


## Scaling camera and target about the point under the cursor keeps that point in place.
func _zoom(factor: float, screen: Vector2) -> void:
	var distance := clampf(_distance * factor, MIN_DISTANCE, MAX_DISTANCE)
	var real := distance / _distance
	var anchor: Variant = _ground_point(screen)
	_distance = distance
	if anchor != null and (anchor as Vector3).distance_to(_target) < MAX_DISTANCE:
		var point: Vector3 = anchor
		_target = point + (_target - point) * real
		_move_target(Vector3.ZERO)


func _move_target(by: Vector3) -> void:
	_target += by
	_target.x = clampf(_target.x, _home.x - PAN_LIMIT, _home.x + PAN_LIMIT)
	_target.z = clampf(_target.z, _home.z - PAN_LIMIT, _home.z + PAN_LIMIT)


func _ground_point(screen: Vector2) -> Variant:
	var plane := Plane(Vector3.UP, _home.y)
	return plane.intersects_ray(camera.project_ray_origin(screen), camera.project_ray_normal(screen))


func _apply() -> void:
	var basis := Basis(Vector3.UP, _shown_yaw) * Basis(Vector3.RIGHT, -_shown_pitch)
	camera.global_transform = Transform3D(basis, _shown_target + basis.z * _shown_distance)
