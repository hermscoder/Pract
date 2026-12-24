class_name Player
extends CharacterBody3D
## Pract movement controller.
##
## Movement is a small explicit state machine. Every timing value is an
## @export so it can be tuned live in the editor's Inspector.
## Rules and numbers follow docs/mechanics/reference-notes.md.

signal state_changed(new_state: State)
## Emitted when leaving a wall with a jump, so the visual can flip.
signal wall_flipped(kind: WallFlip)
## A wall flip was cut short (an air slash): its animation stops.
signal wall_flip_cancelled

enum State { GROUND, AIR, WALL_RUN, WALL_WALK, DASH, WALL_STAND }
enum WallFlip { SIDE, BACK, POP, BOUNCE }

## Character model; empty = auto-load res://assets/characters/player.* or use the capsule.
@export var model_scene: PackedScene

@export_group("Input")
## A press stays "live" this long, so pressing slightly early still works.
## Jump uses the reference's 0.3 s queue.
@export var jump_buffer_time := 0.3
## Dash pressed during another dash (or before it's allowed) fires as soon as it can.
@export var dash_buffer_time := 0.2
## Double-tap: press → release → press within this time (reference: 0.2 s).
@export var double_tap_window := 0.2

@export_group("Run")
## Speed when moving within forward_cone_deg of where you face.
@export var run_speed := 6.3
## Speed cap for strafing and backpedaling (anything outside the forward cone).
@export var back_speed := 4.5
@export var forward_cone_deg := 10.0
## Added along input every second (≈ 0.09 s to full run speed).
@export var ground_accel := 70.0
## Braking when no movement key is held (≈ 0.2 s from full run speed).
@export var stop_decel := 30.0
## How fast speed above the current cap bleeds off on the ground (after dashes).
@export var overspeed_decel := 71.0
## Hard cap on horizontal speed, everywhere (reference: 10 m/s).
@export var max_horizontal_speed := 10.0

@export_group("Air")
@export var gravity := 25.0
@export var jump_velocity := 9.0
## Share of horizontal speed kept when jumping…
@export var jump_keep_ratio := 0.5
## …plus this share of that speed, redirected toward your input.
@export var jump_redirect_ratio := 0.45
## Air acceleration as a fraction of ground_accel. Tiny: jumps are committed arcs.
@export var air_control := 0.05
@export var max_fall_speed := 30.0
@export var coyote_time := 0.1

@export_group("Wall run (side)")
## Facing must be turned this many degrees toward the wall (min..max). ~45° works.
@export var wall_run_min_angle_deg := 20.0
@export var wall_run_max_angle_deg := 60.0
## Max distance from the body's center line to the wall.
@export var wall_run_reach := 1.0
## The wall must continue at least this far ahead.
@export var wall_run_check_ahead := 3.0
## Speed along the wall needed to start, as a fraction of run_speed.
@export var wall_run_min_speed_ratio := 0.6
@export var wall_run_speed := 7.0
## Upward speed when starting a wall run from the ground.
@export var wall_run_ground_hop := 3.5
## Gravity while rising (fraction); zero once falling, so you run level.
@export var wall_run_rise_gravity_scale := 0.1
## Auto jump-off after this long.
@export var wall_run_duration := 1.0
@export var wall_run_off_side := 7.0
@export var wall_run_off_up := 13.0

@export_group("Wall walk (straight up)")
## Facing must be within this angle of straight at the wall.
@export var wall_walk_max_angle_deg := 15.0
@export var wall_walk_reach := 1.2
@export var wall_walk_min_speed_ratio := 0.8
## Measured from footage (3 walls): the run-up lasts 0.60–0.67 s, and the
## flip-to-landing time (1.33–1.40 s, at the verified gravity) puts its top
## 3.5–4.9 m up. So ≈ 3.6 m in 0.65 s.
@export var wall_walk_speed := 5.5
## Auto flip-off after this long.
@export var wall_walk_duration := 0.65
@export var wall_flip_up := 14.0
## Backflip: speed away from the wall.
@export var wall_flip_back := 3.0
## Holding W at the top of a wall: speed onto the ledge.
@export var wall_pop_forward := 2.0
## Holding W before the top: tiny drift away (reference behaviour).
@export var wall_pop_back := 0.5

@export_group("Wall climb")
## Climbing any wall (reference technique): run up → backflip → slash cancels
## the flip → once you stop rising, holding W into the wall stands you on it
## (the reference counts it as landed) → Space runs up again.
@export var wall_stand_max_angle_deg := 30.0
@export var wall_stand_reach := 0.9
## 0 = stand as long as W is held.
@export var wall_stand_max_time := 0.0

