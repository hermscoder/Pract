class_name PlayerCombat
extends Node
## Combat layer: the current action (slash, guard, …), weapons, and hits.
## Timings and cancel rules come from Moves (scripts/player/moves.gd).
## Movement (player.gd) asks this node whether it may move, jump or dash.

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
var _enter_charge := false
var info_massive_targets: Array[Object] = []
## (ref) each weapon has its own shot timer, so switching skips the delay.
var _next_shot_at: Array[float] = []
var _last_slot := 0
var _switch_request := -1
var _reload_request := false
var _rng := RandomNumberGenerator.new()

const SWORD_LOCKED := [&"guard", &"guard_end", &"uppercut", &"slash_return", &"charge",
	&"charged_slash", &"air_massive", &"air_massive_land", &"jump_slash"]


func _ready() -> void:
	_next_shot_at.resize(loadout.size())
	_next_shot_at.fill(-INF)
	_rng.seed = 12345


func weapon() -> Weapon:
	return loadout[slot]


func is_charged() -> bool:
	return player.now() < charged_until


# --- Queries used by movement ------------------------------------------------

func freezes() -> bool:
	return Moves.flag(action, "freeze")


func blocks_move() -> bool:
	return Moves.flag(action, "no_move")


func blocks_jump() -> bool:
	return Moves.flag(action, "no_jump")


func is_guarding() -> bool:
	return action == &"guard"


func allows_dash() -> bool:
	return action == &"" or Moves.flag(action, "dash_ok") \
		or Moves.can_cancel(action, &"dash", action_time)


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
		_try_slash()  # chain straight into the next hit
	else:
		_start(&"slash_return")


func _try_slash() -> void:
	if not _buffered_attack():
		return
	if action in SWORD_LOCKED and not (Moves.can_cancel(action, &"slash", action_time)
			or Moves.can_cancel(action, &"jump_slash", action_time)):
		return  # stays buffered (ref: no slash during these)
	if String(action).begins_with("slash") and action_time < Moves.timing(action)["duration"]:
		return  # wait for this hit to finish; the press stays queued
	if player.is_dashing() and not Moves.can_cancel(&"dash", &"slash", player.state_time):
		return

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
			player.wall_jump_lock = false
			_start(&"air_massive")
		else:
			_start(&"charged_slash")
		return
	if not airborne and not player.is_on_floor() and player.height_above_floor() > 0.2 \
			and not (String(action).begins_with("slash") and combo >= 2):
		_consume_attack()  # (ref) falling, too low for a jump slash: the click is dropped
		return
	if airborne:
		# No cooldown: the reference sets a 0.8 s melee timer here but only
		# checks it for guns, so guard → jump slash chains freely (air K-style).
		_consume_attack()
		player.end_dash()
		player.end_wall_move()
		player.wall_jump_lock = false  # (ref) a slash re-enables tumbling after a wall jump
		combo = 0
		_start(&"jump_slash")
		return

	_consume_attack()
	var continuing := String(action).begins_with("slash") and action != &"slash_return"
	combo = (combo % 4) + 1 if continuing else 1
	player.end_dash()
	_start(StringName("slash%d" % combo))
	if combo == 1:
		_first_slash_at = player.now()
		_enter_charge = true


func _try_guard() -> void:
	if action == &"guard" or weapon().kind != Weapon.Kind.SWORD:
		return
	if player.is_dashing() or player.is_on_wall_move() or player.wall_jump_lock:
		return  # (ref) no guard while tumbling, on a wall, or after a wall jump
	if action in [&"charged_slash", &"air_massive", &"air_massive_land", &"guard_end"]:
		return

	var by_key: bool = _fresh.has("guard")
	var both: bool = _held["attack"] and _held["secondary"] \
		and (_fresh.has("attack") or _fresh.has("secondary"))
	var together := absf(_down_at["attack"] - _down_at["secondary"]) <= Moves.GUARD_TOGETHER_WINDOW
	if not by_key and not both:
		return

	var allowed := false
	if action == &"" or action == &"charge":
		allowed = by_key or together
	elif Moves.can_cancel(action, &"guard", action_time):
		allowed = by_key or together or action == &"slash1" or action == &"uppercut" \
			or action == &"slash_return"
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
	if action != &"" and not Moves.can_cancel(action, &"switch", action_time):
		return  # stays requested until allowed (e.g. after a slash)
	_switch_request = -1
	_last_slot = slot
	slot = to
	combo = 0
	_start(&"switch")
	weapon_changed.emit(weapon())


func _try_reload() -> void:
	var w := weapon()
	var empty_trigger: bool = w.ammo <= 0 and _held["attack"]
	if not (_reload_request or empty_trigger):
		return
	_reload_request = false
	if w.ammo >= w.magazine or not (action == &"" or action == &"shoot"):
		return
	_start(&"reload")


func _try_shoot() -> void:
	var w := weapon()
	if not _held["attack"] or w.ammo <= 0:
		return
	if not (action == &"" or action == &"shoot"):
		return  # switching or reloading
	if player.state == Player.State.WALL_WALK:
		return  # (ref) no shooting while running up a wall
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
	if not player.is_on_floor() or player.is_on_wall_move():
		return
	if not (action == &"" or action == &"slash_return"):
		return
	if player.is_dashing() and not Moves.can_cancel(&"dash", &"uppercut", player.state_time):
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
	var window: Array = Moves.timing(action).get("hit", [])
	if window.is_empty() or _hit_done or action_time < window[0]:
		return
	_hit_done = true
	match action:
		&"slash1", &"slash2", &"slash3", &"slash4", &"jump_slash":
			var dmg: int = weapon().slash_damage[clampi(combo - 1, 0, 3)]
			_melee_box(weapon().slash_range, {damage = dmg, kind = &"slash", knockback = 2.0})
		&"uppercut":
			_melee_box(weapon().slash_range, {damage = weapon().uppercut_damage, kind = &"uppercut",
				knockback = 1.0, launch = weapon().uppercut_launch})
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
	_hit_done = false
	action_started.emit(a)


func _end() -> void:
	if action != &"":
		action_ended.emit(action)
	action = &""
	action_time = 0.0
