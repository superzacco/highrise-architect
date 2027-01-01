class_name GridList
extends RefCounted
## Finding a grid in the world's list.


static func by_id(grids: Array[BuildGrid], grid_id: int) -> BuildGrid:
	for grid: BuildGrid in grids:
		if grid.id == grid_id:
			return grid
	return null


## The grid with the player's first lot, where the sidewalk is.
static func home(grids: Array[BuildGrid]) -> BuildGrid:
	for grid: BuildGrid in grids:
		if not grid.owned.is_empty():
			return grid
	return null
