extends MeshInstance3D
class_name TileInstance

var tileResource: Tile = null:
	set(v):
		_update_tile()


func _init(tileRes: Tile) -> void:
	tileResource = tileRes


func _ready() -> void:
	if !self.mesh: self.mesh = BoxMesh.new()


func _update_tile() -> void:
	pass
