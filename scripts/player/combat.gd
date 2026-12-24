class_name PlayerCombat
extends Node
## Combat layer: the current action (slash, guard, …), weapons, and hits.
## Timings and what-blocks-what come from Moves (scripts/player/moves.gd):
## every input asks "is anything I'm busy with blocking this?" and, if not,
## starts and interrupts the current action. Movement (player.gd) asks the same
## for dash and jump.

signal action_started(action: StringName)
signal action_ended(action: StringName)
signal hit_landed(target: Node, info: Dictionary)
signal weapon_changed(weapon: Weapon)
## A gun shot (one per pellet): for tracers and impact effects.
signal shot_fired(from: Vector3, to: Vector3, hit: bool)

var player: Player
## Current action ("" = none). See Moves.ACTIONS for the list.
var action: StringName = &""
var action_time := 0.0
## Ground combo step, 1..4 while slashing.
var combo := 0
var loadout: Array[Weapon] = [Weapon.sword(), Weapon.shotgun(), Weapon.revolver()]
var slot := 0
## Charged (next slash is a massive) until this simulation time.
var charged_until := -INF

var _held := {"attack": false, "secondary": false, "guard": false}
## Buffered presses (cleared when used).
var _pressed_at := {"attack": -INF, "secondary": -INF, "guard": -INF}
## When each button last went down (never cleared; for "pressed together").
var _down_at := {"attack": -INF, "secondary": -INF, "guard": -INF}
## Buttons pressed since the last tick.
var _fresh := {}
var _first_slash_at := -INF
var _uppercut_at := -INF
var _guard_by_key := false
var _hit_done := false
## Committed hits waiting to land (ref: delayed hits survive an interrupt).
var _pending_hits: Array[Dictionary] = []
var _enter_charge := false
var info_massive_targets: Array[Object] = []
## (ref) each weapon has its own shot timer, so switching skips the delay.
var _next_shot_at: Array[float] = []
var _last_slot := 0
var _switch_request := -1
var _switched_mid_sword_dash := false
var _switched_at := -INF
var _reload_request := false
var _rng := RandomNumberGenerator.new()



func _ready() -> void:
	_next_shot_at.resize(loadout.size())
	_next_shot_at.fill(-INF)
	_rng.seed = 12345


func weapon() -> Weapon:
	return loadout[slot]


## The weapon that decides how you move (dash or roll). Half step (footage):
## sword dash → switch to a gun DURING the dash → dash again within
## Moves.HALF_STEP_WINDOW of the switch = another sword dash. A switch from standing still, then
## a dash during the draw, is a normal roll (user test).
func movement_weapon() -> Weapon:
	if _switched_mid_sword_dash and player.now() - _switched_at <= Moves.HALF_STEP_WINDOW \
			and loadout[_last_slot].kind == Weapon.Kind.SWORD:
		return loadout[_last_slot]
	return weapon()


## Replace the weapons carried (slot 0 in hand). Each weapon keeps its own
## ammo and shot timer, so two of the same gun can be switch-shot.
func set_loadout(weapons: Array[Weapon]) -> void:
	_end()
	loadout = weapons
	slot = 0
	_last_slot = 0
	_switch_request = -1
	_next_shot_at.resize(loadout.size())
	_next_shot_at.fill(-INF)
	weapon_changed.emit(weapon())


func is_charged() -> bool:
	return player.now() < charged_until


# --- Queries used by movement ------------------------------------------------

func freezes() -> bool:
	return Moves.flag(action, "freeze")


func blocks_move() -> bool:
	return Moves.flag(action, "no_move")


func blocks_jump() -> bool:
	return Moves.blocked(&"jump", busy_states())


func is_guarding() -> bool:
	return action == &"guard"


func allows_dash() -> bool:
	return not Moves.blocked(&"dash", busy_states())


## (ref) A dash pressed during a ground slash starts, but the slash holds you
## in place, so it plays out on the spot: the press is lost, no dash after the
## slash (user footage confirms).
func eats_dash() -> bool:
	return action in [&"slash1", &"slash2", &"slash3", &"slash4"]


