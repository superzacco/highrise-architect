class_name Crosshair
extends Control
## The user's crosshair image, drawn pixel for pixel (or at a whole multiple) whatever the window
## stretch, with a dark outline so it reads on any background.

const IMAGE: Texture2D = preload("res://assets/crosshiar.png")
## Window height the image is shown at its own size.
const BASE_HEIGHT := 720.0
const OUTLINE := Color(0.0, 0.0, 0.0, 0.85)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	get_viewport().size_changed.connect(queue_redraw)
	resized.connect(queue_redraw)


func _draw() -> void:
	# Work in real window pixels, undoing the stretch that scales the rest of the interface.
	var to_pixels := get_viewport().get_final_transform() * get_global_transform_with_canvas()
	draw_set_transform_matrix(to_pixels.affine_inverse())
	var middle := to_pixels * (size * 0.5)
	var window_height := (get_viewport().get_final_transform() * get_viewport_rect().size).y
	var times := maxi(roundi(window_height / BASE_HEIGHT), 1)
	var drawn := IMAGE.get_size() * times
	var at := (middle - drawn * 0.5).round()
	for x: int in [-1, 0, 1]:
		for y: int in [-1, 0, 1]:
			if x != 0 or y != 0:
				draw_texture_rect(IMAGE, Rect2(at + Vector2(x, y) * times, drawn), false, OUTLINE)
	draw_texture_rect(IMAGE, Rect2(at, drawn), false)
