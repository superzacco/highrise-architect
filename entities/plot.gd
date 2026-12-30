extends Node3D
class_name Plot

@export var width: int
@export var depth: int

@export var defaultTile: Tile

func _ready() -> void:
	_generate_plot()


func _generate_plot():
	for i in width:
		for j in depth:
			var newT := TileInstance.new(defaultTile)
			self.add_child(newT)
			newT.global_position = Vector3(i, 0, j)
