extends "res://tests/harness.gd"
## Headless combat tests: cancel table, slash, guard, techs.
## Run: godot --headless --path . -s tests/combat_test.gd

var dummy: TrainingDummy


func _run() -> void:
	setup_world()
	dummy = TrainingDummy.new()
	dummy.refill_delay = 1000.0
	root.add_child(dummy)

	await _item7_cancel_table()
	await _item8_slash_and_guard()
	await _item9_k_style()
	await _item10_butterfly()
	await _item11_charge_massive_uppercut()
	await _item12_guns()
	await _two_shotguns()
	await _half_step()
	finish()


# --- Item 7 -------------------------------------------------------------------

func _item7_cancel_table() -> void:
	var b := func(input: StringName, states: Array) -> bool: return Moves.blocked(input, states)
	_check(not b.call(&"slash", [&"tumble"]), "flow: a slash interrupts a tumble (K-style)")
	_check(not b.call(&"guard", [&"slash1"]), "flow: guard interrupts a slash")
	_check(b.call(&"dash", [&"guard"]) and not b.call(&"dash", [&"guard_end"]),
		"flow: dash waits while guarding, goes as soon as the guard is released")
	_check(not b.call(&"dash", [&"jump_slash"]), "flow: dash interrupts a jump slash (light step)")
	_check(not b.call(&"switch", [&"jump_slash"]) and b.call(&"switch", [&"slash1"]),
		"flow: switch interrupts an air slash (slash shot), not a ground slash")
	_check(not b.call(&"switch", [&"tumble"]), "flow: switch goes through mid-dash (ref: no tumble check)")
	_check(not b.call(&"switch", [&"slash_return"]), "flow: switch cuts a ground slash's recovery (footage)")
	_check(b.call(&"slash", [&"guard_end"]) and not b.call(&"dash", [&"guard_end"]),
		"flow: no slash while the guard lowers (ref), but a dash is fine")
	_check(not b.call(&"dash", [&"shoot"]) and not b.call(&"dash", [&"reload"]), "flow: guns never block the dash")
	_check(b.call(&"shoot", [&"switch"]), "flow: no shooting while drawing")


# --- Item 8 -------------------------------------------------------------------

func _reset(dummy_at := Vector3(0, 0.1, -1.8)) -> void:
	player.rotation.y = 0.0
	player.teleport(Vector3(0, 0.05, 0))
	dummy.global_position = dummy_at
	dummy.velocity = Vector3.ZERO
	await _secs(0.4)
	dummy.health = dummy.max_health
	dummy.hits_taken = 0


