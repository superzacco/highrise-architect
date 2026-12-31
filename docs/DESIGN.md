# Design

**[user]** = the user chose this. **[assumed]** = an agent filled a gap; fine to build on, but
confirm it when the feature comes up. First written 2026-12-29 from the opening interview.

## The game in short

You start small and grow into an absurd megacorp tower. You run your own shops, offices, food and
leisure venues and factories, and rent spare space to tenants. Your tenants' people shop in your
stores, and everyone competes for the same elevators, floors and staff.

## Foundations

| Topic | Decision | |
|---|---|---|
| Main inspirations | Corporation Inc. and Retail Tycoon 2 drive the game loop | [user] |
| Other inspirations | Project Highrise, Prison Architect | [user] |
| Must feel great | Watching the machine run; growth and money; solving logistics | [user] |
| Role | Landlord who also runs their own businesses | [user] |
| Multiplayer | Never. Single player only | [user] |
| Tone | Plain and straight, with rare humor that is clever rather than in your face: mostly brand names that give a little chuckle when you read them. No quips in item descriptions or menus. Preferred styles: bland corporate (*General Snack Company*, *Consolidated Bread*) and pretentious foreign (*Fjørn* chairs, *Maison Beige* clothes) | [user] |
| Release | Decide after a prototype proves it's fun | [user] |
| Looks vs simulation | Simulation first; visuals simplify as needed | [user] |

## Building and grids

| Topic | Decision | |
|---|---|---|
| Active grid | Like Source 2 Hammer: pick a plane or grid, and every build tool works in it. New buildings can snap to the nearest building's grid | [user] |
| Diagonals | Come from building on a rotated grid, not from diagonal walls inside a square grid | [assumed] |
| Uses for extra grids | Rotated wings, separate buildings, separate plots, different floor heights | [user] |
| Joining grids at an angle | Connector pieces first; auto-filled wedge floors later | [user] |
| Walls | Thin, on cell edges, drawn by hand Prison Architect style | [user] |
| Room modules | Prefab rooms come later | [user] |
| Construction | Small things are instant; floors, shafts and buildings take time | [user] |
| Tile size | Half-meter tiles, for walls, floors and furniture alike | [user] |
| Aisles | An aisle is whatever gap you leave: 1 m is tiny, 3 m is Costco, and wide costs more as it uses up land. There is also an aisle tool: drag out a tiny, normal or wide aisle, each with its own price and floor | [user] |
| What aisle width does | Narrow: people can't pass, so it jams when busy. Wide: customers use carts and buy much more per trip. Later, wide aisles let you stock whole pallets with a pallet jack | [user] |
| Wall height | 2.75 m for normal commercial buildings. Later building types, such as a Costco-style store, get their own options | [user] |
| Wall, floor, door and window types | All wanted, in this order: double doors, sliding doors, staff-only doors, big shop windows, glass walls, then wall materials, half walls, floors | [user] |
| Late-game scale | 100 floors and 5,000+ people | [user] |

## Controls and game feel

The user is a stickler for this, so treat it as a requirement and not as polish. **[user]**

- **No busywork.** Other games make you do pointless chores, wait through things, click on tiny
  targets, or click the same thing forever. Every feature has to pass this test: how many clicks
  does it take, how often, and what happens when there are 100 of them?
- **Cook, Serve, Delicious** is the reference for hands-on work: quick keyboard combos that feel
  good to get right.
- **Two views.** Walking is first person and in person: you stock, serve and sell with your hands, and
  order and manage on the computer in the back room. The overhead view can only build for now. The
  godlike, know-everything business manager is a later unlock.
- **Minor chores are fine if you never repeat the trip.** Good: click each empty box into a bag you
  carry, then visit the dumpster once. Bad: walking 25 boxes to the dumpster one at a time.
- **Hand work is for when you are small.** By the time there are 50 shelves, staff do it.

## Player

