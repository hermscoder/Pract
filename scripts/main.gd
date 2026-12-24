extends Node3D
## M1 sandbox entry point: builds the world, the player, the camera and a
## debug HUD.

const SPAWN := Vector3(0, 1, 0)

var player: Player
var rig: CameraRig
var _hud: Label
var _ammo: Label
var _top_speed := 0.0


func _ready() -> void:
	_build_environment()
	add_child(TestArena.new())
	for i in 3:
		var dummy := TrainingDummy.new()
		dummy.position = Vector3(-4.0 + i * 4.0, 0.1, -8.0)
		add_child(dummy)

	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.teleport(SPAWN)

	rig = CameraRig.new()
	rig.target = player
	add_child(rig)
	player.camera_rig = rig

	_build_hud()
	var inputs := InputDisplay.new()
	inputs.player = player
	add_child(inputs)
	var menu := LoadoutMenu.new()
	menu.player = player
	add_child(menu)


func _physics_process(_delta: float) -> void:
	if Input.is_action_just_pressed("respawn") or player.global_position.y < -30.0:
		player.teleport(SPAWN)
		_top_speed = 0.0
	_top_speed = maxf(_top_speed, player.horizontal_speed())


func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("toggle_debug"):
		_hud.visible = not _hud.visible
	var cw := player.combat.weapon()
	if cw.kind == Weapon.Kind.GUN:
		var reloading := player.combat.action == &"reload"
		_ammo.text = "%s  %s" % [cw.display_name, "RELOADING" if reloading
			else ("EMPTY  (R)" if cw.ammo == 0 else "%d / %d" % [cw.ammo, cw.magazine])]
		_ammo.modulate = Color(1, 0.45, 0.35) if cw.ammo == 0 else Color.WHITE
	else:
		_ammo.text = cw.display_name
		_ammo.modulate = Color.WHITE
	if _hud.visible:
		var c := player.combat
		_hud.text = "FPS %d\nstate  %s\naction %s\nweapon %s%s%s\nspeed  %.1f m/s\ntop    %.1f m/s\n\n%s" % [
			Engine.get_frames_per_second(),
			Player.State.keys()[player.state],
			c.action if c.action != &"" else "-",
			c.weapon().display_name,
			("  %d/%d" % [c.weapon().ammo, c.weapon().magazine]) if c.weapon().kind == Weapon.Kind.GUN else "",
			"  CHARGED" if c.is_charged() else "",
			player.horizontal_speed(),
			_top_speed,
			"WASD move | Space jump | double-tap a direction: dash (sword) / roll (gun)\n"
			+ "Wall run: run at a wall ~45° holding W, press Space (Space again after 0.4 s to jump off)\n"
			+ "Wall walk: run straight at a wall, press Space (hold W to pop onto a ledge)\n"
			+ "Wall jump: Space right after touching a wall mid-air\n"
			+ "LMB slash (hold after 1st slash = charge) | Shift (or LMB+RMB) guard | RMB uppercut\n"
			+ "1/2/3, Q/E or wheel weapons | R reload\n"
			+ "F5 respawn | F3 toggle HUD | F4 key display | Esc free mouse",
		]


func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.5, 0.8)
	sky_mat.sky_horizon_color = Color(0.75, 0.8, 0.88)
	sky_mat.ground_horizon_color = Color(0.75, 0.8, 0.88)
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55), deg_to_rad(35), 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.1
	add_child(sun)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	# Always-on weapon / ammo readout, bottom right (reference HUD shows it too).
	_ammo = Label.new()
	_ammo.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_ammo.offset_left = -260
	_ammo.offset_top = -60
	_ammo.offset_right = -20
	_ammo.offset_bottom = -16
	_ammo.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo.add_theme_font_size_override("font_size", 24)
	_ammo.add_theme_color_override("font_outline_color", Color.BLACK)
	_ammo.add_theme_constant_override("outline_size", 6)
	layer.add_child(_ammo)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_font_size_override("font_size", 16)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 4)
	layer.add_child(_hud)

	# Crosshair.
	var cross := Label.new()
	cross.text = "+"
	cross.add_theme_font_size_override("font_size", 22)
	cross.set_anchors_preset(Control.PRESET_CENTER)
	cross.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cross.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	layer.add_child(cross)
