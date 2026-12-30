class_name ShotRunner
extends Node
## `-- --shots=<folder>`: poses the game, saves a few screenshots and quits.

var game: GameRoot
var folder := ""


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	# A slow machine or a missing frame must still not leave the window open.
	get_tree().create_timer(9.0).timeout.connect(get_tree().quit.bind(1))
	_run()


func _run() -> void:
	await _shot("1_first_person")
	game.set_overhead(true)
	await _shot("2_overhead_cutaway", 0.6)
	game.tool.select_tool(BuildTool.Tool.FURNITURE)
	await _shot("3_build_furniture_cards")
	# A room dragged off the edge of the lot.
	game.tool.select_tool(BuildTool.Tool.ROOM)
	_point_at(Vector2(25.5, 26.5))
	await _wait(0.1)
	Input.action_press(&"primary")
	game.tool.press()
	_point_at(Vector2(31.5, 29.5))
	await _shot("4_refused_preview")
	game.tool.cancel()
	Input.action_release(&"primary")
	game.tool.set_build_mode(false)
	game.aim_override = null
	game.overhead.frame_on(game.lot_center() + Vector3(0.0, 0.0, 1.0), 20.0, 0.0, 90.0)
	await _shot("5_straight_down", 0.6)
	game.overhead.frame_on(game.lot_center() + Vector3(6.0, 0.0, 6.0), 34.0, deg_to_rad(40.0), 48.0)
	await _shot("6_street_corner", 0.5)
	game._open_menu()
	await _shot("7_pause_menu")
	get_tree().quit()


## Aims the build tool at a floor position given in grid cells.
func _point_at(cell: Vector2) -> void:
	var grid := game.target.grid()
	var world_point := grid.get_transform() * Vector3(cell.x, game.target.base(), cell.y)
	game.aim_override = game.overhead.camera.unproject_position(world_point)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _shot(shot_name: String, settle: float = 0.4) -> void:
	await _wait(settle)
	await RenderingServer.frame_post_draw
	var path := folder.path_join(shot_name + ".png")
	var error := get_viewport().get_texture().get_image().save_png(path)
	print("shot %s: %s" % [path, error_string(error)])
