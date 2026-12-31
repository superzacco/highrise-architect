class_name MenuItem
extends RefCounted
## One thing a ListMenu can list: furniture, a wall type and later goods to order.

var id: StringName
var title := ""
## Cents.
var price := 0
## Cells: footprint of furniture, width in edges of a door or window.
var size := Vector2i.ONE
## The size as the card shows it.
var size_text := ""
var color := Color.WHITE


static func make(item_id: StringName, item_title: String, item_price: int, item_size: Vector2i,
		item_size_text: String, item_color: Color) -> MenuItem:
	var item := MenuItem.new()
	item.id = item_id
	item.title = item_title
	item.price = item_price
	item.size = item_size
	item.size_text = item_size_text
	item.color = item_color
	return item


static func from_object(def: ObjectDef) -> MenuItem:
	return make(def.id, def.display_name, def.price, def.size, "%d x %d" % [def.size.x, def.size.y], def.color)


static func from_structure(def: StructureDef) -> MenuItem:
	var opening := def.kind == StructureDef.Kind.DOOR or def.kind == StructureDef.Kind.WINDOW
	var size_text := "%d m wide" % def.width
	if def.kind == StructureDef.Kind.WALL:
		size_text = "per m"
	elif def.kind == StructureDef.Kind.FLOOR:
		size_text = "per cell"
	return make(def.id, def.display_name, def.price, Vector2i(def.width if opening else 1, 1),
			size_text, def.color)
