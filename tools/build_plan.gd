class_name BuildPlan
extends RefCounted
## What one click or drag would do: draws its preview, says what it costs or why not, and carries
## it out. Everything goes through world.build's check_ and place methods.

const WALL_PREVIEW_OVERHEAD := 1.0

var ok := false
var text := ""
## The action would change nothing.
var neutral := false
var _actions: Array[Callable] = []


func apply() -> void:
	for action: Callable in _actions:
		action.call()


static func money_text(cents: int) -> String:
	var whole := str(absi(cents) / 100)
	var grouped := ""
	while whole.length() > 3:
		grouped = "," + whole.right(3) + grouped
		whole = whole.left(-3)
	var rest := absi(cents) % 100
	var out := "$" + whole + grouped
	if rest != 0:
		out += ".%02d" % rest
	return ("-" if cents < 0 else "") + out


static func price_text(cost: int) -> String:
	if cost > 0:
		return money_text(cost)
	if cost < 0:
		return money_text(-cost) + " back"
	return "Free"


## `already` says what is there when the action would change nothing.
func _single(t: ActiveGrid, check: BuildCheck, action: Callable, what: String, already: String = "") -> void:
	ok = check.ok
	if ok and already != "":
		neutral = true
		text = already
	elif ok:
		text = "%s: %s" % [what, price_text(check.cost)]
		_actions.append(action)
	elif check.reason == Builder.NO_MONEY:
		text = "%s: %s" % [what, short_text(check.cost, t.world.money.balance)]
	else:
		text = check.reason


static func short_text(cost: int, balance: int) -> String:
	return "%s (you have %s)" % [money_text(cost), money_text(balance)]


func tint() -> Color:
	if neutral:
		return BuildPreview.NEUTRAL
	return BuildPreview.OK if ok else BuildPreview.REFUSED


static func room(t: ActiveGrid, area: Rect2i, preview: BuildPreview, wall_height: float) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	plan._single(t, build.check_place_room(t.grid_id, t.level, area),
			build.place_room.bind(t.grid_id, t.level, area), "Room %d x %d" % [area.size.x, area.size.y],
			"Already built" if _floored(t, area) and _walled(t, Edges.border(area)) else "")
	_preview_floor(t, area, preview, plan.tint())
	for x: int in range(area.position.x, area.end.x):
		preview.add_edge(Vector3i(x, area.position.y, 0), t.base(), wall_height, plan.tint())
		preview.add_edge(Vector3i(x, area.end.y, 0), t.base(), wall_height, plan.tint())
	for y: int in range(area.position.y, area.end.y):
		preview.add_edge(Vector3i(area.position.x, y, 1), t.base(), wall_height, plan.tint())
		preview.add_edge(Vector3i(area.end.x, y, 1), t.base(), wall_height, plan.tint())
	return plan


static func floor_area(t: ActiveGrid, area: Rect2i, preview: BuildPreview) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	plan._single(t, build.check_place_floor(t.grid_id, t.level, area),
			build.place_floor.bind(t.grid_id, t.level, area), "Floor %d x %d" % [area.size.x, area.size.y],
			"Already floored" if _floored(t, area) else "")
	_preview_floor(t, area, preview, plan.tint())
	return plan


static func walls(t: ActiveGrid, edges: Array[Vector3i], preview: BuildPreview, height: float) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	plan._single(t, build.check_place_walls(t.grid_id, t.level, edges),
			build.place_walls.bind(t.grid_id, t.level, edges), "Wall, %d m" % edges.size(),
			"Already a wall" if _walled(t, edges) else "")
	for edge: Vector3i in edges:
		preview.add_edge(edge, t.base(), height, plan.tint())
	return plan


static func opening(t: ActiveGrid, edge: Vector3i, kind: BuildGrid.EdgeKind, preview: BuildPreview,
		height: float) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	var what := "Door" if kind == BuildGrid.EdgeKind.DOOR else "Window"
	plan._single(t, build.check_place_opening(t.grid_id, t.level, edge, kind),
			build.place_opening.bind(t.grid_id, t.level, edge, kind), what,
			"Already a " + what.to_lower() if t.grid().get_edge(t.level, edge) == kind else "")
	preview.add_edge(edge, t.base(), height, plan.tint())
	return plan