@export_group("Wall common")
## A manual jump-off (Space) is allowed this long after starting.
@export var wall_jump_min_time := 0.4
## "Wall ended / blocked" checks start this long after starting.
@export var wall_check_grace := 0.3

@export_group("Wall bounce (air)")
## Jump within this long of touching a wall in the air.
## An air slash this recent (s) still cancels a wall flip that starts after it.
@export var flip_slash_grace := 0.2
@export var wall_bounce_window := 0.2
@export var wall_bounce_cooldown := 0.5
@export var wall_bounce_min_height := 0.3
## Speed along the wall is kept and multiplied by this.
@export var wall_bounce_keep := 1.1
@export var wall_bounce_push := 3.0
@export var wall_bounce_up := 14.0

@export_group("Dash (tumble)")
## Reference: 10 m/s with a sword out (9 with a gun, once weapons exist).
@export var dash_speed := 10.0
## How long a tumble lasts (≈ 3.5 m). Measured from reference footage: 0.34–0.36 s
## over 3 dashes. You can't steer or jump during it; a jump pressed during it
## is buffered and fires as it ends (keeping its speed).
@export var dash_duration := 0.35
## Gun out, the dash is a roll: a dive with a flip. Measured 0.73–0.80 s
## over 4 rolls, about twice a sword dash.
@export var roll_duration := 0.75
## Extra wait after a dash ends before the next one. 0 = original rule
## (a new dash may start as soon as the previous one ends).
@export var dash_cooldown := 0.0

var state: State = State.AIR
var state_time := 0.0
## Node that exposes a `yaw: float` (the camera rig). The player faces camera yaw.
var camera_rig: Node3D
var wish_dir := Vector3.ZERO
## Wall being run on / walked up / last jumped off (flat, points away from the wall).
var wall_normal := Vector3.ZERO
## Direction of travel along the wall during a wall run.
var wall_run_dir := Vector3.ZERO
## After jumping off a wall you can't dash until you land (reference rule;
## a slash will clear it once slashes exist).
var wall_jump_lock := false
## Set when a slash cancels a wall-walk backflip: the next stop against a wall
## (holding W) becomes a wall stand.
var climb_ready := false
var _last_flip_from_walk := false

var _coyote := 0.0
var _dash_cooldown := 0.0
## Simulation time each action was last pressed (buffered inputs).
var _pressed_at := {"jump": -INF, "dash": -INF}
var _dash_request := Vector3.ZERO
var _dash_dir := Vector3.ZERO
var _clock := 0.0
var _last_tap := {}
var _wall_contact_time := -10.0
var _wall_contact_normal := Vector3.ZERO
var _last_bounce_time := -10.0
## The look (capsule or plugged-in model).
var visual: PlayerVisual
## Combat layer (actions, weapons, hits). Movement asks it what's allowed.
var combat: PlayerCombat
## True while the current dash is a gun roll rather than a sword tumble.
var dash_is_roll := false

const TAP_DIRS := {
	"move_forward": Vector3(0, 0, -1),
	"move_back": Vector3(0, 0, 1),
	"move_left": Vector3(-1, 0, 0),
	"move_right": Vector3(1, 0, 0),
}


func _ready() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = 1.8
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = 0.9
	add_child(col)

	combat = PlayerCombat.new()
	combat.name = "Combat"
	combat.player = self
	add_child(combat)

	visual = PlayerVisual.new()
	visual.player = self
	visual.model_scene = model_scene
	add_child(visual)

	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(46.0)


func _physics_process(delta: float) -> void:
	_read_input(delta)
	state_time += delta

	combat.tick(delta)

	if state != State.DASH:
		_try_dash()

	if combat.freezes():
		# (ref) slashing stops you dead, even mid-air: no velocity, no gravity.
		velocity = Vector3(0.0, -0.1 if state == State.GROUND else 0.0, 0.0)
	else:
		if combat.blocks_move():
			wish_dir = Vector3.ZERO
		match state:
			State.GROUND: _state_ground(delta)
			State.AIR: _state_air(delta)
			State.WALL_RUN: _state_wall_run(delta)
			State.WALL_WALK: _state_wall_walk(delta)
			State.DASH: _state_dash(delta)
			State.WALL_STAND: _state_wall_stand(delta)

	var intended := Vector3(velocity.x, 0.0, velocity.z).limit_length(max_horizontal_speed)
	velocity.x = intended.x
	velocity.z = intended.z
	move_and_slide()
	if state == State.GROUND:
		# On the ground, walls block your position but not your running speed
		# (as in the reference). Running into a wall keeps you "at speed", which
		# is what wall walks and wall runs check for.
		velocity.x = intended.x
		velocity.z = intended.z
	_after_move()


