class_name TillWork
extends Node3D
## Working the till by hand in first person: aiming at goods on the counter, clicking to scan them,
## and counting out change with the number keys. It changes the world only through Shop, by way of
## TillView.scan() and give_change(). Add it after Hands, so that it hears input first.

## The line in `hint` changed.
signal hint_changed

## Bills and coins, on keys 1 up. Totals are multiples of 5 cents, so 1c is never needed.
const DENOMINATIONS: Array[int] = [2000, 1000, 500, 100, 25, 10, 5]
const WRONG_SIDE := "Stand behind the till"
const NO_ROOM := "No room to stand behind this till"
## How far behind the till's middle the server must be, in its own space: the counter faces +Z.
const BEHIND_MIN := 0.35
## An item is picked when the crosshair passes this close to its middle; the nearest wins.
const PICK_RADIUS := 0.17
## The counter and what is on it, in the till's space.
const COUNTER := AABB(Vector3(-1.0, 0.0, -0.5), Vector3(2.0, 1.45, 1.0))
const COUNTER_MIDDLE := Vector3(0.0, 1.1, 0.0)


## What has been counted out for one cash sale.
class Count:
	extends RefCounted
	var customer_id := -1
	var change_due := 0
	var cash_given := 0
	## Indexes into DENOMINATIONS, in the order pressed.
	var pressed: Array[int] = []


## What the clicks would do now; "" when there is nothing to say.
var hint := ""
## The till being served at, -1 for none.
var at_till := -1
## The item at the crosshair: its till and index in Shop.Till.items, -1 for none.
var aimed_till := -1
var aimed_item := -1
var overlay: TillOverlay

var _world: World
var _player: Player
var _tool: BuildTool
var _view: TillView
var _counts: Dictionary[int, Count] = {}
var _highlight: MeshInstance3D
## The till whose counter is under the crosshair, -1 for none.
var _aimed_counter := -1


func setup(world: World, player: Player, tool: BuildTool, view: TillView) -> void:
	_world = world
	_player = player
	_tool = tool
	_view = view
	overlay = TillOverlay.new()
	add_child(overlay)
	_highlight = OutlineMesh.make(Vector3.ONE, 0.05, Color.WHITE)
	add_child(_highlight)


## Call when the computer screen is taken up or left.
func set_screen_mode(on: bool) -> void:
	overlay.set_screen_mode(on)


func _is_live() -> bool:
	return _player != null and _player.is_active() and not _tool.build_mode and not _tool.is_holding()


func _to_till(till_id: int) -> Transform3D:
	return _view.counter(till_id).node.global_transform.affine_inverse()


## Whether the player is on the server's side of this till.
func _is_behind(till_id: int) -> bool:
	var local := _to_till(till_id) * _player.global_position
	return local.z <= -BEHIND_MIN and absf(local.y) < 1.0


## Whether no wall lies between these two points. Furniture is looked over.
func _clear(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, PlayerColliders.LAYER_SOLID)
	var skipped: Array[RID] = [_player.get_rid()]
	while true:
		query.exclude = skipped
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return true
		var body := hit["collider"] as CollisionObject3D
		if body == null or not body.has_meta(&"object_id"):
			break
		skipped.append(body.get_rid())
	return false


## Within the player's reach and not behind a wall.
func _reaches(point: Vector3) -> bool:
	var eye := _player.camera.global_position
	return eye.distance_to(point) <= _player.interaction.default_reach and _clear(eye, point)


## The till to serve at: the one aimed at if the player is behind it, else the nearest in reach that
## has someone, else the nearest. -1 for none.
func _till_served() -> int:
	for till_id: int in [aimed_till, _aimed_counter]:
		if till_id >= 0 and _is_behind(till_id):
			return till_id
	var found := -1
	var best := INF
	for till_id: int in _view.till_ids():
		var middle := _view.counter(till_id).node.global_transform * COUNTER_MIDDLE
		if not _is_behind(till_id) or not _reaches(middle):
			continue
		var till := _world.shop.till(till_id)
		var score := _player.camera.global_position.distance_to(middle)
		if till == null or till.customer_id < 0:
			score += 100.0
		if score < best:
			best = score
			found = till_id
	return found


