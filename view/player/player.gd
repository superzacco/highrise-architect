class_name Player
extends RigidBody3D
## First-person body, ported from Akuara Nil: Source-style acceleration, air strafing and crouch jumps.
##
## The origin is at the FEET. Facing is a yaw in radians, 0 looking toward -Z.
## Horizontal tuning is in "1x" units: at a hands speed of 2 the real horizontal velocity is doubled,
## while gravity and jump height stay the same.

@export_group("Ground")
@export var walk_speed: float = 4.35
@export var sprint_speed: float = 7.7
@export var crouch_speed: float = 2.4
## How fast speed is added on the ground, m/s per second.
@export var ground_accel: float = 100.0
## Part of the horizontal speed kept over one 60th of a second of friction.
@export var friction_keep_per_60hz: float = 0.85

@export_group("Air")
## Speed that air input can add along the wished direction. Small values give Source air strafing.
@export var air_speed_cap: float = 1.0
@export var air_accel: float = 50.0
@export var max_horizontal_speed: float = 12.0
## Reaches about 0.49 m under the stronger gravity below.
@export var jump_speed: float = 3.47
## How much stronger gravity is for the body than normal (9.8 m/s2).
@export var gravity_strength: float = 1.2
## A jump press this long before landing still hops on landing.
@export var jump_buffer_time: float = 0.1
## After landing, speed above walking speed is kept this long, so a slightly late hop loses nothing.
@export var landing_grace_time: float = 0.1
@export var floor_max_angle_degrees: float = 44.5

@export_group("Body")
@export var radius: float = 0.3
@export var stand_height: float = 1.8
@export var crouch_height: float = 1.1
@export var stand_eye: float = 1.62
@export var crouch_eye: float = 0.92
@export var crouch_time: float = 0.25

@export_group("Look")
## Degrees per mouse count is this times sensitivity_scale times 0.05, as in Akuara Nil.
@export var sensitivity: float = 2.4
@export var fov: float = 90.0

@export_group("Parts")
@export var camera: Camera3D
@export var interaction: Interaction
@export var collider: CollisionShape3D
@export var visual: Node3D
@export var colliders: PlayerColliders

## Visual layer of the player's own body, left out of the eye camera.
const BODY_RENDER_LAYER: int = 1 << 19
const FLOOR_PROBE: float = 0.04

var world: World
## The player's own multiplier from the options menu.
var sensitivity_scale: float = 1.0

var _active: bool = true
var _yaw: float = 0.0
var _pitch: float = 0.0
var _eye: float = 0.0
var _crouched: bool = false
var _crouch_age: float = 0.0
var _crouch_tapped: bool = false
var _jump_buffer: float = 0.0
var _takeoff_time: float = 0.0
## Time spent on the ground since the last landing.
var _ground_time: float = INF
var _grounded: bool = false
var _hands: float = 1.0
var _previous_position: Vector3
var _current_position: Vector3
var _shape: CylinderShape3D


func _ready() -> void:
	_shape = CylinderShape3D.new()
	_shape.radius = radius
	collider.shape = _shape
	_set_hull(false)
	_eye = stand_eye
	camera.fov = fov
	camera.cull_mask &= ~BODY_RENDER_LAYER
	for child: Node in visual.find_children("*", "VisualInstance3D", true, false):
		(child as VisualInstance3D).layers = BODY_RENDER_LAYER
	_reset_smoothing()
	_update_view(0.0)
	gravity_scale = gravity_strength
	if _active:
		camera.make_current()
	interaction.setup(self)


## Call once, before use.
func setup(new_world: World) -> void:
	world = new_world
	colliders.setup(new_world)
	if is_inside_tree():
		colliders.refresh(global_position)


## Turns input and the eye camera on or off. The body stays where it is and stays visible.
func set_active(value: bool) -> void:
	_active = value
	_jump_buffer = 0.0
	_crouch_tapped = false
	if not is_node_ready():
		return
	if value:
		camera.make_current()
	else:
		camera.clear_current()
	interaction.refresh_live()


