class_name Money
extends RefCounted
## The player's cash, in cents.

signal changed(balance: int)

var balance: int = 0


func can_pay(amount: int) -> bool:
	return amount >= 0 and amount <= balance


## Takes the whole amount or nothing. Negative amounts are refused.
func pay(amount: int, _reason: StringName) -> bool:
	if not can_pay(amount):
		return false
	if amount > 0:
		balance -= amount
		changed.emit(balance)
	return true


## Negative amounts are ignored.
func earn(amount: int, _reason: StringName) -> void:
	if amount <= 0:
		return
	balance += amount
	changed.emit(balance)
