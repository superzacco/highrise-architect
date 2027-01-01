extends "res://tests/shop_case.gd"


## The starting shop with a fridge and a vending machine, all filled. Returns their ids.
func _set_up(world: World) -> Dictionary[StringName, int]:
	var ids: Dictionary[StringName, int] = {}
	ids[&"dry_shelf"] = first_of(world, &"dry_shelf").id
	ids[&"till"] = first_of(world, &"till").id
	ids[&"drinks_fridge"] = world.build.place_object(0, 0, &"drinks_fridge", Vector2i(40, 38), 0).object_id
	ids[&"vending_machine"] = world.build.place_object(0, 0, &"vending_machine", Vector2i(38, 46), 3).object_id
	stock_display(world, ids[&"dry_shelf"], &"crisps")
	stock_display(world, ids[&"drinks_fridge"], &"cola")
	stock_display(world, ids[&"vending_machine"], &"soda_can")
	return ids


## A whole day with someone at the till who also refills what runs low.
func _play_day(seed_value: int) -> Dictionary:
	var world: World = real_shop(seed_value)
	var cash_before: int = world.money.balance
	var ids: Dictionary[StringName, int] = _set_up(world)
	var goods: Dictionary[StringName, StringName] = {&"dry_shelf": &"crisps", &"drinks_fridge": &"cola",
			&"vending_machine": &"soda_can"}
	var cash_customers: int = 0
	var seen_cash: Dictionary[int, bool] = {}
	while world.clock.hour() < CustomerTuning.CLOSE_HOUR:
		world.tick()
		if world.clock.ticks % CLICK == 0:
			serve(world, ids[&"till"])
			var at: Shop.Till = world.shop.till(ids[&"till"])
			if at.cash_given > 0 and not seen_cash.has(at.customer_id):
				seen_cash[at.customer_id] = true
				cash_customers += 1
		if world.clock.ticks % 100 == 0:
			for def_id: StringName in goods:
				var shelf: Stock.Shelf = world.stock.shelf(ids[def_id])
				if shelf.units >= 8:
					continue
				if find_box(world, goods[def_id]) >= 0:
					stock_display(world, ids[def_id], goods[def_id])
				elif not world.stock.orders().any(func(o: Stock.Order) -> bool: return o.product_id == goods[def_id]):
					spent_on_stock += world.stock.order(goods[def_id], 1).cost
	run_until_empty(world, 1500, ids[&"till"])
	var tally: Shop.DayTally = world.shop.today()
	return {"world": world, "cash_before": cash_before, "customers": tally.customers, "buyers": tally.buyers,
			"sales": tally.sales, "left": tally.left, "cash_customers": cash_customers,
			"visit_seconds": tally.visit_ticks / _seconds_for(tally.left), "reputation": world.shop.reputation()}


func _seconds_for(count: int) -> float:
	return maxf(count, 1.0) * Clock.TICKS_PER_SECOND


func test_a_whole_day_adds_up() -> void:
	var day: Dictionary = _play_day(1)
	var world: World = day["world"]
	is_true(day["customers"] >= 30 and day["customers"] <= 55, "about 40 a day: %d" % day["customers"])
	eq(world.people.count(), 0, "everyone out")
	eq(day["left"], day["customers"], "all accounted for")
	is_true(day["buyers"] >= 15, "most days sell: %d" % day["buyers"])
	is_true(day["cash_customers"] > 0, "someone paid cash")
	eq(day["sales"], rung_up, "the day's sales are what was sold")
	var furniture: int = 40000 + 60000
	eq(world.money.balance, day["cash_before"] - furniture - spent_on_stock + rung_up, "money")
	for product_id: StringName in units_sold:
		is_true(world.products[product_id].price > 0, "sold something real")
	for product_id: StringName in [&"crisps", &"cola", &"soda_can"]:
		eq(stocked(world, product_id) + units_sold.get(product_id, 0), world.stock.totals(product_id), "goods")


func test_same_seed_gives_the_same_day() -> void:
	var first: String = _short_day(7)
	eq(_short_day(7), first, "replay")
	is_true(_short_day(8) != first, "another seed differs")


