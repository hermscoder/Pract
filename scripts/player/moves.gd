class_name Moves
extends RefCounted
## THE action flow table: every combat timing, and what blocks what.
##
## How the flow works (same model as the reference game):
## - The player is in some **busy states**: the current combat action
##   (slash1, guard, switch…) plus movement states (tumble, wall).
## - Each **input** (dash, jump, slash, guard, switch…) lists the busy states
##   that BLOCK it. Anything not listed doesn't block it, so the input wins:
##   the new action starts and **interrupts** whatever was running.
## - A blocked input isn't lost: it stays buffered (dash 0.2 s, jump 0.3 s,
##   slash 0.4 s) or reserved (weapon switch) and fires the moment nothing blocks it.
##
## Techs are not coded one by one. They fall out of these lists:
##   K-style       dash → slash (slash isn't blocked by tumble) → guard
##                 (guard isn't blocked by slash) → dash (…by guard_end)
##   Butterfly     jump → slash → guard: the jump slash's hit is committed on the click
##   Light step    jump → dash → slash → dash: dash isn't blocked by jump_slash
##   Slash shot    jump → slash → 2: switch isn't blocked by jump_slash, and a held
##                 LMB fires as soon as the draw ends
##   Switch cancel shoot → switch: each gun keeps its own shot timer
## To change a tech, edit a list here, not the logic.
##
## Times are seconds. (ref) = from the reference game's code. The others are
## tuned guesses, because the reference took them from animation files we don't have.

## Action timing.
##   duration: how long the action lasts (0 = until something ends it)
##   hit:      when its hit happens (seconds in)
##   commit:   "start" = the hit is locked in when the action starts and lands at
##             `hit` even if the action gets interrupted (ref: delayed hit).
##             Otherwise the hit only happens if the action is still running.
##   freeze:   velocity forced to zero and gravity off while active (ref: ground slash)
##   no_move:  movement input ignored (ref)
const ACTIONS := {
	# Ground combo. Hits at 0.1 s + 0.05 s per step (ref). Slash 1's hit is held
	# back 0.1 s so a guard inside that window erases it (ref: the K-style cancel);
	# slashes 2–4 are committed on the click (ref).
	# Lengths measured from reference footage (4 combos, 30 fps): swing-to-swing
	# 0.46–0.50 / 0.27–0.34 / 0.33–0.46 s, slash 4 + recovery 0.57–0.63 s,
	# full 4-hit combo 1.80–1.83 s.
	&"slash1": {duration = 0.45, hit = 0.10, freeze = true},
	&"slash2": {duration = 0.30, hit = 0.15, commit = "start", freeze = true},
	&"slash3": {duration = 0.40, hit = 0.20, commit = "start", freeze = true},
	&"slash4": {duration = 0.40, hit = 0.25, commit = "start", freeze = true},
	# Recovery after a combo stops (ref "shot return"). Movement allowed.
	&"slash_return": {duration = 0.15},  # measured: single slash + recovery 0.54–0.60 s
	# Airborne slash (ref "jump shot"): no freeze, hit on the click frame (ref).
	# Measured from reference footage (3 jumps, 30 fps): a fixed 0.6 s from the
	# click whether you land or not; landing doesn't cut it short. Sweep at
	# +0.07–0.25 s, hold, finishing overhead swing at +0.47–0.57 s.
	&"jump_slash": {duration = 0.60, hit = 0.0, commit = "start"},
	# Guard (ref: walk and jump allowed). Ends on release, through guard_end.
	&"guard": {duration = 0.0},
	# (ref) Guard stays on until its lowering animation finishes: no slash meanwhile.
	# Footage (air butterflies): slash → guard → slash every 0.44–0.47 s.
	&"guard_end": {duration = 0.20},
	# RMB alone, sword, on the ground: launcher. Hit at 0.18 s, only if still
	# uppercutting (ref).
	&"uppercut": {duration = 0.55, hit = 0.18, no_move = true},
	# Hold LMB after the first slash.
	&"charge": {duration = 0.0, no_move = true},
	# Charged slash: area "massive". Ground: hit at 0.3 s, frozen (ref).
	&"charged_slash": {duration = 0.75, hit = 0.30, freeze = true, no_move = true},
	# Air: hit at 0.2 s, lasts until landing (ref), then 11 frames of recovery (ref).
	&"air_massive": {duration = 0.0, hit = 0.20, no_move = true},
	&"air_massive_land": {duration = 0.37, no_move = true},
	# Guns. Fire rate comes from each weapon's own shot timer, not this table.
	# Footage: shotgun → switch → shotgun fires every 0.53–0.67 s (0.60 typical), so
	# the shot animation holds the switch ≈ 0.25 s (+ 0.35 s draw).
	&"shoot": {duration = 0.25},
	&"reload": {duration = 0.0},  # length = weapon reload_time
	&"switch": {duration = 0.35},  # drawing the new weapon; measured: switch → first shot 0.30–0.40 s
}

