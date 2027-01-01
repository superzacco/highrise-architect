class_name PeopleView
extends Node3D
## Draws everyone with one MultiMesh, one instance per row of People. The sim's arrays go to the GPU
## as textures, copied whole and only after a tick, and the shader places each person, blends between
## the last tick and this one, and swings the limbs. So a frame costs the same few lines of script
## for five people or five thousand.

## Texels in a row of the data textures, one per person.
const WIDTH := 512
const SHOWN_GOODS := 3
## Meters walked per step.
const STEP := 0.7
## Real seconds a turn takes, and the legs take to start or stop.
const TURN_SECONDS := 0.14
const GAIT_SECONDS := 0.14
## Level value that hides nothing.
const ALL_LEVELS := 1 << 20

const SHADER := """
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform sampler2D ids : filter_nearest;
uniform sampler2D spots : filter_nearest;
uniform sampler2D last_spots : filter_nearest;
uniform sampler2D facings : filter_nearest;
uniform sampler2D motion : filter_nearest;
uniform sampler2D grid_ids : filter_nearest;
uniform sampler2D levels : filter_nearest;
uniform sampler2D looks : filter_nearest;
uniform sampler2D carried : filter_nearest;
uniform sampler2D grid_xforms : filter_nearest;
uniform float view_time = 0.0;
uniform float turn_seconds = 0.14;
uniform float gait_seconds = 0.14;
uniform float hip = 0.8;
uniform float shoulder = 1.36;
uniform float blend = 1.0;
uniform int top_level = 1048576;
uniform float level_height = 2.75;
uniform float step_length = 0.7;
uniform vec3 skins[6] : source_color;
uniform vec3 shirts[12] : source_color;
uniform vec3 trousers[8] : source_color;

varying flat vec3 paint_color;

int whole(vec4 texel) {
	ivec4 b = ivec4(round(texel * 255.0));
	return b.r + (b.g << 8) + (b.b << 16) + (b.a << 24);
}

vec3 to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, vec3(lessThan(c, vec3(0.04045))));
}

vec3 turn_x(vec3 v, float a) {
	return vec3(v.x, v.y * cos(a) - v.z * sin(a), v.y * sin(a) + v.z * cos(a));
}

void vertex() {
	ivec2 at = ivec2(INSTANCE_ID % 512, INSTANCE_ID / 512);
	int limb = int(round(UV.x));
	int paint = int(round(UV.y));
	int level = whole(texelFetch(levels, at, 0));
	ivec4 look = ivec4(round(texelFetch(looks, at, 0) * 255.0));
	vec4 goods = texelFetch(carried, at, 0);
	int count = int(round(goods.a * 255.0));
	bool shown = whole(texelFetch(ids, at, 0)) != 0 && level <= top_level;
	// 0 is no basket, 1 an empty one, then one more for each thing in it.
	if (limb == 5 && (count == 0 || (paint >= 5 && paint - 3 > count))) {
		shown = false;
	}

	vec2 now = texelFetch(spots, at, 0).rg;
	vec2 before = texelFetch(last_spots, at, 0).rg;
	// x: meters walked up to the last tick. y and z: the facing turned from, and when. w: when the
	// legs started (positive) or stopped (negative).
	vec4 moved = texelFetch(motion, at, 0);
	float to = texelFetch(facings, at, 0).r;
	float turned = smoothstep(0.0, 1.0, clamp((view_time - moved.z) / turn_seconds, 0.0, 1.0));
	// The short way round.
	float facing = moved.y + (mod(to - moved.y + PI, TAU) - PI) * turned;
	float ramp = clamp((view_time - abs(moved.w)) / gait_seconds, 0.0, 1.0);
	float amount = moved.w > 0.0 ? ramp : 1.0 - ramp;
	vec2 spot = mix(before, now, blend);
	// By distance walked, so the legs keep time with the floor.
	float swing = sin((moved.x + distance(before, spot)) * PI / step_length) * amount;

	vec3 p = VERTEX;
	vec3 n = NORMAL;
	float angle = 0.0;
	float pivot = 0.0;
	if (limb == 1 || limb == 2) {
		angle = swing * (limb == 1 ? 0.6 : -0.6);
		pivot = hip;
	} else if (limb == 3 || limb == 4) {
		// The hand with the basket hangs still.
		angle = (limb == 4 && count > 0) ? 0.0 : swing * (limb == 3 ? -0.45 : 0.45);
		pivot = shoulder;
	}
	p = turn_x(p - vec3(0.0, pivot, 0.0), angle) + vec3(0.0, pivot, 0.0);
	n = turn_x(n, angle);
	p *= 0.93 + float(look.a) / 127.0 * 0.13;

	vec3 color = vec3(0.0);
	if (paint == 0) { color = skins[look.r % 6]; }
	else if (paint == 1) { color = shirts[look.g % 12]; }
	else if (paint == 2) { color = trousers[look.b % 8]; }
	else if (paint == 3) { color = vec3(0.02, 0.018, 0.016); }
	else if (paint == 4) { color = vec3(0.16, 0.018, 0.015); }
	else if (paint == 5) { color = to_linear(goods.rgb); }
	else if (paint == 6) { color = mix(to_linear(goods.rgb), vec3(0.8), 0.45); }
	else { color = to_linear(goods.rgb) * 0.45; }
	paint_color = color;

	int row = whole(texelFetch(grid_ids, at, 0));
	mat4 grid = mat4(texelFetch(grid_xforms, ivec2(0, row), 0), texelFetch(grid_xforms, ivec2(1, row), 0),
			texelFetch(grid_xforms, ivec2(2, row), 0), texelFetch(grid_xforms, ivec2(3, row), 0));
	vec3 local = vec3(p.x * cos(facing) + p.z * sin(facing) + spot.x,
			p.y + float(level) * level_height,
			-p.x * sin(facing) + p.z * cos(facing) + spot.y);
	VERTEX = shown ? (grid * vec4(local, 1.0)).xyz : vec3(0.0);
	n = vec3(n.x * cos(facing) + n.z * sin(facing), n.y, -n.x * sin(facing) + n.z * cos(facing));
	NORMAL = normalize(mat3(grid) * n);
}

void fragment() {
	ALBEDO = paint_color;
	ROUGHNESS = 1.0;
}
"""

