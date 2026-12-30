class_name UserSettings
extends RefCounted
## The player's own options, kept in a ConfigFile between runs.
## To add one: a variable with a setter here, then a line each in load_file() and save().

const DEFAULT_PATH := "user://settings.cfg"
const SENSITIVITY_MIN := 0.1
const SENSITIVITY_MAX := 4.0
const SENSITIVITY_STEP := 0.05
const SENSITIVITY_DEFAULT := 1.0

## Multiplier on the player's base mouse look sensitivity.
var mouse_sensitivity: float = SENSITIVITY_DEFAULT:
	set(value):
		var clean := _sensitivity_or(value, mouse_sensitivity)
		if not is_equal_approx(clean, mouse_sensitivity):
			mouse_sensitivity = clean
			_unsaved = true

## Empty means nothing is read or written.
var _path: String
var _unsaved := false


func _init(path: String = "") -> void:
	_path = path


## A missing or unreadable file, or a bad value in it, leaves the default.
func load_file() -> void:
	if _path.is_empty() or not FileAccess.file_exists(_path):
		return
	var file := ConfigFile.new()
	# A damaged file is expected and handled, so the engine's parse error is kept quiet.
	var printing := Engine.print_error_messages
	Engine.print_error_messages = false
	var error := file.load(_path)
	Engine.print_error_messages = printing
	if error != OK:
		return
	var value: Variant = file.get_value("input", "mouse_sensitivity", SENSITIVITY_DEFAULT)
	if (value is float or value is int) and value >= SENSITIVITY_MIN and value <= SENSITIVITY_MAX:
		mouse_sensitivity = value
	_unsaved = false


## Writes only if something changed since the last load or save.
func save() -> void:
	if _path.is_empty() or not _unsaved:
		return
	var file := ConfigFile.new()
	file.set_value("input", "mouse_sensitivity", mouse_sensitivity)
	if file.save(_path) == OK:
		_unsaved = false


static func _sensitivity_or(value: float, fallback: float) -> float:
	if not is_finite(value):
		return fallback
	return clampf(snappedf(value, SENSITIVITY_STEP), SENSITIVITY_MIN, SENSITIVITY_MAX)
