extends "res://tests/sim_case.gd"


func test_markup_overrides_and_rounding() -> void:
	var world: World = empty_world()
	var prices: Prices = world.prices
	var base: int = world.products[&"crisps"].price
	var other: int = world.products[&"cola"].price
	var emitted: Array[int] = [0]
	prices.changed.connect(func() -> void: emitted[0] += 1)
	eq(prices.price_of(&"crisps"), base, "suggested")
	prices.set_markup(9.0)
	eq(prices.markup, 2.0, "capped high")
	eq(prices.price_of(&"crisps"), base * 2, "doubled")
	prices.set_markup(0.0)
	eq(prices.markup, 0.5, "capped low")
	prices.set_markup(1.01)
	eq(prices.price_of(&"crisps") % 5, 0, "multiple of 5")
	is_true(absi(prices.price_of(&"crisps") - roundi(base * 1.01)) <= 2, "nearest")
	is_true(not prices.has_override(&"crisps"), "no price of its own yet")
	prices.set_override(&"crisps", 333)
	is_true(prices.has_override(&"crisps"), "its own price")
	eq(prices.price_of(&"crisps"), 335, "override rounded")
	prices.set_markup(2.0)
	eq(prices.price_of(&"crisps"), 335, "markup leaves overrides alone")
	eq(prices.price_of(&"cola"), other * 2, "other products follow it")
	prices.set_override(&"crisps", 0)
	eq(prices.price_of(&"crisps"), 5, "at least 5")
	var before: int = emitted[0]
	prices.clear_override(&"crisps")
	eq(prices.price_of(&"crisps"), base * 2, "back to markup")
	is_true(not prices.has_override(&"crisps"), "cleared")
	prices.clear_override(&"crisps")
	prices.set_markup(2.0)
	prices.set_override(&"moon_rock", 100)
	eq(emitted[0], before + 1, "only real changes are reported")
	eq(prices.price_of(&"moon_rock"), 0, "unknown product")