func _item8_slash_and_guard() -> void:
	# Ground slash: freezes you and hits what's in front after its hit time.
	await _reset()
	Input.action_press("move_forward")
	await _secs(0.1)
	await _tap("attack")
	await _secs(0.03)
	_check(player.combat.action == &"slash1", "LMB starts slash 1 (action %s)" % player.combat.action)
	_check(player.horizontal_speed() < 0.01, "slashing freezes movement (speed %.2f)" % player.horizontal_speed())
	await _secs(0.12)
	_check(dummy.hits_taken == 1 and dummy.health == dummy.max_health - 10,
		"slash 1 hits the dummy for 10 (hits %d, hp %d)" % [dummy.hits_taken, dummy.health])
	Input.action_release("move_forward")
	await _wait_combat_idle(1.0)

	# Mashing LMB (how players do it): full combo, then recovery, then idle.
	await _reset()
	var seen := {}
	for i in 12:  # ~1.3 s of clicks: one full combo (1.8 s) and no second one
		await _tap("attack")
		for k in 12:
			await physics_frame
			seen[player.combat.action] = true
	_check(seen.has(&"slash1") and seen.has(&"slash2") and seen.has(&"slash3") and seen.has(&"slash4"),
		"four presses chain slash 1→4 (%s)" % [seen.keys()])
	var idle := await _wait_combat_idle(1.5)
	_check(idle and dummy.hits_taken == 4, "combo ends in recovery, then idle; 4 hits landed (%d)" % dummy.hits_taken)

	# A slash ends a tumble (K-style step 1).
	await _reset(Vector3(0, 0.1, -12))
	await _tap("dash")
	await _secs(0.15)
	_check(player.state == Player.State.DASH, "tumbling")
	await _tap("attack")
	await _secs(0.02)
	_check(player.state != Player.State.DASH and player.combat.action == &"slash1",
		"slash cancels the tumble (state %s, action %s)" % [_state(), player.combat.action])
	await _wait_combat_idle(1.0)

	# Guard: slash, then RMB within 0.1 s while holding LMB. No damage from the cancelled slash.
	await _reset()
	_send("attack", true)
	await _secs(0.05)
	_send("secondary", true)
	await _secs(0.03)
	_check(player.combat.action == &"guard", "slash → RMB within 0.1 s = guard (action %s)" % player.combat.action)
	await _secs(0.3)
	_check(dummy.hits_taken == 0, "a slash cancelled before its hit does no damage (hits %d)" % dummy.hits_taken)
	_send("secondary", false)
	await _secs(0.02)
	_check(player.combat.action == &"guard_end", "releasing ends the guard")
	_send("attack", false)
	await _wait_combat_idle(0.5)

	# Too late: RMB 0.2 s after the slash doesn't guard.
	await _reset()
	_send("attack", true)
	await _secs(0.2)
	_send("secondary", true)
	await _secs(0.03)
	_check(player.combat.action != &"guard", "RMB 0.2 s after a slash doesn't guard")
	_send("secondary", false)
	_send("attack", false)
	await _wait_combat_idle(1.0)

	# Guard key: walk and guard at the same time.
	await _reset()
	_send("guard", true)
	await _secs(0.05)
	Input.action_press("move_forward")
	await _secs(0.3)
	_check(player.combat.action == &"guard" and player.horizontal_speed() > 4.0,
		"E guards, and you can walk while guarding (speed %.2f)" % player.horizontal_speed())
	Input.action_release("move_forward")
	_send("guard", false)
	await _wait_combat_idle(0.5)

	# Jump slash: airborne, no freeze.
	await _reset(Vector3(0, 0.1, -12))
	await _tap("jump")
	await _secs(0.12)
	await _tap("attack")
	await _secs(0.03)
	var vy1 := player.velocity.y
	await _secs(0.05)
	_check(player.combat.action == &"jump_slash" and player.velocity.y < vy1,
		"airborne slash = jump slash, gravity still applies (action %s)" % player.combat.action)
	await _wait_for_state(Player.State.GROUND, 2.0)
	await _wait_combat_idle(1.0)


# --- Item 9: K-style ---------------------------------------------------------

## One K-style step: tumble toward `dir`, slash after `slash_after` s, RMB 0.04 s
## later (holding LMB), release. Returns true if the tumble, slash and guard all happened.
func _k_step(dir: String, slash_after := 0.1) -> bool:
	Input.action_press(dir)
	await _tap("dash")
	await _secs(0.02)
	Input.action_release(dir)
	var dashed := player.state == Player.State.DASH
	await _secs(slash_after)
	_send("attack", true)
	await _secs(0.02)
	var slashed := player.state != Player.State.DASH and player.combat.action != &""
	await _secs(0.02)
	_send("secondary", true)
	await _secs(0.02)
	var guarded := player.combat.action == &"guard"
	_send("secondary", false)
	_send("attack", false)
	return dashed and slashed and guarded