## Input → busy states that block it. Busy states are action names plus
## "tumble" (dash/roll), "wall" (wall run or walk) and "wall_walk".
## Everything else is interrupted by the input. (ref) lists come from the
## reference's per-action checks.
const BLOCKED_BY := {
	# (ref) Not blocked by jump_slash (light step), slash_return or any gun action.
	# Slashes block it because a slash freezes you; a press during a ground slash
	# is lost (ref + footage: no dash after the slash). Others wait in the buffer.
	# guard_end isn't listed: releasing the guard frees the dash at once (guide:
	# "tap and release"; the reference's guard-exit animation length is unknown).
	&"dash": [&"tumble", &"wall", &"guard", &"charge", &"uppercut",
		&"slash1", &"slash2", &"slash3", &"slash4",
		&"charged_slash", &"air_massive", &"air_massive_land"],
	# (ref) Guard, charge, jump slash and guns don't block jumping.
	&"jump": [&"tumble", &"slash1", &"slash2", &"slash3", &"slash4", &"slash_return",
		&"uppercut", &"charged_slash", &"air_massive", &"air_massive_land"],
	# (ref) Ends a tumble or wall run. A click during a slash waits for that hit to
	# finish, then chains the combo.
	&"slash": [&"slash1", &"slash2", &"slash3", &"slash4", &"slash_return",
		&"jump_slash", &"uppercut", &"guard", &"guard_end",
		&"charged_slash", &"air_massive", &"air_massive_land"],
	# (ref) Interrupts slashes, the jump slash, the uppercut and the charge.
	# Extra timing rule in the code: from a slash or uppercut you need the guard
	# key or both buttons together, or RMB within GUARD_TIME of the first slash.
	&"guard": [&"tumble", &"wall", &"guard", &"guard_end",
		&"charged_slash", &"air_massive", &"air_massive_land"],
	# (ref) Ends a tumble (uppercut out of a dash).
	&"uppercut": [&"wall", &"guard", &"guard_end", &"uppercut", &"charge",
		&"slash1", &"slash2", &"slash3", &"slash4",
		&"charged_slash", &"air_massive", &"air_massive_land", &"reload", &"switch"],
	# (ref) Reserved while blocked. NOT blocked by jump_slash (slash shot), charge,
	# reload (switching interrupts it) or switch. Footage: a ground slash can't be
	# cut by a switch, but its recovery can (the gun comes out as the swing ends).
	# Not blocked by a dash/roll either (ref: the weapon change has no tumble
	# check; footage: the gun comes out mid-dash and the dash carries on).
	&"switch": [&"wall", &"slash1", &"slash2", &"slash3", &"slash4",
		&"uppercut", &"guard", &"shoot",
		&"charged_slash", &"air_massive", &"air_massive_land"],
	# (ref) Shooting works while tumbling/rolling; not while drawing or reloading.
	&"shoot": [&"reload", &"switch", &"wall_walk"],
	&"reload": [&"reload", &"switch"],
}

## Other reference numbers.
const GUARD_TIME := 0.1             # (ref) RMB this soon after the first slash = guard
const GUARD_MAX_TIME := 2.0         # (ref) guard ends by itself after this
const GUARD_TOGETHER_WINDOW := 0.06 # both mouse buttons "together" (ref: same frame)
const SLASH_QUEUE_TIME := 0.4       # (ref) next-slash press is remembered this long
const CHARGE_TIME := 1.7            # (ref: frame 52 of the charge animation at 30 fps)
const CHARGED_DURATION := 15.0      # (ref) how long you stay charged
const COUNTER_CHARGED_DURATION := 1.0  # (ref) charged this long after guarding a melee hit
## Half step: after switching sword → gun during a sword dash, a dash started
## this soon after the switch is still a sword dash. Footage: inside the 0.35 s
## draw; widened on request (playtest misses were 0.02-0.06 s late).
const HALF_STEP_WINDOW := 0.45
const JUMP_SLASH_MIN_HEIGHT := 0.8  # (ref) higher than this (or rising) = jump slash
const JUMP_SLASH_RISING_SPEED := 1.0  # (ref)


static func timing(action: StringName) -> Dictionary:
	return ACTIONS.get(action, {})


static func flag(action: StringName, key: String) -> bool:
	return timing(action).get(key, false)


## Is `input` blocked by any of the busy `states`?
static func blocked(input: StringName, states: Array) -> bool:
	for s: StringName in BLOCKED_BY.get(input, []):
		if states.has(s):
			return true
	return false


## The busy states that block `input` (for debugging / the HUD).
static func blockers(input: StringName, states: Array) -> Array:
	return BLOCKED_BY.get(input, []).filter(func(s: StringName) -> bool: return states.has(s))
