# Milestone 1: the first shop

**Status: agreed 2026-12-29. Step 1 playtested 2026-12-30, fixes under way. Step 2 started.** Decisions the user made are in
[DESIGN.md](../DESIGN.md). Everything marked **[assumed]** here was filled in by an agent. Every
number is a starting value kept in `data/`, to be tuned by playing.

## A minute of play

You stand in a run-down corner shop in first person. The phone-booth-sized back room has a computer
and three boxes of crisps. You grab the boxes, walk to the empty shelf and hold click: it fills up
in about five seconds. The first customer wanders in, takes a bag, and waits at the till. You ring
them up. You walk to the computer, order drinks on its screen, and notice that someone asked for batteries.
You press Tab and the camera lifts out of your head to look down on the whole shop. You drag out a
new wall, drop in a fridge, and press Tab again to land back in your body.

## Two views

- **Tab** switches between first person and overhead at any time. **[assumed]**
- Every action is one sim method, whichever view calls it.
- **Overhead** can only build. Managing from there is a later unlock. **First person** does everything:
  build, stock, serve, and order on the back room computer, an in-world screen.
- You can build in first person too, by aiming at the floor or a wall. **[assumed]**
- While you are overhead, your body stands where you left it. Later, a research item lets it work by
  itself and take click orders. **The owner is an ordinary worker record** whose controller is
  "player", so that upgrade only swaps the controller for the staff one.

## Movement, interaction and screens

Ported from `../Akuara-Nil`: `entities/player/player.gd`, `entities/player/interaction.gd`,
`entities/entity.gd`, `entities/ships/screen.gd` and `util/U.gd`.

| Part | Keep | Change |
|---|---|---|
| Movement | Source-style acceleration, air control, sprint, crouch, crouch jump, and how fast it feels: 4.35 m/s walking and 7.7 sprinting, as measured | Remove multiplayer. Make friction independent of tick rate. Normalize the wish direction, as diagonals were 26% slower. Measure speed after friction, not before. The body is 1 m wide and won't fit through a 1 m door: make it 0.6 m |
| Bunny hopping | The idea | Skip friction on the ground while a jump is held or was just pressed, so timed hops keep their speed. Speed has a cap: 12 m/s **[assumed]** |
| Interaction | Crosshair ray that collects several targets, scroll wheel to pick one, corner brackets around the target, reach per object | Remove multiplayer. Add **hold** actions beside click and press. Target a sim id instead of an `Entity` node |
| Screens | Menus drawn in a `SubViewport` on a real screen, mouse passed through, camera focuses in | Remove ship parts. Show this game's shared menus |

Objects have no node of their own, but the ray needs something to hit. The view keeps a small pool
of invisible colliders for what is near the player, each carrying the sim id it stands for.

## Building

- Rectangle tool: drag a room and get walls plus floor. Line tool: drag walls. Doors and windows
  snap into walls. Blueprint preview, live price, and the reason shown when something won't fit.
- Furniture rotates in 90 degree steps on half-meter cells. Placing keeps the tool active, so ten shelves
  take ten clicks. You can copy existing furniture together with its product. **[assumed]**
- Everything in this milestone builds instantly, as it is all small.
- Refund: full within 24 game hours, half after that.
- Refused: overlaps, and building outside your land. Blocking the only way to the till is allowed,
  but shows a warning, from step 2 on. **[assumed]**
- You can't build on top of yourself. **[assumed]**
- Selling furniture with stock in it puts the stock in boxes on the floor. **[assumed]**

## Time

- 24 hours take 10 minutes at 1x. One game hour is 25 real seconds. The clock never skips.
- Pause, 1x, 2x, 4x and 8x. Open from 8:00 to 20:00; staff restock and clean outside those hours.
- In first person, the world runs at the chosen speed, but your own walking and hand work never go
  faster than 2x, so 8x stays controllable.
- The report arrives at 20:30 and pauses the game unless you turn that off. **[assumed time]**

## Goods and stock

- 18 kinds of display furniture, each with 2 to 4 products, for about 50 products. Names in the two brand styles
  from DESIGN.md, used sparingly.
  Vending and coffee machines sell without the till. **[assumed]**
- The locked glass case simply displays expensive goods here; no unlocking chore. **[assumed]**
- Order at the back room computer. A delivery lands one game hour later at the delivery spot, which
  you can place yourself.
- One box fills one empty shelf. You can carry **two boxes at once** at the start, and more with upgrades.
  Left click uses the box in your left hand, right click the one in your right.
- Hold click on a shelf to fill it: 5 seconds from empty, less when partly full. The first box
  placed on an empty, unassigned shelf also sets its product, which you can change later.
- An empty box drops as trash. Click it into your bag, which holds 30, and empty the bag at the
  dumpster with one click. **[assumed size]**
- A unit of stock is always in exactly one place: delivery, floor, hands, shelf, basket or sold.
- "Order everything that is low" is one button. Automatic reordering is a purchase of $500.
  **[assumed]**

## Customers

