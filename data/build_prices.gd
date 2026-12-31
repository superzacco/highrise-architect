class_name BuildPrices
extends RefCounted
## How much of what structure and objects cost comes back. Prices are in the defs in data/.

## Share of the price returned once something is older than FULL_REFUND_MINUTES.
const LATE_REFUND := 0.5
const FULL_REFUND_MINUTES := 1440.0
