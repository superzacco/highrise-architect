class_name Clock
extends RefCounted
## Game time, counted in whole ticks.

signal speed_changed
signal day_started(day: int)

const TICKS_PER_SECOND := 10
const SPEEDS: Array[int] = [1, 2, 4, 8]
const MINUTES_PER_DAY := 1440.0
const MINUTES_PER_TICK := MINUTES_PER_DAY / (SimTuning.DAY_SECONDS * TICKS_PER_SECOND)

var paused: bool = false
var speed: int = 1
## Ticks run since the game started.
var ticks: int = 0


## Sets one of SPEEDS and unpauses. Other values are ignored.
func set_speed(value: int) -> void:
	if not SPEEDS.has(value):
		return
	speed = value
	paused = false
	speed_changed.emit()


func toggle_pause() -> void:
	paused = not paused
	speed_changed.emit()


## Moves time forward one tick. World.tick() calls this.
func step() -> void:
	var before: int = day()
	ticks += 1
	if day() != before:
		day_started.emit(day())


func total_minutes() -> float:
	return SimTuning.START_MINUTES + ticks * MINUTES_PER_TICK


func day() -> int:
	return floori(total_minutes() / MINUTES_PER_DAY) + 1


func hour() -> int:
	return floori(fmod(total_minutes(), MINUTES_PER_DAY) / 60.0)


func minute() -> int:
	return floori(fmod(total_minutes(), 60.0))


func hands_speed() -> float:
	if paused:
		return 1.0
	return minf(float(speed), SimTuning.MAX_HANDS_SPEED)
