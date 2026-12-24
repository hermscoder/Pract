class_name LoadoutMenu
extends CanvasLayer
## Start-of-session loadout picker (testing aid). Pauses the game until you
## pick: click a button or press 1-3.

const CHOICES := [
	["Sword · Shotgun · Revolver", [&"sword", &"shotgun", &"revolver"]],
	["Sword · Shotgun · Shotgun  (switch-shot)", [&"sword", &"shotgun", &"shotgun"]],
	["Sword · Revolver · Revolver", [&"sword", &"revolver", &"revolver"]],
]

const MODELS := [["Capsule", ""], ["Fighter", "res://assets/characters/fighter_f.glb"]]

var player: Player
var _model_i := 0
var _model_button: Button


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-220, -110)
	box.custom_minimum_size = Vector2(440, 0)
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var title := Label.new()
	title.text = "Choose a loadout"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)
	_model_button = Button.new()
	_model_button.add_theme_font_size_override("font_size", 20)
	_model_button.custom_minimum_size = Vector2(0, 44)
	_model_button.pressed.connect(_next_model)
	box.add_child(_model_button)
	_update_model_button()
	for i in CHOICES.size():
		var b := Button.new()
		b.text = "%d   %s" % [i + 1, CHOICES[i][0]]
		b.add_theme_font_size_override("font_size", 20)
		b.custom_minimum_size = Vector2(0, 44)
		b.pressed.connect(_pick.bind(i))
		box.add_child(b)


func _next_model() -> void:
	_model_i = (_model_i + 1) % MODELS.size()
	_update_model_button()


func _update_model_button() -> void:
	_model_button.text = "M   Model: %s   (click to change)" % MODELS[_model_i][0]


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).keycode == KEY_M:
		get_viewport().set_input_as_handled()
		_next_model()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var i: int = (event as InputEventKey).keycode - KEY_1
		if i >= 0 and i < CHOICES.size():
			get_viewport().set_input_as_handled()
			_pick(i)


func _pick(i: int) -> void:
	var weapons: Array[Weapon] = []
	var count := {}
	for id: StringName in CHOICES[i][1]:
		var w: Weapon = _make(id)
		count[id] = count.get(id, 0) + 1
		if count[id] > 1:
			w.display_name += " %d" % count[id]
		weapons.append(w)
	player.combat.set_loadout(weapons)
	var path: String = MODELS[_model_i][1]
	if path != "" and ResourceLoader.exists(path):
		player.visual.use_model(load(path))
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	queue_free()


static func _make(id: StringName) -> Weapon:
	match id:
		&"shotgun": return Weapon.shotgun()
		&"revolver": return Weapon.revolver()
	return Weapon.sword()
