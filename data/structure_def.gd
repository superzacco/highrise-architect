class_name StructureDef
extends Resource
## One kind of wall, floor, door or window. Tunable values live here so they can be edited in Godot.

enum Kind { WALL, FLOOR, DOOR, WINDOW }

const FOLDER := "res://data/structures/"
const DEFAULT_WALL := &"plaster_wall"
const DEFAULT_FLOOR := &"tile_floor"

@export var id: StringName
@export var display_name: String = ""
@export var kind: Kind = Kind.WALL
## Cents per meter of wall or square meter of floor, or for a whole door or window. unit_price() gives
## what one edge or cell costs.
@export var price: int = 0
## Doors and windows: how many wall edges, each one cell long, in a row they take up.
@export var width: int = 1
## Doors: only the owner and staff may use it.
@export var staff_only: bool = false
## Walls: people can see through or over it.
@export var see_through: bool = false
## Walls: can hold doors and windows.
@export var holds_openings: bool = true
## Walls: height in meters, 0 for the full height of the level.
@export var height: float = 0.0
## Placeholder look.
@export var color: Color = Color.WHITE


## What one piece of it costs, in cents: a wall edge, a floor cell, or a whole door or window.
func unit_price() -> int:
	match kind:
		Kind.WALL:
			return roundi(price * BuildGrid.CELL)
		Kind.FLOOR:
			return roundi(price * BuildGrid.CELL * BuildGrid.CELL)
	return price


## Every type in the data folder, ordered by id so that the result never depends on the file system.
static func load_all() -> Array[StructureDef]:
	var result: Array[StructureDef] = []
	for file: String in ResourceLoader.list_directory(FOLDER):
		if file.ends_with(".tres"):
			result.append(load(FOLDER + file) as StructureDef)
	result.sort_custom(func(a: StructureDef, b: StructureDef) -> bool: return String(a.id) < String(b.id))
	return result
