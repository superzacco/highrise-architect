class_name StockTuning
extends RefCounted
## Starting values of goods, deliveries and prices that can be tuned.

## Game minutes between ordering and delivery.
const DELIVERY_MINUTES := 60.0
## Hand seconds that filling an empty display takes.
const FILL_SECONDS := 5.0
## Most boxes on top of each other. Only a delivery or a push with nowhere else to go goes higher.
const STACK_HEIGHT := 4
## A product is low when a shelf holds less than this share of what it can.
const LOW_SHARE := 1.0 / 3.0
## Boxes stand on a lattice of this spacing in meters, which is also the room one box takes.
const BOX_SPOT := 0.5
## How far in meters a dropped box may slide from the aimed point to find room.
const DROP_REACH := 1.0
## How far in meters a box is carried when something is built over it, without crossing a wall.
const PUSH_REACH := 8.0
## How far south of the lot, in meters, deliveries may spread over the sidewalk.
const SIDEWALK_DEPTH := 4.0
const STARTING_PRODUCT := &"crisps"
const STARTING_BOXES := 3
## A box of returned goods this close in meters is topped up instead of adding another.
const RETURN_REACH := 3.0
## Most boxes one order can hold.
const ORDER_MAX_BOXES := 200

## 1.0 is the suggested price.
const MARKUP_DEFAULT := 1.0
const MARKUP_MIN := 0.5
const MARKUP_MAX := 2.0
## Prices are multiples of this many cents, and at least this much.
const PRICE_STEP := 5
