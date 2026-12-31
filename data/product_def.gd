class_name ProductDef
extends Resource
## One product. Tunable values live here so they can be edited in Godot.

const FOLDER := "res://data/products/"

@export var id: StringName
@export var display_name: String = ""
## The display furniture it can go on.
@export var display: StringName
## Cents per unit when ordering.
@export var cost: int = 0
## Suggested price in cents per unit.
@export var price: int = 0
## Units in a box. One box fills one empty display.
@export var box_units: int = 10
## Placeholder look of the box and of the goods on the shelf.
@export var color: Color = Color.WHITE


func box_cost() -> int:
	return cost * box_units


## Every product in the data folder, ordered by id so that the result never depends on the file system.
static func load_all() -> Array[ProductDef]:
	var result: Array[ProductDef] = []
	for file: String in ResourceLoader.list_directory(FOLDER):
		if file.ends_with(".tres"):
			result.append(load(FOLDER + file) as ProductDef)
	result.sort_custom(func(a: ProductDef, b: ProductDef) -> bool: return String(a.id) < String(b.id))
	return result
