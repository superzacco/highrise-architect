class_name GridView
extends Node3D
## Draws one BuildGrid in its own space, in chunks: floors and walls as merged meshes, furniture and
## door leaves as MultiMeshes. Only the parts of the chunks touched by a change are rebuilt. Walls are
## built at both heights, so the cutaway and view switches only show and hide them. Also draws the
## land overlay.

enum WallView { AUTO, LOW, FULL }

const CHUNK_METERS := 8.0
const CHUNK := int(CHUNK_METERS / BuildGrid.CELL)
const LEVEL_HEIGHT := BuildGrid.LEVEL_HEIGHT
## How far the camera must be turned towards a wall before the automatic cutaway drops it.
const CUT_THRESHOLD := 0.3
## Which parts of a chunk need rebuilding.
const FLOORS := 1
const WALLS := 2
const OBJECTS := 4
const EVERYTHING := FLOORS | WALLS | OBJECTS


## How near the player has to be for a sliding door to open, and how fast it goes.
const DOOR_REACH := 2.2
const DOOR_SPEED := 4.0
## How much of a leaf is still showing when the door is open.
const DOOR_PARKED := 0.1


const LINE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform vec3 color : source_color = vec3(1.0, 0.95, 0.6);
uniform float fine_every = 0.5;
varying vec2 at;

void vertex() {
	at = VERTEX.xz;
}

float lines(float every, float width) {
	vec2 away = abs(fract(at / every + 0.5) - 0.5) * every;
	vec2 pixel = fwidth(at);
	vec2 cover = 1.0 - smoothstep(vec2(width * 0.5) - pixel * 0.5, vec2(width * 0.5) + pixel * 0.5, away);
	return max(cover.x, cover.y);
}

