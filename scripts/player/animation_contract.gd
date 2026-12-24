class_name AnimationContract
extends RefCounted
## Maps gameplay state to animation names, so a character model plugs in
## without touching gameplay code. Full list: docs/ANIMATION_CONTRACT.md.
##
## resolve() returns:
##   names:    candidate clip names, preferred first (fallbacks after)
##   loop:     true for looping clips (run, guard, wall run…)
##   duration: for one-shots, the gameplay length the clip is retimed to (0 = natural speed)
##   upper:    upper-body only (shoot/reload/switch): skipped while moving until
##             the model gets an upper/lower body split


static func resolve(p: Player, flip: StringName = &"") -> Dictionary:
	var c := p.combat
	if c.action != &"":
		var a := _action(p, c)
		var moving := p.horizontal_speed() > 0.3 or not p.is_on_floor()
		if not a.is_empty() and not (a.get("upper", false) and moving):
			return a
	return _movement(p, flip)


static func _entry(names: Array, loop := false, duration := 0.0, upper := false) -> Dictionary:
	var out: Array[StringName] = []
	for n: Variant in names:
		out.append(StringName(n))
	return {names = out, loop = loop, duration = duration, upper = upper}


static func _action(p: Player, c: PlayerCombat) -> Dictionary:
	var dur: float = Moves.timing(c.action).get("duration", 0.0)
	var wid := String(c.weapon().id)
	match c.action:
		&"slash1", &"slash2", &"slash3", &"slash4":
			return _entry([c.action, "slash1"], false, dur)
		&"slash_return":
			return _entry(["slash_return", "idle"], false, dur)
		&"jump_slash":
			return _entry(["jump_slash", "slash1"], false, dur)
		&"guard":
			return _entry(["guard"], true)
		&"guard_end":
			return _entry(["guard_end", "idle"], false, dur)
		&"uppercut":
			return _entry(["uppercut", "slash1"], false, dur)
		&"charge":
			return _entry(["charge", "guard"], true)
		&"charged_slash":
			return _entry(["charged_slash", "slash4"], false, dur)
		&"air_massive":
			return _entry(["air_massive", "jump_slash"])
		&"air_massive_land":
			return _entry(["air_massive_land", "idle"], false, dur)
		&"shoot":
			return _entry(["shoot_" + wid, "shoot"], false, 0.0, true)
		&"reload":
			return _entry(["reload_" + wid, "reload"], false, c.weapon().reload_time, true)
		&"switch":
			return _entry(["switch_" + wid, "switch"], false, dur, true)
	return {}


static func _movement(p: Player, flip: StringName) -> Dictionary:
	var gun := p.combat.weapon().kind == Weapon.Kind.GUN
	match p.state:
		Player.State.DASH:
			# Sword out: dash (no roll). Gun out: roll.
			var d := _dir_name(p, p.dash_dir())
			if p.dash_is_roll:
				return _entry(["roll_" + d, "roll_forward", "dash_" + d, "dash_forward"], false, p.roll_duration)
			return _entry(["dash_" + d, "dash_forward"], false, p.dash_duration)
		Player.State.WALL_RUN:
			var right := p.wall_run_dir.cross(Vector3.UP)
			var side := "right" if p.wall_normal.dot(right) < 0.0 else "left"
			return _entry(["wall_run_" + side, "wall_run"], true)
		Player.State.WALL_WALK:
			return _entry(["wall_walk"], true)
		Player.State.WALL_STAND:
			# Reference footage: a running pose against the wall, between run-ups.
			return _entry(["wall_stand"] + _variant("run", gun), true)
		Player.State.AIR:
			if flip != &"":
				return _entry([flip, "jump_up"])
			if p.velocity.y > 0.0:
				return _entry(_variant("jump_up", gun) + ["fall"])
			return _entry(_variant("fall", gun) + ["jump_up"], true)
	# Ground
	if p.horizontal_speed() < 0.3:
		return _entry(_variant("idle", gun), true)
	var d := _dir_name(p, p.velocity)
	var run := "run" if d == "forward" else "run_" + d
	return _entry(_variant(run, gun) + _variant("run", gun), true)


## "name_gun" first when a gun is out, then "name".
static func _variant(name: String, gun: bool) -> Array:
	return [name + "_gun", name] if gun else [name]


## forward / back / left / right, relative to where the player faces.
static func _dir_name(p: Player, v: Vector3) -> String:
	var local := Basis(Vector3.UP, p.rotation.y).inverse() * Vector3(v.x, 0.0, v.z)
	if absf(local.x) > absf(local.z):
		return "right" if local.x > 0.0 else "left"
	return "back" if local.z > 0.0 else "forward"
