class_name ActiveGrid
extends RefCounted
## The grid and level the build tools work in, and the aiming maths in that grid's space.
## Nothing here assumes where the grid is or how it is turned.

const MAX_REACH := 120.0
const HALF_WALL := SimTuning.WALL_THICKNESS * 0.5

var world: World
var grid_id := 0
var level := 0
var view: GridView


class Aim:
	## Point on the floor, in grid space. Stops short of a wall in the way.
	var point := Vector2.ZERO
	## False when the ray reaches no floor or wall, only furniture; `point` is then on that.
	var grounded := true
	var object_id := -1
	## Where the ray meets that furniture.
	var object_point := Vector2.ZERO
	## Drawn wall under the cursor, or (0, 0, -1).
	var wall := Vector3i(0, 0, -1)
	## First thing the ray meets, in world space, to tell a click from a drag.
	var touch := Vector3.ZERO
	var camera: Camera3D
	var screen := Vector2.ZERO

	func cell() -> Vector2i:
		return BuildGrid.cell_at(point)

	func corner() -> Vector2i:
		return Vector2i((point / BuildGrid.CELL).round())


class _Hits:
	var wall_t := INF
	var wall := Vector3i(0, 0, -1)
	var object_t := INF
	var object_id := -1
	## The ignored object, noted so that a ray meeting nothing else still gets an aim.
	var ignored_t := INF


func grid() -> BuildGrid:
	return world.get_grid(grid_id)


func base() -> float:
	return level * BuildGrid.LEVEL_HEIGHT


## What a screen position points at, or null when it meets nothing. `ignore_id` is looked through.
func aim(camera: Camera3D, screen: Vector2, ignore_id: int = -1) -> Aim:
	var to_world := grid().get_transform()
	var to_local := to_world.affine_inverse()
	var origin := to_local * camera.project_ray_origin(screen)
	var direction := to_local.basis * camera.project_ray_normal(screen)
	origin.y -= base()
	var floor_t := INF
	if direction.y < -0.001:
		floor_t = -origin.y / direction.y
	var hits := _walk(origin, direction, minf(floor_t, MAX_REACH), ignore_id)
	# Furniture behind a wall is out of reach.
	if hits.object_t > hits.wall_t + 0.1:
		hits.object_t = INF
		hits.object_id = -1

	var result := Aim.new()
	result.camera = camera
	result.screen = screen
	var ground_t := floor_t
	if hits.wall_t < floor_t:
		# Just in front of the wall, on the camera's side.
		ground_t = maxf(hits.wall_t - 0.12, 0.0)
	if hits.object_id != -1:
		result.object_id = hits.object_id
		var on_object := origin + direction * hits.object_t
		result.object_point = Vector2(on_object.x, on_object.z)
	if hits.object_t >= hits.wall_t:
		result.wall = hits.wall
	if ground_t <= MAX_REACH:
		var ground := origin + direction * ground_t
		result.point = Vector2(ground.x, ground.z)
	elif hits.object_id != -1 or hits.ignored_t < INF:
		result.grounded = false
		var on_it := origin + direction * minf(hits.object_t, hits.ignored_t)
		result.point = Vector2(on_it.x, on_it.z)
	else:
		return null
	var nearest := minf(minf(hits.object_t, hits.ignored_t), minf(hits.wall_t, floor_t))
	var touch := origin + direction * nearest
	touch.y += base()
	result.touch = to_world * touch
	return result


## Steps through the cells under the part of the ray that is at wall height, testing only the
## walls and furniture there.
func _walk(origin: Vector3, direction: Vector3, limit: float, ignore_id: int) -> _Hits:
	var hits := _Hits.new()
	var size := grid().size
	var low := Vector3(-HALF_WALL, 0.0, -HALF_WALL)
	var high := Vector3(size.x * BuildGrid.CELL + HALF_WALL, WallMeshes.HEIGHT, size.y * BuildGrid.CELL + HALF_WALL)
	var from := 0.0
	var to := limit
	for axis: int in 3:
		if absf(direction[axis]) < 0.000001:
			if origin[axis] < low[axis] or origin[axis] > high[axis]:
				return hits
			continue
		var first := (low[axis] - origin[axis]) / direction[axis]
		var second := (high[axis] - origin[axis]) / direction[axis]
		from = maxf(from, minf(first, second))
		to = minf(to, maxf(first, second))
	if from > to + 0.001:
		return hits

	var start := origin + direction * from
	var cell := BuildGrid.cell_at(Vector2(start.x, start.z))
	var step := Vector2i(1 if direction.x > 0.0 else -1, 1 if direction.z > 0.0 else -1)
	var every := Vector2(INF, INF)
	var next := Vector2(INF, INF)
	if absf(direction.x) > 0.000001:
		every.x = absf(BuildGrid.CELL / direction.x)
		next.x = ((cell.x + maxi(step.x, 0)) * BuildGrid.CELL - origin.x) / direction.x
	if absf(direction.z) > 0.000001:
		every.y = absf(BuildGrid.CELL / direction.z)
		next.y = ((cell.y + maxi(step.y, 0)) * BuildGrid.CELL - origin.z) / direction.z
	while true:
		_test_cell(cell, origin, direction, limit, ignore_id, hits)
		var leaves := minf(next.x, next.y)
		if leaves > to or minf(hits.wall_t, hits.object_t) <= leaves:
			break
		if next.x < next.y:
			next.x += every.x
			cell.x += step.x
		else:
			next.y += every.y
			cell.y += step.y
	return hits


