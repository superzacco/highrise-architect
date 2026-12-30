class_name BuildCheck
extends RefCounted
## The answer to a build action or its check_ twin.

var ok: bool = true
## Short and plain, empty when ok.
var reason: String = ""
## In cents; negative when money comes back.
var cost: int = 0
var object_id: int = -1


static func refused(why: String, would_cost: int = 0) -> BuildCheck:
	var result := BuildCheck.new()
	result.ok = false
	result.reason = why
	result.cost = would_cost
	return result
