class_name CustomerTuning
extends RefCounted
## Starting values of people and customers that can be tuned. All of them are [assumed].
## "Seconds" are real seconds at 1x; "minutes" are game minutes (25 real seconds make 60 of them).

# Walking

## Meters per real second at 1x.
const WALK_SPEED := 1.4
## Each person is up to this much faster or slower.
const WALK_SPEED_SPREAD := 0.25
## Most people who get a path in one tick, and how many of those may be ones whose floor changed.
const REPATHS_PER_TICK := 100
const CHANGED_PER_TICK := 40
## Most sets of goals whose routes are worked out afresh in one tick, after the floor changed.
const ROUTES_PER_TICK := 2
## How long someone walled in waits before stepping out through the wall.
const TRAPPED_MINUTES := 30.0
## Most walled-in people whose way out is worked out in one tick.
const ESCAPES_PER_TICK := 4
## How far, in corner steps, someone built over is moved to the nearest free corner.
const NUDGE_STEPS := 20

# Opening hours and arrivals

const OPEN_HOUR := 8
const CLOSE_HOUR := 20
## Customers a day for each star of reputation: 40 at 2 stars.
const CUSTOMERS_PER_STAR := 20.0
## Customers a day however bad the reputation.
const CUSTOMERS_MIN := 6.0
## The first customer of a new shop comes after this share of the usual wait.
const FIRST_ARRIVAL := 0.2
## The wait for each customer is the usual one times a number between these.
const ARRIVAL_SPREAD_MIN := 0.5
const ARRIVAL_SPREAD_MAX := 1.5
## How busy each open hour is, from OPEN_HOUR on.
const HOUR_WEIGHTS: Array[float] = [3.0, 4.0, 5.0, 7.0, 10.0, 8.0, 5.0, 5.0, 7.0, 10.0, 7.0, 4.0]
## Where they appear: cells south of the lot, and cells beyond its west and east ends.
const SPAWN_OUT := 4
const SPAWN_ALONG := 8

# What they want

## Chance of wanting 1, 2 or 3 products.
const WANT_COUNT_CHANCES: Array[float] = [0.45, 0.35, 0.2]
## Chance of also wanting something you aren't known for.
const UNKNOWN_WANT_CHANCE := 1.0 / 6.0
## A product you held within this many days counts as known.
const KNOWN_DAYS := 3
## Chance of taking 1, 2 or 3 units.
const UNIT_CHANCES: Array[float] = [0.6, 0.3, 0.1]
## Anything with a suggested price above this many cents is taken one at a time.
const SINGLE_UNIT_PRICE := 2000
## Budget: the suggested price of everything wanted, times a number between these, plus the extra.
const BUDGET_MIN_FACTOR := 1.5
const BUDGET_MAX_FACTOR := 4.0
const BUDGET_EXTRA := 500
## Chance of leaving something, per 1.0 of price above the suggested one. 1.5: at +20% 3 in 10 do.
const EXPENSIVE_SKIP := 1.5

# Shopping

const PICK_SECONDS := 1.5
const LOOK_SECONDS := 1.5
const IMPULSE_CHANCE := 0.08
## Meters.
const IMPULSE_REACH := 1.5
## Most customers who decide what to do next in one tick. The rest stand until a later one.
const DECISIONS_PER_TICK := 60
## Most queue lines worked out again in one tick.
const LINES_PER_TICK := 1
## Furniture that sells by itself.
const MACHINES: Array[StringName] = [&"vending_machine", &"coffee_machine"]

# The till

const TILL_ID := &"till"
const CASH_CHANCE := 1.0 / 6.0
## Bills and round amounts a cash customer may hand over, in cents.
const BILLS: Array[int] = [500, 1000, 2000, 5000, 10000]
## How likely each of BILLS is the one they round up to.
const BILL_WEIGHTS: Array[float] = [0.65, 0.22, 0.11, 0.015, 0.005]
## Game minutes in the queue, or at a till where nothing happens, before giving up.
const PATIENCE_MINUTES := 60.0
## Places in one line; anyone beyond stands at its end.
const QUEUE_PLACES := 24
## Those joining walk to one of this many places at the front.
const QUEUE_JOIN_PLACES := 4
## A place this many corner steps from the last one counts as near it.
const QUEUE_SHORT_STEPS := 4
## Most corners looked at for one place.
const QUEUE_SEARCH_LIMIT := 600
## Cells a line keeps clear off both ends of a till and behind it, where the server stands and gets in.
const QUEUE_SERVER_SIDE := 2
const QUEUE_SERVER_DEPTH := 8
## Places at the front of a line that other lines may not use.
const QUEUE_HELD_PLACES := 8
## Cells a line keeps clear of doorways, and meters of displays, where it can.
const QUEUE_DOOR_CLEARANCE := 2
const QUEUE_DISPLAY_CLEARANCE := 0.75

# Reputation, in stars

const REPUTATION_START := 2.0
const REPUTATION_HAPPY := 0.03
const REPUTATION_BOUGHT := 0.01
## Per missing, sold out or overpriced product.
const REPUTATION_MISSING := -0.02
const REPUTATION_UNREACHABLE := -0.04
const REPUTATION_GAVE_UP := -0.08