| Topic | Decision | |
|---|---|---|
| View | Overhead management camera and a walking character, with a toggle | [user] |
| Overhead view | Only builds at first. Ordering, prices and the rest of managing from overhead is a later unlock. This replaces "everything in either mode" | [user] |
| Walking | First person, working from the very first version | [user] |
| Movement | Source engine style, based on the user's Akuara Nil project | [user] |
| Interaction | Based on the Akuara Nil interaction raycast | [user] |
| Computers | In-world screens based on the Akuara Nil ones, from step 2 on. The back room computer is where you order stock and manage the shop | [user] |
| Purpose of walking | Hands-on work early (stock, serve, clean), boss actions later | [user] |

## Business

| Topic | Decision | |
|---|---|---|
| Start | Choose a background: shop, office or landlord | [user] |
| Businesses you can own | Retail, offices, food and leisure, factories and warehouses | [user] |
| Offices | Earn direct income per worker, like Corporation Inc. | [user] |
| Tenants | Pay rent and bring foot traffic, but use elevators and services and complain | [user] |
| Customers | Arrive with a shopping list and also buy on impulse along their route, so layout matters | [user] |
| Stock | Physical inside the building: it arrives at the dock, and staff carry it to storage and shelves | [user] |
| Elevators | Moderate depth: capacity and waiting matter, and you add shafts and cars. No scheduling | [user] |
| Staff | Named people with skills at first; departments and managers at scale. Anyone can still be clicked | [user] |
| Progression | Research tree | [user] |
| Failure | Bankruptcy ends the game | [user] |
| Time | Day cycle with opening hours, rush hours, and night restocking and cleaning. Pause and speed controls | [user] |
| City | A backdrop first; a city map when multiple plots arrive | [user] |

## Milestone 1: the first shop