func _test_cell(cell: Vector2i, origin: Vector3, direction: Vector3, limit: float, ignore_id: int,
		hits: _Hits) -> void:
	for edge: Vector3i in [Edges.north(cell), Edges.west(cell), Edges.south(cell), Edges.east(cell)]:
		var height := view.wall_height(level, edge)
		if height == 0.0:
			continue
		var from := BuildGrid.corner(Vector2i(edge.x, edge.y))
		var box := AABB(Vector3(from.x, 0.0, from.y - HALF_WALL), Vector3(BuildGrid.CELL, height, HALF_WALL * 2.0)) \
				if edge.z == Edges.NORTH \
				else AABB(Vector3(from.x - HALF_WALL, 0.0, from.y), Vector3(HALF_WALL * 2.0, height, BuildGrid.CELL))
		var t := _ray_box(origin, direction, box)
		if t < hits.wall_t and t <= limit:
			hits.wall_t = t
			hits.wall = edge
	var object_id := grid().get_object_at(level, cell)
	if object_id == -1 or object_id == hits.object_id:
		return
	var object := grid().get_object(object_id)
	var footprint := BuildGrid.rect_of(object.footprint())
	var box := AABB(Vector3(footprint.position.x, 0.0, footprint.position.y),
			Vector3(footprint.size.x, world.defs[object.def_id].height, footprint.size.y))
	var t := _ray_box(origin, direction, box)
	if object_id == ignore_id:
		hits.ignored_t = minf(hits.ignored_t, t)
	elif t < hits.object_t and t <= limit + 0.1:
		hits.object_t = t
		hits.object_id = object_id


## A ray running exactly along a face, parallel to it, would otherwise pass through the box.
static func _ray_box(origin: Vector3, direction: Vector3, box: AABB) -> float:
	for axis: int in 3:
		if absf(direction[axis]) < 0.000001:
			direction[axis] = 0.000001
	var hit: Variant = box.intersects_ray(origin, direction)
	if hit == null:
		return INF
	return origin.distance_to(hit) / direction.length()


## The edge closest to a point.
static func nearest_edge(point: Vector2) -> Vector3i:
	var cell := BuildGrid.cell_at(point)
	var inner := point / BuildGrid.CELL - Vector2(cell)
	var distances: Array[float] = [inner.y, 1.0 - inner.y, inner.x, 1.0 - inner.x]
	var edges: Array[Vector3i] = [
		Vector3i(cell.x, cell.y, 0), Vector3i(cell.x, cell.y + 1, 0),
		Vector3i(cell.x, cell.y, 1), Vector3i(cell.x + 1, cell.y, 1),
	]
	return edges[distances.find(distances.min())]


## The point halfway along an edge.
static func edge_middle(edge: Vector3i) -> Vector2:
	var half := Vector2(0.5, 0.0) if edge.z == Edges.NORTH else Vector2(0.0, 0.5)
	return (Vector2(edge.x, edge.y) + half) * BuildGrid.CELL


## How far a point is from the line an edge lies on.
static func distance_across(point: Vector2, edge: Vector3i) -> float:
	var middle := edge_middle(edge)
	return absf(point.y - middle.y) if edge.z == Edges.NORTH else absf(point.x - middle.x)


## The existing wall closest to a point, so doors and windows don't need precise aim.
func nearest_wall(point: Vector2, reach: float) -> Vector3i:
	var best := nearest_edge(point)
	var best_distance := reach
	var cell := BuildGrid.cell_at(point)
	var around := ceili(reach / BuildGrid.CELL)
	for y: int in range(cell.y - around, cell.y + around + 2):
		for x: int in range(cell.x - around, cell.x + around + 2):
			for side: int in 2:
				var edge := Vector3i(x, y, side)
				if grid().get_edge(level, edge) == BuildGrid.EdgeKind.NONE:
					continue
				var distance := point.distance_to(edge_middle(edge))
				if distance < best_distance:
					best_distance = distance
					best = edge
	return best