## One or several of the same furniture. The ones that fit and are affordable get placed.
static func furniture(t: ActiveGrid, def: ObjectDef, cells: Array[Vector2i], turns: int,
		preview: BuildPreview) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	var total := 0
	var placeable := 0
	var reason := ""
	for cell: Vector2i in cells:
		var check := build.check_place_object(t.grid_id, t.level, def.id, cell, turns)
		var good := check.ok
		var why := check.reason
		if good and not t.world.money.can_pay(total + check.cost):
			good = false
			why = Builder.NO_MONEY
		if good:
			total += check.cost
			placeable += 1
			plan._actions.append(build.place_object.bind(t.grid_id, t.level, def.id, cell, turns))
		elif reason == "":
			reason = why
			if why == Builder.NO_MONEY:
				reason = "%s: %s" % [def.display_name, short_text(check.cost, t.world.money.balance - total)]
		preview.add_object(def.id, footprint(def, cell, turns), turns, t.base(), good)
	plan.ok = placeable > 0
	if placeable == 0:
		plan.text = reason
	elif cells.size() == 1:
		plan.text = "%s: %s" % [def.display_name, price_text(total)]
	else:
		plan.text = "%d x %s: %s" % [placeable, def.display_name, price_text(total)]
		if reason != "":
			plan.text += "\n%d left out: %s" % [cells.size() - placeable, reason]
	return plan


static func move(t: ActiveGrid, object_id: int, def: ObjectDef, cell: Vector2i, turns: int,
		preview: BuildPreview) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	plan._single(t, build.check_move_object(t.grid_id, object_id, t.level, cell, turns),
			build.move_object.bind(t.grid_id, object_id, t.level, cell, turns), "Move " + def.display_name)
	preview.add_object(def.id, footprint(def, cell, turns), turns, t.base(), plan.ok)
	return plan


static func sell(t: ActiveGrid, object: PlacedObject, preview: BuildPreview) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	var def := t.world.defs[object.def_id]
	plan._single(t, build.check_remove_object(t.grid_id, object.id),
			build.remove_object.bind(t.grid_id, object.id), "Sell " + def.display_name)
	preview.add_object(def.id, object.footprint(), object.rotation, t.base(), plan.ok)
	return plan


static func remove_wall(t: ActiveGrid, edge: Vector3i, preview: BuildPreview) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	var edges: Array[Vector3i] = [edge]
	plan._single(t, build.check_remove_edges(t.grid_id, t.level, edges),
			build.remove_edges.bind(t.grid_id, t.level, edges), "Remove wall")
	preview.add_removed_edge(edge, t.base(), maxf(t.view.wall_height(t.level, edge), 0.6) + 0.05)
	return plan


## `view` gives the drawn height of each wall, so the red sleeves cover what is on screen.
static func bulldoze(t: ActiveGrid, area: Rect2i, preview: BuildPreview) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	plan._single(t, build.check_bulldoze(t.grid_id, t.level, area),
			build.bulldoze.bind(t.grid_id, t.level, area), "Bulldoze %d x %d" % [area.size.x, area.size.y])
	_preview_floor(t, area, preview, plan.tint())
	for object: PlacedObject in t.grid().get_objects_in(t.level, area):
		preview.add_object(object.def_id, object.footprint(), object.rotation, t.base(), plan.ok)
	var edges := Edges.border(area)
	edges.append_array(Edges.inside(area))
	for edge: Vector3i in edges:
		var height := t.view.wall_height(t.level, edge)
		if height > 0.0:
			preview.add_removed_edge(edge, t.base(), maxf(height, 0.6) + 0.05)
	return plan


## The corner cell that centers a piece of furniture on the aimed point.
static func cell_for(def: ObjectDef, point: Vector2, turns: int) -> Vector2i:
	return Vector2i((point - Vector2(rotated_size(def, turns)) * 0.5).round())


static func rotated_size(def: ObjectDef, turns: int) -> Vector2i:
	return def.size if turns % 2 == 0 else Vector2i(def.size.y, def.size.x)


static func footprint(def: ObjectDef, cell: Vector2i, turns: int) -> Rect2i:
	return Rect2i(cell, rotated_size(def, turns))


static func _floored(t: ActiveGrid, area: Rect2i) -> bool:
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			if t.grid().get_floor(t.level, Vector2i(x, y)) == BuildGrid.FloorKind.NONE:
				return false
	return true


static func _walled(t: ActiveGrid, edges: Array[Vector3i]) -> bool:
	for edge: Vector3i in edges:
		if t.grid().get_edge(t.level, edge) == BuildGrid.EdgeKind.NONE:
			return false
	return not edges.is_empty()


static func _preview_floor(t: ActiveGrid, area: Rect2i, preview: BuildPreview, tint: Color) -> void:
	var center := Vector2(area.position) + Vector2(area.size) * 0.5
	preview.add_tinted_box(Vector3(center.x, t.base() + 0.06, center.y),
			Vector3(area.size.x - 0.06, 0.05, area.size.y - 0.06), tint)