void fragment() {
	vec2 pixel = fwidth(at);
	// Meters to a pixel: the faint lines go once they would crowd together.
	float far = smoothstep(0.03, 0.055, max(pixel.x, pixel.y));
	ALBEDO = color;
	ALPHA = max(lines(1.0, 0.03) * 0.55, lines(fine_every, 0.015) * 0.22 * (1.0 - far));
}
"""


class Chunk:
	var floors := Node3D.new()
	var walls := Node3D.new()
	var objects := Node3D.new()
	## Sliding doors drawn in this chunk.
	var sliders: Array[DoorSlider] = []
	## Corners in this chunk with a post on them.
	var posts: Dictionary[Vector2i, bool] = {}


## One sliding door: where it is and which instances are its two leaves.
class DoorSlider:
	var key: Vector4i
	var middle: Vector2
	var level: int
	var at: Transform3D
	var index: int
	var leaves: Array[MultiMesh] = []

var grid: BuildGrid
var wall_view := WallView.AUTO
## First person always shows full walls.
var force_full := true
## Chunk parts rebuilt so far, for tests.
var rebuilds := 0

var _defs: Dictionary[StringName, ObjectDef]
var _walls: WallMeshes
var _objects: ObjectMeshes
var _chunks: Dictionary[Vector3i, Chunk] = {}
## The edges in and around the chunk whose walls are being built: reading each once is much faster.
var _kinds: Dictionary[Vector3i, BuildGrid.EdgeKind] = {}
var _post_at: Dictionary[Vector2i, bool] = {}
var _dirty: Dictionary[Vector3i, int] = {}
var _levels: Dictionary[int, bool] = {0: true}
## Grid-space direction the camera looks along, as signs; drives the cutaway.
var _cut := Vector2i(0, -1)
var _hidden_object := -1
var _hidden_chunk := Vector3i.ZERO
## The player's position in the world, for sliding doors.
var _viewer: Variant = null
## How far each sliding door is open, 0 to 1. Kept across rebuilds.
var _openness: Dictionary[Vector4i, float] = {}
## Doors not fully closed, so they close even when the player is suddenly far away.
var _ajar: Dictionary[Vector4i, DoorSlider] = {}
var _land: MeshInstance3D
var _land_built: Array[Rect2i] = []
var _land_visible := false


func setup(build_grid: BuildGrid, defs: Dictionary[StringName, ObjectDef], walls: WallMeshes,
		objects: ObjectMeshes) -> void:
	grid = build_grid
	_defs = defs
	_walls = walls
	_objects = objects
	transform = grid.get_transform()
	grid.changed.connect(_on_changed)
	_land = MeshInstance3D.new()
	_land.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_land.visible = false
	add_child(_land)
	mark_all()


func mark_all() -> void:
	for level: int in _levels:
		# Edges and posts exist one past the last cell.
		_mark(level, Rect2i(Vector2i.ZERO, grid.size + Vector2i.ONE), EVERYTHING)


func set_land_visible(value: bool) -> void:
	_land_visible = value
	_land.visible = value


## Hides one object, while the player is carrying it around.
func set_hidden_object(object_id: int) -> void:
	if object_id == _hidden_object:
		return
	if _hidden_object != -1:
		_dirty[_hidden_chunk] = _dirty.get(_hidden_chunk, 0) | OBJECTS
	_hidden_object = object_id
	var object := grid.get_object(object_id) if object_id != -1 else null
	if object != null:
		_hidden_chunk = Vector3i(object.cell.x / CHUNK, object.cell.y / CHUNK, object.level)
		_dirty[_hidden_chunk] = _dirty.get(_hidden_chunk, 0) | OBJECTS


func set_force_full(value: bool) -> void:
	if value != force_full:
		force_full = value
		_show_walls()


func set_wall_view(value: WallView) -> void:
	wall_view = value
	_show_walls()


func update_camera(camera: Camera3D) -> void:
	# The camera's up vector still gives a direction when it looks straight down.
	var ahead := -camera.global_basis.z + camera.global_basis.y * 0.01
	var local := global_basis.inverse() * ahead
	var flat := Vector2(local.x, local.z).normalized()
	var cut := Vector2i(
			0 if absf(flat.x) < CUT_THRESHOLD else int(signf(flat.x)),
			0 if absf(flat.y) < CUT_THRESHOLD else int(signf(flat.y)))
	if cut != _cut:
		_cut = cut
		if wall_view == WallView.AUTO and not force_full:
			_show_walls()


## Height the wall on an edge is drawn at right now, or 0 if there is none. Used for aiming.
func wall_height(level: int, edge: Vector3i) -> float:
	if grid.get_edge(level, edge) == BuildGrid.EdgeKind.NONE:
		return 0.0
	return _walls.shown_height(grid.get_wall_id(level, edge), _is_low(1 << _drawn_class(level, edge)))


## A wide door or window is one mesh, so all of it drops by its first edge.
func _drawn_class(level: int, edge: Vector3i) -> int:
	var offset := grid.opening_offset(level, edge)
	if offset > 0:
		edge -= Vector3i(offset, 0, 0) if edge.z == Edges.NORTH else Vector3i(0, offset, 0)
	return _edge_class(level, edge)


## Edges that drop together: same direction, same floors on the two sides.
func _edge_class(level: int, edge: Vector3i) -> int:
	var cell := Vector2i(edge.x, edge.y)
	var before := cell - (Vector2i(0, 1) if edge.z == 0 else Vector2i(1, 0))
	var floors := 0
	if grid.get_floor(level, before) != BuildGrid.FloorKind.NONE:
		floors |= 1
	if grid.get_floor(level, cell) != BuildGrid.FloorKind.NONE:
		floors |= 2
	return edge.z * 4 + floors


## Whether walls of all the classes in the mask are low. A post stays full beside any full wall.
func _is_low(mask: int) -> bool:
	if force_full or wall_view == WallView.FULL:
		return false
	if wall_view == WallView.LOW:
		return true
	for edge_class: int in 8:
		if not mask & (1 << edge_class):
			continue
		# Low when a floor lies right behind the wall, seen from the camera.
		var along := _cut.y if edge_class < 4 else _cut.x
		if along == 0 or not edge_class & (2 if along > 0 else 1):
			return false
	return true


func _show_walls() -> void:
	for key: Vector3i in _chunks:
		_show_chunk_walls(_chunks[key])


func _show_chunk_walls(chunk: Chunk) -> void:
	for node: Node in chunk.walls.get_children():
		(node as GeometryInstance3D).visible = _is_low(node.get_meta(&"mask")) == node.get_meta(&"low")


func _on_changed(level: int, area: Rect2i) -> void:
	_levels[level] = true
	# Neighbors matter too: posts and the walls that look at this floor.
	# A wide door or window is drawn by its first edge, and drops with it, posts and all.
	_mark(level, area.grow(_walls.widest_opening()), EVERYTHING)


func _mark(level: int, area: Rect2i, parts: int) -> void:
	var bounds := Rect2i(Vector2i.ZERO, grid.size + Vector2i.ONE)
	var clipped := area.intersection(bounds)
	if not clipped.has_area():
		return
	for y: int in range(clipped.position.y / CHUNK, (clipped.end.y - 1) / CHUNK + 1):
		for x: int in range(clipped.position.x / CHUNK, (clipped.end.x - 1) / CHUNK + 1):
			var key := Vector3i(x, y, level)
			_dirty[key] = _dirty.get(key, 0) | parts


func set_viewer(point: Vector3) -> void:
	_viewer = point


func _process(delta: float) -> void:
	for key: Vector3i in _dirty:
		_rebuild(key, _dirty[key])
	_dirty.clear()
	_move_doors(delta)
	# Only new land changes the overlay.
	if _land_visible and grid.owned != _land_built:
		_land_built = grid.owned.duplicate()
		_rebuild_land()


func _rebuild(key: Vector3i, parts: int) -> void:
	if not _chunks.has(key):
		var made := Chunk.new()
		add_child(made.floors)
		add_child(made.walls)
		add_child(made.objects)
		_chunks[key] = made
		parts = EVERYTHING
	var chunk := _chunks[key]
	var level := key.z
	var base := level * LEVEL_HEIGHT
	var area := Rect2i(Vector2i(key.x, key.y) * CHUNK, Vector2i(CHUNK, CHUNK))
	if parts & FLOORS:
		rebuilds += 1
		_clear(chunk.floors)
		_add_floors(chunk.floors, level, area, base)
	if parts & WALLS:
		rebuilds += 1
		_clear(chunk.walls)
		chunk.sliders.clear()
		_add_walls(chunk, level, area, base)
		_show_chunk_walls(chunk)
	if parts & OBJECTS:
		rebuilds += 1
		_clear(chunk.objects)
		_add_objects(chunk.objects, level, area, base)


static func _clear(node: Node3D) -> void:
	for child: Node in node.get_children():
		node.remove_child(child)
		child.queue_free()


## One flat quad for every rectangle of the same floor: runs along x, then equal runs along y.
func _add_floors(root: Node3D, level: int, area: Rect2i, base: float) -> void:
	var rects: Dictionary[StringName, Array] = {}
	# Rectangles still growing, keyed by (start x, end x, type), holding the row they started on.
	var open: Dictionary[Array, int] = {}
	var end := Vector2i(mini(area.end.x, grid.size.x), mini(area.end.y, grid.size.y))
	for y: int in range(area.position.y, end.y + 1):
		var runs: Dictionary[Array, int] = {}
		if y < end.y:
			var start := area.position.x
			var current: StringName = &""
			for x: int in range(area.position.x, end.x + 1):
				var id: StringName = grid.get_floor_id(level, Vector2i(x, y)) if x < end.x else &""
				if id == current:
					continue
				if current != &"":
					var run: Array = [start, x, current]
					runs[run] = open.get(run, y)
				start = x
				current = id
		for run: Array in open:
			if not runs.has(run):
				_group(rects, run[2], Rect2i(run[0], open[run], run[1] - run[0], y - open[run]))
		open = runs
	if rects.is_empty():
		return
	var mesh := ArrayMesh.new()
	for id: StringName in rects:
		var points := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var colors := PackedColorArray()
		var indices := PackedInt32Array()
		for rect: Rect2i in rects[id]:
			var meters := BuildGrid.rect_of(rect)
			var first := points.size()
			for corner: Vector2 in [meters.position, Vector2(meters.end.x, meters.position.y), meters.end,
					Vector2(meters.position.x, meters.end.y)]:
				points.append(Vector3(corner.x, base + 0.01, corner.y))
				normals.append(Vector3.UP)
				uvs.append(corner / WallMeshes.FLOOR_REPEAT)
				colors.append(Color.WHITE)
			for offset: int in [0, 1, 2, 0, 2, 3]:
				indices.append(first + offset)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _walls.floor_material(id))
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	root.add_child(instance)


## Straight stretches of wall as one piece each, then doors, windows and posts. There is one mesh for
## each set of edges that drop together, at each of the two heights.
func _add_walls(chunk: Chunk, level: int, area: Rect2i, base: float) -> void:
	## [mask, low] to the MeshKit of that mesh.
	var kits: Dictionary[Array, MeshKit] = {}
	var sliding: Dictionary[int, Array] = {}
	var end := Vector2i(mini(area.end.x, grid.size.x + 1), mini(area.end.y, grid.size.y + 1))
	_read_edges(level, Rect2i(area.position - Vector2i.ONE, end - area.position + Vector2i.ONE * 2))
	for side: int in 2:
		var along_step := Vector2i(1, 0) if side == Edges.NORTH else Vector2i(0, 1)
		var across_step := Vector2i.ONE - along_step
		var along_from := area.position.x if side == Edges.NORTH else area.position.y
		var along_to := end.x if side == Edges.NORTH else end.y
		var line_from := area.position.y if side == Edges.NORTH else area.position.x
		var line_to := end.y if side == Edges.NORTH else end.x
		for line: int in range(line_from, line_to):
			var start := along_from
			## [wall type, mask] of the stretch being collected, empty for none.
			var current: Array = []
			for along: int in range(along_from, along_to + 1):
				var corner := along_step * along + across_step * line
				var edge := Vector3i(corner.x, corner.y, side)
				var found: Array = []
				if along < along_to:
					var kind: BuildGrid.EdgeKind = _kinds.get(edge, BuildGrid.EdgeKind.NONE)
					if kind == BuildGrid.EdgeKind.WALL:
						found = [grid.get_wall_id(level, edge), 1 << _edge_class(level, edge)]
					elif kind != BuildGrid.EdgeKind.NONE:
						_add_opening(chunk, kits, sliding, level, edge, base)
				if found == current and (current.is_empty() or not _has_post(level, corner)):
					continue
				if not current.is_empty():
					_add_stretch(kits, level, side, along_step * start + across_step * line, corner, current, base)
				start = along
				current = found
	_add_posts(chunk, kits, level, area, base)
	for key: Array in kits:
		var mesh := kits[key].commit()
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.set_meta(&"mask", key[0])
		instance.set_meta(&"low", key[1])
		chunk.walls.add_child(instance)
	for mask: int in sliding:
		_add_leaves(chunk, mask, sliding[mask])


static func _kit(kits: Dictionary[Array, MeshKit], mask: int, low: bool) -> MeshKit:
	var key: Array = [mask, low]
	if not kits.has(key):
		kits[key] = MeshKit.new()
	return kits[key]


## Plain wall from one corner to another, stopping short of any post at either.
func _add_stretch(kits: Dictionary[Array, MeshKit], level: int, side: int, from: Vector2i, to: Vector2i,
		type: Array, base: float) -> void:
	var trim_from := WallMeshes.THICK * 0.5 if _has_post(level, from) else 0.0
	var trim_to := WallMeshes.THICK * 0.5 if _has_post(level, to) else 0.0
	var a := BuildGrid.corner(from)
	var b := BuildGrid.corner(to)
	var ahead := (b - a).normalized()
	a += ahead * trim_from
	b -= ahead * trim_to
	var middle := (a + b) * 0.5
	var turn := Basis.IDENTITY if side == Edges.NORTH else Basis(Vector3.UP, -PI * 0.5)
	for low: bool in [false, true]:
		var kit := _kit(kits, type[1], low)
		kit.transform = Transform3D(turn, Vector3(middle.x, base, middle.y))
		_walls.wall(kit, type[0], low, a.distance_to(b))


## A door or window, drawn whole by its first edge.
func _add_opening(chunk: Chunk, kits: Dictionary[Array, MeshKit], sliding: Dictionary[int, Array], level: int,
		edge: Vector3i, base: float) -> void:
	var opening := grid.get_opening(level, edge)
	if opening == null or opening.first != edge:
		return
	var mask := 1 << _drawn_class(level, edge)
	var at := edge_transform(edge, base, opening.width)
	# Each part of a wide one is in its own edge's wall.
	var around := PackedStringArray()
	for part: Vector3i in opening.edges():
		around.append(grid.get_wall_id(level, part))
	for low: bool in [false, true]:
		var kit := _kit(kits, mask, low)
		kit.transform = at
		_walls.opening(kit, opening.def_id, around, low)
	if opening.def_id == WallMeshes.SLIDING:
		_add_slider(chunk, sliding, level, edge, mask, at)


static func _edges_at(corner: Vector2i) -> Array[Vector3i]:
	# East, west, south and north of the corner.
	return [Vector3i(corner.x, corner.y, Edges.NORTH), Vector3i(corner.x - 1, corner.y, Edges.NORTH),
			Vector3i(corner.x, corner.y, Edges.WEST), Vector3i(corner.x, corner.y - 1, Edges.WEST)]


func _read_edges(level: int, area: Rect2i) -> void:
	_kinds.clear()
	_post_at.clear()
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			for side: int in 2:
				var edge := Vector3i(x, y, side)
				var kind := grid.get_edge(level, edge)
				if kind != BuildGrid.EdgeKind.NONE:
					_kinds[edge] = kind


## A post stands where a wall ends, turns or meets another, and beside a door or window. Where a wall
## just runs on there is none, and nothing stands in the middle of a wide opening.
func _has_post(level: int, corner: Vector2i) -> bool:
	if _post_at.has(corner):
		return _post_at[corner]
	var edges := _edges_at(corner)
	var none := BuildGrid.EdgeKind.NONE
	var east: BuildGrid.EdgeKind = _kinds.get(edges[0], none)
	var west: BuildGrid.EdgeKind = _kinds.get(edges[1], none)
	var south: BuildGrid.EdgeKind = _kinds.get(edges[2], none)
	var north: BuildGrid.EdgeKind = _kinds.get(edges[3], none)
	var result := east != none or west != none or south != none or north != none
	# Two in one line, and nothing across.
	if east != none and west != none and south == none and north == none:
		result = east != BuildGrid.EdgeKind.WALL or west != BuildGrid.EdgeKind.WALL
	elif south != none and north != none and east == none and west == none:
		result = south != BuildGrid.EdgeKind.WALL or north != BuildGrid.EdgeKind.WALL
	if result and ((east > BuildGrid.EdgeKind.WALL and grid.opening_offset(level, edges[0]) > 0)
			or (south > BuildGrid.EdgeKind.WALL and grid.opening_offset(level, edges[2]) > 0)):
		result = false
	_post_at[corner] = result
	return result


## The post on a corner takes the look of a full wall there, or else of glass. A half wall meeting a
## full one gets a second post inside it, which shows when the full wall is cut away.
func _add_posts(chunk: Chunk, kits: Dictionary[Array, MeshKit], level: int, area: Rect2i, base: float) -> void:
	chunk.posts.clear()
	var corners: Dictionary[Vector2i, bool] = {}
	for edge: Vector3i in _kinds:
		var from := Vector2i(edge.x, edge.y)
		var to := from + (Vector2i(1, 0) if edge.z == Edges.NORTH else Vector2i(0, 1))
		for corner: Vector2i in [from, to]:
			if area.has_point(corner):
				corners[corner] = true
	for corner: Vector2i in corners:
		if _has_post(level, corner):
			chunk.posts[corner] = true
			_add_post(kits, level, corner, base)


func _add_post(kits: Dictionary[Array, MeshKit], level: int, corner: Vector2i, base: float) -> void:
	var tall: StringName = &""
	var tall_mask := 0
	var short: StringName = &""
	var short_mask := 0
	for edge: Vector3i in _edges_at(corner):
		if not _kinds.has(edge):
			continue
		var id := grid.get_wall_id(level, edge)
		var def: StructureDef = _walls.structures[id]
		if def.height > 0.0:
			short = id
			short_mask |= 1 << _drawn_class(level, edge)
		else:
			if tall == &"" or (_walls.structures[tall].see_through and not def.see_through):
				tall = id
			tall_mask |= 1 << _drawn_class(level, edge)
	var meters := BuildGrid.corner(corner)
	var at := Transform3D(Basis.IDENTITY, Vector3(meters.x, base, meters.y))
	for low: bool in [false, true]:
		if tall != &"":
			var kit := _kit(kits, tall_mask, low)
			kit.transform = at
			_walls.post(kit, tall, low)
		if short != &"":
			var kit := _kit(kits, short_mask, low)
			kit.transform = at
			_walls.post(kit, short, low, tall != &"")


## Whether a post is drawn on this corner.
func has_post(level: int, corner: Vector2i) -> bool:
	var chunk: Chunk = _chunks.get(Vector3i(corner.x / CHUNK, corner.y / CHUNK, level))
	return chunk != null and chunk.posts.has(corner)


func _add_slider(chunk: Chunk, by_mask: Dictionary[int, Array], level: int, edge: Vector3i, mask: int,
		at: Transform3D) -> void:
	var slider := DoorSlider.new()
	slider.key = Vector4i(edge.x, edge.y, edge.z, level)
	slider.middle = Vector2(at.origin.x, at.origin.z)
	slider.level = level
	slider.at = at
	if not by_mask.has(mask):
		by_mask[mask] = []
	slider.index = by_mask[mask].size()
	by_mask[mask].append(slider)
	chunk.sliders.append(slider)


## Two instances per door, in one MultiMesh for each height.
func _add_leaves(chunk: Chunk, mask: int, sliders: Array) -> void:
	for low: bool in [false, true]:
		var list: Array[Transform3D] = []
		list.resize(sliders.size() * 2)
		var instance := _add_multimesh(chunk.walls, _walls.panel(low), list)
		instance.set_meta(&"mask", mask)
		instance.set_meta(&"low", low)
		for slider: DoorSlider in sliders:
			slider.leaves.append(instance.multimesh)
	for slider: DoorSlider in sliders:
		_place_leaves(slider, _openness.get(slider.key, 0.0))


func _place_leaves(slider: DoorSlider, open: float) -> void:
	var width := _walls.panel_width()
	var showing := lerpf(1.0, DOOR_PARKED, open)
	for side: int in 2:
		var sign := -1.0 if side == 0 else 1.0
		# Each leaf draws back into its own side of the frame.
		var offset := sign * width * (1.0 - showing * 0.5)
		var leaf: Transform3D = slider.at * Transform3D(Basis.from_scale(Vector3(showing, 1.0, 1.0)), Vector3(offset, 0.0, 0.0))
		for multimesh: MultiMesh in slider.leaves:
			multimesh.set_instance_transform(slider.index * 2 + side, leaf)


## How far the sliding door on this first edge is open, 0 to 1.
func door_openness(level: int, first: Vector3i) -> float:
	return _openness.get(Vector4i(first.x, first.y, first.z, level), 0.0)


## Only doors in the chunks around the player are looked at, and those still open.
func _move_doors(delta: float) -> void:
	if _viewer == null:
		return
	var local: Vector3 = transform.affine_inverse() * (_viewer as Vector3)
	var level := maxi(floori((local.y + 0.1) / LEVEL_HEIGHT), 0)
	var spot := Vector2(local.x, local.z)
	var here := Vector2i((spot / (CHUNK * BuildGrid.CELL)).floor())
	var near: Dictionary[Vector4i, DoorSlider] = _ajar.duplicate()
	for y: int in range(here.y - 1, here.y + 2):
		for x: int in range(here.x - 1, here.x + 2):
			var chunk: Chunk = _chunks.get(Vector3i(x, y, level))
			if chunk != null:
				for slider: DoorSlider in chunk.sliders:
					near[slider.key] = slider
	for key: Vector4i in near:
		var slider := near[key]
		var wanted := 1.0 if slider.level == level and slider.middle.distance_to(spot) < DOOR_REACH else 0.0
		var open := move_toward(_openness.get(key, 0.0), wanted, delta * DOOR_SPEED)
		if open != _openness.get(key, 0.0):
			_openness[key] = open
			_place_leaves(slider, open)
		if open > 0.0:
			_ajar[key] = slider
		else:
			_ajar.erase(key)


static func _group(groups: Dictionary, key: Variant, at: Variant) -> void:
	if not groups.has(key):
		groups[key] = []
	groups[key].append(at)


func _add_objects(root: Node3D, level: int, area: Rect2i, base: float) -> void:
	var by_def: Dictionary[StringName, Array] = {}
	for object: PlacedObject in grid.get_objects_in(level, area):
		if not area.has_point(object.cell) or object.id == _hidden_object:
			continue
		if not by_def.has(object.def_id):
			by_def[object.def_id] = []
		by_def[object.def_id].append(object_transform(object.footprint(), object.rotation, base))
	for def_id: StringName in by_def:
		if not _defs.has(def_id):
			continue
		var list: Array[Transform3D] = []
		list.assign(by_def[def_id])
		_add_multimesh(root, _objects.get_mesh(_defs[def_id]), list)


## The middle of a run of `width` edges starting at this one, turned to lie along it.
static func edge_transform(edge: Vector3i, base: float, width: int = 1) -> Transform3D:
	var start := BuildGrid.corner(Vector2i(edge.x, edge.y))
	var half := width * BuildGrid.CELL * 0.5
	if edge.z == Edges.NORTH:
		return Transform3D(Basis.IDENTITY, Vector3(start.x + half, base, start.y))
	return Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(start.x, base, start.y + half))


## Rotation is quarter turns clockwise seen from above.
static func object_transform(footprint: Rect2i, turns: int, base: float) -> Transform3D:
	var center := BuildGrid.rect_of(footprint).get_center()
	return Transform3D(Basis(Vector3.UP, -turns * PI * 0.5), Vector3(center.x, base, center.y))


static func _add_multimesh(root: Node3D, mesh: Mesh, transforms: Array[Transform3D]) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i: int in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	root.add_child(instance)
	return instance


## Owned land: grid lines, clear every meter and faint every half, and a bright border. The lines are
## drawn by a shader, so they stay thin and fade out instead of turning into a mesh from far away.
func _rebuild_land() -> void:
	var k := MeshKit.new()
	var border := Color(1.0, 0.8, 0.1)
	var cell_size := BuildGrid.CELL
	var any := false
	for y: int in grid.size.y:
		for x: int in grid.size.x:
			var cell := Vector2i(x, y)
			if not grid.is_owned(cell):
				continue
			any = true
			var low := BuildGrid.corner(cell)
			var high := BuildGrid.corner(cell + Vector2i.ONE)
			if not grid.is_owned(cell + Vector2i.UP):
				k.slab(low.x + cell_size * 0.5, 0.02, low.y, cell_size + 0.14, 0.06, 0.14, border)
			if not grid.is_owned(cell + Vector2i.DOWN):
				k.slab(low.x + cell_size * 0.5, 0.02, high.y, cell_size + 0.14, 0.06, 0.14, border)
			if not grid.is_owned(cell + Vector2i.LEFT):
				k.slab(low.x, 0.02, low.y + cell_size * 0.5, 0.14, 0.06, cell_size + 0.14, border)
			if not grid.is_owned(cell + Vector2i.RIGHT):
				k.slab(high.x, 0.02, low.y + cell_size * 0.5, 0.14, 0.06, cell_size + 0.14, border)
	if not any:
		_land.mesh = null
		return
	var both := ArrayMesh.new()
	var edge := k.commit()
	both.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, edge.surface_get_arrays(0))
	var solid := StandardMaterial3D.new()
	solid.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	solid.vertex_color_use_as_albedo = true
	solid.vertex_color_is_srgb = true
	both.surface_set_material(0, solid)

	var points := PackedVector3Array()
	for lot: Rect2i in grid.owned:
		var area := BuildGrid.rect_of(lot)
		var corners: Array[Vector3] = []
		for corner: Vector2 in [area.position, Vector2(area.end.x, area.position.y), area.end,
				Vector2(area.position.x, area.end.y)]:
			corners.append(Vector3(corner.x, 0.022, corner.y))
		for index: int in [0, 1, 2, 0, 2, 3]:
			points.append(corners[index])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	both.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var shader := Shader.new()
	shader.code = LINE_SHADER
	var lines := ShaderMaterial.new()
	lines.shader = shader
	lines.set_shader_parameter(&"fine_every", cell_size)
	both.surface_set_material(1, lines)
	_land.mesh = both
