extends SceneTree
## Runs every test_*.gd in tests/. Each method starting with test_ is one test.


## Counts script errors, which would otherwise end a test early and look like a pass.
class ErrorCounter:
	extends Logger
	var count: int = 0
	var last: String = ""

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		count += 1
		last = "%s:%d %s %s" % [file, line, code, rationale]


func _initialize() -> void:
	var errors := ErrorCounter.new()
	OS.add_logger(errors)
	var total: int = 0
	var failed: int = 0
	var files: PackedStringArray = DirAccess.get_files_at("res://tests")
	files.sort()
	for file: String in files:
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		var script: GDScript = load("res://tests/" + file)
		if script == null or not script.can_instantiate():
			total += 1
			failed += 1
			print("FAIL %s: could not load" % file)
			continue
		for method: Dictionary in script.get_script_method_list():
			var test_name: String = method["name"]
			if not test_name.begins_with("test_"):
				continue
			total += 1
			var suite: RefCounted = script.new()
			var errors_before: int = errors.count
			suite.call(test_name)
			var failures: PackedStringArray = suite.get("failures")
			if errors.count > errors_before:
				failures.append("expected: no script errors, actual: " + errors.last)
			elif suite.get("checks") == 0:
				failures.append("expected: at least one check, actual: none ran")
			if not failures.is_empty():
				failed += 1
				for failure: String in failures:
					print("FAIL %s %s: %s" % [file, test_name, failure])
	print("%d tests, %d passed, %d failed" % [total, total - failed, failed])
	OS.remove_logger(errors)
	quit(1 if failed > 0 or total == 0 else 0)
