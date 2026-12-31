class_name Stock
extends RefCounted
## Goods: orders, boxes, and what is on the shelves. Every unit is always in exactly one place.


func _init(_world_grids: Array[BuildGrid], _build: Builder, _money: Money, _clock: Clock,
		_defs: Dictionary[StringName, ObjectDef], _products: Dictionary[StringName, ProductDef]) -> void:
	pass


## One tick, called by World after the clock has moved.
func step() -> void:
	pass


## Goods the shop starts with. World calls this at the end of start_shop().
func add_starting_boxes() -> void:
	pass
