# Build menu and structure types

Agreed 2026-12-30 after the first playtest. **[assumed]** marks what an agent filled in.
This extends [step-1-interface.md](step-1-interface.md), and wins where the two differ.

## What the player gets

- One bar of tabs at the bottom, and only one menu open at a time. The menu sits right above its tab,
  is at most **three rows** tall, and never covers the middle of the screen.
- **Tabs [assumed]:** `1` Room, `2` Structure, `3` Displays, `4` Equipment, `5` Bulldoze. Room and
  Bulldoze have no menu.
- **Structure** replaces the four separate tools. Its menu has sub-tabs: Walls, Floors, Doors,
  Windows. **Displays** has sub-tabs by goods: All, Food and drink, Clothes, Home, Checkout **[assumed]**.
- **Hovering** a tab pops its menu out; moving away from both closes it after a short grace time, so a
  slightly sloppy mouse path doesn't lose it. Clicking the tab or pressing its key keeps it open.
- Hovering a sub-tab switches to it. No click needed.
- **Keys:** pressing the tab's key again steps to its next sub-tab. Opening a tab arms the type used
  last in it, so `2` and drag builds a wall without touching the menu. **[assumed]**
- **Sort and filter** in every menu that lists things: sort by price, size or name (click again to
  flip the order), filter by size and by "can afford". The choice is remembered per tab while playing.
- Picking an item closes the menu. In first person, an open menu frees the mouse, as before.
- Later, not now: search, and a hold-B wheel.

## Types

All in `data/structures/*.tres` (class `StructureDef`). The player's order of importance: double
doors, sliding doors, staff doors, big shop windows, glass walls, then wall materials, half walls and
floors.

- **Double door, sliding door, shop window** take two wall edges in a row.
- **Sliding doors** open by themselves when someone is near. That is looks only. **[assumed]**
- **Staff door:** customers never go through it. The owner and staff do.
- **Glass wall:** full height, see-through, holds doors and windows. **Half wall:** 1 m high, blocks
  walking, can be seen over, holds no doors or windows.
- Dragging walls or floor of another type over existing ones **swaps** them: you pay for the new and
  are refunded for the old. Doors and windows in a swapped wall stay. Rooms never swap anything; they
  only fill in what is missing. **[assumed]**

## Sim interface

Old calls keep working while both sides are built; `get_edge()` still returns the `EdgeKind`.

```gdscript
# World
var structures: Dictionary[StringName, StructureDef]     # filled from StructureDef.load_all()

# BuildGrid
func get_wall_id(level: int, edge: Vector3i) -> StringName      # also under a door or window; &"" if none
func get_floor_id(level: int, cell: Vector2i) -> StringName     # &"" if none
func get_opening(level: int, edge: Vector3i) -> GridOpening     # null if none

# GridOpening (sim/grid_opening.gd), RefCounted
var def_id: StringName
var first: Vector3i          # its edge with the lowest x or y
var width: int
func edges() -> Array[Vector3i]

# Builder, each with a check_ twin
func place_room(grid_id, level, area, wall_id := DEFAULT_WALL, floor_id := DEFAULT_FLOOR)
func place_floor(grid_id, level, area, floor_id := DEFAULT_FLOOR)
func place_walls(grid_id, level, edges, wall_id := DEFAULT_WALL)
func place_opening_type(grid_id, level, first: Vector3i, def_id: StringName)
static func opening_edges(first: Vector3i, width: int) -> Array[Vector3i]   # runs toward +x or +y
```

- `place_opening_type` needs a wall that holds openings on every edge it covers. Doors and windows it
  touches are replaced whole and refunded; where the old one was wider, plain wall remains.
- A wide opening can't have a side wall meeting it between its edges: placing either onto the other is
  refused with "A wall is in the way".
- Removing or bulldozing any edge of an opening takes the whole opening, wall included.
- Swapping to a wall that holds no openings skips edges that have one.
- Refund ages stay separate for the wall and the opening, as before. Prices come from the defs.
- If everything asked for already exists with the same type, the answer is ok with a cost of 0.

```gdscript
# Paths: staff doors are closed unless staff is true
func find_path(grid_id, level, from, goals, staff := false) -> PackedVector2Array
func can_reach(..., staff := false) -> bool
func distance(..., staff := false) -> float
```