func _item9_k_style() -> void:
	# Ground: 6 alternating tumbles, each cancelled by slash → guard.
	await _reset(Vector3(0, 0.1, -30))
	var start := player.now()
	var ok := true
	var xs: Array[float] = []
	for i in 6:
		ok = ok and await _k_step("move_left" if i % 2 == 0 else "move_right")
		xs.append(player.global_position.x)
		await _secs(0.1)  # guard_end (0.08 s); the next dash press is buffered anyway
	var per_cycle := (player.now() - start) / 6.0
	_check(ok, "ground K-style: 6 tumble → slash → guard cycles all chain")
	_check(per_cycle < player.dash_duration,
		"K-style cycles (%.2f s) are faster than plain tumbles (%.2f s)" % [per_cycle, player.dash_duration])
	_check(xs[0] < xs[1] and xs[1] > xs[2], "it zigzags left/right (x: %s)" % [xs])
	await _wait_combat_idle(1.0)

	# Air: in ONE jump, tumble left → jump slash → guard → tumble right.
	await _reset(Vector3(0, 0.1, -30))
	await _tap("jump")
	await _secs(0.04)
	Input.action_press("move_left")
	await _tap("dash")
	await _secs(0.02)
	Input.action_release("move_left")
	await _secs(0.08)
	_send("attack", true)
	await _secs(0.02)
	var air_slash := player.combat.action == &"jump_slash"
	_send("secondary", true)  # pressed together-ish with LMB → guard
	await _secs(0.02)
	var air_guard := player.combat.action == &"guard"
	_send("secondary", false)
	_send("attack", false)
	Input.action_press("move_right")
	await _tap("dash")
	await _secs(0.15)
	Input.action_release("move_right")
	_check(air_slash and air_guard and player.state == Player.State.DASH and player.velocity.x > 8.0
		and not player.is_on_floor(),
		"air K-style: left → jump slash → guard → right in one jump (slash %s, guard %s, state %s)"
		% [air_slash, air_guard, _state()])
	# …and again as soon as the guard has lowered: no jump slash cooldown (ref only times guns).
	await _wait_combat_idle(0.5)
	_send("attack", true)
	await _secs(0.02)
	var air_slash2 := player.combat.action == &"jump_slash"
	_send("secondary", true)
	await _secs(0.02)
	var air_guard2 := player.combat.action == &"guard"
	_send("secondary", false)
	_send("attack", false)
	Input.action_press("move_left")
	await _tap("dash")  # pressed during guard_end: buffered, fires when it ends
	await _secs(0.12)
	Input.action_release("move_left")
	_check(air_slash2 and air_guard2 and player.state == Player.State.DASH and player.velocity.x < -8.0,
		"air K-style chains again in the same jump: right → jump slash → guard → left (slash %s, guard %s, state %s, h %.2f)"
		% [air_slash2, air_guard2, _state(), player.height_above_floor()])
	await _wait_for_state(Player.State.GROUND, 2.0)
	await _wait_combat_idle(1.0)

	# Mistimed: RMB too late (0.25 s) → no guard → the next tumble waits.
	await _reset(Vector3(0, 0.1, -30))
	Input.action_press("move_left")
	await _tap("dash")
	await _secs(0.02)
	Input.action_release("move_left")
	await _secs(0.1)
	await _tap("attack")
	await _secs(0.25)
	await _tap("secondary")
	Input.action_press("move_right")
	await _tap("dash")
	await _secs(0.03)
	Input.action_release("move_right")
	_check(player.state != Player.State.DASH, "mistimed K-style drops the chain (state %s, action %s)"
		% [_state(), player.combat.action])
	await _wait_combat_idle(1.5)


# --- Item 10: butterfly --------------------------------------------------------