## What the player is busy with right now: the combat action plus movement
## states. Inputs check these against Moves.BLOCKED_BY.
func busy_states() -> Array[StringName]:
	var s: Array[StringName] = []
	if action != &"":
		s.append(action)
	if player.is_dashing():
		s.append(&"tumble")
	if player.is_on_wall_move():
		s.append(&"wall")
	if player.state == Player.State.WALL_WALK:
		s.append(&"wall_walk")
	return s


# --- Input -------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_pressed():
		for i in 3:
			if event.is_action_pressed("weapon_%d" % (i + 1)):
				_switch_request = i
		if event.is_action_pressed("quick_switch"):
			_switch_request = _last_slot
		if event.is_action_pressed("weapon_next"):
			_switch_request = posmod(slot + 1, loadout.size())
		if event.is_action_pressed("weapon_prev"):
			_switch_request = posmod(slot - 1, loadout.size())
		if event.is_action_pressed("reload"):
			_reload_request = true
	for a: String in _held:
		if event.is_action(a):
			var down := event.is_pressed()
			if down and not _held[a]:
				_pressed_at[a] = player.now()
				_down_at[a] = player.now()
				_fresh[a] = true
			_held[a] = down


func _buffered_attack() -> bool:
	return player.now() - _pressed_at["attack"] <= Moves.SLASH_QUEUE_TIME


func _consume_attack() -> void:
	_pressed_at["attack"] = -INF


# --- Tick (called by the player every physics tick, before movement) ---------

func tick(delta: float) -> void:
	if action != &"":
		action_time += delta
	if not _held["attack"]:
		_enter_charge = false  # (ref) charging needs LMB held from the first slash
	_update_action()
	_try_switch()
	_try_guard()
	if weapon().kind == Weapon.Kind.SWORD:
		_try_uppercut()
		_try_slash()
	else:
		_try_reload()
		_try_shoot()
	_process_hit()
	_fresh.clear()


func _update_action() -> void:
	var t := Moves.timing(action)
	var duration: float = t.get("duration", 0.0)
	match action:
		&"":
			pass
		&"slash1", &"slash2", &"slash3", &"slash4":
			if action_time >= duration:
				_finish_slash()
		&"guard":
			var released: bool = (not _held["guard"]) if _guard_by_key \
				else not (_held["attack"] and _held["secondary"])
			if released or action_time >= Moves.GUARD_MAX_TIME:
				_start(&"guard_end")
		&"slash_return":
			if action_time >= duration:
				combo = 0
				_end()
		&"charge":
			if not _held["attack"]:
				_end()  # released too early: no charge
			elif action_time >= Moves.CHARGE_TIME:
				charged_until = player.now() + Moves.CHARGED_DURATION
				_end()
		&"air_massive":
			if player.is_on_floor() and action_time > 0.05:
				_start(&"air_massive_land")
		&"reload":
			if action_time >= weapon().reload_time:
				weapon().ammo = weapon().magazine
				_end()
		_:
			if duration > 0.0 and action_time >= duration:
				_end()


func _finish_slash() -> void:
	if combo == 1 and _enter_charge and _held["attack"]:
		_start(&"charge")
	elif combo < 4 and _buffered_attack():
		_try_slash(true)  # chain straight into the next hit
	else:
		_start(&"slash_return")


## `chain`: called as a combo hit finishes, to roll into the next one.
func _try_slash(chain := false) -> void:
	if not _buffered_attack():
		return
	if not chain and Moves.blocked(&"slash", busy_states()):
		return  # stays buffered and fires once nothing blocks it

	var airborne := not player.is_on_floor() and (
		player.velocity.y > Moves.JUMP_SLASH_RISING_SPEED
		or player.height_above_floor() > Moves.JUMP_SLASH_MIN_HEIGHT)
	if is_charged():
		# Charged: the next slash is a massive (ground or air).
		_consume_attack()
		charged_until = -INF
		player.end_dash()
		combo = 0
		if airborne:
			player.end_wall_move()
			player.cancel_wall_flip()
			_start(&"air_massive")
		else:
			_start(&"charged_slash")
		return
	if not airborne and not player.is_on_floor() and player.height_above_floor() > 0.2 \
			and not (chain and combo >= 2):
		_consume_attack()  # (ref) falling, too low for a jump slash: the click is dropped
		return
	if airborne:
		# No cooldown: the reference sets a 0.8 s melee timer here but only
		# checks it for guns, so guard → jump slash chains freely (air K-style).
		_consume_attack()
		player.end_dash()
		player.end_wall_move()
		player.cancel_wall_flip()  # (ref) a slash ends the flip and re-enables tumbling
		combo = 0
		_start(&"jump_slash")
		return

	_consume_attack()
	combo = (combo % 4) + 1 if chain else 1
	player.end_dash()
	_start(StringName("slash%d" % combo))
	if combo == 1:
		_first_slash_at = player.now()
		_enter_charge = true


