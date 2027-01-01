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
signal boxes_changed                       # a box appeared, moved, changed hands or went
signal box_changed(box_id: int)            # only the units in a box changed
signal shelf_changed(object_id: int)
signal orders_changed
signal delivered(boxes: int)                # a delivery landed, with this many boxes in all
enum Hand { LEFT, RIGHT }
var products: Dictionary[StringName, ProductDef]

class Box:    id, product_id, units, grid_id, level, spot: Vector2 (grid space, meters), stack: int, hand: int (-1 on the floor)
class Shelf:  object_id, product_id (&"" for none), units
class Order:  product_id, boxes, arrives_tick

func order(product_id, boxes: int) -> StockCheck          # pays now, arrives after one game hour; 200 boxes at most
func boxes() -> Array[Box]                                # id order, on the floor and in hands
func held(hand: Hand) -> Box                              # null if empty
func take(hand, box_id) -> StockCheck                     # refused if that hand is full
func drop(hand, grid_id, level, spot: Vector2) -> StockCheck
func fill(hand, object_id, hand_seconds: float) -> StockCheck   # call while the button is held
func shelf(object_id) -> Shelf                            # null if it isn't a display
func capacity(object_id) -> int                           # box_units of its product, 0 without one
func set_product(object_id, product_id) -> StockCheck     # &"" clears; goods left go into a box beside it
func orders() -> Array[Order]
func restock_list() -> Dictionary[StringName, int]        # product -> boxes to order, in product id order
func low_products() -> Array[StringName]                  # the keys of restock_list()
func totals(product_id) -> int                            # units everywhere, for tests
```

- Every action has a `check_` twin. `StockCheck`: `ok`, `reason` (short and plain), `cost`, `units`,
  and for drops `spot` and `stack`: where the box lands and how many are under it.
- Filling an empty display takes 5 seconds of hand time, and moves units one by one. Letting go keeps
  what is done. The first box on a display without a product sets it. An emptied box is gone.
  **[assumed until trash arrives in step 4]**
- A box of another product is refused with "This holds <name>", and one for other furniture with
  "Goes on a <furniture>".
- Deliveries land on the first placed `delivery_spot` with room, stacked neatly up to 4 high; if there
  is none, on the sidewalk by the lot. Nothing is ever lost or refused for lack of space.
- Removing a display puts its goods in a box where it stood. Moving one keeps its goods.
- Units are conserved: ordered = on the way + boxes + shelves + sold.
- `restock_list()` takes, per product, what its displays are missing, less the units in boxes (on the
  floor and in hands) and on order, rounded up to whole boxes, at most one order's worth. A product is
  listed only if at least one of its displays is below a third and something is still missing. It
  looks at everything: call it when a menu opens, not every tick.
- An order of more than 200 boxes (`StockTuning.ORDER_MAX_BOXES`) is refused with "At most 200 boxes
  at a time".
- Each call or build action sends `boxes_changed` or `box_changed` at most once. Anything that shows
  units in a box listens to both.

## `Prices` (`sim/prices.gd`), reached as `world.prices`

```gdscript
signal changed
var markup: float = 1.0                                   # 1.0 is the suggested price; 0.5 to 2.0
func set_markup(value: float) -> void
func set_override(product_id, cents: int) -> void
func clear_override(product_id) -> void
func has_override(product_id) -> bool
func price_of(product_id) -> int                          # rounded to 5 cents, at least 5
```

## The starting shop

The back room moves to the street side, so trucks can unload behind it. In meters from the corner of
the 12 x 12 m lot, x to the east and y to the south:

- Shop from (1, 1) to (10, 8). Back room from (7, 1) to (10, 4), with a **staff door** on its west wall
  into the shop and another on its east wall to the outside.
- Computer desk in the back room. Delivery spot (2 x 2 m) at (10, 1) to (12, 3), outside the back door,
  beside the street. Dumpster south of it.
- Street door and window on the south side, till near the door, one empty dry goods shelf.
- Three boxes of crisps wait in the back room.

## People and customers

The rules are "Customers" and "Till" in [first-shop.md](first-shop.md). Still being asked, so **not
built yet and easy to add**: what happens when people meet in a narrow aisle (for now they pass
through each other), carts, wrong change, walking out without paying, closing time details, and how
bubbles look. Every number is **[assumed]** and lives in `data/customer_tuning.gd`.

### `People` (`sim/people.gd`), reached as `world.people`

Bodies that walk. Packed arrays with one row per person, reused after someone leaves; `ids` never are.

```gdscript
signal added(id: int)
signal removed(id: int)
enum Kind { CUSTOMER, STAFF }
func count() -> int
func rows() -> PackedInt32Array            # rows in use, for the view
var ids: PackedInt32Array
var kinds: PackedByteArray
var spots: PackedVector2Array              # grid space, meters, this tick
var last_spots: PackedVector2Array         # one tick ago; the view blends between them
var facings: PackedFloat32Array
var grid_ids, levels, looks: PackedInt32Array   # looks: a random number the view turns into colors
func add(kind, grid_id, level, corner: Vector2i, speed: float) -> int
func remove(id) -> void
func walk_to(id, goals: Array[Vector2i]) -> void
func is_walking(id) -> bool
func is_stuck(id) -> bool                  # asked for a path and there is none
```

- Standing still costs nothing per tick. Someone whose floor changed asks for a new path in id order,
  at most `REPATHS_PER_TICK` people a tick, and keeps walking the old one until then unless it is
  blocked right ahead.
- Walled in: they wait. After `TRAPPED_MINUTES` they step out through the wall to the nearest corner
  that leads to their goal.

### `Shop` (`sim/shop.gd`), reached as `world.shop`

```gdscript
signal customer_changed(id: int)           # state, thought, basket or place in the queue
signal till_changed(till_id: int)
signal sold(product_id: StringName, units: int, cents: int)
enum State { TO_SHOP, BROWSING, PICKING, TO_QUEUE, QUEUING, AT_TILL, LEAVING }
enum Thought { NONE, NOT_STOCKED, SOLD_OUT, TOO_EXPENSIVE, WAITED_TOO_LONG, CANT_REACH, HAPPY }