func now() -> float:
	return _clock


## Direction of the current (or last) tumble/roll.
func dash_dir() -> Vector3:
	return _dash_dir


## Length of the current (or next) dash: a gun roll lasts longer.
func current_dash_duration() -> float:
	return roll_duration if dash_is_roll else dash_duration


func is_dashing() -> bool:
	return state == State.DASH


func is_on_wall_move() -> bool:
	return state == State.WALL_RUN or state == State.WALL_WALK


func facing() -> Vector3:
	return _facing()


## Ends a tumble early (a slash cancels it). Speed is kept; a ground slash
## then freezes you anyway.
func end_dash() -> void:
	if state == State.DASH:
		_set_state(State.GROUND if is_on_floor() else State.AIR)


## Drops off a wall run / wall walk without a jump (slashing on a wall).
func end_wall_move() -> void:
	if is_on_wall_move():
		_set_state(State.AIR)


func height_above_floor() -> float:
	var hit := _ray(global_position + Vector3.UP * 0.05, Vector3.DOWN, 20.0)
	return 20.0 if hit.is_empty() else global_position.y - (hit["position"] as Vector3).y


## Aim ray: from the camera through the crosshair, or straight ahead without one.
func aim_ray() -> Array[Vector3]:
	if camera_rig and camera_rig.has_method(&"aim_ray"):
		return camera_rig.aim_ray()
	return [global_position + Vector3.UP * 1.5, _facing()]


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func teleport(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	reset_physics_interpolation()
	_land()
	_set_state(State.AIR)


# --- Input -----------------------------------------------------------------

func _read_input(delta: float) -> void:
	_clock += delta
	if camera_rig:
		rotation.y = camera_rig.yaw
	wish_dir = _input_dir_now()

	_coyote = maxf(_coyote - delta, 0.0)
	_dash_cooldown = maxf(_dash_cooldown - delta, 0.0)


## Presses come in as events the moment they happen, not polled once per tick,
## so taps between ticks (or two taps inside one tick) are never lost.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo() or not event.is_pressed():
		return
	if event.is_action_pressed("jump"):
		_pressed_at["jump"] = _clock
	if event.is_action_pressed("dash"):
		var dir := _input_dir_now()
		_queue_dash(dir if dir != Vector3.ZERO else _facing())
	for action: String in TAP_DIRS:
		if event.is_action_pressed(action):
			if _clock - _last_tap.get(action, -INF) <= double_tap_window:
				_queue_dash(_yaw_basis() * TAP_DIRS[action])
				_last_tap[action] = -INF
			else:
				_last_tap[action] = _clock


func _queue_dash(dir: Vector3) -> void:
	_dash_request = dir
	_pressed_at["dash"] = _clock


func _buffered(action: String) -> bool:
	var window := jump_buffer_time if action == "jump" else dash_buffer_time
	return _clock - _pressed_at[action] <= window


func _consume(action: String) -> void:
	_pressed_at[action] = -INF


# --- States ----------------------------------------------------------------

func _state_ground(delta: float) -> void:
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var input_dir := wish_dir.normalized()
	hv += input_dir * ground_accel * delta

	var speed := hv.length()
	var dir := hv / speed if speed > 0.0001 else Vector3.ZERO
	var cap := run_speed if dir.dot(_facing()) > cos(deg_to_rad(forward_cone_deg)) else back_speed
	if speed > cap:
		# Snap down to the cap when we only overshot by this tick's accel;
		# bleed gradually when carrying real extra momentum (e.g. after a dash).
		var overshoot_allowed := ground_accel * delta
		speed = cap if speed - cap <= overshoot_allowed else maxf(speed - overspeed_decel * delta, cap)
	if input_dir == Vector3.ZERO:
		speed = maxf(speed - stop_decel * delta, 0.0)

	hv = dir * speed
	velocity.x = hv.x
	velocity.z = hv.z
	velocity.y -= gravity * delta
	_try_jump()


func _state_air(delta: float) -> void:
	_air_control(delta)
	velocity.y = maxf(velocity.y - gravity * delta, -max_fall_speed)
	if climb_ready and velocity.y <= 0.0 and _try_wall_stand():
		return
	_try_jump()


## An air slash ends a wall jump-off flip (no speed change) and allows
## tumbling again. After a wall-walk backflip it also readies a wall stand.
func cancel_wall_flip() -> void:
	if not wall_jump_lock:
		return
	if _last_flip_from_walk:
		climb_ready = true
	wall_jump_lock = false
	wall_flip_cancelled.emit()


## Playtest (key log): Space and the click on the same frame, or a click while
## the dash is still carrying you to the wall, start the slash a few frames
## BEFORE the flip. The player meant "flip, then slash", so a slash that began
## at most `flip_slash_grace` ago cancels the new flip as if pressed after it.
func _slash_cancels_new_flip() -> void:
	var a := combat.action
	if (a == &"jump_slash" or a == &"air_massive") and combat.action_time <= flip_slash_grace:
		cancel_wall_flip()


func _wall_ahead() -> Dictionary:
	var f := _facing()
	var hit := _ray(global_position + Vector3.UP * 1.0, f, wall_stand_reach)
	if hit.is_empty() or _flat(hit.normal).dot(-f) < cos(deg_to_rad(wall_stand_max_angle_deg)):
		return {}
	return hit


func _try_wall_stand() -> bool:
	if not Input.is_action_pressed("move_forward"):
		return false
	var hit := _wall_ahead()
	if hit.is_empty():
		return false
	wall_normal = _flat(hit.normal)
	velocity = Vector3.ZERO
	climb_ready = false
	_set_state(State.WALL_STAND)
	return true


func _state_wall_stand(_delta: float) -> void:
	velocity = -wall_normal * 0.5  # keep contact; no gravity while standing
	var hit := _wall_ahead()
	if not Input.is_action_pressed("move_forward") or hit.is_empty() \
			or (wall_stand_max_time > 0.0 and state_time >= wall_stand_max_time):
		_set_state(State.AIR)
		return
	if _buffered("jump") and not combat.blocks_jump() and not combat.is_guarding():
		# Counts as landed: a fresh run-up, no run-in speed needed.
		wall_normal = _flat(hit.normal)
		velocity = Vector3.ZERO
		_consume("jump")
		_set_state(State.WALL_WALK)


func _state_wall_run(delta: float) -> void:
	var g := gravity * wall_run_rise_gravity_scale if velocity.y > 0.0 else 0.0
	var vy := velocity.y - g * delta
	velocity = wall_run_dir * wall_run_speed - wall_normal * 1.0  # slight hug
	velocity.y = vy

	if (_buffered("jump") and state_time >= wall_jump_min_time) or state_time >= wall_run_duration:
		_wall_jump_off()
		return
	if state_time >= wall_check_grace:
		var hit := _ray(global_position + Vector3.UP * 0.9, -wall_normal, wall_run_reach)
		var blocked := _ray(global_position + Vector3.UP * 1.0, wall_run_dir, 1.0)
		if hit.is_empty() or not blocked.is_empty():
			_wall_jump_off()  # wall ended or something ahead: jump off
			return
		_follow_wall(_flat(hit.normal))


func _state_wall_walk(_delta: float) -> void:
	velocity = -wall_normal * 0.5 + Vector3.UP * wall_walk_speed
	if (_buffered("jump") and state_time >= wall_jump_min_time) or state_time >= wall_walk_duration:
		_wall_jump_off()
		return
	if state_time >= wall_check_grace:
		var feet := _ray(global_position + Vector3.UP * 0.4, -wall_normal, wall_walk_reach)
		if feet.is_empty() or is_on_ceiling():
			_wall_jump_off(feet.is_empty())  # feet past the top: can pop onto the ledge


func _state_dash(delta: float) -> void:
	# Fixed speed, no steering, no friction. Falling speed was cancelled when the
	# dash started (see _try_dash); gravity then applies normally, so unlimited
	# air dashes never hover.
	velocity.x = _dash_dir.x * dash_speed
	velocity.z = _dash_dir.z * dash_speed
	velocity.y = maxf(velocity.y - gravity * delta, -max_fall_speed)
	if state_time >= current_dash_duration():
		# Speed is kept: it bleeds off on the ground, carries on in the air.
		_set_state(State.GROUND if is_on_floor() else State.AIR)


# --- Transitions -----------------------------------------------------------

func _after_move() -> void:
	if is_on_wall() and (state == State.AIR or state == State.DASH):
		var n := _flat(get_wall_normal())
		if n != Vector3.ZERO:
			_wall_contact_time = _clock
			_wall_contact_normal = n
			if state == State.DASH and not is_on_floor() and n.dot(_dash_dir) < -0.7:
				# Dashing head-on into a wall in the air stops the dash there, so a
				# jump pressed on contact bounces off at once (dash → wall jump →
				# slash → dash… climbs). Sliding along a wall keeps the dash.
				_set_state(State.AIR)

	match state:
		State.GROUND:
			if not is_on_floor():
				_coyote = coyote_time
				_set_state(State.AIR)
		State.AIR:
			if is_on_floor():
				_land()
				_set_state(State.GROUND)
		State.WALL_RUN, State.WALL_WALK, State.WALL_STAND:
			if is_on_floor() and state_time > 0.1 and velocity.y <= 0.0:
				_land()
				_set_state(State.GROUND)


## Space pressed: wall walk, wall run, wall bounce, or a normal jump,
## in the reference's priority order.
func _try_jump() -> void:
	if not _buffered("jump") or combat.blocks_jump():
		return  # blocked presses stay buffered
	var grounded := state == State.GROUND
	var guarding := combat.is_guarding()  # (ref) guard allows jumping, not wall moves
	if grounded and not guarding and _try_wall_walk():
		return
	if not guarding and (grounded or velocity.y > -0.1) and _try_wall_run(grounded):
		return
	if not grounded and _coyote <= 0.0:
		if not guarding:
			_try_wall_bounce()
		return
	# Normal jump: keep part of your speed, redirect part toward your input.
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	hv = hv * jump_keep_ratio + wish_dir.normalized() * hv.length() * jump_redirect_ratio
	velocity = Vector3(hv.x, jump_velocity, hv.z)
	_consume("jump")
	_coyote = 0.0
	_set_state(State.AIR)


func _try_wall_walk() -> bool:
	var f := _facing()
	if velocity.dot(f) < wall_walk_min_speed_ratio * run_speed:
		return false
	var low := _ray(global_position + Vector3.UP * 1.0, f, wall_walk_reach)
	var high := _ray(global_position + Vector3.UP * 1.6, f, wall_walk_reach)
	if low.is_empty() or high.is_empty():
		return false
	var cos_max := cos(deg_to_rad(wall_walk_max_angle_deg))
	var n := _flat(low.normal)
	if n.dot(-f) < cos_max or _flat(high.normal).dot(-f) < cos_max:
		return false
	wall_normal = n
	velocity = Vector3.ZERO
	_consume("jump")
	_set_state(State.WALL_WALK)
	return true


func _try_wall_run(from_ground: bool) -> bool:
	var f := _facing()
	var right := f.cross(Vector3.UP).normalized()
	var origin := global_position + Vector3.UP * 1.5
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	for side: Vector3 in [-right, right]:
		var hit := _ray(origin, side, wall_run_reach)
		if hit.is_empty():
			continue
		var n := _flat(hit.normal)
		if n == Vector3.ZERO or f.dot(n) >= 0.0:
			continue  # must be turned toward the wall
		var angle := rad_to_deg(acos(clampf(n.dot(-side), -1.0, 1.0)))
		if angle < wall_run_min_angle_deg or angle > wall_run_max_angle_deg:
			continue
		var t := Vector3.UP.cross(n).normalized()
		if t.dot(f) < 0.0:
			t = -t
		if hv.dot(t) < wall_run_min_speed_ratio * run_speed:
			continue
		# The wall must continue ahead, roughly flush, and the path must be clear.
		var dist := origin.distance_to(hit.position)
		var ahead_origin := origin + t * wall_run_check_ahead
		var ahead := _ray(ahead_origin, -n, wall_run_reach + 0.5)
		if ahead.is_empty() or absf(ahead_origin.distance_to(ahead.position) - dist) > 0.25:
			continue
		if not _ray(global_position + Vector3.UP * 1.0, t, 1.0).is_empty():
			continue
		wall_normal = n
		wall_run_dir = t
		velocity = t * wall_run_speed
		velocity.y = wall_run_ground_hop if from_ground else maxf(velocity.y, 0.0)
		_consume("jump")
		_set_state(State.WALL_RUN)
		return true
	return false


func _wall_jump_off(reached_top := false) -> void:
	var kind := WallFlip.SIDE
	if state == State.WALL_RUN:
		velocity = wall_run_dir * wall_run_speed + Vector3.UP * maxf(velocity.y, 0.0)
		velocity += wall_normal * wall_run_off_side + Vector3.UP * wall_run_off_up
	else:
		if Input.is_action_pressed("move_forward") and reached_top:
			kind = WallFlip.POP  # feet past the top: onto the ledge
			velocity = -wall_normal * wall_pop_forward + Vector3.UP * wall_flip_up
		elif Input.is_action_pressed("move_forward"):
			# Still a backflip (reference footage), just with almost no push away,
			# so you stay close enough to slash-cancel it and climb.
			kind = WallFlip.BACK
			velocity = wall_normal * wall_pop_back + Vector3.UP * wall_flip_up
		else:
			kind = WallFlip.BACK
			velocity = wall_normal * wall_flip_back + Vector3.UP * wall_flip_up
	_consume("jump")
	wall_jump_lock = true
	_last_flip_from_walk = state == State.WALL_WALK
	_set_state(State.AIR)
	wall_flipped.emit(kind)
	_slash_cancels_new_flip()


func _try_wall_bounce() -> bool:
	if _clock - _wall_contact_time > wall_bounce_window:
		return false
	if _clock - _last_bounce_time < wall_bounce_cooldown:
		return false
	if not _ray(global_position + Vector3.UP * 0.1, Vector3.DOWN, wall_bounce_min_height + 0.1).is_empty():
		return false
	var n := _wall_contact_normal
	var v := velocity
	v -= n * minf(v.dot(n), 0.0)  # drop the into-wall part
	v *= wall_bounce_keep
	v += n * wall_bounce_push
	v.y = wall_bounce_up
	velocity = v
	wall_normal = n
	_last_bounce_time = _clock
	_consume("jump")
	wall_jump_lock = true
	_last_flip_from_walk = false
	_set_state(State.AIR)
	wall_flipped.emit(WallFlip.BOUNCE)
	_slash_cancels_new_flip()
	return true


func _try_dash() -> void:
	if not _buffered("dash"):
		return
	# Not allowed yet: leave it buffered; it fires the moment it becomes legal.
	if _dash_cooldown > 0.0 or wall_jump_lock:
		return
	if state == State.WALL_RUN or state == State.WALL_WALK:
		return  # reference: no tumbling while on a wall
	if not combat.allows_dash():
		return  # e.g. mid-slash or guarding: stays buffered (K-style timing)
	_consume("dash")
	# (ref) sword out: a 10 m/s tumble. Gun out: a 9 m/s roll.
	dash_speed = combat.weapon().dash_speed
	dash_is_roll = combat.weapon().kind == Weapon.Kind.GUN
	_dash_dir = Vector3(_dash_request.x, 0.0, _dash_request.z).normalized()
	# A tumble stops a fall but keeps an upward jump, so you can tumble left and
	# then right within one jump. Chained tumbles still can't hover.
	velocity.y = maxf(velocity.y, 0.0)
	_set_state(State.DASH)


func _land() -> void:
	wall_jump_lock = false
	climb_ready = false


func _set_state(s: State) -> void:
	if s == state:
		return
	if state == State.DASH:
		_dash_cooldown = dash_cooldown  # counts from when the dash ends
	state = s
	state_time = 0.0
	state_changed.emit(s)


func _air_control(delta: float) -> void:
	# A small nudge, and only while slower than run speed. Real direction
	# changes in the air come from dashes and walls.
	if wish_dir == Vector3.ZERO or horizontal_speed() >= run_speed:
		return
	var nudge := wish_dir.normalized() * ground_accel * air_control * delta
	velocity.x += nudge.x
	velocity.z += nudge.z


## Follow angled walls during a wall run.
func _follow_wall(n: Vector3) -> void:
	if n == Vector3.ZERO:
		return
	wall_normal = n
	var along := wall_run_dir - n * wall_run_dir.dot(n)
	if along.length() > 0.1:
		wall_run_dir = along.normalized()


# --- Helpers ---------------------------------------------------------------

func _facing() -> Vector3:
	return _yaw_basis() * Vector3.FORWARD


func _yaw_basis() -> Basis:
	return Basis(Vector3.UP, camera_rig.yaw if camera_rig else rotation.y)


## Movement input direction right now (used by events between ticks).
func _input_dir_now() -> Vector3:
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	return (_yaw_basis() * Vector3(iv.x, 0.0, iv.y)).normalized()


func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length() > 0.01 else Vector3.ZERO


func _ray(from: Vector3, dir: Vector3, length: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * length)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)