func _try_guard() -> void:
	if weapon().kind != Weapon.Kind.SWORD or player.wall_jump_lock:
		return
	if Moves.blocked(&"guard", busy_states()):
		return

	var by_key: bool = _fresh.has("guard")
	var both: bool = _held["attack"] and _held["secondary"] \
		and (_fresh.has("attack") or _fresh.has("secondary"))
	var together := absf(_down_at["attack"] - _down_at["secondary"]) <= Moves.GUARD_TOGETHER_WINDOW
	if not by_key and not both:
		return

	# (ref) The guard key or both buttons together always work. Otherwise: RMB
	# within GUARD_TIME of the first slash, or LMB within GUARD_TIME of an uppercut.
	var allowed := by_key or together \
		or (_fresh.has("secondary") and player.now() - _first_slash_at <= Moves.GUARD_TIME) \
		or (_fresh.has("attack") and player.now() - _uppercut_at <= Moves.GUARD_TIME)
	if not allowed:
		return

	_guard_by_key = by_key
	_consume_attack()  # (ref) guarding drops the queued slash
	combo = 0
	_start(&"guard")


# --- Guns and switching ------------------------------------------------------

func _try_switch() -> void:
	if _switch_request < 0:
		return
	var to := _switch_request
	if to == slot or to >= loadout.size():
		_switch_request = -1
		return
	if Moves.blocked(&"switch", busy_states()):
		return  # (ref) reserved: goes through the moment nothing blocks it
	_switch_request = -1
	_switched_mid_sword_dash = player.state == Player.State.DASH and not player.dash_is_roll \
		and loadout[slot].kind == Weapon.Kind.SWORD
	_switched_at = player.now()
	_last_slot = slot
	slot = to
	combo = 0
	_consume_attack()  # (ref) a weapon change drops the queued click
	_start(&"switch")
	weapon_changed.emit(weapon())


func _try_reload() -> void:
	var w := weapon()
	var empty_trigger: bool = w.ammo <= 0 and _held["attack"]
	if not (_reload_request or empty_trigger):
		return
	_reload_request = false
	if w.ammo >= w.magazine or Moves.blocked(&"reload", busy_states()):
		return
	_start(&"reload")


func _try_shoot() -> void:
	var w := weapon()
	if not _held["attack"] or w.ammo <= 0:
		return
	if Moves.blocked(&"shoot", busy_states()):
		return  # drawing, reloading, or running up a wall
	if player.now() < _next_shot_at[slot]:
		return
	w.ammo -= 1
	_next_shot_at[slot] = player.now() + w.shot_delay
	_start(&"shoot")
	var ray := player.aim_ray()
	for i in w.pellets:
		_fire_pellet(ray[0], _spread(ray[1], w.spread_deg), w)


func _spread(dir: Vector3, degrees: float) -> Vector3:
	if degrees <= 0.0:
		return dir
	var side := dir.cross(Vector3.UP).normalized()
	if side == Vector3.ZERO:
		side = Vector3.RIGHT
	var up := side.cross(dir).normalized()
	var a := deg_to_rad(degrees) * sqrt(_rng.randf())
	var spin := _rng.randf() * TAU
	return (dir * cos(a) + (side * cos(spin) + up * sin(spin)) * sin(a)).normalized()


func _fire_pellet(from: Vector3, dir: Vector3, w: Weapon) -> void:
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * w.range)
	q.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	var to: Vector3 = hit.get("position", from + dir * w.range)
	var target: Object = hit.get("collider")
	var landed := false
	if target is Node and (target as Node).is_in_group(&"damageable"):
		landed = true
		var info := {damage = w.damage, kind = &"gun", weapon = w.id, knockback = 0.5,
			attacker = player, dir = dir}
		if target.has_method(&"take_hit"):
			target.take_hit(info)
		hit_landed.emit(target, info)
	shot_fired.emit(from, to, landed)