func is_active() -> bool:
	return _active


func teleport(position_to: Vector3, facing: float) -> void:
	_yaw = facing
	_pitch = 0.0
	_jump_buffer = 0.0
	_takeoff_time = 0.0
	_ground_time = INF
	_crouched = false
	if not is_inside_tree():
		position = position_to
		return
	global_position = position_to
	linear_velocity = Vector3.ZERO
	_set_hull(false)
	_eye = stand_eye
	colliders.refresh(position_to)
	_reset_smoothing()
	_update_view(0.0)


## Mouse movement in screen pixels. Applied at once, never smoothed.
func look(relative: Vector2) -> void:
	var turn: Vector2 = relative * deg_to_rad(sensitivity * sensitivity_scale * 0.05)
	_yaw = wrapf(_yaw - turn.x, -PI, PI)
	_pitch = clampf(_pitch - turn.y, -PI / 2.0, PI / 2.0)
	camera.rotation = Vector3(_pitch, _yaw, 0.0)


func get_facing() -> float:
	return _yaw


func is_grounded() -> bool:
	return _grounded


func is_crouched() -> bool:
	return _crouched


## Horizontal speed before the game-speed scale.
func get_move_speed() -> float:
	return Vector2(linear_velocity.x, linear_velocity.z).length() / _hands


func _input(event: InputEvent) -> void:
	var motion: InputEventMouseMotion = event as InputEventMouseMotion
	if motion != null and _active and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look(motion.screen_relative)


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	# Presses are caught here so one that starts and ends between physics ticks still counts.
	if event.is_action_pressed(&"jump"):
		_jump_buffer = jump_buffer_time
	if event.is_action_pressed(&"crouch"):
		_crouch_tapped = true


func _physics_process(delta: float) -> void:
	_previous_position = _current_position
	_current_position = global_position
	colliders.update_around(global_position)

	var velocity: Vector3 = linear_velocity
	# The scale of the last tick is removed, so changing game speed mid-air is seamless.
	var flat: Vector2 = Vector2(velocity.x, velocity.z) / _hands
	_hands = _read_hands_speed()

	_grounded = velocity.y <= 0.5 and _find_floor()
	if _takeoff_time > 0.0:
		_takeoff_time -= delta
		if not _grounded:
			_takeoff_time = 0.0
	var takeoff_pending: bool = _takeoff_time > 0.0

	if not _grounded:
		_ground_time = 0.0
	# The small margin keeps rounding from adding a tick to the window.
	var just_landed: bool = _grounded and _ground_time < landing_grace_time - 0.001
	if _grounded:
		_ground_time += delta

	_update_crouch(delta)

	var wish: Vector2 = Vector2.ZERO
	var sprinting: bool = false
	if _active:
		var axes: Vector2 = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		# A rotation about +Y turns the X/Z plane the opposite way to Vector2.rotated().
		wish = axes.rotated(-_yaw).normalized()
		sprinting = Input.is_action_pressed(&"sprint")

	var jumping: bool = _grounded and not takeoff_pending and _jump_buffer > 0.0
	# Speed beyond walking is carried through a landing and a takeoff as if still in the air.
	# At walking speed or below, landing is ordinary ground, so it never feels like ice.
	var carried: bool = (just_landed or takeoff_pending) and flat.length() > walk_speed + 0.01
	if _grounded and not jumping and not carried:
		var target: float = walk_speed
		if _crouched:
			target = crouch_speed
		elif sprinting:
			target = sprint_speed
		flat *= pow(friction_keep_per_60hz, delta * 60.0)
		flat += wish * clampf(target - flat.dot(wish), 0.0, ground_accel * delta)
		if wish == Vector2.ZERO and flat.length() < 0.01:
			flat = Vector2.ZERO
	else:
		flat += wish * clampf(air_speed_cap - flat.dot(wish), 0.0, air_accel * delta)
	flat = flat.limit_length(max_horizontal_speed)

	velocity.x = flat.x * _hands
	velocity.z = flat.y * _hands
	if jumping:
		velocity.y = jump_speed
		_takeoff_time = jump_buffer_time
		_jump_buffer = 0.0
		_grounded = false
		# Jumping just as you duck is a crouch jump: the feet come up, as in Akuara Nil.
		if _crouched and _crouch_age < crouch_time:
			_raise_feet()
	linear_velocity = velocity
	_jump_buffer = maxf(_jump_buffer - delta, 0.0)