func _short_day(seed_value: int) -> String:
	rung_up = 0
	var world: World = real_shop(seed_value)
	var ids: Dictionary[StringName, int] = _set_up(world)
	to_morning(world, 11.5)
	run_served(world, ids[&"till"], 1200)
	var parts := PackedStringArray([str(world.money.balance), str(world.shop.reputation()),
			str(world.shop.today().customers), str(world.shop.today().lost)])
	for row: int in world.people.rows():
		parts.append("%d %s %d" % [world.people.ids[row], world.people.spots[row], world.people.looks[row]])
	return "|".join(parts)


func test_a_paused_game_changes_nothing() -> void:
	var world: World = real_shop()
	_set_up(world)
	to_morning(world)
	var customer: Shop.Customer = send(world, [&"crisps"])
	pass_ticks(world, 30)
	world.clock.toggle_pause()
	var spot: Vector2 = world.people.spots[world.people.row_of(customer.id)]
	var ticks: int = world.clock.ticks
	var balance: int = world.money.balance
	for i: int in 200:
		world.advance(0.1)
	eq(world.clock.ticks, ticks, "no time")
	eq(world.people.spots[world.people.row_of(customer.id)], spot, "no walking")
	eq(world.money.balance, balance, "no money")


func test_a_happy_visit_and_the_first_sale_is_quick() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world)
	var balance: int = world.money.balance
	var price: int = world.prices.price_of(&"crisps")
	var customer: Shop.Customer = send(world, [&"crisps"])
	var id: int = customer.id
	is_true(run_until(world, 400, func() -> bool: return world.shop.till(till_id).customer_id == id), "reaches the till")
	eq(customer.state, Shop.State.AT_TILL, "state")
	var units: int = world.shop.till(till_id).items.size()
	eq(customer.basket[&"crisps"], units, "basket")
	# A later price change doesn't touch what was already taken.
	world.prices.set_markup(2.0)
	serve_out(world, till_id, id)
	eq(world.money.balance, balance + units * price, "paid what it cost when taken")
	eq(rung_up, units * price, "sold signal")
	eq(customer.thought, Shop.Thought.HAPPY, "happy")
	is_true(run_until_empty(world, 600), "leaves")
	is_true(world.shop.reputation() > CustomerTuning.REPUTATION_START, "better thought of")


func test_thoughts_for_missing_and_sold_out() -> void:
	var world: World = real_shop()
	to_morning(world)
	var shelf: int = first_of(world, &"dry_shelf").id
	var empty_shop: Shop.Customer = send(world, [&"batteries"])
	is_true(run_until(world, 600, func() -> bool: return empty_shop.thought != Shop.Thought.NONE), "tells")
	eq(empty_shop.thought, Shop.Thought.NOT_STOCKED, "not stocked")
	eq(empty_shop.thought_product, &"batteries", "what")
	eq(world.shop.today().lost[&"batteries"][Shop.Thought.NOT_STOCKED], 1, "tallied")
	world.stock.set_product(shelf, &"crisps")
	var late: Shop.Customer = send(world, [&"crisps"])
	is_true(run_until(world, 600, func() -> bool: return late.thought != Shop.Thought.NONE), "tells again")
	eq(late.thought, Shop.Thought.SOLD_OUT, "sold out")
	is_true(run_until_empty(world, 800), "both leave")
	is_true(world.shop.reputation() < CustomerTuning.REPUTATION_START, "worse thought of")
	eq(rung_up, 0, "nothing sold")


func test_too_expensive() -> void:
	var world: World = real_shop()
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world)
	world.prices.set_markup(2.0)
	var customer: Shop.Customer = send(world, [&"crisps"])
	is_true(run_until_empty(world, 800), "leaves")
	eq(customer.thought, Shop.Thought.TOO_EXPENSIVE, "double price")
	eq(world.stock.shelf(first_of(world, &"dry_shelf").id).units, 24, "nothing taken")
	world.prices.set_markup(1.0)
	var poor: Shop.Customer = send(world, [&"crisps"])
	poor.budget = 100
	is_true(run_until_empty(world, 800), "leaves too")
	eq(poor.thought, Shop.Thought.TOO_EXPENSIVE, "can't afford it")