## RMB alone, sword out, on the ground: uppercut (launches). Works out of a tumble.
func _try_uppercut() -> void:
	if not _fresh.has("secondary") or _held["attack"]:
		return
	if not player.is_on_floor() or Moves.blocked(&"uppercut", busy_states()):
		return
	player.end_dash()
	combo = 0
	_uppercut_at = player.now()
	_start(&"uppercut")


## Call when this player's guard blocks a melee hit: guard ends and you're
## briefly charged, so you can punish with a massive (ref: 1 s).
func on_melee_blocked() -> void:
	if action != &"guard":
		return
	charged_until = maxf(charged_until, player.now() + Moves.COUNTER_CHARGED_DURATION)
	_start(&"guard_end")


# --- Hits --------------------------------------------------------------------

func _process_hit() -> void:
	# Committed hits land even if their action was interrupted (ref).
	for h: Dictionary in _pending_hits.duplicate():
		if player.now() >= h["at"]:
			_pending_hits.erase(h)
			_do_hit(h["action"], h["combo"], h["weapon"])
	# Uncommitted hits only happen if the action is still running.
	var t := Moves.timing(action)
	if t.has("hit") and not _hit_done and action_time >= t["hit"]:
		_hit_done = true
		_do_hit(action, combo, weapon())


func _do_hit(a: StringName, step: int, w: Weapon) -> void:
	match a:
		&"slash1", &"slash2", &"slash3", &"slash4", &"jump_slash":
			var dmg: int = w.slash_damage[clampi(step - 1, 0, 3)]
			_melee_box(w.slash_range, {damage = dmg, kind = &"slash", knockback = 2.0})
		&"uppercut":
			_melee_box(w.slash_range, {damage = w.uppercut_damage, kind = &"uppercut",
				knockback = 1.0, launch = w.uppercut_launch})
		&"charged_slash", &"air_massive":
			_massive()


func _melee_box(reach: float, info: Dictionary) -> void:
	var f := player.facing()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.6, 1.8, reach)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis.looking_at(f, Vector3.UP),
		player.global_position + Vector3.UP * 0.9 + f * reach * 0.5)
	q.exclude = [player.get_rid()]
	_deliver(q, info, f)


## Area hit around you, pushing everything outward (ref "massive").
func _massive() -> void:
	var shape := SphereShape3D.new()
	shape.radius = weapon().massive_radius
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis.IDENTITY, player.global_position + Vector3.UP * 0.9)
	q.exclude = [player.get_rid()]
	info_massive_targets.clear()
	for r: Dictionary in player.get_world_3d().direct_space_state.intersect_shape(q, 16):
		var target: Object = r["collider"]
		if target is Node3D and (target as Node).is_in_group(&"damageable") \
				and not info_massive_targets.has(target):
			info_massive_targets.append(target)
			var away := (target as Node3D).global_position - player.global_position
			away.y = 0.0
			var info := {damage = weapon().massive_damage, kind = &"massive", knockback = 8.0,
				launch = 4.0, attacker = player, dir = away.normalized()}
			if target.has_method(&"take_hit"):
				target.take_hit(info)
			hit_landed.emit(target, info)


func _deliver(q: PhysicsShapeQueryParameters3D, info: Dictionary, dir: Vector3) -> void:
	info["attacker"] = player
	info["dir"] = dir
	var seen := {}
	for r: Dictionary in player.get_world_3d().direct_space_state.intersect_shape(q, 16):
		var target: Object = r["collider"]
		if seen.has(target) or not (target is Node) or not (target as Node).is_in_group(&"damageable"):
			continue
		seen[target] = true
		if target.has_method(&"take_hit"):
			target.take_hit(info)
		hit_landed.emit(target, info)


# --- Action bookkeeping ------------------------------------------------------

func _start(a: StringName) -> void:
	if action != &"":
		action_ended.emit(action)
	action = a
	action_time = 0.0
	var t := Moves.timing(a)
	_hit_done = t.get("commit", "") == "start"
	if _hit_done and t.has("hit"):
		_pending_hits.append({at = player.now() + float(t["hit"]), action = a, combo = combo,
			weapon = weapon()})
	action_started.emit(a)


func _end() -> void:
	if action != &"":
		action_ended.emit(action)
	action = &""
	action_time = 0.0
