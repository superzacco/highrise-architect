extends "res://tests/sim_case.gd"


func test_every_speed_keeps_up_at_60_fps() -> void:
	for speed: int in Clock.SPEEDS:
		var world: World = empty_world()
		world.clock.set_speed(speed)
		for frame: int in 600:
			world.advance(1.0 / 60.0)
		eq(world.clock.ticks, 100 * speed, "10 seconds at %dx" % speed)


func test_pause_stops_time_and_set_speed_resumes() -> void:
	var world: World = empty_world()
	world.clock.toggle_pause()
	world.advance(1.0)
	eq(world.clock.ticks, 0, "paused")
	eq(world.clock.hands_speed(), 1.0, "hands while paused")
	world.clock.set_speed(8)
	eq(world.clock.paused, false, "set_speed unpauses")
	eq(world.clock.hands_speed(), 2.0, "hands capped")
	world.clock.set_speed(3)
	eq(world.clock.speed, 8, "unknown speed ignored")


func test_slow_frame_does_not_spiral() -> void:
	var world: World = empty_world()
	world.clock.set_speed(8)
	world.advance(30.0)
	eq(world.clock.ticks, SimTuning.MAX_TICKS_PER_ADVANCE, "capped")
	world.advance(1.0 / 60.0)
	eq(world.clock.ticks, SimTuning.MAX_TICKS_PER_ADVANCE + 1, "backlog was dropped")


func test_time_of_day_and_new_days() -> void:
	var world: World = empty_world()
	var days: Array[int] = []
	world.clock.day_started.connect(func(day: int) -> void: days.append(day))
	eq([world.clock.day(), world.clock.hour(), world.clock.minute()], [1, 7, 0], "start")
	pass_ticks(world, 4249)
	eq([world.clock.day(), world.clock.hour(), world.clock.minute()], [1, 23, 59], "before midnight")
	pass_ticks(world, 1)
	eq([world.clock.day(), world.clock.hour(), world.clock.minute()], [2, 0, 0], "midnight")
	pass_ticks(world, 6000)
	eq(days, [2, 3] as Array[int], "one signal per day")