func _item10_butterfly() -> void:
	# Ground: slash → guard within 0.1 s erases the hit (ref; the K-style cancel).
	await _reset()
	_send("attack", true)
	await _secs(0.05)
	_send("secondary", true)
	await _secs(0.2)
	_send("secondary", false)
	_send("attack", false)
	_check(dummy.hits_taken == 0, "ground: slash → guard erases the hit (hits %d)" % dummy.hits_taken)
	await _wait_combat_idle(1.0)

	# Footage: Shift ~0.07 s after the click = the sword only loops, no hit;
	# Shift ~0.14 s after = the swing lands, then the guard cuts the recovery.
	for case in [[0.07, 0], [0.14, 1]]:
		await _reset()
		_send("attack", true)
		await _secs(case[0])
		_send("attack", false)
		_send("guard", true)
		await _secs(0.03)
		var guarding: bool = player.combat.action == &"guard"
		_send("guard", false)
		await _secs(0.1)
		_check(guarding and dummy.hits_taken == case[1],
			"ground: Shift %.2f s after the click guards, hits %d (got %d, guard %s)" % [case[0], case[1], dummy.hits_taken, guarding])
		await _wait_combat_idle(1.0)

	# Air butterfly (guide): jump → slash on the way up → tap guard → land → repeat.
	# Damage goes out on the click frame, so the guard right after doesn't erase it.
	var hits := 0
	var guards := 0
	for i in 3:
		await _reset()
		await _tap("jump")
		await _secs(0.06)
		await _bf_slash_guard()
		guards += int(_last_guarded)
		hits += dummy.hits_taken
		await _wait_for_state(Player.State.GROUND, 1.5)
	_check(hits == 3 and guards == 3,
		"air butterfly: 3 × (jump → slash → tap guard), every slash hits (hits %d, guards %d)" % [hits, guards])

	# Double butterfly (guide): jump → slash → guard → slash → guard, two hits in one jump.
	await _reset()
	await _tap("jump")
	await _secs(0.04)
	await _bf_slash_guard()
	var first := dummy.hits_taken
	dummy.global_position = Vector3(0, player.global_position.y, -1.8)
	dummy.velocity = Vector3.ZERO
	await _wait_combat_idle(0.5)  # (ref) no slash until the guard has lowered
	await _bf_slash_guard()
	_check(first == 1 and dummy.hits_taken == 2 and not player.is_on_floor(),
		"double butterfly: two hits in one jump (hits %d, airborne %s)" % [dummy.hits_taken, not player.is_on_floor()])
	await _wait_for_state(Player.State.GROUND, 1.5)
	await _wait_combat_idle(1.0)

	# Slash shot (guide): jump → hold LMB (slash) → 2 → the shotgun fires on its own.
	await _reset()
	await _tap("jump")
	await _secs(0.05)
	_send("attack", true)
	await _secs(0.02)
	var slashed := player.combat.action == &"jump_slash"
	var ammo: int = player.combat.loadout[1].ammo
	await _tap("weapon_2")
	await _secs(Moves.timing(&"switch")["duration"] + 0.1)
	_send("attack", false)
	_check(slashed and dummy.hits_taken == 1 and player.combat.loadout[1].ammo == ammo - 1,
		"slash shot: air slash hits, switch goes through, held LMB fires the shotgun (hits %d, ammo %d→%d)"
		% [dummy.hits_taken, ammo, player.combat.loadout[1].ammo])
	await _wait_for_state(Player.State.GROUND, 1.5)
	await _tap("weapon_1")
	await _wait_combat_idle(1.0)

	# Slash shot WITH a dash: jump → dash → slash → 2 → shot, three ways of pressing.
	for style: String in ["hold LMB", "click again after the draw", "2 pressed during the dash"]:
		var r: Array = await _slash_shot_with_dash(style)
		# 2 pressed during the dash now switches at once (the dash carries on),
		# so the click is a shot, not a slash.
		var want_slash := style != "2 pressed during the dash"
		_check(r[0] == want_slash and r[1], "slash shot (jump → dash → slash → 2 → shot), %s (slashed %s, shot %s)"
			% [style, r[0], r[1]])

	# Light step (guide): jump → dash → slash → dash. Dash interrupts the jump slash.
	await _reset()
	await _tap("jump")
	await _secs(0.04)
	await _dash_dir("move_left")
	await _secs(0.05)
	await _tap("attack")
	await _secs(0.03)
	var ls_slash := player.combat.action == &"jump_slash"
	await _dash_dir("move_right")
	await _secs(0.03)
	_check(ls_slash and player.state == Player.State.DASH and player.velocity.x > 8.0,
		"light step: jump → dash → slash → dash, no guard needed (slash %s, state %s)" % [ls_slash, _state()])
	await _wait_for_state(Player.State.GROUND, 1.5)
	await _wait_combat_idle(1.0)