class Customer:  id, state, wants: Array[StringName], basket: Dictionary[StringName, int],
                 budget, pays_cash: bool, thought, thought_product, joined_queue_tick
class Till:      object_id, queue: PackedInt32Array, customer_id (-1), items: Array[StringName] still to
                 scan, scanned: Array[StringName], total, cash_given (0 for card), change_due

func customer(id) -> Customer
func till(object_id) -> Till
func scan(till_id, index: int) -> ShopCheck          # rings up one item from `items`
func give_change(till_id, cents: int) -> ShopCheck   # cash only, once everything is scanned
func keep_waiting(till_id: int) -> void              # the one being served starts their patience over; call
                                                     # for each change key. Nothing with no one there
func reputation() -> float                           # 0 to 5
func is_open() -> bool                               # 8:00 to 20:00
func today() -> DayTally                             # customers, buyers, sales, lost sales by product and reason
```

- **Arrivals:** by hour with rushes around noon and 17:00, scaled by reputation: 40 a day at 2 stars.
  Customers appear at the edge of the sidewalk and leave the same way.
- **Wants:** 1 to 3 products, mostly ones you are known for; about 1 in 6 also wants something you
  don't stock. "Known for" is what your displays have held in the last days.
- **Shopping:** they go to the nearest display with each wanted product, take 1 to 3 units, and may add
  an impulse buy from a display they pass within 1.5 m. Taking units removes them from the shelf at
  once, into the basket. Someone who leaves without paying puts the goods back into a box by the till.
  **[assumed until walking out is decided]**
- **Too expensive** compares your price with the suggested one: the more above it, the more people
  skip it.
- **Queue:** one line per till, from its front into free space, never through walls. It stays indoors
  while there is room, then keeps off doorways, then off the server's side of tills, then off displays.
  With several tills people pick the shortest line. Up to 60 game minutes from joining; being called
  does not restart it, each scanned item and each change key does.
- **Paying:** card customers are done when the last item is scanned. Cash is about 1 in 6: they hand
  over a likely amount in bills, and leave when the exact change is given. Too little or too much is
  refused for now.
- **Vending and coffee machines** sell by themselves, without the till.
- **Reputation** moves a little with every visit, by what went well or badly.
- Selling the till, a display or a wall while people use it never loses goods or strands anyone.
- `Stock.totals()` counts baskets and sold units, so goods are still conserved.
