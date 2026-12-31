class_name GridOpening
extends RefCounted
## One door or window, as read from a grid. A wide one covers several edges in a row.

var def_id: StringName
## Its edge with the lowest x or y.
var first: Vector3i
var width: int = 1


## North edges run toward +x, west edges toward +y.
func edges() -> Array[Vector3i]:
	return Edges.run(first, width)