func test_the_queue_moves_up_one_place_at_a_time_in_order() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world)
	var sent: Array[int] = []
	for i: int in 5:
		sent.append(send(world, [&"crisps"]).id)
		pass_ticks(world, 8)
	var all_in: Callable = func() -> bool:
		var at: Shop.Till = world.shop.till(till_id)
		return at.queue.size() == 4 and sent.all(func(id: int) -> bool: return not world.people.is_walking(id))
	is_true(run_until(world, 500, all_in), "all five in line")
	var at: Shop.Till = world.shop.till(till_id)
	var order: Array[int] = [at.customer_id]
	order.append_array(Array(at.queue))
	var places: Array[Vector2] = []
	for id: int in order:
		places.append(world.people.spots[world.people.row_of(id)])
	for i: int in 4:
		for j: int in range(i + 1, 5):
			is_true(places[i].distance_to(places[j]) >= 0.99, "places %d and %d are apart" % [i, j])
	for served: int in 4:
		eq(world.shop.till(till_id).customer_id, order[served], "served in order %d" % served)
		serve_out(world, till_id, order[served])
		eq(Array(world.shop.till(till_id).queue), order.slice(served + 1), "nobody swapped")
		is_true(run_until(world, 60, func() -> bool: return world.shop.till(till_id).customer_id >= 0), "next called")
		pass_ticks(world, 40)
		for k: int in range(served + 1, 5):
			var spot: Vector2 = world.people.spots[world.people.row_of(order[k])]
			eq(spot, places[k - served - 1], "%d moved up one place" % k)


func test_giving_up_puts_the_goods_back() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world)
	var balance: int = world.money.balance
	var total: int = world.stock.totals(&"crisps")
	var first: Shop.Customer = send(world, [&"crisps"])
	var second: Shop.Customer = send(world, [&"crisps"])
	var patience: int = ceili(CustomerTuning.PATIENCE_MINUTES / Clock.MINUTES_PER_TICK)
	is_true(run_until(world, 400, func() -> bool:
		return first.state == Shop.State.AT_TILL or second.state == Shop.State.AT_TILL), "at the till")
	pass_ticks(world, patience / 2)
	eq(world.people.count(), 2, "still waiting half way")
	is_true(run_until_empty(world, patience + 600), "both give up")
	eq(first.thought, Shop.Thought.WAITED_TOO_LONG, "first")
	eq(second.thought, Shop.Thought.WAITED_TOO_LONG, "second")
	eq(world.money.balance, balance, "nothing paid")
	eq(world.stock.totals(&"crisps"), total, "conserved")
	eq(stocked(world, &"crisps"), total, "all back in shelf and boxes")
	var by_till: Vector2 = BuildGrid.rect_of(world.get_grid(0).get_object(till_id).footprint()).get_center()
	var near: int = 0
	for box: Stock.Box in world.stock.boxes():
		if box.product_id == &"crisps" and box.spot.distance_to(by_till) < 2.5:
			near += 1
	is_true(near >= 1, "a box by the till")
	eq(world.shop.till(till_id).queue.size(), 0, "line empty")


