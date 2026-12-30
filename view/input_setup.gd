class_name InputSetup
extends RefCounted
## Default controls, registered in code so project.godot stays untouched.

const KEYS: Dictionary[StringName, Key] = {
	&"move_forward": KEY_W,
	&"move_back": KEY_S,
	&"move_left": KEY_A,
	&"move_right": KEY_D,
	&"jump": KEY_SPACE,
	&"sprint": KEY_SHIFT,
	&"crouch": KEY_CTRL,
	&"interact": KEY_F,
	&"switch_view": KEY_TAB,
	&"build_mode": KEY_B,
	&"rotate_item": KEY_R,
	&"copy_item": KEY_C,
	&"wall_view": KEY_V,
	&"slower": KEY_COMMA,
	&"faster": KEY_PERIOD,
	&"pause_time": KEY_P,
	&"cancel": KEY_ESCAPE,
	&"tool_1": KEY_1,
	&"tool_2": KEY_2,
	&"tool_3": KEY_3,
	&"tool_4": KEY_4,
	&"tool_5": KEY_5,
	&"tool_6": KEY_6,
	&"tool_7": KEY_7,
}
const BUTTONS: Dictionary[StringName, MouseButton] = {
	&"primary": MOUSE_BUTTON_LEFT,
	&"secondary": MOUSE_BUTTON_RIGHT,
	&"scroll_up": MOUSE_BUTTON_WHEEL_UP,
	&"scroll_down": MOUSE_BUTTON_WHEEL_DOWN,
}


static func register() -> void:
	for action: StringName in KEYS:
		if not InputMap.has_action(action):
			var key := InputEventKey.new()
			key.physical_keycode = KEYS[action]
			_add(action, key)
	for action: StringName in BUTTONS:
		if not InputMap.has_action(action):
			var button := InputEventMouseButton.new()
			button.button_index = BUTTONS[action]
			_add(action, button)


static func _add(action: StringName, event: InputEvent) -> void:
	InputMap.add_action(action)
	InputMap.action_add_event(action, event)
