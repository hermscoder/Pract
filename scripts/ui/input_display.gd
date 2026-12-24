class_name InputDisplay
extends CanvasLayer
## On-screen input display for recording playtests (F4 toggles it).
## Shows what you press and what the game does, so a screen recording tells
## exactly which input led to which move.
##   Top row:    keys held right now.
##   Log below:  the last presses (white) and game reactions (yellow), each with
##               its time in seconds since the first entry of the current burst.

const KEYS := [
	["move_forward", "W"], ["move_left", "A"], ["move_back", "S"], ["move_right", "D"],
	["jump", "Space"], ["guard", "Shift"], ["attack", "LMB"], ["secondary", "RMB"],
	["weapon_1", "1"], ["weapon_2", "2"], ["weapon_3", "3"],
	["weapon_prev", "Q"], ["weapon_next", "E"], ["reload", "R"],
]
const LOG_LINES := 7
const BURST_GAP := 1.0  # seconds of silence that start a new burst (time resets to 0)

var player: Player
var _held: Label
var _log: RichTextLabel
var _entries: Array[String] = []
var _down := {}
var _burst_start := -INF
var _last_entry := -INF


func _ready() -> void:
	layer = 5
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-220, 40)
	box.custom_minimum_size = Vector2(440, 0)
	add_child(box)
	_held = Label.new()
	_held.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_held.add_theme_font_size_override("font_size", 22)
	_held.add_theme_color_override("font_outline_color", Color.BLACK)
	_held.add_theme_constant_override("outline_size", 6)
	box.add_child(_held)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.fit_content = true
	_log.scroll_active = false
	_log.custom_minimum_size = Vector2(440, 0)
	_log.add_theme_font_size_override("normal_font_size", 16)
	_log.add_theme_color_override("font_outline_color", Color.BLACK)
	_log.add_theme_constant_override("outline_size", 5)
	box.add_child(_log)
	if player:
		player.state_changed.connect(_on_state)
		player.wall_flipped.connect(_on_flip)
		player.combat.action_started.connect(_on_action)
		player.wall_flip_cancelled.connect(_add.bind("▶ flip cancelled", Color.ORANGE))


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_inputs"):
		visible = not visible
		return
	if event.is_echo():
		return
	for k: Array in KEYS:
		if event.is_action_pressed(k[0]):
			_down[k[0]] = true
			_add(k[1], Color.WHITE)
		elif event.is_action_released(k[0]):
			_down[k[0]] = false


func _process(_delta: float) -> void:
	if not visible:
		return
	var held: PackedStringArray = []
	for k: Array in KEYS:
		if _down.get(k[0], false):
			held.append(k[1])
	_held.text = " ".join(held) if not held.is_empty() else " "
	_log.text = "\n".join(_entries)


func _on_state(s: Player.State) -> void:
	match s:
		Player.State.DASH: _add("▶ dash" if not player.dash_is_roll else "▶ roll", Color.YELLOW)
		Player.State.WALL_RUN: _add("▶ wall run", Color.YELLOW)
		Player.State.WALL_WALK: _add("▶ wall walk", Color.YELLOW)
		Player.State.WALL_STAND: _add("▶ wall stand", Color.YELLOW)
		Player.State.GROUND: _add("▶ land", Color.GRAY)


func _on_flip(kind: Player.WallFlip) -> void:
	_add("▶ flip " + str(Player.WallFlip.keys()[kind]).to_lower(), Color.YELLOW)


func _on_action(a: StringName) -> void:
	_add("▶ " + String(a), Color.YELLOW)


func _add(text: String, color: Color) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_entry > BURST_GAP:
		_burst_start = now
		_entries.clear()
	_last_entry = now
	_entries.append("[color=#%s]%5.2f  %s[/color]" % [color.to_html(false), now - _burst_start, text])
	while _entries.size() > LOG_LINES:
		_entries.pop_front()
