extends "res://tests/harness.gd"
## Checks the model plug-in path: a fake model with named clips gets loaded,
## replaces the capsule, and plays the clips the animation contract asks for.
## Run: godot --headless --path . -s tests/animation_test.gd

const CLIPS := ["idle", "run", "run_left", "jump_up", "fall", "dash_left", "dash_forward",
	"roll_forward", "slash1", "slash2", "guard", "wall_run_left", "wall_run_right",
	"wall_flip_left", "shoot"]


func _run() -> void:
	root.add_child(preload("res://scripts/autoload/input_setup.gd").new())
	root.add_child(TestArena.new())
	player = Player.new()
	player.model_scene = _fake_model()
	root.add_child(player)
	var v := player.visual

	player.teleport(Vector3(0, 0.05, 0))
	await _secs(0.4)
	_check(v._model != null and not v._placeholder_body[0].visible, "model loaded, capsule hidden")
	_check(v._hand.get_parent() is BoneAttachment3D, "weapons attach to the model's hand_r bone")
	_check(v.current_animation() == &"idle", "standing: idle (%s)" % v.current_animation())

	Input.action_press("move_forward")
	await _secs(0.2)
	_check(v.current_animation() == &"run", "running forward: run (%s)" % v.current_animation())
	Input.action_release("move_forward")
	Input.action_press("move_left")
	await _secs(0.2)
	_check(v.current_animation() == &"run_left", "strafing left: run_left (%s)" % v.current_animation())
	Input.action_release("move_left")
	Input.action_press("move_back")
	await _secs(0.2)
	_check(v.current_animation() == &"run", "no run_back clip: falls back to run (%s)" % v.current_animation())
	Input.action_release("move_back")
	await _secs(0.4)

	Input.action_press("move_left")
	await _tap("dash")
	await _secs(0.05)
	Input.action_release("move_left")
	_check(v.current_animation() == &"dash_left", "sword dash left: dash_left (%s)" % v.current_animation())
	_check(absf(v._anim.get_playing_speed() - 1.0 / player.dash_duration) < 0.01,
		"one-shot clips are retimed to gameplay (1 s clip, 0.5 s dash → speed %.2f)" % v._anim.get_playing_speed())
	await _secs(0.6)

	await _tap("attack")
	await _secs(0.03)
	_check(v.current_animation() == &"slash1", "slash: slash1 (%s)" % v.current_animation())
	await _secs(0.6)

	_send("guard", true)
	await _secs(0.05)
	_check(v.current_animation() == &"guard", "guard: guard (%s)" % v.current_animation())
	_send("guard", false)
	await _secs(0.3)

	await _tap("weapon_2")
	await _secs(Moves.timing(&"switch")["duration"] + 0.05)  # gun fully drawn
	Input.action_press("move_left")
	await _tap("dash")
	await _secs(0.05)
	Input.action_release("move_left")
	_check(v.current_animation() == &"roll_forward", "gun roll left, no roll_left clip: roll_forward (%s)" % v.current_animation())
	await _secs(0.6)
	await _tap("weapon_1")
	await _secs(0.3)

	# Wall run with the wall on the left.
	player.rotation.y = deg_to_rad(35.0)
	player.teleport(Vector3(-19.0, 0.05, -6.0))
	await _secs(0.2)
	Input.action_press("move_forward")
	await _secs(0.15)
	await _tap("jump")
	await _secs(0.1)
	_check(v.current_animation() == &"wall_run_left", "wall on the left: wall_run_left (%s)" % v.current_animation())
	await _wait_for_state(Player.State.AIR, 1.5)
	await _secs(0.03)
	_check(v.current_animation() == &"wall_flip_left", "jump-off: wall_flip_left (%s)" % v.current_animation())
	Input.action_release("move_forward")
	# Missing clips: the body leans/flips like the capsule. _covers says whether
	# a clip really is the asked-for move or just a stand-in.
	_check(v._covers([&"roll_left", &"roll_forward", &"dash_left"], &"roll_forward")
		and not v._covers([&"wall_flip_back", &"jump_up"], &"jump_up")
		and not v._covers([&"dash_left", &"dash_forward"], &""),
		"clip coverage: roll_forward stands in for roll_left; jump_up isn't a wall flip")

	# The real character: weapons on its grip bone (Godot renames mixamorig: bones).
	var fighter := "res://assets/characters/fighter_f.glb"
	if ResourceLoader.exists(fighter):
		var p2 := Player.new()
		root.add_child(p2)
		p2.teleport(Vector3(6, 0.05, 0))
		await _secs(0.2)
		p2.visual.use_model(load(fighter))
		await _secs(0.2)
		var vis: PlayerVisual = p2.visual
		_check(vis._weapon_models.has(&"sword") and vis._weapon_models.has(&"shotgun")
			and vis._weapon_models[&"sword"].visible and not vis._sword.visible,
			"fighter: katana model on the grip bone, placeholder hidden")
		p2.queue_free()
	finish()


func _fake_model() -> PackedScene:
	var model := Node3D.new()
	model.name = "FakeModel"
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	skel.add_bone("root")
	skel.add_bone("hand_r")
	skel.set_bone_parent(1, 0)
	model.add_child(skel)
	skel.owner = model
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	var lib := AnimationLibrary.new()
	for clip: String in CLIPS:
		var a := Animation.new()
		a.length = 1.0
		lib.add_animation(clip, a)
	ap.add_animation_library("", lib)
	model.add_child(ap)
	ap.owner = model
	var packed := PackedScene.new()
	packed.pack(model)
	model.free()
	return packed
