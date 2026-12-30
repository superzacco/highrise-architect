class_name PlacedObject
extends RefCounted
## One piece of furniture or equipment on a grid. Only Builder changes it.

var id: int = -1
var def_id: StringName
var grid_id: int = 0
var level: int = 0
var cell: Vector2i
var rotation: int = 0
## Unrotated footprint, copied from the ObjectDef.
var size: Vector2i = Vector2i.ONE
## What it cost, in cents; the base for its refund.
var price_paid: int = 0
## Clock tick when it was bought.
var placed_tick: int = 0


func footprint() -> Rect2i:
	return rect_for(cell, size, rotation)


static func rect_for(at: Vector2i, unrotated: Vector2i, quarter_turns: int) -> Rect2i:
	if posmod(quarter_turns, 2) == 1:
		return Rect2i(at, Vector2i(unrotated.y, unrotated.x))
	return Rect2i(at, unrotated)