1. A customer arrives with a list of 1 to 3 products and a budget. Most want things you are known
   for selling; about 1 in 6 also wants something you don't stock.
2. They walk to each item. At every display they pass there is a chance of an impulse buy.
3. They skip items that are missing or too expensive, and say so in a thought bubble.
4. They queue, pay and leave. After 60 game minutes in the queue they give up
   **[assumed]**, and some of them walk out without paying.
5. Some leave a review that names the actual problem, or praises you.

Reputation runs from 0 to 5 stars and decides how many people come. Start at 2 stars and about 40
customers a day, with rushes around noon and 17:00. **[assumed]**

## Till

By hand, you click each item to scan it, with no cooldown. Most customers pay by card, which needs
nothing from you. A few pay cash, and you give change with a number key per bill and coin. A cashier handles everything, so with
one hire you can split the work either way: one at the till, one on stock. A cashier takes about 4 real
seconds per customer at 1x. **[assumed]**

## Staff

- Hire from a list of three applicants a day, each with a name, a wage and a speed. **[assumed]**
- Roles: cashier, stocker, cleaner. Idle people help elsewhere, and go back when their job calls.
- Wages are paid at the end of each day: about $60. **[assumed]**

## Money

| Starting value **[assumed]** | |
|---|---|
| Cash | $2,000 |
| Dry goods shelf / drinks fridge | $150 / $400 |
| Daily upkeep | $20 |
| Average basket | $8, at a 40% margin |
| Neighboring lot | from $3,000 |

- One markup slider for the store, and overrides per product. A suggested price is always visible.
- Three lenders with different limits, rates and deadlines, each writing their own emails.
- If you can't cover a bill, you must borrow. When no lender has any room left, you are bankrupt.

## Trouble

- **Dirt** builds up where people walk. **Spills and litter** appear as single messes. Hold and
  sweep across them to clean. A dirty shop costs reputation.
- **Shoplifters** are about 1 in 25 customers. They pick a display out of sight of you and your
  staff, then head for the door. Being seen makes them give up. You can stop one in person by **tackling** them, **throwing** something at them, or
  **chasing** them down the street to get the goods back. Hitting an innocent person costs reputation. **[assumed]**
- Doing nothing about it is a valid choice. The loss is a line in the report.
- **Later in this milestone:** staff mood and quitting, breaks and tiredness, breakdowns, and
  supplier price swings. Each gets its own short round of questions first.

## Land

- Your corner lot is 12 x 12 m. Buyable lots next to it are empty or hold a plain one-story shell.
- Buying is one action. The shell's walls become yours, and are edited or bulldozed like any others.
- A **bulldoze** tool drags over an area and removes everything in it. **[assumed]**
- The rest of the neighborhood is gray boxes of growing height, with no function.

## Information

Click or follow any person, foot traffic heatmap, review feed, emails, profit per product table,
and the daily report as listed in DESIGN.md.

## Not in this milestone

More than one floor, rotated grids, the map generator, offices, tenants, research, guards, cameras,
alarms, repeat offenders, and final art or sound. Saving is not included either. **[assumed]**

## Sim interface

The sim is headless; both views use only this. Exact signatures are fixed at the start of each step.

| Part | Does |
|---|---|
| `World` | Owns the rest, runs ticks (10 per game-speed second), holds the seeded random generator |
| `BuildGrid` | Cells, edges, objects. `can_place_*`, `place_*`, `remove`, `bulldoze`, `buy_lot`; emits what changed |
| `Paths` | Room-level and cell-level routes, updated after building |
| `Stock` | Boxes, shelves, orders, carrying, trash |
| `People` | Arrays for owner, staff and customers. The view reports where the owner walks |
| `Jobs` | Finds work for staff, by role and then by need |
| `Shop` | Customer lists, impulse buys, queue, till, theft, reputation, reviews |
| `Money` | Every payment with its reason, prices, wages, loans, bankruptcy |
| `Clock` | Time, speed, opening hours, day end |

## Build order

The user plays after each step and gets asked how it felt before the next one starts.

1. **Walk and build.** Movement, interaction, both cameras and the switch, building tools,
   furniture, gray neighborhood.
2. **Open for business.** Stock, ordering on the computer, filling shelves, customers, till, clock, money. Benchmark with
   5,000 people.
3. **Not just you.** Staff, loans, report, reviews, emails.
4. **Trouble.** Mess, trash bag, shoplifting, buying land, heatmap.
5. **More trouble.** Staff mood and breaks, breakdowns, supplier prices.

## Done when

- [ ] A new game reaches its first sale within a minute
- [ ] Everything can be done in first person, and building works in both views
- [ ] Money and goods always add up in tests, and the same seed replays the same day
- [ ] Building while people are walking never leaves anyone stuck for good
- [ ] 60 fps on the user's laptop with a full shop, and the 5,000 person benchmark is recorded
- [ ] The user has played several days and said whether it is fun

## Later, not in this milestone

Managing the shop from overhead, as an unlock.

The owner working by itself and taking orders from overhead, as a research item.
