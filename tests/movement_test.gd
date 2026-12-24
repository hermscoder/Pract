extends "res://tests/harness.gd"
## Headless movement regression test. Simulates inputs and checks outcomes.
## Run: godot --headless --path . -s tests/movement_test.gd


func _run() -> void:
	setup_world()

	# Ground + jump
	player.teleport(Vector3(0, 1, 0))
	await _secs(0.667)
	_check(player.state == Player.State.GROUND, "lands on ground")
	await _tap("jump")
	await _secs(0.167)
	_check(player.state == Player.State.AIR and player.global_position.y > 1.0, "jump goes airborne")
	await _secs(1.0)
	_check(player.state == Player.State.GROUND, "lands after jump")

	# Item 1: crisp ground movement (reference model)
	Input.action_press("move_forward")
	await _secs(0.117)  # ~0.12 s
	_check(absf(player.horizontal_speed() - player.run_speed) < 0.05,
		"forward reaches run speed within 0.12 s (%.2f)" % player.horizontal_speed())
	Input.action_release("move_forward")
	await _secs(0.233)  # ~0.23 s
	_check(player.horizontal_speed() < 0.01, "stops within 0.23 s of release (%.2f)" % player.horizontal_speed())

	Input.action_press("move_right")
	await _secs(0.5)
	_check(absf(player.horizontal_speed() - player.back_speed) < 0.05,
		"strafe capped at back speed (%.2f)" % player.horizontal_speed())
	Input.action_release("move_right")
	Input.action_press("move_back")
	await _secs(0.5)
	_check(absf(player.horizontal_speed() - player.back_speed) < 0.05 and player.velocity.z > 0.0,
		"backpedal capped at back speed (%.2f)" % player.horizontal_speed())
	Input.action_release("move_back")
	Input.action_press("move_forward")
	await _secs(0.2)  # ~0.2 s to flip direction fully
	_check(player.velocity.z < -player.back_speed, "reverses back→forward within 0.2 s (vz %.2f)" % player.velocity.z)
	await _secs(0.333)

	# Jump redirects momentum: running jump keeps ~95 % forward, standing jump goes straight up
	await _tap("jump")
	await _secs(0.033)
	var expected := player.run_speed * (player.jump_keep_ratio + player.jump_redirect_ratio)
	_check(absf(player.horizontal_speed() - expected) < 0.15,
		"running jump speed = keep + redirect (%.2f ≈ %.2f)" % [player.horizontal_speed(), expected])
	Input.action_release("move_forward")
	await _secs(1.5)
	await _tap("jump")
	await _secs(0.033)
	_check(player.state == Player.State.AIR and player.horizontal_speed() < 0.01, "standing jump goes straight up")
	Input.action_press("move_right")
	await _secs(0.5)
	_check(player.horizontal_speed() < 2.0, "air control is only a nudge (%.2f m/s after 0.5 s)" % player.horizontal_speed())
	Input.action_release("move_right")
	await _secs(0.667)

	Input.action_press("move_forward")
	await _secs(0.333)

	# Item 3: tumble (reference): 10 m/s for 0.35 s ≈ 3.5 m, no steering, no jumping during it.
	var start := player.global_position
	await _tap("dash")
	await _secs(0.05)
	_check(player.state == Player.State.DASH and absf(player.horizontal_speed() - player.dash_speed) < 0.01,
		"tumble moves at 10 m/s (%.2f)" % player.horizontal_speed())
	Input.action_release("move_forward")
	Input.action_press("move_right")  # steering attempt: must be ignored
	await _secs(0.12)
	_check(player.state == Player.State.DASH and absf(player.velocity.x) < 0.01, "can't steer during a tumble")
	Input.action_release("move_right")
	Input.action_press("move_forward")  # hold the tumble's direction so the jump redirects along it
	await _tap("jump")  # ~0.26 s in: buffered, not a cancel
	await _secs(0.03)
	_check(player.state == Player.State.DASH, "jump doesn't cancel a tumble")
	await _wait_for_state(Player.State.AIR, 0.4)
	var travelled := Vector2(start.x, start.z).distance_to(Vector2(player.global_position.x, player.global_position.z))
	var dash_len := player.dash_speed * player.dash_duration
	_check(absf(travelled - dash_len) < 0.5, "tumble covers ≈ %.1f m (%.2f)" % [dash_len, travelled])
	await _secs(0.02)
	var expected_tj := player.dash_speed * (player.jump_keep_ratio + player.jump_redirect_ratio)
	_check(player.state == Player.State.AIR and player.velocity.y > 0.0 and player.horizontal_speed() > expected_tj - 0.6,
		"buffered jump fires as the tumble ends, keeping its speed (%.2f)" % player.horizontal_speed())
	Input.action_release("move_forward")
	await _wait_for_state(Player.State.GROUND, 2.0)
	await _secs(0.5)

	# Speed cap: nothing exceeds 10 m/s horizontally.
	player.teleport(Vector3(0, 8, 0))
	player.velocity = Vector3(30, 0, 0)
	await _secs(0.03)
	_check(player.horizontal_speed() <= player.max_horizontal_speed + 0.001,
		"horizontal speed capped at 10 m/s (%.2f)" % player.horizontal_speed())
	await _wait_for_state(Player.State.GROUND, 2.0)

	# Double-tap dash
	player.teleport(Vector3(0, 1, 0))
	await _secs(0.5)
	await _tap("move_right")
	await _secs(0.05)
	await _tap("move_right")
	await _secs(0.033)
	_check(player.state == Player.State.DASH and player.velocity.x > 9.0, "double-tap dash right")
	await _secs(0.667)

	# Unlimited air dashes (original rule): dash left, then right, while airborne.
	# Start high so both dashes are certainly in the air.
	player.teleport(Vector3(0, 12, 0))
	await _secs(0.033)
	Input.action_press("move_left")
	await _tap("dash")
	await _secs(0.017)  # simulated presses register one tick late; keep the direction held
	Input.action_release("move_left")
	await _secs(0.017)
	var left_ok := player.state == Player.State.DASH and player.velocity.x < -9.0
	await _secs(player.dash_duration + 0.02)
	Input.action_press("move_right")
	await _tap("dash")
	await _secs(0.017)
	Input.action_release("move_right")
	await _secs(0.017)
	_check(left_ok and player.state == Player.State.DASH and player.velocity.x > 9.0
		and not player.is_on_floor(), "air dash left then right without landing")
	await _secs(0.133)
	_check(player.velocity.y < -2.0 and not player.is_on_floor(),
		"air dash falls under gravity, no hovering (vy %.2f)" % player.velocity.y)
	await _secs(1.5)

	# A normal jump fits a tumble left and then a tumble right before landing.
	player.teleport(Vector3(0, 0.05, 0))
	await _secs(0.3)
	await _tap("jump")
	await _secs(0.04)
	Input.action_press("move_left")
	await _tap("dash")
	await _secs(0.02)
	Input.action_release("move_left")
	var first_left := player.state == Player.State.DASH and player.velocity.x < -9.0
	await _secs(player.dash_duration - 0.15)  # press the next one a bit early: buffered
	Input.action_press("move_right")
	await _tap("dash")
	await _secs(0.2)
	Input.action_release("move_right")
	_check(first_left and player.state == Player.State.DASH and player.velocity.x > 9.0
		and player.global_position.y > 0.3,
		"one jump: tumble left, then right, before landing (y %.2f, state %s)" % [player.global_position.y, _state()])
	await _wait_for_state(Player.State.GROUND, 2.0)
	await _secs(0.3)

	# --- Item 2: input timing ---
	_check(Engine.physics_ticks_per_second == 120, "physics runs at 120 Hz")

	# Two full taps inside a single tick still count as a double-tap.
	player.teleport(Vector3(0, 0.05, 0))
	await _secs(0.3)
	_send("move_right", true)
	_send("move_right", false)
	_send("move_right", true)
	_send("move_right", false)
	await _secs(0.03)
	_check(player.state == Player.State.DASH and player.velocity.x > 9.0, "double-tap inside one tick is never lost")
	await _secs(0.6)

	# Two taps too far apart are not a double-tap.
	await _tap("move_right")
	await _secs(0.3)
	await _tap("move_right")
	await _secs(0.03)
	_check(player.state != Player.State.DASH, "taps 0.3 s apart don't dash")
	await _secs(0.4)

	# Jump pressed ~0.2 s before landing still jumps on landing (0.3 s buffer).
	player.teleport(Vector3(0, 3.0, 0))
	await _secs(0.3)
	await _tap("jump")
	await _secs(0.35)
	_check(player.state == Player.State.AIR and player.velocity.y > 0.0,
		"early jump press fires on landing (state %s, vy %.2f)" % [_state(), player.velocity.y])
	await _wait_for_state(Player.State.GROUND, 2.0)
	await _secs(0.2)

	# Dash pressed just before the current dash ends fires right after it.
	Input.action_press("move_forward")
	await _tap("dash")
	await _secs(player.dash_duration - 0.06)
	Input.action_release("move_forward")
	Input.action_press("move_left")
	await _tap("dash")
	await _secs(0.08)
	_check(player.state == Player.State.DASH and player.velocity.x < -9.0,
		"dash pressed during a dash chains into the next one (vel %s)" % player.velocity)
	Input.action_release("move_left")
	await _wait_for_state(Player.State.GROUND, 2.0)
	await _secs(0.3)

	# --- Walls (reference rules: you press Space to start, they end in a jump-off) ---

	# Side wall run: on the ground beside the lane wall (face at x = -19.7),
	# turned 35° toward it, running along it (-Z), then Space.
	player.rotation.y = deg_to_rad(35.0)
	player.teleport(Vector3(-19.0, 0.05, -6.0))
	await _secs(0.167)
	Input.action_press("move_forward")
	await _secs(0.167)
	await _tap("jump")
	await _secs(0.05)
	_check(player.state == Player.State.WALL_RUN, "wall run starts with Space at ~35° (state %s)" % _state())
	await _secs(0.333)
	_check(player.state == Player.State.WALL_RUN and player.velocity.z < -6.0 and absf(player.velocity.x) < 1.5,
		"wall run moves along the wall (vel %s)" % player.velocity)
	var off := await _wait_for_state(Player.State.AIR, 1.0)
	_check(off and player.velocity.x > 5.0 and player.velocity.y > 10.0,
		"wall run ends with an automatic jump-off away from the wall (vel %s)" % player.velocity)
	await _tap("dash")
	await _secs(0.033)
	_check(player.state != Player.State.DASH, "no dash after a wall jump-off until landing")
	Input.action_release("move_forward")
	await _wait_for_state(Player.State.GROUND, 3.333)

	# Bumping a wall mid-air does NOT start a wall run by itself.
	player.teleport(Vector3(-19.0, 3.0, -6.0))
	player.velocity = Vector3(-3.0, 2.0, -5.0)
	await _secs(0.333)
	_check(player.state == Player.State.AIR, "touching a wall in the air without Space doesn't wall-run")
	await _wait_for_state(Player.State.GROUND, 3.333)

	# Wall walk: run straight at the tall climb wall (face at z = -19.7), Space, let go → backflip.
	player.rotation.y = 0.0
	player.teleport(Vector3(30, 0.05, -18.6))
	await _secs(0.167)
	Input.action_press("move_forward")
	await _secs(0.2)
	await _tap("jump")
	await _secs(0.05)
	_check(player.state == Player.State.WALL_WALK and player.velocity.y > 2.0, "wall walk starts (state %s)" % _state())
	Input.action_release("move_forward")
	off = await _wait_for_state(Player.State.AIR, 1.333)
	_check(off and player.velocity.z > 2.0 and player.velocity.y > 10.0,
		"wall walk ends in a backflip away from the wall (vel %s)" % player.velocity)
	await _wait_for_state(Player.State.GROUND, 3.333)

	# Wall walk onto a 3 m ledge (front face at z = -3), holding W the whole time.
	player.teleport(Vector3(38, 0.05, -1.2))
	await _secs(0.167)
	Input.action_press("move_forward")
	await _secs(0.233)
	await _tap("jump")
	var landed := await _wait_for_state(Player.State.GROUND, 3.333, 0.167)
	_check(landed and player.global_position.y > 2.9,
		"wall walk + hold W pops you onto a 3 m ledge (y %.2f)" % player.global_position.y)
	Input.action_release("move_forward")

	# Wall climb (any wall): run up → flip → slash cancels it → holding W you
	# stand against the wall → Space runs up again, higher. 12 m outer wall, face z = -59.5.
	player.rotation.y = 0.0
	player.teleport(Vector3(0, 0.05, -57.0))
	await _secs(0.167)
	Input.action_press("move_forward")
	await _secs(0.25)
	await _tap("jump")
	var off2 := await _wait_for_state(Player.State.AIR, 1.0)
	await _secs(0.05)
	await _tap("attack")  # cancel the backflip
	var stood := await _wait_for_state(Player.State.WALL_STAND, 1.0)
	var stand_y := player.global_position.y
	_check(off2 and stood and stand_y > 6.0,
		"climb: slash after the flip, then stand on the wall (state %s, y %.1f)" % [_state(), stand_y])
	await _secs(0.3)
	_check(player.state == Player.State.WALL_STAND and absf(player.velocity.y) < 0.01,
		"climb: standing holds you in place")
	await _tap("jump")
	await _secs(0.05)
	_check(player.state == Player.State.WALL_WALK, "climb: Space from the stand runs up again (%s)" % _state())
	var on_top := await _wait_for_state(Player.State.GROUND, 3.0)
	_check(on_top and player.global_position.y > 11.9,
		"climb: the second run-up gets you onto the 12 m wall (y %.1f)" % player.global_position.y)
	Input.action_release("move_forward")
	await _wait_for_state(Player.State.GROUND, 4.0)

	# Dash climb (user's clip): jump → dash into the wall → Space bounces off at
	# once (the dash stops on head-on contact) → slash cancels the flip → dash
	# into the wall again → … Each cycle climbs.
	player.rotation.y = 0.0
	player.teleport(Vector3(0, 0.05, -57.0))
	await _secs(0.3)
	await _tap("jump")
	await _secs(0.1)
	var heights: Array[float] = []
	var cancelled := 0
	for cycle in 2:
		Input.action_press("move_forward")
		await _tap("dash")
		await _secs(0.3)
		_check(player.state != Player.State.DASH, "dash climb %d: the dash stops at the wall (%s)" % [cycle + 1, _state()])
		await _tap("jump")
		await _secs(0.05)
		var flipping: bool = player.wall_jump_lock and player.visual._flip_t >= 0.0
		await _tap("attack")
		await _secs(0.05)
		if flipping and not player.wall_jump_lock and player.visual._flip_t < 0.0:
			cancelled += 1
		await _secs(0.15)
		heights.append(player.global_position.y)
		Input.action_release("move_forward")
	_check(cancelled == 2, "dash climb: every backflip is cancelled by the slash (%d/2)" % cancelled)
	_check(heights[1] > heights[0] + 2.5, "dash climb: each cycle climbs (%s)" % [heights])
	await _wait_for_state(Player.State.GROUND, 4.0)

	# Key log (playtest): the click lands a few frames BEFORE the bounce: same
	# frame (slash processed first), or click first while still flying at the
	# wall. Either way the slash must cancel the flip. A slash long before the
	# bounce doesn't: that flip plays.
	for case in [["same frame", 0.0, true], ["click 0.07 s first", 0.07, true]]:
		player.rotation.y = 0.0
		player.teleport(Vector3(0, 0.05, -57.0))
		await _secs(0.3)
		await _tap("jump")
		await _secs(0.1)
		Input.action_press("move_forward")
		await _tap("dash")
		await _secs(0.3)
		if case[1] == 0.0:
			_send("attack", true)
			_send("jump", true)
			await physics_frame
			_send("attack", false)
			_send("jump", false)
		else:
			await _tap("attack")
			await _secs(case[1])
			await _tap("jump")
		await _secs(0.05)
		var bounced: bool = player._clock - player._last_bounce_time < 0.2
		var flip_gone: bool = not player.wall_jump_lock and player.visual._flip_t < 0.0
		_check(bounced and flip_gone == case[2], "slash then bounce, %s: bounced %s, flip cancelled %s" % [case[0], bounced, flip_gone])
		Input.action_release("move_forward")
		await _wait_for_state(Player.State.GROUND, 4.0)

	# Control: a slash 0.3 s old (past the 0.2 s grace) leaves the flip alone.
	player.teleport(Vector3(0, 0.05, -58.9))
	await _secs(0.3)
	await _tap("jump")
	await _secs(0.1)
	await _tap("attack")
	await _secs(0.3)
	player.velocity.z = -6.0
	await _secs(0.05)
	await _tap("jump")
	await _secs(0.05)
	var old_bounced: bool = player._clock - player._last_bounce_time < 0.2
	_check(old_bounced and player.wall_jump_lock and player.visual._flip_t >= 0.0,
		"slash 0.3 s before the bounce: the flip plays (bounced %s, lock %s)" % [old_bounced, player.wall_jump_lock])
	await _wait_for_state(Player.State.GROUND, 4.0)

	# Without the slash, the flip plays out: no wall stand, you fall back down.
	player.teleport(Vector3(0, 0.05, -57.0))
	await _secs(0.167)
	Input.action_press("move_forward")
	await _secs(0.25)
	await _tap("jump")
	var saw_stand := false
	for k in 360:
		await physics_frame
		saw_stand = saw_stand or player.state == Player.State.WALL_STAND
		if player.state == Player.State.GROUND and k > 30:
			break
	_check(not saw_stand and player.state == Player.State.GROUND, "no slash, no wall stand: back on the ground")
	Input.action_release("move_forward")

	# Wall bounce: Space just after touching a wall mid-air.
	player.teleport(Vector3(30, 3.0, -18.8))
	player.velocity = Vector3(0, 0, -5)
	await _secs(0.133)
	await _tap("jump")
	await _secs(0.033)
	_check(player.state == Player.State.AIR and player.velocity.y > 12.0 and player.velocity.z > 2.0,
		"wall bounce: up and away (vel %s)" % player.velocity)
	await _wait_for_state(Player.State.GROUND, 3.333)

	finish()
