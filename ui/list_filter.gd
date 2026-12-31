class_name ListFilter
extends RefCounted
## The sort and filter choice of one menu, and the list that comes out of it.

enum Sort { PRICE, SIZE, NAME }

## Filter value for every size.
const ANY := Vector2i.ZERO

var sort := Sort.PRICE
var ascending := true
var size := ANY
var affordable := false


## Picking the current order again turns it around.
func choose_sort(value: Sort) -> void:
	if value == sort:
		ascending = not ascending
	else:
		sort = value
		ascending = true


## The chosen size, or ANY when the list holds nothing of it: a choice made in one list must not
## empty another.
func size_for(items: Array[MenuItem]) -> Vector2i:
	for item: MenuItem in items:
		if item.size == size:
			return size
	return ANY


func arrange(items: Array[MenuItem], balance: int) -> Array[MenuItem]:
	var wanted := size_for(items)
	var result: Array[MenuItem] = []
	for item: MenuItem in items:
		if wanted != ANY and item.size != wanted:
			continue
		if affordable and item.price > balance:
			continue
		result.append(item)
	result.sort_custom(_before)
	return result


func _before(a: MenuItem, b: MenuItem) -> bool:
	var order := 0
	match sort:
		Sort.PRICE:
			order = signi(a.price - b.price)
		Sort.SIZE:
			order = signi(a.size.x * a.size.y - b.size.x * b.size.y)
		Sort.NAME:
			order = a.title.naturalnocasecmp_to(b.title)
	if order != 0:
		return (order < 0) == ascending
	# Ties always read the same way: cheapest first, then by name.
	if a.price != b.price:
		return a.price < b.price
	return a.title.naturalnocasecmp_to(b.title) < 0