func _dash_dir(dir: String) -> void:
	Input.action_press(dir)
	await _tap("dash")
	await physics_frame
	Input.action_release(dir)


## Returns [slashed, shot].
func _slash_shot_with_dash(style: String) -> Array:
	var c := player.combat
	await _reset()
	c.loadout[1].ammo = c.loadout[1].magazine
	var ammo: int = c.loadout[1].ammo
	var started: Array[StringName] = []
	var on_start := func(a: StringName) -> void: started.append(a)
	c.action_started.connect(on_start)
	await _tap("jump")
	await _secs(0.04)
	Input.action_press("move_left")
	await _tap("dash")
	if style == "2 pressed during the dash":
		await _secs(0.03)
		await _tap("weapon_2")  # reserved while tumbling
	await _secs(0.05)
	Input.action_release("move_left")
	_send("attack", true)
	await _secs(0.02)
	if style == "click again after the draw":
		_send("attack", false)
	if style != "2 pressed during the dash":
		await _tap("weapon_2")
	if style == "click again after the draw":
		await _secs(Moves.timing(&"switch")["duration"] + 0.02)
		await _tap("attack")
	await _secs(Moves.timing(&"switch")["duration"] + 0.1)
	_send("attack", false)
	var shot := c.loadout[1].ammo == ammo - 1
	var slashed := started.has(&"jump_slash")
	c.action_started.disconnect(on_start)
	await _wait_for_state(Player.State.GROUND, 1.5)
	await _tap("weapon_1")
	await _wait_combat_idle(1.0)
	return [slashed, shot]


var _last_guarded := false


func _bf_slash_guard() -> void:
	_send("attack", true)
	await _secs(0.02)
	_send("guard", true)
	await _secs(0.02)
	_last_guarded = player.combat.action == &"guard"
	_send("guard", false)
	_send("attack", false)
	await _secs(0.02)


# --- Item 11: charge, massives, uppercut ---------------------------------------

func _charge_up() -> void:
	_send("attack", true)
	await _secs(Moves.timing(&"slash1")["duration"] + Moves.CHARGE_TIME + 0.05)
	_send("attack", false)
	await _secs(0.02)