const SKINS: Array[Color] = [Color(0.98, 0.83, 0.70), Color(0.93, 0.73, 0.56), Color(0.82, 0.62, 0.44),
		Color(0.68, 0.48, 0.32), Color(0.50, 0.33, 0.22), Color(0.34, 0.22, 0.15)]
const SHIRTS: Array[Color] = [Color(0.80, 0.22, 0.20), Color(0.20, 0.44, 0.78), Color(0.22, 0.60, 0.34),
		Color(0.94, 0.74, 0.16), Color(0.55, 0.30, 0.66), Color(0.92, 0.48, 0.18), Color(0.15, 0.62, 0.66),
		Color(0.90, 0.90, 0.87), Color(0.16, 0.17, 0.22), Color(0.91, 0.52, 0.66), Color(0.52, 0.56, 0.60),
		Color(0.48, 0.64, 0.18)]
const TROUSERS: Array[Color] = [Color(0.17, 0.24, 0.42), Color(0.30, 0.42, 0.60), Color(0.12, 0.12, 0.14),
		Color(0.45, 0.45, 0.47), Color(0.55, 0.45, 0.30), Color(0.33, 0.22, 0.15), Color(0.25, 0.30, 0.20),
		Color(0.64, 0.58, 0.47)]

## Highest level drawn.
var top_level_shown := ALL_LEVELS:
	set(value):
		top_level_shown = value
		if _material != null:
			_material.set_shader_parameter(&"top_level", value)

var _world: World
var _people: People
var _multimesh: MultiMesh
var _material: ShaderMaterial
var _images: Dictionary[StringName, Image] = {}
var _textures: Dictionary[StringName, ImageTexture] = {}
## Four bytes a row: the color of the goods carried and how many are shown.
var _carried := PackedByteArray()
var _rows := 0
var _capacity := 0
var _seen_ticks := -1
var _dirty := true
var _grid_count := -1
## Real seconds the game has run, for turns and legs. Starts late enough that nothing is turning.
var _time := 10.0
## Four numbers a row, as the shader reads them from `motion`.
var _motion := PackedFloat32Array()
## The rows as they were last uploaded.
var _prev_ids := PackedInt32Array()
var _prev_befores := PackedVector2Array()
var _prev_facings := PackedFloat32Array()
## Uploads so far and the last blend, for tests.
var uploads := 0
var blend := 0.0