func test_cash_needs_the_exact_change() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	# Below the suggested price, and never a round amount, so that there is always change.
	world.prices.set_override(&"crisps", 235)
	to_morning(world)
	var customer: Shop.Customer = send(world, [&"crisps"], true)
	is_true(run_until(world, 400, func() -> bool: return customer.state == Shop.State.AT_TILL), "at the till")
	var at: Shop.Till = world.shop.till(till_id)
	var balance: int = world.money.balance
	var due: int = at.items.size() * world.prices.price_of(&"crisps")
	eq(world.shop.give_change(till_id, 0).reason, Shop.SCAN_FIRST, "not yet")
	eq(world.shop.scan(till_id, 99).reason, Shop.NO_ITEM, "no such item")
	while not at.items.is_empty():
		is_true(world.shop.scan(till_id, at.items.size() - 1).ok, "scan")
	eq(at.total, due, "total")
	is_true(at.cash_given >= due and CustomerTuning.BILLS.any(func(b: int) -> bool: return at.cash_given % b == 0),
			"round bills")
	eq(at.change_due, at.cash_given - due, "change")
	eq(world.money.balance, balance, "not paid before the change")
	eq(world.shop.give_change(till_id, at.change_due - 5).reason, Shop.TOO_LITTLE, "too little")
	eq(world.shop.give_change(till_id, at.change_due + 5).reason, Shop.TOO_MUCH, "too much")
	is_true(world.shop.give_change(till_id, at.change_due).ok, "exact")
	eq(world.money.balance, balance + due, "paid once")
	eq(world.shop.give_change(till_id, 0).reason, Shop.NOBODY, "not twice")


func test_card_is_done_at_the_last_item() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	stock_display(world, first_of(world, &"dry_shelf").id, &"crisps")
	to_morning(world)
	var customer: Shop.Customer = send(world, [&"crisps"])
	is_true(run_until(world, 400, func() -> bool: return customer.state == Shop.State.AT_TILL), "at the till")
	var balance: int = world.money.balance
	var units: int = customer.basket[&"crisps"]
	for i: int in units:
		eq(world.money.balance, balance, "nothing before the last")
		world.shop.scan(till_id, 0)
	eq(world.money.balance, balance + units * world.prices.price_of(&"crisps"), "paid")
	eq(customer.state, Shop.State.LEAVING, "goes")
	eq(world.shop.give_change(till_id, 0).reason, Shop.NOBODY, "no one left")


func test_machines_sell_without_a_till() -> void:
	var world: World = real_shop()
	world.build.remove_object(0, first_of(world, &"till").id)
	var machine: int = world.build.place_object(0, 0, &"vending_machine", Vector2i(38, 46), 3).object_id
	stock_display(world, machine, &"soda_can")
	to_morning(world)
	var balance: int = world.money.balance
	var customer: Shop.Customer = send(world, [&"soda_can"])
	is_true(run_until_empty(world, 900), "leaves")
	var sold_units: int = units_sold.get(&"soda_can", 0)
	is_true(sold_units >= 1, "bought")
	eq(world.money.balance, balance + sold_units * world.prices.price_of(&"soda_can"), "paid at once")
	eq(customer.basket.size(), 0, "no basket")
	eq(customer.thought, Shop.Thought.HAPPY, "happy")
	eq(stocked(world, &"soda_can") + sold_units, world.stock.totals(&"soda_can"), "goods")


func test_impulse_buys_happen_once_per_display() -> void:
	var world: World = real_shop()
	var till_id: int = first_of(world, &"till").id
	var shelf: int = first_of(world, &"dry_shelf").id
	var rack: int = world.build.place_object(0, 0, &"impulse_rack", Vector2i(44, 46), 0).object_id
	stock_display(world, rack, &"gum")
	stock_display(world, shelf, &"crisps")
	var passed: int = 0
	var with_gum: int = 0
	for i: int in 40:
		if world.stock.shelf(shelf).units < 8:
			stock_display(world, shelf, &"crisps")
		to_morning(world)
		var customer: Shop.Customer = send(world, [&"crisps"])
		is_true(run_until(world, 500, func() -> bool: return customer.state == Shop.State.AT_TILL), "reaches the till")
		var gum: int = customer.basket.get(&"gum", 0)
		is_true(gum <= 1, "at most once")
		with_gum += gum
		passed += 1 if customer._seen.has(rack) else 0
		serve_out(world, till_id, customer.id)
		is_true(run_until_empty(world, 600), "leaves")
	is_true(passed >= 20, "most walk past the rack: %d" % passed)
	is_true(with_gum >= 1, "someone picked up gum: %d" % with_gum)
	is_true(with_gum < passed / 2, "but not most: %d" % with_gum)
