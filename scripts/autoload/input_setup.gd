extends Node
## Registers the game's input actions at startup.
## Kept in code (not project.godot) so bindings are easy to read and diff.
## A rebinding menu can later overwrite these from a user config file.

const KEY_BINDINGS := {
	"move_forward": [KEY_W],
	"move_back": [KEY_S],
	"move_left": [KEY_A],
	"move_right": [KEY_D],
	"jump": [KEY_SPACE],
	"dash": [KEY_SHIFT],
	"guard": [KEY_E],
	"weapon_1": [KEY_1],
	"weapon_2": [KEY_2],
	"weapon_3": [KEY_3],
	"quick_switch": [KEY_Q],
	"reload": [KEY_R],
	"respawn": [KEY_F5],
	"toggle_debug": [KEY_F3],
}

const MOUSE_BINDINGS := {
	"attack": [MOUSE_BUTTON_LEFT],
	"secondary": [MOUSE_BUTTON_RIGHT],
	"weapon_next": [MOUSE_BUTTON_WHEEL_DOWN],
	"weapon_prev": [MOUSE_BUTTON_WHEEL_UP],
}


func _ready() -> void:
	for action: String in KEY_BINDINGS:
		_ensure(action)
		for key: Key in KEY_BINDINGS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
	for action: String in MOUSE_BINDINGS:
		_ensure(action)
		for button: MouseButton in MOUSE_BINDINGS[action]:
			var ev := InputEventMouseButton.new()
			ev.button_index = button
			InputMap.action_add_event(action, ev)


func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