func _item11_charge_massive_uppercut() -> void:
	# Releasing early: no charge.
	await _reset(Vector3(0, 0.1, -30))
	_send("attack", true)
	await _secs(0.5)
	_check(player.combat.action == &"charge", "holding LMB after the first slash charges (action %s)" % player.combat.action)
	await _secs(0.5)
	_send("attack", false)
	await _secs(0.03)
	_check(not player.combat.is_charged() and player.combat.action == &"", "releasing before 1.7 s: no charge")

	# Full charge, then a ground massive hits everything around you.
	await _reset(Vector3(0, 0.1, -30))
	await _charge_up()
	_check(player.combat.is_charged(), "holding ~1.7 s after the first slash: charged")
	dummy.global_position = Vector3(2.0, 0.1, 0.5)  # beside you, not in front
	await _secs(0.3)
	dummy.hits_taken = 0
	await _tap("attack")
	await _secs(0.03)
	_check(player.combat.action == &"charged_slash", "charged + LMB = charged slash (action %s)" % player.combat.action)
	await _secs(0.35)
	_check(dummy.hits_taken == 1 and dummy.last_hit.get("kind") == &"massive" and dummy.velocity.x > 3.0,
		"massive hits all around and knocks the dummy away (hits %d, vx %.1f)" % [dummy.hits_taken, dummy.velocity.x])
	_check(not player.combat.is_charged(), "the massive uses up the charge")
	await _wait_combat_idle(1.5)

	# Air massive: charged, jump, LMB in the air; lasts until landing, then a landing recovery.
	await _reset(Vector3(0, 0.1, -30))
	await _charge_up()
	await _tap("jump")
	await _secs(0.15)
	await _tap("attack")
	await _secs(0.03)
	var in_air := player.combat.action == &"air_massive"
	await _wait_for_state(Player.State.GROUND, 2.0)
	await _secs(0.03)
	_check(in_air and player.combat.action == &"air_massive_land",
		"air massive in the air, then a landing recovery (action %s)" % player.combat.action)
	await _wait_combat_idle(1.0)

	# Uppercut: RMB alone launches the dummy.
	await _reset()
	await _tap("secondary")
	await _secs(0.03)
	_check(player.combat.action == &"uppercut", "RMB alone on the ground = uppercut (action %s)" % player.combat.action)
	await _secs(0.2)
	_check(dummy.hits_taken == 1 and dummy.velocity.y > 5.0, "uppercut launches the dummy (vy %.1f)" % dummy.velocity.y)
	await _wait_combat_idle(1.0)

	# Uppercut out of a tumble.
	await _reset(Vector3(0, 0.1, -30))
	await _tap("dash")
	await _secs(0.15)
	await _tap("secondary")
	await _secs(0.02)
	_check(player.state != Player.State.DASH and player.combat.action == &"uppercut", "uppercut cancels a tumble")
	await _wait_combat_idle(1.0)

	# Guarding a melee hit gives a short counter-charge.
	await _reset(Vector3(0, 0.1, -30))
	_send("guard", true)
	await _secs(0.05)
	player.combat.on_melee_blocked()
	_send("guard", false)
	await _secs(0.02)
	_check(player.combat.is_charged(), "blocking a melee hit: briefly charged (counter)")
	await _secs(Moves.COUNTER_CHARGED_DURATION + 0.1)
	_check(not player.combat.is_charged(), "the counter-charge wears off after 1 s")
	await _wait_combat_idle(1.0)


# --- Item 12: guns, switching, roll ---------------------------------------------

