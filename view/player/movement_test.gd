extends Node3D
## Headless check of the first-person player, driven with simulated key presses.
## Run: godot --headless --fixed-fps 60 --path . res://view/player/movement_test.tscn

const PLAYER: PackedScene = preload("res://view/player/player.tscn")
## Open ground, well away from the shop.
const FIELD: Vector3 = Vector3(100.0, 0.0, 100.0)
const UP: float = BuildGrid.LEVEL_HEIGHT

var world: World
var player: Player
var failures: int = 0
var pressed_log: Array[Vector2i] = []
var names_seen: PackedStringArray = PackedStringArray()
var selected_seen: int = -1


func _ready() -> void:
	InputSetup.register()
	var defs: Array[ObjectDef] = GameRoot._load_defs()
	defs.append(_def(&"tall", _c(1, 1), 2.1))
	world = World.new(defs, 1)
	world.start_shop()
	player = PLAYER.instantiate()
	add_child(player)
	player.setup(world)
	player.interaction.pressed.connect(func(g: int, o: int) -> void: pressed_log.append(Vector2i(g, o)))
	player.interaction.targets_changed.connect(func(n: PackedStringArray, s: int) -> void:
		names_seen = n
		selected_seen = s)
	_run.call_deferred()


func _run() -> void:
	_look()
	await _speeds()
	await _hops()
	await _jumping()
	await _crouching()
	await _game_speed()
	await _doors()
	await _interaction()
	await _geometry()
	print("RESULT: %s (%d failed)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(1 if failures > 0 else 0)


func _look() -> void:
	# Degrees one mouse count turned before the default was doubled.
	var old: float = 1.2 * 0.05
	for multiplier: float in [1.0, 0.1, 2.5]:
		player.sensitivity_scale = multiplier
		player.teleport(FIELD, 0.0)
		player.look(Vector2(-100.0, -50.0))
		var want: float = 2.0 * old * multiplier
		_report("degrees turned by 100 counts at %.2f" % multiplier, rad_to_deg(player.get_facing()), 100.0 * want, 0.001)
		_report("degrees pitched by 50 counts at %.2f" % multiplier, rad_to_deg(player.camera.rotation.x), 50.0 * want, 0.001)
	player.sensitivity_scale = 1.0


func _speeds() -> void:
	_report("walk speed", await _top_speed([KEY_W]), 4.35, 0.05)
	_report("diagonal speed", await _top_speed([KEY_W, KEY_D]), 4.35, 0.05)
	_report("sprint speed", await _top_speed([KEY_SHIFT, KEY_W]), 7.7, 0.08)
	_report("crouch speed", await _top_speed([KEY_CTRL, KEY_W]), 2.4, 0.05)
	await _place(FIELD)
	_key(KEY_W, true)
	var ticks: int = 0
	while player.get_move_speed() < 4.3 and ticks < 60:
		await _tick()
		ticks += 1
	_key(KEY_W, false)
	_check("ticks from standstill to walking speed (about 4)", ticks <= 6, str(ticks))
	await _ticks(20)
	_check("comes to a stop", player.get_move_speed() < 0.3, "%.3f m/s after 20 ticks" % player.get_move_speed())


func _hops() -> void:
	await _place(FIELD)
	player.linear_velocity = Vector3(0.0, 0.0, -11.0)
	_tap(KEY_SPACE)
	await _ticks(3)
	for hop: int in 5:
		var waited: int = 0
		while not (player.linear_velocity.y < 0.0 and player.global_position.y < 0.12) and waited < 120:
			await _tick()
			waited += 1
		_tap(KEY_SPACE)
		var highest: float = 0.0
		while player.linear_velocity.y < 1.0 and waited < 160:
			await _tick()
			waited += 1
			highest = maxf(highest, player.global_position.y)
		await _ticks(3)
		_report("timed hop %d from 11 m/s" % (hop + 1), player.get_move_speed(), 11.0, 0.05)

	await _landing_window()

	# A single press, then Space held down: one jump only, and friction returns after the window.
	await _place(FIELD)
	player.linear_velocity = Vector3(0.0, 0.0, -11.0)
	_key(KEY_SPACE, true)
	var takeoffs: int = await _count_takeoffs(150)
	_check("held jump does not auto-hop", takeoffs == 1, "%d takeoffs" % takeoffs)
	_check("holding Space stops you", player.get_move_speed() < 0.1, "%.3f m/s" % player.get_move_speed())
	_key(KEY_SPACE, false)

	await _walk_landing()

	await _place(FIELD)
	player.linear_velocity = Vector3(0.0, 0.0, -11.0)
	_tap(KEY_SPACE)
	takeoffs = await _count_takeoffs(90)
	_check("no new press means no new hop, friction returns", takeoffs == 1 and player.get_move_speed() < 1.0,
			"%d takeoffs, %.2f m/s" % [takeoffs, player.get_move_speed()])

	await _place(FIELD)
	player.linear_velocity = Vector3(20.0, 0.0, 0.0)
	_tap(KEY_SPACE)
	await _ticks(4)
	_report("horizontal cap", player.get_move_speed(), 12.0, 0.05)

	# Air strafing: hop while strafing right and turning right.
	await _place(FIELD)
	_key(KEY_SHIFT, true)
	_key(KEY_W, true)
	await _ticks(60)
	_tap(KEY_SPACE)
	await _ticks(2)
	_key(KEY_W, false)
	_key(KEY_D, true)
	var fastest: float = 0.0
	for i: int in 600:
		# A little turn each tick, as in a slow sweep of the mouse.
		player.look(_degrees(1.2, 0.0))
		if player.linear_velocity.y < 0.0 and player.global_position.y < 0.12:
			_tap(KEY_SPACE)
		await _tick()
		fastest = maxf(fastest, player.get_move_speed())
	_check("air strafing gains speed and stays capped", fastest > 9.0 and fastest < 12.01, "peak %.2f m/s" % fastest)
	_release_all()


## Ticks from a takeoff until the ground is first seen under the feet again.
func _airtime() -> int:
	await _place(FIELD)
	_tap(KEY_SPACE)
	var ticks: int = 0
	var airborne: bool = false
	while ticks < 120:
		await _tick()
		ticks += 1
		if not player.is_grounded():
			airborne = true
		elif airborne:
			return ticks - 1
	return ticks


## Presses Space a set number of ticks before or after landing from 11 m/s.
func _landing_window() -> void:
	var landing: int = await _airtime()
	for offset: int in [-3, 0, 3, 12]:
		await _place(FIELD)
		player.linear_velocity = Vector3(0.0, 0.0, -11.0)
		_tap(KEY_SPACE)
		await _ticks(landing + offset)
		_tap(KEY_SPACE)
		var takeoffs: int = await _count_takeoffs(8)
		var speed: float = player.get_move_speed()
		var when: String = "on landing" if offset == 0 \
				else "%d ticks %s landing" % [absi(offset), "before" if offset < 0 else "after"]
		if offset <= 3:
			_check("hop pressed %s keeps speed" % when, takeoffs == 1 and absf(speed - 11.0) < 0.05,
					"%d takeoff, %.3f m/s" % [takeoffs, speed])
		else:
			_check("hop pressed %s has lost speed" % when, speed < 8.0, "%.3f m/s" % speed)
		await _ticks(60)


## An ordinary jump at walking speed, keys let go in the air: landing must stop like normal ground.
func _walk_landing() -> void:
	await _place(FIELD)
	_key(KEY_W, true)
	await _ticks(30)
	var from: Vector3 = player.global_position
	_key(KEY_W, false)
	await _ticks(40)
	var ground_stop: float = player.global_position.distance_to(from)

	await _place(FIELD)
	_key(KEY_W, true)
	await _ticks(30)
	_tap(KEY_SPACE)
	await _ticks(10)
	_key(KEY_W, false)
	while not player.is_grounded():
		await _tick()
	from = player.global_position
	await _ticks(40)
	var landing_stop: float = player.global_position.distance_to(from)
	_check("walking jump does not slide on landing", landing_stop < ground_stop + 0.1,
			"%.2f m after landing, %.2f m from a plain stop" % [landing_stop, ground_stop])


func _jumping() -> void:
	_report("jump height", await _jump_height([]), 0.483, 0.02)
	_report("crouch jump height of feet", await _jump_height([KEY_CTRL], true), 1.183, 0.03)
	await _place(FIELD)
	_tap(KEY_SPACE)
	await _ticks(6)
	_check("a tap shorter than a tick still jumps", player.global_position.y > 0.15, "%.2f m" % player.global_position.y)
	await _ticks(60)

	await _place(FIELD)
	_key(KEY_CTRL, true)
	_tap(KEY_SPACE)
	var highest: float = 0.0
	for i: int in 40:
		await _tick()
		highest = maxf(highest, player.global_position.y)
	_check("crouch and jump together is a crouch jump", highest > 1.0, "feet reached %.2f m" % highest)
	_release_all()
	await _ticks(60)

	# Jumping while pressed against a wall must not allow a second jump in the air.
	await _walk(Vector3(2.5, 0.0, 2.6), 0.0, [KEY_W], 20)
	_key(KEY_W, true)
	_tap(KEY_SPACE)
	await _ticks(8)
	_tap(KEY_SPACE)
	await _ticks(2)
	_check("no wall jumping", player.linear_velocity.y < 2.0 and player.global_position.y < 0.6,
			"feet %.2f, rising %.2f" % [player.global_position.y, player.linear_velocity.y])
	_release_all()
	await _ticks(60)

	# A jump must cost nothing, also when walking into it from the ground.
	await _place(FIELD)
	_key(KEY_SHIFT, true)
	_key(KEY_W, true)
	await _ticks(60)
	var before: float = player.get_move_speed()
	_tap(KEY_SPACE)
	await _ticks(10)
	_report("speed kept through takeoff", player.get_move_speed(), before, 0.05)
	_release_all()


func _crouching() -> void:
	await _place(FIELD)
	_key(KEY_CTRL, true)
	await _ticks(30)
	_report("crouched eye height", player.camera.global_position.y, 0.92, 0.03)
	var ceiling: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(4.0, 0.2, 4.0)
	shape.shape = box
	ceiling.add_child(shape)
	add_child(ceiling)
	ceiling.global_position = FIELD + Vector3(0.0, 1.45, 0.0)
	await _ticks(3)
	_key(KEY_CTRL, false)
	await _ticks(30)
	_check("stays crouched under a low ceiling", player.is_crouched() and absf(player.global_position.y) < 0.05,
			"crouched %s, feet %.2f" % [player.is_crouched(), player.global_position.y])
	ceiling.queue_free()
	await _ticks(30)
	_check("stands up once there is room", not player.is_crouched(), str(player.is_crouched()))
	_report("standing eye height", player.camera.global_position.y - player.global_position.y, 1.62, 0.02)


func _game_speed() -> void:
	world.clock.set_speed(2)
	_report("walk speed at 2x", await _top_speed([KEY_W]), 8.7, 0.1)
	_report("jump height at 2x", await _jump_height([]), 0.483, 0.02)
	world.clock.set_speed(8)
	_report("walk speed at 8x is held to 2x", await _top_speed([KEY_W]), 8.7, 0.1)
	await _place(FIELD)
	player.linear_velocity = Vector3(0.0, 0.0, -10.0)
	_tap(KEY_SPACE)
	await _ticks(8)
	world.clock.set_speed(1)
	await _ticks(4)
	_report("changing speed mid-air keeps momentum", player.get_move_speed(), 5.0, 0.1)
	await _ticks(60)


func _doors() -> void:
	# World is grid meters less 24. The street door is world x 0..1 on the line z = 2; walls are 0.1 thick.
	for start_x: float in [0.5, 0.32, 0.68]:
		await _walk(Vector3(start_x, 0.0, 4.5), 0.0, [KEY_W], 60)
		_check("walks through a 1 m door from x %.2f" % start_x, player.global_position.z < 0.5,
				"ended at %s" % player.global_position)
	await _walk(Vector3(0.05, 0.0, 3.0), 0.0, [KEY_W], 60)
	_check("clipping a door jamb slides in", player.global_position.z < 1.0, "ended at %s" % player.global_position)
	await _walk(Vector3(-0.5, 0.0, 4.0), -0.5, [KEY_SHIFT, KEY_W], 45)
	_check("sprinting through the door at an angle", player.global_position.z < 1.6, "ended at %s" % player.global_position)
	world.clock.set_speed(2)
	await _walk(Vector3(0.5, 0.0, 6.0), 0.0, [KEY_SHIFT, KEY_W], 24)
	_check("sprinting through at 2x", player.global_position.z < 0.5, "ended at %s" % player.global_position)
	world.clock.set_speed(1)
	await _walk(Vector3(2.5, 0.0, 4.0), 0.0, [KEY_SHIFT, KEY_W], 60)
	_check("a wall stops the body", player.global_position.z > 2.3, "ended at %s" % player.global_position)
	# The staff door into the back room, world x = 1, z -4..-3, and the door out of it at x = 4.
	await _walk(Vector3(-0.5, 0.0, -3.5), -PI / 2.0, [KEY_W], 60)
	_check("walks through the staff door", player.global_position.x > 1.5, "ended at %s" % player.global_position)
	await _walk(Vector3(2.5, 0.0, -3.5), -PI / 2.0, [KEY_W], 60)
	_check("walks out of the back door", player.global_position.x > 4.5, "ended at %s" % player.global_position)
	# Sliding along a long wall must not catch on the joins between cells.
	await _walk(Vector3(-1.0, 0.0, 1.55), -PI / 2.0 - 0.3, [KEY_W], 60)
	_check("slides along a wall without catching", player.global_position.x > 2.5, "ended at %s" % player.global_position)


func _interaction() -> void:
	# Till: world x 1.5..3.5, z 0..1.
	await _walk(Vector3(2.5, 0.0, -1.5), PI, [], 1)
	player.look(_degrees(0.0, 30.0))
	await _ticks(3)
	_check("targets the till", names_seen.size() == 1 and names_seen[0] == "Till", str(names_seen))
	_check("brackets frame the till", _brackets_frame(Vector3(2.5, 0.5, 0.5)), "corner positions")
	var till: Vector2i = player.interaction.get_selected()
	_tap(KEY_F)
	await _ticks(2)
	_check("F emits pressed", pressed_log == [till], str(pressed_log))
	pressed_log.clear()
	_mouse(MOUSE_BUTTON_LEFT, true)
	await _ticks(60)
	_check("nothing pressed until release", pressed_log.is_empty(), str(pressed_log))
	_mouse(MOUSE_BUTTON_LEFT, false)
	await _ticks(2)
	_check("releasing after a long hold is not a click", pressed_log.is_empty(), str(pressed_log))
	for held: int in [3, 12, 20]:
		pressed_log.clear()
		_mouse(MOUSE_BUTTON_LEFT, true)
		await _ticks(held)
		_mouse(MOUSE_BUTTON_LEFT, false)
		await _ticks(2)
		var is_click: bool = held <= 15
		var expected: Array[Vector2i] = []
		if is_click:
			expected.append(till)
		_check("button down %d ticks %s" % [held, "clicks" if is_click else "does not click"],
				pressed_log == expected, str(pressed_log))

	await _walk(Vector3(2.5, 0.0, 3.2), 0.0, [], 1)
	player.look(_degrees(0.0, 25.0))
	await _ticks(3)
	_check("walls block the crosshair", names_seen.is_empty(), str(names_seen))
	_check("brackets hide with no target", not _brackets_shown(), "corner visibility")
	await _walk(Vector3(-2.5, 0.0, 0.5), -PI / 2.0, [], 1)
	player.look(_degrees(0.0, 13.0))
	await _ticks(3)
	_check("nothing beyond 3 m", names_seen.is_empty(), str(names_seen))

	# Two things in a line: the wheel chooses between them.
	world.build.place_object(0, 0, &"dry_shelf", _c(24.5, 23.5), 1)
	await _walk(Vector3(-0.8, 0.0, 0.5), -PI / 2.0, [], 1)
	player.look(_degrees(0.0, 19.0))
	await _ticks(3)
	_check("collects targets one behind another", names_seen.size() == 2, str(names_seen))
	_mouse(MOUSE_BUTTON_WHEEL_UP, true)
	await _ticks(2)
	_check("scroll picks the other", selected_seen == 1 and player.interaction.get_selected() != Vector2i(-1, -1),
			"selected %d" % selected_seen)
	player.set_active(false)
	await _ticks(2)
	_check("inactive clears targets", names_seen.is_empty() and player.interaction.get_selected() == Vector2i(-1, -1),
			str(names_seen))
	var at: Vector3 = player.global_position
	_key(KEY_W, true)
	await _ticks(30)
	_check("inactive ignores movement keys", player.global_position.distance_to(at) < 0.05, str(player.global_position))
	_key(KEY_W, false)
	_check("eye camera does not draw the own body", player.camera.cull_mask & Player.BODY_RENDER_LAYER == 0, "cull mask")


## Cells for a place or a length in grid meters.
static func _c(x: float, y: float) -> Vector2i:
	return Vector2i((Vector2(x, y) / BuildGrid.CELL).round())


static func _r(x: float, y: float, width: float, depth: float) -> Rect2i:
	return Rect2i(_c(x, y), _c(width, depth))


func _def(id: StringName, size: Vector2i, height: float) -> ObjectDef:
	var def: ObjectDef = ObjectDef.new()
	def.id = id
	def.display_name = String(id)
	def.size = size
	def.height = height
	return def


func _tick() -> void:
	await get_tree().physics_frame


func _ticks(count: int) -> void:
	for i: int in count:
		await _tick()


func _key(code: Key, down: bool) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(code: Key) -> void:
	_key(code, true)
	_key(code, false)


func _mouse(button: MouseButton, down: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _release_all() -> void:
	for code: Key in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SHIFT, KEY_CTRL, KEY_SPACE]:
		_key(code, false)


func _place(at: Vector3, facing: float = 0.0) -> void:
	_release_all()
	await _tick()
	player.teleport(at, facing)
	await _ticks(5)


func _walk(from: Vector3, facing: float, keys: Array, ticks: int) -> void:
	await _place(from, facing)
	for code: Key in keys:
		_key(code, true)
	await _ticks(ticks)
	_release_all()


func _top_speed(keys: Array) -> float:
	await _place(FIELD)
	for code: Key in keys:
		_key(code, true)
	await _ticks(90)
	var from: Vector3 = player.global_position
	await _ticks(60)
	var speed: float = player.global_position.distance_to(from)
	_release_all()
	return speed


func _jump_height(keys: Array, crouch_after: bool = false) -> float:
	await _place(FIELD)
	if not crouch_after:
		for code: Key in keys:
			_key(code, true)
	_tap(KEY_SPACE)
	await _ticks(2)
	if crouch_after:
		for code: Key in keys:
			_key(code, true)
	var highest: float = 0.0
	for i: int in 70:
		await _tick()
		highest = maxf(highest, player.global_position.y)
	_release_all()
	await _ticks(30)
	return highest


func _count_takeoffs(ticks: int) -> int:
	var count: int = 0
	var rising: bool = false
	for i: int in ticks:
		await _tick()
		var up: bool = player.linear_velocity.y > 1.0
		if up and not rising:
			count += 1
		rising = up
	return count


func _report(label: String, value: float, expected: float, tolerance: float) -> void:
	_check(label, absf(value - expected) <= tolerance, "%.3f (want %.2f)" % [value, expected])


func _check(label: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
	print("%s  %s: %s" % ["PASS" if ok else "FAIL", label, detail])


func _brackets_shown() -> bool:
	for child: Node in player.interaction.get_children():
		if (child as Sprite3D).visible:
			return true
	return false


## The four corners, on screen, surround the given point.
func _brackets_frame(point: Vector3) -> bool:
	var corners: Array[Node] = player.interaction.get_children()
	if corners.size() != 4 or not _brackets_shown():
		return false
	var top_left: Vector2 = player.camera.unproject_position((corners[0] as Sprite3D).global_position)
	var bottom_right: Vector2 = player.camera.unproject_position((corners[3] as Sprite3D).global_position)
	var middle: Vector2 = player.camera.unproject_position(point)
	return Rect2(top_left, bottom_right - top_left).has_point(middle)


## Mouse counts that turn by these angles at the current sensitivity.
func _degrees(right: float, down: float) -> Vector2:
	return Vector2(right, down) / (player.sensitivity * player.sensitivity_scale * 0.05)


## Walls, floors and ground under awkward conditions. Every check moves with real key presses.
func _geometry() -> void:
	player.set_active(true)
	world.money.earn(1000000, &"test")

	# The street wall (world z = 2) and the till (world x 1.5..3.5, z 0..1).
	await _crouch_beside("the street wall", Vector3(2.5, 0.0, 3.5), 0.0)
	await _crouch_beside("the till", Vector3(2.5, 0.0, -1.5), PI)

	world.build.place_object(0, 0, &"tall", _c(27, 25), 0)
	await _jump_at_wall("a 2.1 m object", world.get_grid(0), Vector3(27.5, 2.1, 25.5), 26.0)

	await _place(Vector3(2.5, UP + 0.3, 2.0), -PI / 2.0)
	await _ticks(40)
	_check("stands on a wall top", absf(player.global_position.y - UP) < 0.05 and player.is_grounded(),
			"feet %.3f" % player.global_position.y)
	_key(KEY_W, true)
	await _ticks(12)
	_release_all()
	_check("walks along a wall top", player.global_position.x > 3.0 and absf(player.global_position.y - UP) < 0.05,
			"at %s" % player.global_position)

	for edge_at: float in [998.0, 4998.0]:
		await _walk(Vector3(edge_at, 0.0, 100.0), -PI / 2.0, [KEY_SHIFT, KEY_W], 60)
		await _ticks(30)
		_check("ground continues past x %.0f" % edge_at,
				player.global_position.x > edge_at + 4.0 and absf(player.global_position.y) < 0.05,
				"at %s" % player.global_position)

	# A floor one level up, outside the shop: grid x 20..24, y 27..30.
	world.build.place_floor(0, 1, _r(20, 27, 4, 3))
	await _place(Vector3(-3.0, UP + 0.3, 4.5), -PI / 2.0)
	await _ticks(40)
	_check("a level 1 floor holds the player", absf(player.global_position.y - UP) < 0.05,
			"feet %.3f" % player.global_position.y)
	_key(KEY_W, true)
	await _ticks(30)
	_release_all()
	_check("walks across a level 1 floor", player.global_position.x > -1.5 and absf(player.global_position.y - UP) < 0.05,
			"at %s" % player.global_position)

	# An L-shaped upper floor over the shop: two slabs and the walls under them, all flush.
	world.build.place_floor(0, 1, _r(19, 19, 9, 4))
	world.build.place_floor(0, 1, _r(19, 23, 5, 3))
	for run: Array in [[Vector3(-4.5, UP + 0.05, -3.5), -PI / 2.0], [Vector3(-3.5, UP + 0.05, -4.5), PI], [Vector3(3.5, UP + 0.05, -2.5), PI / 2.0],
			[Vector3(-4.5, UP + 0.05, -4.5), -PI / 2.0 - 0.7]]:
		await _place(run[0], run[1])
		await _ticks(20)
		_key(KEY_SHIFT, true)
		_key(KEY_W, true)
		var off: float = 0.0
		for i: int in 45:
			await _tick()
			off = maxf(off, absf(player.global_position.y - UP))
		_release_all()
		_check("no bumps running over an upper floor from %s" % run[0], off < 0.02, "height off by up to %.3f m" % off)

	# A grid added after setup(), 1.5 m up.
	var raised: BuildGrid = _add_grid(1, Vector3(40.0, 1.5, 40.0), 0.0)
	await _ticks(2)
	world.build.place_floor(1, 0, _r(0, 0, 6, 6))
	await _place(Vector3(42.0, 1.8, 42.0))
	await _ticks(40)
	_check("a grid at y 1.5 holds the player", absf(player.global_position.y - raised.origin.y) < 0.05,
			"feet %.3f" % player.global_position.y)
	await _place(Vector3(20.0, 0.0, 20.0))
	_check("ground stays at y 0 under a raised grid", absf(player.global_position.y) < 0.05,
			"feet %.3f" % player.global_position.y)

	# Added while the player already stands next to it, then built on.
	await _place(Vector3(62.5, 0.0, 62.1), PI)
	_add_grid(2, Vector3(60.0, 0.0, 60.0), 0.0)
	await _ticks(2)
	var edges := Builder.line_edges(_c(0, 3), _c(6, 3))
	world.build.place_walls(2, 0, edges)
	await _ticks(2)
	_key(KEY_W, true)
	await _ticks(60)
	_release_all()
	_check("a grid added after setup blocks the player", player.global_position.z < 62.7,
			"ended at %s" % player.global_position)

	var turned: BuildGrid = _add_grid(3, Vector3(80.0, 0.0, 80.0), 0.5)
	edges = Builder.line_edges(_c(0, 3), _c(8, 3))
	world.build.place_walls(3, 0, edges)
	world.build.place_object(3, 0, &"tall", _c(2, 2), 0)
	await _crouch_beside("a turned wall", turned.get_transform() * Vector3(5.5, 0.0, 1.5), PI + turned.yaw)
	await _jump_at_wall("a 2.1 m object on a turned grid", turned, Vector3(2.5, 2.1, 2.5), 3.0)


func _add_grid(id: int, origin: Vector3, yaw: float) -> BuildGrid:
	var grid: BuildGrid = BuildGrid.new(id, _c(10, 10), origin, yaw)
	grid.owned.append(_r(0, 0, 10, 10))
	world.grids.append(grid)
	return grid


## Walks into something, lets go of everything, then taps crouch.
func _crouch_beside(label: String, from: Vector3, facing: float) -> void:
	await _walk(from, facing, [KEY_W], 60)
	await _ticks(20)
	for held: int in [1, 10]:
		_key(KEY_CTRL, true)
		await _ticks(held)
		_key(KEY_CTRL, false)
		await _ticks(30)
		_check("stands up after crouching %d ticks beside %s" % [held, label], not player.is_crouched(),
				"crouched %s at %s" % [player.is_crouched(), player.global_position])


## Starts on top of a tall object and runs and jumps at the wall on the local line z = wall_z.
func _jump_at_wall(label: String, grid: BuildGrid, local_from: Vector3, wall_z: float) -> void:
	await _place(grid.get_transform() * local_from, PI + grid.yaw)
	await _ticks(20)
	var height: float = player.global_position.y
	_key(KEY_W, true)
	_tap(KEY_SPACE)
	var furthest: float = -INF
	for i: int in 60:
		await _tick()
		furthest = maxf(furthest, (grid.get_transform().affine_inverse() * player.global_position).z)
	_release_all()
	_check("cannot jump through a wall from %s" % label, absf(height - 2.1) < 0.05 and furthest < wall_z - 0.25,
			"started at %.2f, reached z %.2f of wall %.1f" % [height, furthest, wall_z])