## Whether someone could stand behind this till and reach over it.
func has_room_behind(till_id: int) -> bool:
	var counter := _view.counter(till_id)
	var to_world := counter.node.global_transform
	var grid := counter.grid
	var to_grid := grid.get_transform().affine_inverse()
	var level := grid.get_object(till_id).level
	for back: int in range(0, 8):
		for across: int in range(-7, 8):
			var spot := to_world * Vector3(across * 0.2, 0.0, -0.82 - back * 0.2)
			var local := to_grid * spot
			if _fits(grid, level, Vector2(local.x, local.z)) \
					and _clear(spot + Vector3.UP * _player.stand_eye, to_world * COUNTER_MIDDLE):
				return true
	return false


## Whether the body fits here: no furniture in the way and no wall through it.
func _fits(grid: BuildGrid, level: int, spot: Vector2) -> bool:
	var reach := Vector2.ONE * (_player.radius - 0.02)
	var low := BuildGrid.cell_at(spot - reach)
	var high := BuildGrid.cell_at(spot + reach)
	for y: int in range(low.y, high.y + 1):
		for x: int in range(low.x, high.x + 1):
			var cell := Vector2i(x, y)
			var object_id := grid.get_object_at(level, cell)
			if object_id != -1 and _world.defs[grid.get_object(object_id).def_id].blocks_walking:
				return false
			if (x > low.x and _blocks(grid, level, Edges.west(cell))) \
					or (y > low.y and _blocks(grid, level, Edges.north(cell))):
				return false
	return true


static func _blocks(grid: BuildGrid, level: int, edge: Vector3i) -> bool:
	var kind := grid.get_edge(level, edge)
	return kind != BuildGrid.EdgeKind.NONE and kind != BuildGrid.EdgeKind.DOOR


## The till at which change is being counted, or null.
func _cash_till() -> Shop.Till:
	if at_till < 0:
		return null
	var till := _world.shop.till(at_till)
	if till == null or till.customer_id < 0 or not till.items.is_empty() or till.cash_given == 0:
		return null
	return till


static func _fits_sale(count: Count, till: Shop.Till) -> bool:
	return till != null and till.items.is_empty() and count.customer_id == till.customer_id \
			and count.change_due == till.change_due and count.cash_given == till.cash_given


func _count(till: Shop.Till) -> Count:
	var count: Count = _counts.get(till.object_id)
	if count == null or not _fits_sale(count, till):
		count = Count.new()
		count.customer_id = till.customer_id
		count.change_due = till.change_due
		count.cash_given = till.cash_given
		_counts[till.object_id] = count
	return count


## Money counted for a sale that has ended or changed is forgotten, even while nobody looks.
func _drop_stale_counts() -> void:
	for till_id: int in _counts.keys():
		if not _fits_sale(_counts[till_id], _world.shop.till(till_id)):
			_counts.erase(till_id)


## Cents counted out so far at the till served at.
func counted() -> int:
	var till := _cash_till()
	if till == null:
		return 0
	var sum := 0
	for index: int in _count(till).pressed:
		sum += DENOMINATIONS[index]
	return sum


func _unhandled_input(event: InputEvent) -> void:
	if not _is_live():
		return
	_look()
	var right := event.is_action_pressed(&"secondary")
	if event.is_action_pressed(&"primary") or right:
		if right and _take_back():
			get_viewport().set_input_as_handled()
		elif aimed_item >= 0 and _is_behind(aimed_till) \
				and not (right and _world.stock.held(Stock.Hand.RIGHT) != null):
			var till_id := aimed_till
			_view.scan(till_id, aimed_item)
			_after_scan(till_id)
			_look()
			get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or _cash_till() == null:
		return
	var index := _money_key(key.physical_keycode)
	if index >= 0:
		# Held keys don't repeat: one press, one coin.
		if not key.echo:
			_add_money(index)
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_BACKSPACE:
		_take_back()
		get_viewport().set_input_as_handled()


static func _money_key(code: Key) -> int:
	for i: int in DENOMINATIONS.size():
		if code == KEY_1 + i or code == KEY_KP_1 + i:
			return i
	return -1


## Someone whose change is being counted keeps waiting.
func _keep_waiting() -> void:
	_world.shop.keep_waiting(at_till)


func _add_money(index: int) -> void:
	var till := _cash_till()
	_count(till).pressed.append(index)
	_keep_waiting()
	if counted() == till.change_due:
		var change := till.change_due
		var total := till.total
		if _world.shop.give_change(at_till, change).ok:
			_counts.erase(at_till)
			_view.set_paid(at_till, "Total %s\nChange %s\nPaid" % [BuildPlan.money_text(total),
					BuildPlan.money_text(change)])
	_show()


