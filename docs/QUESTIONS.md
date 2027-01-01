# Open questions

Raise these when their feature comes up, and add new ones as they appear. Once answered, move the
decision to DESIGN.md and delete the question here.

## Conflicts between answers so far

- Research tree is the progression, but offices only earn direct income. So what produces research:
  money, a lab department, time, or milestones?
- "Watching the machine run" is a top priority and there are 5,000+ people, but elevators are only
  moderately deep. What is the main late-game logistics puzzle, if not vertical traffic?
- Shops have opening hours. Do offices, tenants, factories and night deliveries follow them too?

## Milestone 1: shop

Decided: see [specs/first-shop.md](specs/first-shop.md). Ask about staff mood, breakdowns and supplier
prices before step 5.

Asked in chat and not answered yet. The agent's pick is in brackets; none of it is decided or built:

- Aisle tool lays: floor only, floor that keeps furniture off [pick], or floor plus shelves on both sides?
- Delivery: a truck pulls up and boxes appear [pick], boxes just appear (now), or you unload the truck?
- Putting a box down: neatly (now), thrown, or tap to place and hold to throw [pick]?
- Till: stand behind it [pick, being built], anywhere within reach, or a locked till view?
- Wrong change: impossible (now), or too much costs you and too little annoys them [pick]?
- Two people meeting in a narrow aisle: wait, squeeze past slowly [pick], or give up when it is packed?
- Carts: from a cart stand you buy [pick], brought along if aisles are wide, or also baskets?
- People leaving without paying: caught like thieves [pick], not at all, or by blocking the door?
- Closing time: nobody new and those inside finish [pick, as it works now], a last rush, or a sign you flip?
- Thought bubbles: only when something is wrong [pick], always a small icon, or only on a look or click?

From building the customers, numbers in `data/customer_tuning.gd`:

- A new game starts at 7:00 and the shop opens at 8:00, so the first sale takes about 50 seconds.
  Start closer to opening, or is that time for stocking?
- People queue for 60 game minutes, which is 25 real seconds at 1x. Too short while you are at the
  computer or carrying boxes?
- Should scanning and giving change work while the game is paused? They do now.
- Counting out too much change shows in red until you take some back. Or should the key be refused?
- Change keys are $20, $10, $5, $1, 25c, 10c and 5c. Add $50 and 50c for fewer presses?
- Customers leave with empty hands after paying. Should they carry a bag out?
- Customers walk through you. Should they go round you, or bump into you?
- Only stars bring customers (about 20 a day per star, at most 100). Should more products, a bigger shop
  or ads bring more too? In a test week, $720 of extra furniture earned only about $10 more a day.
- One walkout costs 0.08 stars and a happy visit earns 0.03. In a test, three minutes away from a busy
  till took the shop from about 3 stars to 0.7. Too harsh?
- The price is fixed when an item is picked up, not at the till. Right?
- Each change key keeps the customer waiting patiently, as a scan does. Otherwise they leave after about
  3 seconds at 8x. Right?
- Left click scans even with a box in that hand; right click scans only with that hand empty. Right?

## Undecided from the second round

- Managing from overhead unlocks with your first manager, or through the research tree. The user leans
  to the first but isn't sure. Ask again when hiring exists.

## After playing step 1

These were chosen by agents. Confirm them with the user once they have played it.

- Undo for building: there is none. Refunds soften mistakes, but a wrong bulldoze still costs half.
- Overhead, a plain click picks up furniture even outside build mode.
- Delete sells at once, without asking. The till and computer desk can be sold too.
- Right-click backs out one step. Esc does the same, then leaves build mode, then opens the menu.
- Furniture can be climbed and stood on.
- At 2x, you run twice as fast but jump just as high, so jumps go twice as far.
- The crosshair reaches things behind furniture, but not behind windows.
- Room and floor drags that leave your land are refused whole; bulldoze drags are trimmed to it.
- A dragged furniture row stops at 30, and skips what doesn't fit or can't be afforded.
- Are the keys right: Tab, B, 1-5, R, C, V, Del, P, comma, period?
- Are the overhead camera speeds right?

## Building and grids

- Should the active grid only be flat (any height and rotation), or can it also be a wall or slope,
  as in Hammer? What would you build on it?
- Can a grid sit at any angle, or only steps such as 15 or 45 degrees?
- Do you also want 45 degree walls inside a normal square grid?
- Can floors have different heights in the same building?
- Are roofs, facades and exterior looks something you design?
- Does structure matter: supports, weight, maximum overhang?
- Do power, water, heating and internet need to be routed, or just bought?

## Assumed defaults to confirm

- People as simple 3D shapes with swappable parts, rather than flat sprites.

## Offices, staff and tenants

- Which Corporation Inc. features matter most: supervisors, janitors, IT, happiness, upgrades?
- What do managers automate once you have too many people to run by hand?
- What do staff need: breaks, food, toilets, a commute, sleep?
- Which tenants exist: offices, shops, apartments, hotels?
- Do tenants compete with your own shops?
- Do residents live in the building around the clock?

## Walking and boss actions

- Does time keep running, or slow down, while you walk?
- What are the boss actions: motivate, fire, negotiate, handle emergencies?
- Can you build while walking?

## Bigger picture

- Is there an ending or a goal, or do you play forever?
- Random events: fires, power cuts, inspections, celebrities, strikes?
- Rival companies, ever?
- What makes this game different from its inspirations in one sentence?
- What music and sound mood fits?
