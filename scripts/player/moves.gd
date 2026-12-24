class_name Moves
extends RefCounted
## THE timing and cancel table. Every combat action's timing, and every rule
## for what may interrupt what, lives here. To add, remove or rebalance a tech,
## edit this file, not the logic.
##
## Times are seconds. Values marked (ref) come from the reference game's code
## (docs/mechanics/reference-notes.md); the others are tuned guesses, because
## the reference took them from animation lengths we don't have.

## Action timing.
##   duration: how long the action lasts (0 = until something ends it)
##   hit:      [start, end] window where its hitbox is live (once per action)
##   freeze:   velocity forced to zero and gravity off while active (ref: slash)
##   no_move:  movement input ignored
##   no_jump:  jump input ignored (stays buffered)
##   dash_ok:  a tumble/roll may start during it (ref: allowed while using guns)
const ACTIONS := {
	# Ground combo. Hits land 0.1 s + 0.05 s per combo step in (ref).
	&"slash1": {duration = 0.30, hit = [0.10, 0.16], freeze = true, no_move = true, no_jump = true},
	&"slash2": {duration = 0.30, hit = [0.15, 0.21], freeze = true, no_move = true, no_jump = true},
	&"slash3": {duration = 0.32, hit = [0.20, 0.26], freeze = true, no_move = true, no_jump = true},
	&"slash4": {duration = 0.40, hit = [0.25, 0.31], freeze = true, no_move = true, no_jump = true},
	# Recovery after a combo stops (ref "shot return"). Movement allowed.
	&"slash_return": {duration = 0.25, no_jump = true},
	# Airborne slash (ref "jump shot"): no freeze. (ref) Its damage goes out on
	# the click frame, so a guard right after it can't erase it: that's why the
	# butterfly (jump → slash → guard) deals damage in the air but not on the ground.
	&"jump_slash": {duration = 0.45, hit = [0.0, 0.08], no_move = true, no_jump = true},
	# Guard: walk and jump allowed (ref). Ends on release after guard_end.
	&"guard": {duration = 0.0},
	&"guard_end": {duration = 0.08},
	# Right mouse alone, sword, on the ground: launcher (ref hit at 0.18 s).
	&"uppercut": {duration = 0.55, hit = [0.18, 0.26], no_move = true, no_jump = true},
	# Hold left mouse after the first slash.
	&"charge": {duration = 0.0, no_move = true, no_jump = true},
	# Charged slash on the ground: area "massive" (ref hit at 0.3 s), frozen.
	&"charged_slash": {duration = 0.75, hit = [0.30, 0.36], freeze = true, no_move = true, no_jump = true},
	# Charged slash in the air: area "massive" (ref hit at 0.2 s), lasts until landing.
	&"air_massive": {duration = 0.0, hit = [0.20, 0.26], no_move = true, no_jump = true},
	&"air_massive_land": {duration = 0.37, no_move = true, no_jump = true},  # (ref 11 frames)
	# Guns. Shot recovery comes from the weapon's own delay, not this table.
	&"shoot": {duration = 0.12, dash_ok = true},
	&"reload": {duration = 0.0, dash_ok = true},  # length = weapon reload_time
	&"switch": {duration = 0.20, dash_ok = true},
}

## Cancel rules: [from, into, window_start, window_end, why].
## "From action X, between start and end seconds into it, Y may start now."
## A row with from = &"dash" means a tumble/roll (movement state).
const CANCELS := [
	[&"dash", &"slash", 0.0, INF, "K-style 1: a slash ends a tumble (ref)"],
	[&"dash", &"jump_slash", 0.0, INF, "Air K-style: a jump slash ends an air tumble (ref)"],
	[&"dash", &"uppercut", 0.0, INF, "Uppercut out of a tumble (ref)"],
	# (ref) Guard only within 0.1 s of the first slash, before its hit at 0.10 s:
	# on the ground a guard always erases the hit (pure K-style cancel).
	[&"slash1", &"guard", 0.0, 0.10, "K-style 2: guard cancels the first slash (ref)"],
	[&"uppercut", &"guard", 0.0, 0.10, "Guard within 0.1 s of an uppercut (ref)"],
	[&"jump_slash", &"guard", 0.0, INF, "Air K-style: guard ends a jump slash (ref)"],
	# Guide: "tap and release" the block; releasing unlocks the dash and the
	# next slash at once (the next press is buffered anyway).
	[&"guard_end", &"dash", 0.0, INF, "K-style 3: tumble as soon as the guard is released"],
	[&"guard_end", &"slash", 0.0, INF, "Double butterfly: slash again right after the block"],
	[&"guard_end", &"jump_slash", 0.0, INF, "Double butterfly: slash again right after the block"],
	[&"jump_slash", &"switch", 0.0, INF, "Slash shot: an air slash doesn't lock switching (ref)"],
	[&"slash_return", &"dash", 0.0, INF, "Tumble out of slash recovery (ref)"],
	[&"slash_return", &"guard", 0.0, INF, "Guard out of slash recovery"],
	[&"shoot", &"switch", 0.0, INF, "Switch cancel: swap weapons right after a shot (ref)"],
	[&"reload", &"switch", 0.0, INF, "Switch cancel: swapping interrupts a reload (ref)"],
	[&"switch", &"switch", 0.0, INF, "Keep scrolling through weapons"],
	[&"slash_return", &"switch", 0.0, INF, "Swap weapons out of slash recovery"],
	[&"guard_end", &"switch", 0.0, INF, "Swap weapons as a guard ends"],
]

## Other reference numbers.
const GUARD_MAX_TIME := 2.0         # (ref) guard ends by itself after this
const GUARD_TOGETHER_WINDOW := 0.06 # both mouse buttons "together" (ref: same frame)
const SLASH_QUEUE_TIME := 0.4       # (ref) next-slash press is remembered this long
const CHARGE_TIME := 1.7            # (ref: frame 52 of the charge animation at 30 fps)
const CHARGED_DURATION := 15.0      # (ref) how long you stay charged
const COUNTER_CHARGED_DURATION := 1.0  # (ref) charged this long after guarding a melee hit
const JUMP_SLASH_MIN_HEIGHT := 0.8  # (ref) higher than this (or rising) = jump slash
const JUMP_SLASH_RISING_SPEED := 1.0  # (ref)


static func timing(action: StringName) -> Dictionary:
	return ACTIONS.get(action, {})


static func flag(action: StringName, key: String) -> bool:
	return timing(action).get(key, false)


## Can `into` start now, interrupting `from` that has run for `t` seconds?
static func can_cancel(from: StringName, into: StringName, t: float) -> bool:
	for row: Array in CANCELS:
		if row[0] == from and row[1] == into and t >= row[2] and t <= row[3]:
			return true
	return false