func setup(world: World) -> void:
	_world = world
	_people = world.people
	var shader := Shader.new()
	shader.code = SHADER
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter(&"level_height", BuildGrid.LEVEL_HEIGHT)
	_material.set_shader_parameter(&"step_length", STEP)
	_material.set_shader_parameter(&"turn_seconds", TURN_SECONDS)
	_material.set_shader_parameter(&"gait_seconds", GAIT_SECONDS)
	_material.set_shader_parameter(&"hip", PeopleMeshes.HIP)
	_material.set_shader_parameter(&"shoulder", PeopleMeshes.SHOULDER)
	_material.set_shader_parameter(&"skins", PackedColorArray(SKINS))
	_material.set_shader_parameter(&"shirts", PackedColorArray(SHIRTS))
	_material.set_shader_parameter(&"trousers", PackedColorArray(TROUSERS))
	_material.set_shader_parameter(&"top_level", top_level_shown)

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.mesh = PeopleMeshes.person()
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = _multimesh
	instance.material_override = _material
	# The shader puts them anywhere, so the engine must not cull by the instances' transforms.
	instance.custom_aabb = AABB(Vector3(-1000.0, -10.0, -1000.0), Vector3(2000.0, 600.0, 2000.0))
	add_child(instance)

	_people.added.connect(_on_added)
	_people.removed.connect(func(_id: int) -> void: _dirty = true)
	world.shop.customer_changed.connect(_on_customer_changed)
	for row: int in _people.rows():
		_on_customer_changed(_people.ids[row])
	refresh()


func _process(delta: float) -> void:
	if _world != null:
		if not _world.clock.paused:
			_time += delta
		refresh()


## Brings the picture up to the sim. Called every frame.
func refresh() -> void:
	if _world.grids.size() != _grid_count:
		_set_grids()
	if _world.clock.ticks != _seen_ticks or _dirty:
		_upload()
	blend = tick_fraction()
	_material.set_shader_parameter(&"blend", blend)
	_material.set_shader_parameter(&"view_time", _time)


## How far the game is from the last tick to the next, 0 to 1. Stays put while paused.
func tick_fraction() -> float:
	return _world.tick_fraction()


## How many people are drawn: rows in use, on a level that shows.
func drawn_count() -> int:
	var count := 0
	for row: int in _people.rows():
		if _people.levels[row] <= top_level_shown:
			count += 1
	return count


## The number of goods shown in this person's hand.
func carried(id: int) -> int:
	var row := _people.row_of(id)
	return 0 if row < 0 or row * 4 >= _carried.size() else maxi(_carried[row * 4 + 3] - 1, 0)


## The way this person is drawn facing, in radians, as the shader works it out. For tests.
func shown_facing(id: int) -> float:
	var row := _people.row_of(id)
	return _facing_at(row, _people.facings[row])


## The angle of the left leg as drawn, in radians. For tests.
func leg_swing(id: int) -> float:
	var row := _people.row_of(id)
	var at := row * 4
	var ramp := clampf((_time - absf(_motion[at + 3])) / GAIT_SECONDS, 0.0, 1.0)
	var amount := ramp if _motion[at + 3] > 0.0 else 1.0 - ramp
	var before := _people.last_spots[row]
	var walked := _motion[at] + before.distance_to(before.lerp(_people.spots[row], blend))
	return sin(walked * PI / STEP) * amount * 0.6


func _facing_at(row: int, to: float) -> float:
	var from := _motion[row * 4 + 1]
	var turned := smoothstep(0.0, 1.0, clampf((_time - _motion[row * 4 + 2]) / TURN_SECONDS, 0.0, 1.0))
	return from + wrapf(to - from, -PI, PI) * turned


## Adds up how far everyone has walked, and notes who turned, started or stopped. The one loop over
## people, run only after a tick.
func _track() -> void:
	var ids := _people.ids
	var befores := _people.last_spots
	var spots := _people.spots
	var facings := _people.facings
	if _motion.size() < ids.size() * 4:
		_motion.resize(ids.size() * 4)
	var known := _prev_ids.size()
	for row: int in _people.rows():
		var at := row * 4
		var before := befores[row]
		# The row they had last time: another's removal moves one of them down.
		var old := row
		if row >= known or _prev_ids[row] != ids[row]:
			old = _prev_ids.find(ids[row], mini(row, known))
		if old < 0:
			_motion[at] = 0.0
			_motion[at + 1] = facings[row]
			_motion[at + 2] = 0.0
			_motion[at + 3] = 0.0
		else:
			if old != row:
				for i: int in 4:
					_motion[at + i] = _motion[old * 4 + i]
			if before != _prev_befores[old]:
				# One whole cycle of the legs is dropped as it passes, to keep the number small.
				_motion[at] = fmod(_motion[at] + _prev_befores[old].distance_to(before), STEP * 2.0)
			if facings[row] != _prev_facings[old]:
				# Someone who has never walked just faces the new way.
				if _motion[at + 3] == 0.0:
					_motion[at + 1] = facings[row]
				else:
					_motion[at + 1] = _facing_at(row, _prev_facings[old])
					_motion[at + 2] = _time
		var walking := before != spots[row]
		if walking != (_motion[at + 3] > 0.0):
			_motion[at + 3] = _time if walking else -_time
	# Copies: the sim writes into its arrays in place.
	_prev_ids = ids.duplicate()
	_prev_befores = befores.duplicate()
	_prev_facings = facings.duplicate()


