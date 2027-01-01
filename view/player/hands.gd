class_name Hands
extends Node3D
## The two hands in first person: taking boxes, filling displays, putting boxes down, and the boxes
## seen in them. Left click is the left hand and right click the right one. It changes the world only
## through Stock.

## F, or a click with either hand, on something to use: the computer.
signal used(object_id: int)
## The line in `hint` changed.
signal hint_changed

## What a button that is down is doing. A hold never turns into something else.
enum Hold { NONE, FILL, SPENT }

const ACTIONS: Array[StringName] = [&"primary", &"secondary"]
const HAND_NAMES: PackedStringArray = ["Left", "Right"]
const COMPUTER := &"computer_desk"
## Extra room around a box that still picks it, in meters. It never reaches past anything solid.
const BOX_MARGIN := 0.1
## How far inside a box the point is that the room around it is checked from. A box may stick a
## little into a wall.
const BOX_INSET := 0.08
## Width of the squares the box stacks are sorted into, in meters.
const BUCKET := 1.0
const CLEAR_SECONDS := 0.6
const MESSAGE_SECONDS := 1.2
## Held boxes are tiny and close to the eye, so that they stay inside the body and never reach a wall.
const HELD_SCALE := 0.115
const HELD_AT := Vector3(0.162, -0.108, -0.135)


## What is at the crosshair.
class Aim:
	extends RefCounted
	## The top box of the stack aimed at, or null.
	var box: Stock.Box
	var display: PlacedObject
	var computer: PlacedObject
	## Free floor within reach.
	var floor_grid: BuildGrid
	var floor_level := 0
	## In that grid's space, meters.
	var floor_point: Vector2


## The game turns this off in build mode.
var enabled := true:
	set(value):
		enabled = value
		if not value:
			end_holds()
## Why the thing aimed at won't do, for the tip at the crosshair. "" for nothing.
var tip := ""
## What the clicks would do now; "" when there is nothing to say.
var hint := ""
var aim := Aim.new()

var _world: World
var _player: Player
var _overlay: HandsOverlay
var _holds: Array[Hold] = [Hold.NONE, Hold.NONE]
var _clear_target := -1
var _clear_seconds := 0.0
var _message := ""
var _message_left := 0.0
var _held: Array[Node3D] = []
var _carried: Array[Node3D] = []
var _highlight: MeshInstance3D
var _landing: MeshInstance3D
## The top box of every stack, by (grid, level, square x, square y), so that looking costs the same
## however many boxes there are.
var _tops: Dictionary[Vector4i, Array] = {}
var _tops_stale := true


func setup(world: World, player: Player, overlay: HandsOverlay) -> void:
	_world = world
	_player = player
	_overlay = overlay
	player.interaction.describe = _describe
	for hand: int in 2:
		var side := -1.0 if hand == Stock.Hand.LEFT else 1.0
		var held := StockView.make_box()
		player.camera.add_child(held)
		held.transform = Transform3D(Basis(Vector3.UP, -side * 0.3).scaled(Vector3.ONE * HELD_SCALE),
				Vector3(HELD_AT.x * side, HELD_AT.y, HELD_AT.z))
		_held.append(held)
		var carried := StockView.make_box()
		player.visual.add_child(carried)
		carried.transform = Transform3D(Basis.from_scale(Vector3.ONE * 0.85), Vector3(0.45 * side, 0.85, -0.05))
		for part: Node in carried.get_children():
			(part as VisualInstance3D).layers = Player.BODY_RENDER_LAYER
		_carried.append(carried)
	_highlight = _make_outline(Color(1.0, 1.0, 1.0, 0.9), 0.014)
	_landing = _make_outline(Color(1.0, 1.0, 1.0, 0.35), 0.01)
	world.stock.boxes_changed.connect(_refresh_held)
	world.stock.boxes_changed.connect(func() -> void: _tops_stale = true)
	world.stock.box_changed.connect(func(_id: int) -> void: _refresh_held())
	_refresh_held()


## Lets go of every hold, leaving the boxes where they are.
func end_holds() -> void:
	_holds = [Hold.NONE, Hold.NONE]
	_clear_target = -1
	_clear_seconds = 0.0


