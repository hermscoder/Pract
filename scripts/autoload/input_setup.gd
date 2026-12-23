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
	"respawn": [KEY_R],
	"toggle_debug": [KEY_F3],
}


func _ready() -> void:
	for action: String in KEY_BINDINGS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key: Key in KEY_BINDINGS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