## The last uploaded data of a kind, for tests.
func image(kind: StringName) -> Image:
	return _images.get(kind)


func _set_grids() -> void:
	_grid_count = _world.grids.size()
	var highest := 0
	for grid: BuildGrid in _world.grids:
		highest = maxi(highest, grid.id)
	# A row of four columns for each grid id, however high the ids go.
	var made := Image.create_empty(4, highest + 1, false, Image.FORMAT_RGBAF)
	for grid: BuildGrid in _world.grids:
		var to_world := grid.get_transform()
		var columns: Array[Vector3] = [to_world.basis.x, to_world.basis.y, to_world.basis.z, to_world.origin]
		for i: int in 4:
			var c := columns[i]
			made.set_pixel(i, grid.id, Color(c.x, c.y, c.z, 1.0 if i == 3 else 0.0))
	_images[&"grid_xforms"] = made
	_material.set_shader_parameter(&"grid_xforms", ImageTexture.create_from_image(made))


func _upload() -> void:
	_dirty = false
	_seen_ticks = _world.clock.ticks
	_rows = _people.ids.size()
	if _rows > _capacity:
		_grow()
	_multimesh.visible_instance_count = _rows
	if _rows == 0:
		return
	uploads += 1
	_track()
	_put(&"motion", _motion.to_byte_array(), Image.FORMAT_RGBAF, 16)
	_put(&"ids", _people.ids.to_byte_array(), Image.FORMAT_RGBA8, 4)
	_put(&"spots", _people.spots.to_byte_array(), Image.FORMAT_RGF, 8)
	_put(&"last_spots", _people.last_spots.to_byte_array(), Image.FORMAT_RGF, 8)
	_put(&"facings", _people.facings.to_byte_array(), Image.FORMAT_RF, 4)
	_put(&"grid_ids", _people.grid_ids.to_byte_array(), Image.FORMAT_RGBA8, 4)
	_put(&"levels", _people.levels.to_byte_array(), Image.FORMAT_RGBA8, 4)
	_put(&"looks", _people.looks.to_byte_array(), Image.FORMAT_RGBA8, 4)
	_put(&"carried", _carried.duplicate(), Image.FORMAT_RGBA8, 4)


func _put(kind: StringName, bytes: PackedByteArray, format: Image.Format, size: int) -> void:
	var height := _capacity / WIDTH
	bytes.resize(_capacity * size)
	var made := Image.create_from_data(WIDTH, height, false, format, bytes)
	_images[kind] = made
	var texture: ImageTexture = _textures.get(kind)
	if texture != null and texture.get_height() == height:
		texture.update(made)
		return
	texture = ImageTexture.create_from_image(made)
	_textures[kind] = texture
	_material.set_shader_parameter(kind, texture)


func _grow() -> void:
	_capacity = ceili(float(_rows) / WIDTH) * WIDTH
	_multimesh.instance_count = _capacity
	var identity := PackedFloat32Array()
	identity.resize(_capacity * 12)
	for i: int in _capacity:
		identity[i * 12] = 1.0
		identity[i * 12 + 5] = 1.0
		identity[i * 12 + 10] = 1.0
	_multimesh.buffer = identity


func _on_added(id: int) -> void:
	_set_carried(_people.row_of(id), Color.BLACK, 0)
	_dirty = true


func _on_customer_changed(id: int) -> void:
	var row := _people.row_of(id)
	var customer: Shop.Customer = _world.shop.customer(id)
	if row < 0 or customer == null:
		return
	var units := 0
	var color := Color.BLACK
	for product_id: StringName in customer.basket:
		if units == 0:
			color = _world.stock.products[product_id].color
		units += customer.basket[product_id]
	# Once the goods lie on the counter, the basket in the hand is empty.
	var shown := mini(units, SHOWN_GOODS)
	if units > 0:
		shown = 1 if customer.state == Shop.State.AT_TILL else shown + 1
	_set_carried(row, color, shown)


func _set_carried(row: int, color: Color, count: int) -> void:
	if (row + 1) * 4 > _carried.size():
		_carried.resize((row + WIDTH) * 4)
	var at := row * 4
	var bytes := PackedByteArray([color.r8, color.g8, color.b8, count])
	if _carried.slice(at, at + 4) == bytes:
		return
	for i: int in 4:
		_carried[at + i] = bytes[i]
	_dirty = true