func hold(hand: int) -> Hold:
	return _holds[hand]


## The box meshes in the first-person view and on the body, for tests.
func held_node(hand: int) -> Node3D:
	return _held[hand]


func landing() -> MeshInstance3D:
	return _landing


func _is_live() -> bool:
	return enabled and _player != null and _player.is_active()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		end_holds()


func _unhandled_input(event: InputEvent) -> void:
	if not _is_live():
		return
	for hand: int in 2:
		if event.is_action_pressed(ACTIONS[hand]):
			if _press(hand):
				get_viewport().set_input_as_handled()
			return
		if event.is_action_released(ACTIONS[hand]):
			_holds[hand] = Hold.NONE
			return
	if event.is_action_pressed(&"interact"):
		_look()
		if aim.computer != null:
			used.emit(aim.computer.id)
			get_viewport().set_input_as_handled()
		elif aim.display != null:
			var shelf := _world.stock.shelf(aim.display.id)
			if shelf != null and shelf.product_id != &"":
				_clear_target = aim.display.id
				_clear_seconds = 0.0
			get_viewport().set_input_as_handled()


## Returns whether the click was used.
func _press(hand: int) -> bool:
	_look()
	var stock := _world.stock
	var box := stock.held(hand as Stock.Hand)
	_holds[hand] = Hold.SPENT
	if aim.computer != null:
		used.emit(aim.computer.id)
		return true
	if box == null:
		if aim.box == null:
			return false
		var taken := stock.take(hand as Stock.Hand, aim.box.id)
		if not taken.ok:
			_say(taken.reason)
		return true
	if aim.box != null:
		# On top of that stack; the sim moves it beside if the stack is full.
		var stacked := stock.drop(hand as Stock.Hand, aim.box.grid_id, aim.box.level, aim.box.spot)
		if not stacked.ok:
			_say(stacked.reason)
		return true
	if aim.display != null:
		_holds[hand] = Hold.FILL
		return true
	if aim.floor_grid != null:
		var dropped := stock.drop(hand as Stock.Hand, aim.floor_grid.id, aim.floor_level, aim.floor_point)
		if not dropped.ok:
			_say(dropped.reason)
		return true
	return false


func _process(delta: float) -> void:
	if _world == null:
		return
	_message_left = maxf(_message_left - delta, 0.0)
	if not _is_live():
		end_holds()
		_player.interaction.covered = false
		aim = Aim.new()
		tip = ""
		_message_left = 0.0
		_set_hint("")
		_highlight.hide()
		_landing.hide()
		_overlay.set_aimed("")
		_overlay.set_ring(-1.0, Color.WHITE)
		_show_held()
		return
	_look()
	_fill(delta)
	_clear(delta)
	_show_aim()
	_show_held()


func _fill(delta: float) -> void:
	for hand: int in 2:
		if _holds[hand] != Hold.NONE and not Input.is_action_pressed(ACTIONS[hand]):
			_holds[hand] = Hold.NONE
		if _holds[hand] == Hold.FILL and aim.display != null and _world.stock.held(hand as Stock.Hand) != null:
			_world.stock.fill(hand as Stock.Hand, aim.display.id, delta * _world.clock.hands_speed())


func _clear(delta: float) -> void:
	if _clear_target == -1:
		return
	if not Input.is_action_pressed(&"interact") or aim.display == null or aim.display.id != _clear_target:
		_clear_target = -1
		return
	_clear_seconds += delta
	if _clear_seconds >= CLEAR_SECONDS:
		var cleared := _world.stock.set_product(_clear_target, &"")
		if not cleared.ok:
			_say(cleared.reason)
		# Once per press.
		_clear_target = -1


func _say(text: String) -> void:
	_message = text
	_message_left = MESSAGE_SECONDS


# Looking

