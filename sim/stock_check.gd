class_name StockCheck
extends RefCounted
## The answer to a stock action or its check_ twin.

var ok: bool = true
## Short and plain, empty when ok.
var reason: String = ""
## In cents.
var cost: int = 0
## Units of goods the action moves or orders.
var units: int = 0
## Dropping only: where the box lands, in grid space, and how many boxes are under it.
var spot := Vector2.ZERO
var stack: int = 0


static func refused(why: String) -> StockCheck:
	var result := StockCheck.new()
	result.ok = false
	result.reason = why
	return result