func _take_back() -> bool:
	var till := _cash_till()
	if till == null or _count(till).pressed.is_empty():
		return false
	_count(till).pressed.pop_back()
	_keep_waiting()
	_show()
	return true


func _after_scan(till_id: int) -> void:
	# A sale rung up again starts its change again.
	_counts.erase(till_id)
	var till := _world.shop.till(till_id)
	if till != null and till.items.is_empty() and till.cash_given > 0:
		_view.set_display(till_id, "Total %s\nCash %s\nChange %s" % [BuildPlan.money_text(till.total),
				BuildPlan.money_text(till.cash_given), BuildPlan.money_text(till.change_due)])


func _process(_delta: float) -> void:
	if _world == null:
		return
	_drop_stale_counts()
	_look()
	_show()


func _look() -> void:
	aimed_till = -1
	aimed_item = -1
	_aimed_counter = -1
	at_till = -1
	if not _is_live():
		return
	_view.sync()
	var camera := _player.camera
	var from := camera.global_position
	var way := -camera.global_basis.z
	var nearest := PICK_RADIUS
	var nearest_counter := INF
	for till_id: int in _view.till_ids():
		var counter := _view.counter(till_id)
		var to_till := _to_till(till_id)
		var at: Variant = COUNTER.intersects_ray(to_till * from, to_till.basis * way)
		if at != null:
			var point: Vector3 = counter.node.global_transform * (at as Vector3)
			if from.distance_to(point) < nearest_counter and _reaches(point):
				nearest_counter = from.distance_to(point)
				_aimed_counter = till_id
		for i: int in counter.items.size():
			if counter.items[i].slot < 0:
				continue
			var center := _view.item_center(till_id, i)
			var offset := center - from
			var along := offset.dot(way)
			if along <= 0.0:
				continue
			var miss := (offset - way * along).length()
			if miss < nearest and _reaches(center):
				nearest = miss
				aimed_till = till_id
				aimed_item = i
	at_till = _till_served()


## Why the till aimed at can't be served from here, or "".
func _why_not() -> String:
	var till_id := aimed_till if aimed_till >= 0 else _aimed_counter
	if till_id < 0 or _is_behind(till_id):
		return ""
	if not has_room_behind(till_id):
		return NO_ROOM
	return WRONG_SIDE if aimed_item >= 0 else ""


func _show() -> void:
	var live := _is_live()
	var aimed := ""
	var tip := ""
	_highlight.visible = false
	if live:
		tip = _why_not()
		if aimed_item >= 0:
			var counter := _view.counter(aimed_till)
			var item := counter.items[aimed_item]
			aimed = "%s  %s" % [_world.stock.products[item.product_id].display_name,
					BuildPlan.money_text(_world.shop.check_scan(aimed_till, aimed_item).cents)]
			if _is_behind(aimed_till):
				var size := _view.size_of(item.product_id) + Vector3.ONE * 0.025
				_highlight.global_transform = counter.node.global_transform * Transform3D(
						Basis.from_scale(size), TillView.slot_spot(item.slot))
				_highlight.visible = true
		# The till comes before the furniture under it, and never shows as furniture to its server,
		# with or without a customer.
		if aimed_item >= 0 or (_aimed_counter >= 0 and _is_behind(_aimed_counter)):
			_player.interaction.covered = true
	overlay.set_crosshair(aimed, tip)

	var till := _cash_till() if live else null
	if till != null:
		var counts: Array[int] = []
		counts.resize(DENOMINATIONS.size())
		counts.fill(0)
		for index: int in _count(till).pressed:
			counts[index] += 1
		overlay.show_cash(DENOMINATIONS, counts, till.cash_given, till.total, till.change_due)
	else:
		overlay.hide_cash()

	# Everyone waiting at any till; at your own, not the one you are serving.
	var waiting := 0
	for till_id: int in _view.till_ids():
		var other := _world.shop.till(till_id)
		if other != null:
			waiting += other.queue.size() + (1 if other.customer_id >= 0 and till_id != at_till else 0)
	overlay.set_waiting(waiting, live and at_till >= 0)

	var text := ""
	if live and at_till >= 0:
		if till != null:
			text = "1-7 give change    Backspace take back"
		else:
			var serving := _world.shop.till(at_till)
			if serving != null and not serving.items.is_empty():
				text = "Click each item to scan it"
	if text != hint:
		hint = text
		hint_changed.emit()
