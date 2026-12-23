extends SceneTree
## Shared helpers for headless tests. Tests extend this and implement _run().

var player: Player
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	pass


func setup_world() -> void:
	root.add_child(preload("res://scripts/autoload/input_setup.gd").new())
	root.add_child(TestArena.new())
	player = Player.new()
	root.add_child(player)


func finish() -> void:
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _state() -> String:
	return Player.State.keys()[player.state]


## Waits until the player is in `s` (after at least `min_secs`). Returns false on timeout.
func _wait_for_state(s: Player.State, max_secs: float, min_secs := 0.0) -> bool:
	var t := 0.0
	while t < max_secs:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if t >= min_secs and player.state == s:
			return true
	return false


## Press and release through the real input pipeline (InputEvents), like a keyboard.
func _tap(action: String) -> void:
	_send(action, true)
	await physics_frame
	_send(action, false)


func _send(action: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	Input.parse_input_event(ev)


## Waits for `t` seconds of simulation time (independent of tick rate).
func _secs(t: float) -> void:
	for i in ceili(t * Engine.physics_ticks_per_second):
		await physics_frame


func _check(ok: bool, label: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + label)
	if not ok:
		failures += 1