func _process(delta: float) -> void:
	_update_view(delta)


func _update_view(delta: float) -> void:
	var fraction: float = Engine.get_physics_interpolation_fraction()
	var feet: Vector3 = _previous_position.lerp(_current_position, fraction)
	var eye_target: float = crouch_eye if _crouched else stand_eye
	var eye_rate: float = (stand_eye - crouch_eye) / maxf(crouch_time, 0.001)
	_eye = move_toward(_eye, eye_target, eye_rate * delta)
	camera.global_position = feet + Vector3(0.0, _eye, 0.0)
	camera.rotation = Vector3(_pitch, _yaw, 0.0)
	visual.global_position = feet
	visual.rotation = Vector3(0.0, _yaw, 0.0)
	visual.scale = Vector3(1.0, (crouch_height if _crouched else stand_height) / stand_height, 1.0)


func _reset_smoothing() -> void:
	_previous_position = global_position
	_current_position = global_position


func _read_hands_speed() -> float:
	if world == null:
		return 1.0
	return clampf(world.clock.hands_speed(), 0.05, 2.0)


func _find_floor() -> bool:
	var hit: KinematicCollision3D = KinematicCollision3D.new()
	if not test_move(global_transform, Vector3(0.0, -FLOOR_PROBE, 0.0), hit, 0.001, true, 4):
		return false
	var minimum: float = cos(deg_to_rad(floor_max_angle_degrees))
	for i: int in hit.get_collision_count():
		if hit.get_normal(i).y > minimum:
			return true
	return false


func _update_crouch(delta: float) -> void:
	var wanted: bool = _active and (Input.is_action_pressed(&"crouch") or _crouch_tapped)
	_crouch_tapped = false
	if _crouched:
		_crouch_age += delta
	if wanted and not _crouched:
		_crouched = true
		_crouch_age = 0.0
		_set_hull(true)
		if not _grounded:
			_raise_feet()
	elif not wanted and _crouched:
		_try_stand()


## Moves a crouched body up so the head stays put and the feet tuck in. The view does not move.
func _raise_feet() -> void:
	_shift_feet(stand_height - crouch_height)


func _try_stand() -> void:
	var drop: float = stand_height - crouch_height
	if not _grounded and _has_room_to_stand(-drop):
		_shift_feet(-drop)
	elif not _has_room_to_stand(0.0):
		return
	_crouched = false
	_set_hull(false)


func _shift_feet(amount: float) -> void:
	var offset: Vector3 = Vector3(0.0, amount, 0.0)
	global_position += offset
	_previous_position += offset
	_current_position += offset
	_eye = clampf(_eye - amount, crouch_eye, stand_eye)


func _has_room_to_stand(feet_offset: float) -> bool:
	var shape: CylinderShape3D = CylinderShape3D.new()
	# The body rests a little inside what it touches, so the sides are pulled in further than that.
	shape.radius = radius - 0.04
	shape.height = stand_height - 0.04
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis.IDENTITY,
			global_position + Vector3(0.0, feet_offset + stand_height * 0.5 + 0.01, 0.0))
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _set_hull(crouched: bool) -> void:
	var height: float = crouch_height if crouched else stand_height
	_shape.height = height
	collider.position = Vector3(0.0, height * 0.5, 0.0)
