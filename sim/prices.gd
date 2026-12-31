class_name Prices
extends RefCounted
## What customers pay: one markup for the whole store, with overrides per product.

signal changed


func _init(_products: Dictionary[StringName, ProductDef]) -> void:
	pass
