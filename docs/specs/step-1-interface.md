# Step 1 interface: walk and build

The contract between `sim-coder` and `game-coder`. Spec: [first-shop.md](first-shop.md). Neither side
changes these names or meanings alone; report a problem instead.

## Conventions

- Money is a whole number of **cents**.
- Cell `(x, y)` covers x to x+1 and z = y to y+1 in grid space, in meters. One level is 3 m high.
- An **edge** is `Vector3i(x, y, side)`. Side `0` is the north edge of the cell (its -Z side) and `1`
  is the west edge (its -X side). A cell's south edge is the north edge of `(x, y+1)`, and its east
  edge is the west edge of `(x+1, y)`.
- Object rotation is 0 to 3 quarter turns clockwise seen from above. `cell` is the lowest x and y
  corner of the rotated footprint.
- Everything takes a grid id and a level, even though step 1 has one of each.

## `World` (`sim/world.gd`, RefCounted)

```gdscript
var clock: Clock
var money: Money
var build: Builder
var grids: Array[BuildGrid]
var rng: RandomNumberGenerator
var defs: Dictionary[StringName, ObjectDef]
func _init(object_defs: Array[ObjectDef], seed_value: int) -> void
func start_shop() -> void                 # the corner lot with the run-down shop, and $2,000
func advance(real_delta: float) -> void   # call every frame; runs 0 or more fixed ticks
func tick() -> void                       # one fixed step, used directly by tests
func get_grid(grid_id: int) -> BuildGrid
func set_owner_spot(grid_id: int, level: int, point: Vector2) -> void  # where the player stands, in grid space
```

## `Clock` (`sim/clock.gd`)

```gdscript
const TICKS_PER_SECOND := 10              # at 1x
const SPEEDS: Array[int] = [1, 2, 4, 8]
signal speed_changed
signal day_started(day: int)
var paused: bool
var speed: int
func set_speed(value: int) -> void        # also unpauses
func toggle_pause() -> void
func total_minutes() -> float             # game minutes since midnight of day 1; the game starts at 7:00
func day() -> int                         # starts at 1
func hour() -> int
func minute() -> int
func hands_speed() -> float               # for the player's own movement: 0 < speed <= 2, 1 while paused
```

24 game hours are 600 seconds at 1x. While paused, the player can still walk and build.

## `Money` (`sim/money.gd`)

```gdscript
signal changed(balance: int)
var balance: int
func can_pay(amount: int) -> bool
func pay(amount: int, reason: StringName) -> bool
func earn(amount: int, reason: StringName) -> void
```

## `BuildGrid` (`sim/build_grid.gd`), read by the view

```gdscript
enum EdgeKind { NONE, WALL, DOOR, WINDOW }
enum FloorKind { NONE, BASIC }
signal changed(level: int, area: Rect2i)
var id: int
var origin: Vector3
var yaw: float                            # radians around the vertical axis
var size: Vector2i                        # cells
func get_transform() -> Transform3D       # grid space to world space
func is_owned(cell: Vector2i) -> bool
func get_edge(level: int, edge: Vector3i) -> EdgeKind
func get_floor(level: int, cell: Vector2i) -> FloorKind
func get_object_at(level: int, cell: Vector2i) -> int       # object id, or -1
func get_object(object_id: int) -> PlacedObject             # null if gone
func get_objects_in(level: int, area: Rect2i) -> Array[PlacedObject]
```

`PlacedObject` (`sim/placed_object.gd`): `id`, `def_id`, `grid_id`, `level`, `cell`, `rotation`,
`footprint() -> Rect2i`.

## `Builder` (`sim/builder.gd`), the only way to change a grid

Each action has a `check_` twin with the same arguments that changes nothing. Both return a
`BuildCheck` (`sim/build_check.gd`): `ok: bool`, `reason: String` (short and plain, ready to show),
`cost: int` (negative when money comes back), `object_id: int`.

```gdscript
func place_room(grid_id: int, level: int, area: Rect2i) -> BuildCheck          # floor plus outer walls
func place_floor(grid_id: int, level: int, area: Rect2i) -> BuildCheck
func place_walls(grid_id: int, level: int, edges: Array[Vector3i]) -> BuildCheck
func place_opening(grid_id: int, level: int, edge: Vector3i, kind: BuildGrid.EdgeKind) -> BuildCheck
func place_object(grid_id: int, level: int, def_id: StringName, cell: Vector2i, rotation: int) -> BuildCheck
func move_object(grid_id: int, object_id: int, level: int, cell: Vector2i, rotation: int) -> BuildCheck
func remove_object(grid_id: int, object_id: int) -> BuildCheck
func remove_edges(grid_id: int, level: int, edges: Array[Vector3i]) -> BuildCheck
func bulldoze(grid_id: int, level: int, area: Rect2i) -> BuildCheck            # everything in it and its border
static func line_edges(from_corner: Vector2i, to_corner: Vector2i) -> Array[Vector3i]  # snaps to the longer axis
```

- Rooms and walls skip parts that already exist and charge only for new ones. Existing doors and
  windows stay.
- Openings need an existing wall. Changing a door to a window is allowed.
- Refused: outside owned land, objects overlapping, a wall through an object's footprint, an object
  across a wall, and not enough money. An outer wall on the border of owned land is allowed.
- Objects can stand on bare ground. Moving is free.
- Also refused: walls, rooms, objects and moves that would touch the owner's body (a circle of 0.3 m
  at their spot, same grid and level), with "You're standing there". So is an opening change that turns
  a doorway they touch into wall or window. Other openings and bulldozing are fine.
- Refund: the full price paid within 24 game hours of placing, then half. What the shop starts with
  counts as old. Moving something doesn't change its age.
- Prices of walls, floors, doors and windows are in `data/structures/*.tres`, of objects in
  `data/objects/*.tres`. The refund rule's numbers are in `data/build_prices.gd`.

## View side

- Game scene: `view/game.tscn`. Object definitions: `data/objects/*.tres`, loaded as an array and
  passed to `World`.
- Built shapes for collision exist only near the player, from pooled bodies.
- Controls come from `view/input_setup.gd`. `view/game.gd` calls `InputSetup.register()` first.
- Object ids the starter shop uses: `dry_shelf` (2x1), `till` (2x1), `computer_desk` (2x1),
  `dumpster` (2x1, outside).

### `Player` (`view/player/player.tscn`, `player.gd`, a `RigidBody3D`)

```gdscript
var camera: Camera3D                      # eye camera; build tools aim from its center
var interaction: Interaction
func setup(world: World) -> void          # call once, before use
func set_active(value: bool) -> void      # input and eye camera on or off; the body stays and is visible
func teleport(position: Vector3, facing: float) -> void
```

The player owns its nearby collision (walls, objects, ground) and reads it from the grids.
The game scene owns mouse capture, the Tab switch and all on-screen UI.

### `Interaction` (`view/player/interaction.gd`)

```gdscript
signal targets_changed(names: PackedStringArray, selected: int)
signal pressed(grid_id: int, object_id: int)          # F or click released
signal hold_progress(grid_id: int, object_id: int, held_seconds: float)
var enabled: bool                                     # the game turns it off in build mode
func get_selected() -> Vector2i                       # (grid_id, object_id), or (-1, -1)
```
