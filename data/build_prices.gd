class_name BuildPrices
extends RefCounted
## Prices of structure, in cents.

const FLOOR := 500
const WALL := 1000
const DOOR := 6000
const WINDOW := 4000
## Share of the price returned once something is older than FULL_REFUND_MINUTES.
const LATE_REFUND := 0.5
const FULL_REFUND_MINUTES := 1440.0
