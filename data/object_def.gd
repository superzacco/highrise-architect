class_name ObjectDef
extends Resource
## One kind of furniture or equipment. Tunable values live here so they can be edited in Godot.

@export var id: StringName
@export var display_name: String = ""
@export var category: StringName = &"display"
## Sub-tab in the Displays menu: food_drink, clothes, home or checkout. Equipment has one list.
@export var group: StringName = &""
## Footprint in cells (BuildGrid.CELL meters each) before rotation: x is width, y is depth. The front faces +Z.
@export var size: Vector2i = Vector2i.ONE
@export var height: float = 1.0
## Price in cents.
@export var price: int = 0
@export var blocks_walking: bool = true
## Placeholder look.
@export var color: Color = Color.WHITE
