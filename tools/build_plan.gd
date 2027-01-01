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


## A length of so many cells, in meters: "3" or "4.5".
static func meters(cells: int) -> String:
	var value := cells * BuildGrid.CELL
	if is_equal_approx(value, roundf(value)):
		return str(roundi(value))
	return String.num(value, 2)


static func area_text(size: Vector2i) -> String:
	return "%s x %s m" % [meters(size.x), meters(size.y)]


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


static func room(t: ActiveGrid, area: Rect2i, preview: BuildPreview, wall_height: float, wall: StructureDef,
		floor_def: StructureDef) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	plan._single(t, build.check_place_room(t.grid_id, t.level, area, wall.id, floor_def.id),
			build.place_room.bind(t.grid_id, t.level, area, wall.id, floor_def.id),
			"Room " + area_text(area.size),
			"Already built" if _floored(t, area) and _walled(t, Edges.border(area)) else "")
	_preview_floor(t, area, preview, plan.tint())
	var height := _shown_height(wall, wall_height)
	for edge: Vector3i in Edges.border(area):
		preview.add_edge(edge, t.base(), height, plan.tint())
	return plan


static func floor_area(t: ActiveGrid, area: Rect2i, preview: BuildPreview, def: StructureDef) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	plan._single(t, build.check_place_floor(t.grid_id, t.level, area, def.id),
			build.place_floor.bind(t.grid_id, t.level, area, def.id),
			"%s %s" % [def.display_name, area_text(area.size)],
			"Already " + def.display_name if _floored(t, area, def.id) else "")
	_preview_floor(t, area, preview, plan.tint())
	return plan


static func walls(t: ActiveGrid, edges: Array[Vector3i], preview: BuildPreview, height: float,
		def: StructureDef) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	# Walls whose door or window the new kind can't hold are left as they are.
	var kept: Dictionary[Vector3i, bool] = {}
	var changes := false
	for edge: Vector3i in edges:
		if t.grid().get_wall_id(t.level, edge) == def.id:
			continue
		if not def.holds_openings and t.grid().get_opening(t.level, edge) != null:
			kept[edge] = true
		else:
			changes = true
	var unchanged := ""
	if not changes:
		unchanged = "Already " + def.display_name if kept.is_empty() else Builder.NO_OPENINGS_HERE
	plan._single(t, build.check_place_walls(t.grid_id, t.level, edges, def.id),
			build.place_walls.bind(t.grid_id, t.level, edges, def.id),
			"%s, %s m" % [def.display_name, meters(edges.size())], unchanged)
	for edge: Vector3i in edges:
		preview.add_edge(edge, t.base(), _shown_height(def, height),
				BuildPreview.NEUTRAL if kept.has(edge) else plan.tint())
	return plan


static func opening(t: ActiveGrid, first: Vector3i, def: StructureDef, preview: BuildPreview,
		height: float) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	var there := t.grid().get_opening(t.level, first)
	plan._single(t, build.check_place_opening_type(t.grid_id, t.level, first, def.id),
			build.place_opening_type.bind(t.grid_id, t.level, first, def.id), def.display_name,
			"Already a " + def.display_name if there != null and there.def_id == def.id and there.first == first else "")
	# Say what it takes out.
	var gone := PackedStringArray()
	var seen: Dictionary[Vector3i, bool] = {}
	for edge: Vector3i in Builder.opening_edges(first, def.width):
		var old := t.grid().get_opening(t.level, edge)
		if old != null and not seen.has(old.first):
			seen[old.first] = true
			gone.append(t.world.structures[old.def_id].display_name)
	if plan.ok and not plan.neutral and not gone.is_empty():
		plan.text += ", replaces " + " and ".join(gone)
	for edge: Vector3i in Builder.opening_edges(first, def.width):
		preview.add_edge(edge, t.base(), height, plan.tint())
	return plan


## One or several of the same furniture.
## The ones that fit and are affordable get placed.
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
	_preview_removed(t, edges, preview)
	return plan


## `view` gives the drawn height of each wall, so the red sleeves cover what is on screen.
static func bulldoze(t: ActiveGrid, area: Rect2i, preview: BuildPreview) -> BuildPlan:
	var plan := BuildPlan.new()
	var build := t.world.build
	plan._single(t, build.check_bulldoze(t.grid_id, t.level, area),
			build.bulldoze.bind(t.grid_id, t.level, area), "Bulldoze " + area_text(area.size))
	_preview_floor(t, area, preview, plan.tint())
	for object: PlacedObject in t.grid().get_objects_in(t.level, area):
		preview.add_object(object.def_id, object.footprint(), object.rotation, t.base(), plan.ok)
	var edges := Edges.border(area)
	edges.append_array(Edges.inside(area))
	_preview_removed(t, edges, preview)
	return plan


## Red sleeves over these walls. A wide door or window goes whole, so all of it is marked.
static func _preview_removed(t: ActiveGrid, edges: Array[Vector3i], preview: BuildPreview) -> void:
	var all: Dictionary[Vector3i, bool] = {}
	for edge: Vector3i in edges:
		var there := t.grid().get_opening(t.level, edge)
		if there != null:
			for part: Vector3i in there.edges():
				all[part] = true
		elif t.grid().get_edge(t.level, edge) != BuildGrid.EdgeKind.NONE:
			all[edge] = true
	for edge: Vector3i in all:
		var height := t.view.wall_height(t.level, edge)
		preview.add_removed_edge(edge, t.base(), maxf(height, 0.6) + 0.05)


static func _shown_height(wall: StructureDef, full: float) -> float:
	return minf(wall.height, full) if wall.height > 0.0 else full


## The corner cell that centers a piece of furniture on the aimed point.
static func cell_for(def: ObjectDef, point: Vector2, turns: int) -> Vector2i:
	return Vector2i((point / BuildGrid.CELL - Vector2(rotated_size(def, turns)) * 0.5).round())


static func rotated_size(def: ObjectDef, turns: int) -> Vector2i:
	return def.size if turns % 2 == 0 else Vector2i(def.size.y, def.size.x)


static func footprint(def: ObjectDef, cell: Vector2i, turns: int) -> Rect2i:
	return Rect2i(cell, rotated_size(def, turns))


## With an id, floored with that type only.
static func _floored(t: ActiveGrid, area: Rect2i, def_id: StringName = &"") -> bool:
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var there := t.grid().get_floor_id(t.level, Vector2i(x, y))
			if there == &"" or (def_id != &"" and there != def_id):
				return false
	return true


static func _walled(t: ActiveGrid, edges: Array[Vector3i]) -> bool:
	for edge: Vector3i in edges:
		if t.grid().get_edge(t.level, edge) == BuildGrid.EdgeKind.NONE:
			return false
	return not edges.is_empty()


static func _preview_floor(t: ActiveGrid, area: Rect2i, preview: BuildPreview, tint: Color) -> void:
	var rect := BuildGrid.rect_of(area)
	var center := rect.get_center()
	preview.add_tinted_box(Vector3(center.x, t.base() + 0.06, center.y),
			Vector3(rect.size.x - 0.06, 0.05, rect.size.y - 0.06), tint)