func _item12_guns() -> void:
	var c := player.combat
	await _reset(Vector3(0, 0.1, -5))
	for w in c.loadout:
		w.ammo = w.magazine
	await _tap("weapon_2")
	await _secs(0.02)
	_check(c.weapon().id == &"shotgun" and c.action == &"switch", "2 switches to the shotgun (switch action)")
	await _secs(Moves.timing(&"switch")["duration"] + 0.05)
	_check(c.action == &"", "switch ends after its draw time")

	# Shotgun: 8 pellets, one shot per second even when holding LMB.
	_send("attack", true)
	await _secs(0.5)
	_send("attack", false)
	_check(c.weapon().ammo == 5, "holding LMB 0.5 s fires once (shot delay 1 s) (ammo %d)" % c.weapon().ammo)
	_check(dummy.hits_taken >= 5, "shotgun pellets hit the dummy 5 m away (%d of 8)" % dummy.hits_taken)

	# Switch cancel: right after a shotgun shot, swap to the revolver and fire at once.
	await _secs(0.6)
	await _tap("attack")  # fresh shotgun shot; its 1 s timer starts now
	await _secs(0.02)
	await _tap("weapon_3")  # (ref) reserved until the shot animation ends, then drawn
	await _secs(Moves.timing(&"shoot")["duration"] + Moves.timing(&"switch")["duration"] + 0.03)
	var hits_before := dummy.hits_taken
	await _tap("attack")
	await _secs(0.03)
	_check(c.weapon().id == &"revolver" and dummy.hits_taken == hits_before + 1,
		"switch cancel: the revolver fires right after a shotgun shot")
	# Back to the shotgun: its own 1 s timer still applies.
	await _tap("quick_switch")
	await _secs(0.22)
	_check(c.weapon().id == &"shotgun", "Q quick-switches back to the last weapon")
	var ammo_before := c.weapon().ammo
	await _tap("attack")
	await _secs(0.03)
	_check(c.weapon().ammo == ammo_before, "each gun keeps its own shot timer (no shotgun shot yet)")
	await _secs(1.0)

	# Reload: empty + LMB auto-reloads; switching interrupts it.
	c.weapon().ammo = 0
	_send("attack", true)
	await _secs(0.05)
	_send("attack", false)
	_check(c.action == &"reload", "empty magazine + LMB starts a reload (action %s)" % c.action)
	await _tap("weapon_1")
	await _secs(0.02)
	_check(c.weapon().id == &"sword" and c.loadout[1].ammo == 0, "switching interrupts the reload")
	await _secs(0.3)
	await _tap("weapon_2")
	await _secs(Moves.timing(&"switch")["duration"] + 0.05)
	await _tap("reload")
	await _secs(c.weapon().reload_time + 0.05)
	_check(c.weapon().ammo == c.weapon().magazine, "R reloads a full magazine (ammo %d)" % c.weapon().ammo)

	# Gun out: the dash is a 9 m/s roll.
	await _tap("dash")
	await _secs(0.03)
	_check(player.state == Player.State.DASH and player.dash_is_roll
		and absf(player.horizontal_speed() - 9.0) < 0.01,
		"gun out: dash is a 9 m/s roll (%.2f)" % player.horizontal_speed())
	_check(player.visual._flip_t >= 0.0, "gun out: the body rolls")
	# Shooting while rolling is allowed.
	var ammo_roll := c.weapon().ammo
	await _secs(0.6)
	_check(player.state == Player.State.DASH, "gun roll lasts longer than a sword dash (0.75 s, footage)")
	await _secs(0.4)
	await _tap("attack")
	await _secs(0.03)
	_check(c.weapon().ammo == ammo_roll - 1, "shooting works right after / during a roll")
	await _tap("weapon_1")
	await _secs(Moves.timing(&"switch")["duration"] + 0.05)
	await _tap("dash")
	await _secs(0.03)
	_check(not player.dash_is_roll and absf(player.horizontal_speed() - 10.0) < 0.01,
		"sword out: dash is a 10 m/s dash")
	await _secs(0.1)
	var up := player.visual.global_basis.y
	_check(player.visual._flip_t < 0.0 and up.y > 0.7 and up.y < 0.97,
		"sword out: no roll, body leans into the dash (up.y %.2f)" % up.y)
	await _secs(0.6)


func _wait_combat_idle(max_secs: float) -> bool:
	var t := 0.0
	while t < max_secs:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if player.combat.action == &"":
			return true
	return false


## Loadout menu option: sword + two shotguns. Hold LMB, alternate 2/3: each
## shotgun has its own ammo and shot timer, so shots come every ~0.6 s
## (footage: 0.53-0.67 s) instead of the 1 s single-gun delay.
func _two_shotguns() -> void:
	var c := player.combat
	var w: Array[Weapon] = [Weapon.sword(), Weapon.shotgun(), Weapon.shotgun()]
	c.set_loadout(w)
	await _wait_combat_idle(0.5)
	_check(c.weapon().kind == Weapon.Kind.SWORD and c.loadout[1] != c.loadout[2],
		"two shotguns: sword in hand, two separate shotguns")
	var shots: Array[float] = []
	var count := func(_a: Vector3, _b: Vector3, _h: bool) -> void:
		if shots.is_empty() or player.now() - shots[-1] > 0.05:
			shots.append(player.now())
	c.shot_fired.connect(count)
	_send("attack", true)
	for k in 5:
		await _tap("weapon_2" if k % 2 == 0 else "weapon_3")
		var t := 0.0
		var n := shots.size()
		while shots.size() == n and t < 1.5:
			await physics_frame
			t += 1.0 / Engine.physics_ticks_per_second
	_send("attack", false)
	c.shot_fired.disconnect(count)
	var gaps: Array[float] = []
	for i in range(1, shots.size()):
		gaps.append(snappedf(shots[i] - shots[i - 1], 0.01))
	_check(shots.size() == 5 and gaps.max() < 0.75,
		"two shotguns: held LMB + alternating switches fire every ~0.6 s (gaps %s)" % [gaps])
	_check(c.loadout[1].ammo == 3 and c.loadout[2].ammo == 4,
		"two shotguns: separate ammo (%d, %d)" % [c.loadout[1].ammo, c.loadout[2].ammo])
	var std: Array[Weapon] = [Weapon.sword(), Weapon.shotgun(), Weapon.revolver()]
	c.set_loadout(std)


