class_name ShopCheck
extends RefCounted
## The answer to a till action.

var ok: bool = true
## Short and plain, "" if ok.
var reason: String = ""
## scan(): the price of the item. give_change(): the change.
var cents: int = 0


static func refused(why: String) -> ShopCheck:
	var result := ShopCheck.new()
	result.ok = false
	result.reason = why
	return result
