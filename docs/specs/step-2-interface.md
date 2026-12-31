# Step 2 interface: open for business

Extends [step-1-interface.md](step-1-interface.md) and [build-menu.md](build-menu.md), and wins where
they differ. The game rules are in [first-shop.md](first-shop.md). Built in this order: tiles, stock,
computer, customers and till.

## Half-meter tiles

- `BuildGrid.CELL` is **0.5** (meters). It is the only place that number lives. Grid space stays in
  meters; cell `(x, y)` covers `x * CELL` to `(x + 1) * CELL`.
- `BuildGrid.LEVEL_HEIGHT` is **2.75**, and also the only place that number lives.
- Helpers: `BuildGrid.cell_at(point: Vector2) -> Vector2i`, `cell_center(cell) -> Vector2`,
  `corner(cell) -> Vector2` and `rect_of(cells: Rect2i) -> Rect2`.
- `ObjectDef.size` and `StructureDef.width` count cells: a door is 2 wide, a double door 4. UI shows
  meters.
- `StructureDef.price` is per **meter** of wall or **square meter** of floor. `unit_price()` gives cents
  per edge or cell.
- **People are 1 m wide for path planning.** A gap of 0.5 m can't be walked through, 1 m can. Paths run
  over cell **corners**: someone at a corner needs its four cells free and no wall between them. So a
  1 m aisle is one lane, and every extra half meter adds one. `find_path`, `can_reach`, `distance` and
  `stand_cells` keep their names, but `Vector2i` there now means a corner, at `corner(it)`.
- The player's body and the paths must agree: where a path exists, the player fits as well.

## Signals from `Builder`

`object_placed(grid_id, object)`, `object_moved(grid_id, object)`, `object_removed(grid_id, object)`,
sent once the grid is changed and before `changed`. The sim uses them to keep its own data right.

## `Stock` (`sim/stock.gd`), reached as `world.stock`

```gdscript
signal boxes_changed                       # a box appeared, moved, changed or went
signal shelf_changed(object_id: int)
signal orders_changed
enum Hand { LEFT, RIGHT }
var products: Dictionary[StringName, ProductDef]

class Box:    id, product_id, units, grid_id, level, spot: Vector2 (grid space, meters), stack: int, hand: int (-1 on the floor)
class Shelf:  object_id, product_id (&"" for none), units
class Order:  product_id, boxes, arrives_tick

func order(product_id, boxes: int) -> StockCheck          # pays now, arrives after one game hour
func boxes() -> Array[Box]                                # id order, on the floor and in hands
func held(hand: Hand) -> Box                              # null if empty
func take(hand, box_id) -> StockCheck                     # refused if that hand is full
func drop(hand, grid_id, level, spot: Vector2) -> StockCheck
func fill(hand, object_id, hand_seconds: float) -> StockCheck   # call while the button is held
func shelf(object_id) -> Shelf                            # null if it isn't a display
func capacity(object_id) -> int                           # box_units of its product, 0 without one
func set_product(object_id, product_id) -> StockCheck     # &"" clears; goods left go into a box beside it
func orders() -> Array[Order]
func low_products() -> Array[StringName]                  # on a shelf below a third, with no box or order
func totals(product_id) -> int                            # units everywhere, for tests
```

- Every action has a `check_` twin. `StockCheck`: `ok`, `reason` (short and plain), `cost`, `units`.
- Filling an empty display takes 5 seconds of hand time, and moves units one by one. Letting go keeps
  what is done. The first box on a display without a product sets it. An emptied box is gone.
  **[assumed until trash arrives in step 4]**
- A box of another product is refused with "This holds <name>", and one for other furniture with
  "Goes on a <furniture>".
- Deliveries land on the first placed `delivery_spot` with room, stacked neatly up to 4 high; if there
  is none, on the sidewalk by the lot. Nothing is ever lost or refused for lack of space.
- Removing a display puts its goods in a box where it stood. Moving one keeps its goods.
- Units are conserved: ordered = on the way + boxes + shelves + sold.

## `Prices` (`sim/prices.gd`), reached as `world.prices`

```gdscript
signal changed
var markup: float = 1.0                                   # 1.0 is the suggested price; 0.5 to 2.0
func set_markup(value: float) -> void
func set_override(product_id, cents: int) -> void
func clear_override(product_id) -> void
func price_of(product_id) -> int                          # rounded to 5 cents, at least 5
```

## The starting shop

The back room moves to the street side, so trucks can unload behind it. In meters from the corner of
the 12 x 12 m lot, x to the east and y to the south:

- Shop from (1, 1) to (10, 8). Back room from (7, 1) to (10, 4), with a **staff door** on its west wall
  into the shop and a plain door on its east wall to the outside.
- Computer desk in the back room. Delivery spot (2 x 2 m) at (10, 1) to (12, 3), outside the back door,
  beside the street. Dumpster south of it.
- Street door and window on the south side, till near the door, one empty dry goods shelf.
- Three boxes of crisps wait in the back room.
