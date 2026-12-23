extends SceneTree
## Headless movement regression test. Simulates inputs and checks outcomes.
## Run: godot --headless --path . -s tests/movement_test.gd

var player: Player
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(preload("res://scripts/autoload/input_setup.gd").new())
	root.add_child(TestArena.new())
	player = Player.new()
	root.add_child(player)

	# Ground + jump
	player.teleport(Vector3(0, 1, 0))
	await _frames(40)
	_check(player.state == Player.State.GROUND, "lands on ground")
	await _tap("jump")
	await _frames(10)
	_check(player.state == Player.State.AIR and player.global_position.y > 1.0, "jump goes airborne")
	await _frames(60)
	_check(player.state == Player.State.GROUND, "lands after jump")

	# Run speed
	Input.action_press("move_forward")
	await _frames(40)
	_check(absf(player.horizontal_speed() - player.run_speed) < 0.2, "reaches run speed (%.1f)" % player.horizontal_speed())

	# Dash
	await _tap("dash")
	await _frames(3)
	_check(player.state == Player.State.DASH and player.horizontal_speed() > 18.0, "ground dash")

	# Dash-jump cancel keeps speed
	await _frames(4)
	await _tap("jump")
	await _frames(2)
	_check(player.state == Player.State.AIR and player.horizontal_speed() > 17.0,
		"dash-jump keeps speed (%.1f)" % player.horizontal_speed())
	Input.action_release("move_forward")
	await _frames(90)

	# Double-tap dash
	player.teleport(Vector3(0, 1, 0))
	await _frames(30)
	await _tap("move_right")
	await _frames(3)
	await _tap("move_right")
	await _frames(2)
	_check(player.state == Player.State.DASH and player.velocity.x > 15.0, "double-tap dash right")
	await _frames(40)

	# Wall run: airborne next to the first lane wall (x = -20), moving along it.
	player.teleport(Vector3(-19.0, 3.0, -6.0))
	Input.action_press("move_left")
	Input.action_press("move_forward")
	var saw_wall_run := false
	for i in 30:
		await physics_frame
		saw_wall_run = saw_wall_run or player.state == Player.State.WALL_RUN
		if saw_wall_run:
			break
	_check(saw_wall_run, "wall run starts")
	await _frames(10)
	_check(player.state == Player.State.WALL_RUN and player.velocity.z < -10.0, "wall run moves along wall")

	# Wall jump off it
	await _tap("jump")
	await _frames(2)
	_check(player.state == Player.State.AIR and player.velocity.x > 5.0 and player.velocity.y > 5.0, "wall jump pushes away")
	Input.action_release("move_left")
	Input.action_release("move_forward")

	# Wall climb: face the climb wall at z = -20 (player looks -Z by default).
	player.teleport(Vector3(30, 1, -18.5))
	await _frames(20)
	Input.action_press("move_forward")
	await _tap("jump")
	var saw_climb := false
	for i in 30:
		await physics_frame
		saw_climb = saw_climb or player.state == Player.State.WALL_CLIMB
	_check(saw_climb, "wall climb starts")
	Input.action_release("move_forward")

	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _tap(action: String) -> void:
	Input.action_press(action)
	await physics_frame
	Input.action_release(action)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, label: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + label)
	if not ok:
		failures += 1