| Topic | Decision | |
|---|---|---|
| Starting plot | Tiny (about 12 x 12 m), with a small run-down shop on it: walls, door, till, one shelf. Buy neighboring land to grow | [user] |
| What it sells | Anything, chosen per shelf. There is no shop type | [user] |
| Shelves and goods | Furniture limits goods: shelves for boxed, fridges for cold, racks for clothes, and so on | [user] |
| Prices | One store-wide markup, plus overrides per product | [user] |
| Demand | Mostly drawn by what you're known for selling. Some ask for things you don't stock, hinting at what to add | [user] |
| Unhappy customers | Lost sale, lower reputation, thought bubbles, and snarky reviews that say what's wrong | [user] |
| Ordering | By hand first; automatic reordering is an early upgrade | [user] |
| Staff | Each has a main role and helps elsewhere when idle | [user] |
| First worker | You. You do the work by hand until you can hire | [user] |
| Clock | Always plays the full 24 hours; about 10 minutes at 1x | [user] |
| Speeds | Pause, 1x, 2x, 4x, 8x | [user] |
| Daily report | Can pause the game, and that pause can be turned off | [user] |
| Opening hours | Fixed 8:00 to 20:00 at first | [user] |
| Money trouble | Loans first; bankrupt when nobody will lend more | [user] |
| Building | Drag rectangles for rooms, drag lines for walls. Doors and windows snap into walls | [user] |
| Refunds | Full within 24 game hours of placing, half after that | [user] |
| Camera | Free orbit: WASD pan, mouse rotate and tilt, zoom to cursor | [user] |
| Seeing inside | Automatic wall cutaway, plus a key to override it | [user] |
| Display furniture | Dry goods shelf, drinks fridge, freezer, produce bins, bakery case, clothes rack, shoe wall, electronics table, book and magazine stand, toy shelf, tool wall, furniture display, flower stand, locked glass case, vending machine, coffee machine, bargain bin, checkout impulse rack | [user] |
| Problems, first | Mess and cleaning; shoplifting | [user] |
| Problems, after those | Staff mood and quitting; breaks and tiredness; things breaking down; supplier price swings | [user] |
| Problems, not now | Food going off, late deliveries, refunds, inspectors, power cuts, weather | [user] |
| Pull forward | Money only: everything is available if you can pay, until the research tree arrives | [user] |
| Loans | Several lenders with different rates, limits and deadlines | [user] |
| Map and land | Randomly generated, with a few choices. Your run-down one-story shop sits on a street corner, and the area gets very dense in every direction. You buy out neighbors: mostly abandoned places, sometimes empty lots | [user] |
| Information | Click a person, follow a person, foot traffic heatmap, review feed, emails, profit per product table | [user] |
| Daily report | Income and costs, best and worst sellers, customers served, reputation change, requests you don't stock, comparison with yesterday | [user] |
| Neighborhood in milestone 1 | Plain gray boxes with no detail. The focus is on your land. The generated map comes later | [user] |
| Buying land | You just get the land and whatever is on it. No popup or choice: keep it, change it, or bulldoze it seconds later | [user] |
| Overhead body | Your body stands still while you are overhead. Working by itself and taking click orders comes later as research, reusing the staff NPC | [user] |
| Till by hand | Click each item, no cooldown. Card needs no input; a few customers pay cash and need change. Change is given with a number key per bill and coin | [user] |
| First person speed | The world runs at up to 8x, but you never move or work faster than 2x | [user] |
| Stopping thieves | Tackle, throw something, or chase them outside | [user] |
| Bunny hopping | Works, with a speed cap | [user] |
| Movement feel | Felt good in the first playtest. Gravity raised to 1.2x with the lower jump that comes with it, and mouse look made twice as fast | [user] |
| Options | In the Esc menu, starting with mouse sensitivity | [user] |
| Build menu | Tabs along the bottom. Menus pop out on hover, up to 2 or 3 rows tall, one at a time. Walls, floors, doors and windows share one. See [specs/build-menu.md](specs/build-menu.md) | [user] |
| Sort and filter | In every build menu and similar list: by price, size and so on | [user] |
| Build menu, later | Search, and a hold-B wheel | [user] |
| Carrying | Two boxes at once at the start, one in each hand: left click uses the left one, right click the right one. Upgrades let you hold more | [user] |
| Filling shelves | By hand in first person: click and hold, about 5 seconds for an empty shelf | [user] |
| Shelf products | The first box you put on a shelf decides what it holds, and you can change it later | [user] |
| Deliveries | Take one game hour. They land at a delivery spot you place yourself; the starting shop has one where trucks unload behind the back room | [user] |
| Computer | A small desktop with apps: Orders, Prices, Emails | [user] |
| Till upgrades | Clicking each item first. Then a key shown on each item, as in Cook, Serve, Delicious. Then sweeping across items with the mouse held | [user] |
| Nobody at the till | People queue, get annoyed and leave after a while, and some walk out without paying | [user] |
| Walled-in people | They wait for you to open the way. If that takes too long, they step out through the wall | [user] |
| Shoplifting | Thieves use spots nobody can see, and you can catch them yourself. Ignoring it is allowed. Later: repeat offenders, guards, cameras and alarms; locked cases last | [user] |
| Mess | Foot traffic dirt plus spills and litter. Empty boxes go in a carried bag, then to the dumpster in one trip | [user] |

## Look

| Topic | Decision | |
|---|---|---|
| Style | Leaning textured retro (PS1/N64); not final | [user] |
| People | Very simple shapes with many combinations, in the spirit of Prison Architect's characters | [user] |
| People in step 2 | Simple people with a walking motion and varied colors. Hair, hats and outfits later | [user] |
| How people are made | 3D shapes with swappable skin, hair, hat, outfit and prop, drawn instanced | [assumed] |
| Models | Agents make placeholders; the user makes the real ones later | [user] |

## Person detail

People on floors you are viewing really walk and act. Everyone else is simulated as timed trips
that must give the same economic results. **[user]**