func _look() -> void:
	aim = Aim.new()
	var camera := _player.camera
	var from := camera.global_position
	var way := -camera.global_basis.z
	var reach := _player.interaction.default_reach
	var query := PhysicsRayQueryParameters3D.create(from, from + way * reach,
			PlayerColliders.LAYER_SOLID | PlayerColliders.LAYER_TARGET)
	query.exclude = [_player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var blocked: float = from.distance_to(hit["position"]) if not hit.is_empty() else reach
	# A hand that is filling looks past boxes, so that one lying in the way can't break the hold.
	if not _holds.has(Hold.FILL):
		aim.box = _box_at(from, way, minf(blocked + 0.01, reach))
	_player.interaction.covered = aim.box != null
	if aim.box != null:
		return
	var selected := _player.interaction.get_selected()
	var grid: BuildGrid = _world.get_grid(selected.x) if selected != Interaction.NOTHING else null
	var object: PlacedObject = grid.get_object(selected.y) if grid != null else null
	if object != null:
		if object.def_id == COMPUTER:
			aim.computer = object
		elif _world.stock.shelf(object.id) != null:
			aim.display = object
		return
	_look_at_floor(from, way, blocked, reach)


## The top box of the stack nearest the crosshair, among those the ray passes close enough to.
func _box_at(from: Vector3, way: Vector3, reach: float) -> Stock.Box:
	if _tops_stale:
		_sort_boxes()
	var found: Array = []
	var half := Vector2(GoodsMeshes.BOX.x, GoodsMeshes.BOX.z) * 0.5 + Vector2.ONE * BOX_MARGIN
	for grid: BuildGrid in _world.grids:
		var to_grid := grid.get_transform().affine_inverse()
		var start := to_grid * from
		var along := to_grid.basis * way
		for top: Stock.Box in _stacks_along(grid.id, start, start + along * reach, half):
			var base := top.level * BuildGrid.LEVEL_HEIGHT
			var height := (top.stack + 1) * GoodsMeshes.BOX.y
			var bounds := AABB(Vector3(top.spot.x - half.x, base - BOX_MARGIN, top.spot.y - half.y),
					Vector3(half.x * 2.0, height + BOX_MARGIN * 2.0, half.y * 2.0))
			var at: Variant = bounds.intersects_ray(start, along)
			if at == null or start.distance_to(at) > reach:
				continue
			var axis := Vector3(top.spot.x, base, top.spot.y)
			var closest := Geometry3D.get_closest_points_between_segments(start, start + along * (reach + 1.0),
					axis, axis + Vector3.UP * height)
			# Nearest the crosshair, and of two alike the one in front.
			found.append([snappedf(closest[0].distance_to(closest[1]), 0.01), start.distance_to(at), top.id, top, at])
	found.sort()
	for entry: Array in found:
		if _on_box_side(entry[3], entry[4]):
			return entry[3]
	return null


## Whether nothing solid lies between the stack and `at`, where the ray met the room around it, in
## the stack's grid. That room never reaches past a wall or a floor, so nothing behind one can be
## named, taken or stacked on.
func _on_box_side(box: Stock.Box, at: Vector3) -> bool:
	var to_world := _world.get_grid(box.grid_id).get_transform()
	var base := box.level * BuildGrid.LEVEL_HEIGHT
	var reach := Vector2(GoodsMeshes.BOX.x, GoodsMeshes.BOX.z) * 0.5 - Vector2.ONE * BOX_INSET
	var low := Vector3(box.spot.x - reach.x, base + 0.02, box.spot.y - reach.y)
	var high := Vector3(box.spot.x + reach.x, base + (box.stack + 1) * GoodsMeshes.BOX.y - 0.02,
			box.spot.y + reach.y)
	var query := PhysicsRayQueryParameters3D.create(to_world * at.clamp(low, high), to_world * at,
			PlayerColliders.LAYER_SOLID)
	query.exclude = [_player.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _sort_boxes() -> void:
	_tops_stale = false
	var tops: Dictionary[Array, Stock.Box] = {}
	for box: Stock.Box in _world.stock.boxes():
		if box.hand != Stock.NO_HAND:
			continue
		var key: Array = [box.grid_id, box.level, box.spot]
		if not tops.has(key) or tops[key].stack < box.stack:
			tops[key] = box
	_tops.clear()
	for top: Stock.Box in tops.values():
		var square := Vector2i((top.spot / BUCKET).floor())
		var key := Vector4i(top.grid_id, top.level, square.x, square.y)
		if not _tops.has(key):
			_tops[key] = []
		_tops[key].append(top)


## The stacks that a ray from start to end, in grid space, could come near.
func _stacks_along(grid_id: int, start: Vector3, end: Vector3, half: Vector2) -> Array:
	var low := start.min(end)
	var high := start.max(end)
	var first := Vector2i(((Vector2(low.x, low.z) - half) / BUCKET).floor())
	var last := Vector2i(((Vector2(high.x, high.z) + half) / BUCKET).floor())
	# A level lower too, as a high stack reaches up.
	var bottom := maxi(floori(low.y / BuildGrid.LEVEL_HEIGHT) - 1, 0)
	var top := floori((high.y + BOX_MARGIN) / BuildGrid.LEVEL_HEIGHT)
	var result: Array = []
	for level: int in range(bottom, top + 1):
		for y: int in range(first.y, last.y + 1):
			for x: int in range(first.x, last.x + 1):
				result.append_array(_tops.get(Vector4i(grid_id, level, x, y), []))
	return result


func _look_at_floor(from: Vector3, way: Vector3, blocked: float, reach: float) -> void:
	for grid: BuildGrid in _world.grids:
		var to_grid := grid.get_transform().affine_inverse()
		var start := to_grid * from
		var along := to_grid.basis * way
		var level := maxi(floori(((to_grid * _player.global_position).y + 0.1) / BuildGrid.LEVEL_HEIGHT), 0)
		if along.y > -0.01:
			continue
		var distance := (level * BuildGrid.LEVEL_HEIGHT - start.y) / along.y
		# Barely past what the ray hit: any further and it is the floor behind a wall.
		if distance < 0.0 or distance > reach or distance > blocked + 0.005:
			continue
		var point := Vector2(start.x + along.x * distance, start.z + along.z * distance)
		var cell := BuildGrid.cell_at(point)
		if not Rect2i(Vector2i.ZERO, grid.size).has_point(cell) or not _is_bare(grid, level, cell):
			continue
		aim.floor_grid = grid
		aim.floor_level = level
		aim.floor_point = point
		return


func _is_bare(grid: BuildGrid, level: int, cell: Vector2i) -> bool:
	if level > 0 and grid.get_floor(level, cell) == BuildGrid.FloorKind.NONE:
		return false
	var object_id := grid.get_object_at(level, cell)
	return object_id == -1 or not _world.defs[grid.get_object(object_id).def_id].blocks_walking


# Showing

## The name by the crosshair for a piece of furniture.
func _describe(object: PlacedObject, def_name: String) -> String:
	var shelf := _world.stock.shelf(object.id)
	if shelf == null:
		return def_name
	if shelf.product_id == &"":
		return "%s, Empty" % def_name
	return "%s, %s %d/%d" % [def_name, _world.stock.products[shelf.product_id].display_name, shelf.units,
			_world.stock.capacity(object.id)]


func _show_aim() -> void:
	var stock := _world.stock
	var boxes: Array[Stock.Box] = [stock.held(Stock.Hand.LEFT), stock.held(Stock.Hand.RIGHT)]
	_overlay.set_aimed("" if aim.box == null else "%s, %d units" % [
			stock.products[aim.box.product_id].display_name, aim.box.units])

	var reasons := PackedStringArray()
	var does := PackedStringArray()
	for hand: int in 2:
		var side := HAND_NAMES[hand]
		var click := side + " click"
		if aim.computer != null:
			continue
		if aim.box != null and boxes[hand] == null:
			does.append(click + ": take box")
		elif boxes[hand] != null and (aim.box != null or (aim.display == null and aim.floor_grid != null)):
			var check := _check_put(hand)
			if not check.ok:
				reasons.append(_said_by(side, boxes, check.reason))
			elif aim.box != null and check.spot.is_equal_approx(aim.box.spot):
				does.append(click + ": put box on top")
			else:
				does.append(click + ": put box down")
		elif boxes[hand] != null and aim.display != null:
			var check := stock.check_fill(hand as Stock.Hand, aim.display.id, 0.0)
			if check.ok:
				does.append("Hold %s: fill" % click.to_lower())
			else:
				reasons.append(_said_by(side, boxes, check.reason))
	if aim.computer != null:
		does.append("F or click: use computer")
	elif aim.display != null:
		var shelf := stock.shelf(aim.display.id)
		if shelf.product_id != &"":
			does.append("Hold F: clear product")
	_set_hint("    ".join(does))
	# Both hands refused for the same reason read as one line.
	if reasons.size() == 2 and reasons[0].trim_prefix("Left: ") == reasons[1].trim_prefix("Right: "):
		reasons = PackedStringArray([reasons[0].trim_prefix("Left: ")])
	tip = _message if _message_left > 0.0 else "\n".join(reasons)

	if _clear_target != -1:
		_overlay.set_ring(_clear_seconds / CLEAR_SECONDS, UiStyle.BAD)
	elif aim.display != null and (boxes[0] != null or boxes[1] != null):
		_overlay.set_ring(_fullness(aim.display.id, boxes), UiStyle.GOOD)
	else:
		_overlay.set_ring(-1.0, Color.WHITE)

	_highlight.visible = aim.box != null
	if aim.box != null:
		_highlight.global_transform = _world.get_grid(aim.box.grid_id).get_transform() \
				* StockView.box_transform(aim.box)
	_show_landing(boxes)


## With boxes in both hands, says which one it is about.
func _said_by(side: String, boxes: Array[Stock.Box], reason: String) -> String:
	return "%s: %s" % [side, reason] if boxes[0] != null and boxes[1] != null else reason


## What putting this hand's box down where aimed would do: on the stack aimed at, or on the floor.
func _check_put(hand: int) -> StockCheck:
	if aim.box != null:
		return _world.stock.check_drop(hand as Stock.Hand, aim.box.grid_id, aim.box.level, aim.box.spot)
	return _world.stock.check_drop(hand as Stock.Hand, aim.floor_grid.id, aim.floor_level, aim.floor_point)


## How full a display is, counting the part of a unit already in; -1 if no box in hand goes on it.
func _fullness(object_id: int, boxes: Array[Stock.Box]) -> float:
	var shelf := _world.stock.shelf(object_id)
	var full := _world.stock.capacity(object_id)
	if full == 0:
		for hand: int in 2:
			if boxes[hand] != null and _world.stock.check_fill(hand as Stock.Hand, object_id, 0.0).ok:
				return 0.0
		return -1.0
	return (shelf.units + shelf.progress) / full


## The outline of where a box would go: on the stack aimed at, or on the floor.
func _show_landing(boxes: Array[Stock.Box]) -> void:
	var hand := 0 if boxes[0] != null else 1
	_landing.visible = false
	if boxes[hand] == null or (aim.box == null and aim.floor_grid == null):
		return
	var grid := _world.get_grid(aim.box.grid_id) if aim.box != null else aim.floor_grid
	var level := aim.box.level if aim.box != null else aim.floor_level
	var check := _check_put(hand)
	if not check.ok:
		return
	var there := Stock.Box.new()
	there.level = level
	there.spot = check.spot
	there.stack = check.stack
	_landing.global_transform = grid.get_transform() * StockView.box_transform(there)
	_landing.visible = true


func _set_hint(text: String) -> void:
	if text == hint:
		return
	hint = text
	hint_changed.emit()


func _refresh_held() -> void:
	for hand: int in 2:
		var box := _world.stock.held(hand as Stock.Hand)
		for node: Node3D in [_held[hand], _carried[hand]]:
			node.visible = box != null
			if box != null:
				StockView.tint_box(node, _world.stock.products[box.product_id])


func _show_held() -> void:
	var camera := _player.camera
	var seen := get_viewport().get_camera_3d() == camera
	for hand: int in 2:
		var box := _world.stock.held(hand as Stock.Hand)
		_held[hand].visible = box != null and seen
		if box == null or not seen:
			_overlay.set_held(hand, "", Vector2.ZERO)
			continue
		var top := _held[hand].global_position + camera.global_basis.y * (GoodsMeshes.BOX.y * HELD_SCALE)
		_overlay.set_held(hand, "%s\n%d units" % [_world.stock.products[box.product_id].display_name, box.units],
				camera.unproject_position(top) - Vector2(0, 14))


func _make_outline(color: Color, thick: float) -> MeshInstance3D:
	var instance := OutlineMesh.make(GoodsMeshes.BOX, thick, color)
	add_child(instance)
	return instance
