class_name SimTuning
extends RefCounted
## Starting values of the simulation that can be tuned. Building prices are in build_prices.gd.

## Cash at the start of a new shop, in cents.
const START_MONEY := 200000
## Real seconds that 24 game hours take at 1x.
const DAY_SECONDS := 600.0
## Game time on day 1 when the game starts, in minutes after midnight (7:00).
const START_MINUTES := 420.0
## Most ticks one advance() call may run; time beyond this is dropped.
const MAX_TICKS_PER_ADVANCE := 16
## Fastest the player's own movement and hand work go.
const MAX_HANDS_SPEED := 2.0
## Radius of the owner's body in meters. Nothing solid can be built into it.
const OWNER_RADIUS := 0.3
## Thickness of walls in meters.
const WALL_THICKNESS := 0.1
## How far the body may already overlap something before building there is refused. Physics lets it
## rest about 0.02 m inside whatever it leans on.
const BODY_SLACK := 0.04