## Half step (footage + user tests): sword dash left → 2 mid-dash (the gun comes
## out, the dash carries on) → dash right while the gun is still drawn = a
## sword dash, not a roll. Switch from standing → dash during the draw = roll.
## A dash pressed during a ground slash is lost.
func _half_step() -> void:
	var c := player.combat
	await _reset()
	Input.action_press("move_left")
	await _tap("dash")
	await _secs(0.1)
	Input.action_release("move_left")
	await _tap("weapon_2")
	await _secs(0.02)
	_check(c.weapon().kind == Weapon.Kind.GUN and player.state == Player.State.DASH and not player.dash_is_roll,
		"half step: 2 mid-dash draws the gun, the sword dash carries on (%s, roll %s)" % [_state(), player.dash_is_roll])
	await _secs(0.12)
	Input.action_press("move_right")
	await _tap("dash")  # buffered until the first dash ends, still inside the draw
	Input.action_release("move_right")
	var t := 0.0
	while not (player.state == Player.State.DASH and player.dash_dir().x > 0.5) and t < 0.5:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
	_check(player.dash_dir().x > 0.5 and not player.dash_is_roll,
		"half step: the dash back right is a sword dash (roll %s)" % player.dash_is_roll)
	await _wait_combat_idle(1.0)
	await _tap("weapon_1")
	await _wait_combat_idle(1.0)

	# Window: the second dash 0.40 s after the switch (past the 0.35 s draw) is
	# still a sword dash; 0.55 s after, a roll.
	for case in [[0.40, false], [0.55, true]]:
		Input.action_press("move_left")
		await _tap("dash")
		await _secs(0.25)
		Input.action_release("move_left")
		await _tap("weapon_2")
		await _secs(case[0] - 0.05)
		Input.action_press("move_right")
		await _tap("dash")
		await _secs(0.05)
		Input.action_release("move_right")
		_check(player.state == Player.State.DASH and player.dash_is_roll == case[1],
			"half step, second dash %.2f s after the switch: %s (%s, roll %s)"
			% [case[0], "roll" if case[1] else "sword dash", _state(), player.dash_is_roll])
		await _wait_combat_idle(1.5)
		await _tap("weapon_1")
		await _wait_combat_idle(1.0)

	# Control: switch from standing, dash during the draw → roll.
	await _tap("weapon_2")
	await _secs(0.1)
	Input.action_press("move_left")
	await _tap("dash")
	await _secs(0.05)
	Input.action_release("move_left")
	_check(player.state == Player.State.DASH and player.dash_is_roll,
		"switch from standing, dash during the draw: a roll (%s, roll %s)" % [_state(), player.dash_is_roll])
	await _wait_combat_idle(1.5)
	await _tap("weapon_1")
	await _wait_combat_idle(1.0)

	# A dash pressed during a ground slash is lost: no dash after the slash.
	await _tap("attack")
	await _secs(0.25)
	Input.action_press("move_left")
	await _tap("dash")
	Input.action_release("move_left")
	var dashed := false
	for k in int(0.6 * Engine.physics_ticks_per_second):
		await physics_frame
		dashed = dashed or player.state == Player.State.DASH
	_check(not dashed, "dash pressed during a ground slash: lost, no dash after it")
	await _wait_combat_idle(1.0)
