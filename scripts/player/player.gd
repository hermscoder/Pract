class_name Player
extends CharacterBody3D
## Pract movement controller (M1).
##
## Movement is a small explicit state machine. Every timing value is an
## @export so it can be tuned live in the editor's Inspector.
## Design rule: tech (dash-jump, wall chains, air-strafing) is *intended*,
## not accidental. If you want a tech to exist, give it a rule here.

signal state_changed(new_state: State)

enum State { GROUND, AIR, WALL_RUN, WALL_CLIMB, DASH }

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
@export var jump_buffer_time := 0.12

@export_group("Wall")
@export var wall_run_speed := 11.0
@export var wall_run_duration := 0.9
@export var wall_run_lift := 3.5
@export var wall_run_gravity_scale := 0.2
@export var wall_climb_speed := 8.0
@export var wall_climb_duration := 0.45
@export var wall_jump_push := 9.0
@export var wall_jump_up := 9.5
## Input must point this much into the wall (dot product) to climb instead of run.
@export var wall_climb_input_threshold := 0.8

@export_group("Dash")
@export var dash_speed := 19.0
@export var dash_duration := 0.22
@export var dash_cooldown := 0.4
## Speed kept when a dash ends normally (not cancelled).
@export var dash_exit_speed := 11.0
## Earliest time into a dash that a jump may cancel it (keeps dash speed).
@export var dash_jump_cancel_time := 0.08
@export var air_dashes := 1
@export var double_tap_window := 0.22

var state: State = State.AIR
var state_time := 0.0
## Node that exposes a `yaw: float` (the camera rig). The player faces camera yaw.
var camera_rig: Node3D
var wish_dir := Vector3.ZERO

var _coyote := 0.0
var _jump_buffer := 0.0
var _dash_cooldown := 0.0
var _dash_request := Vector3.ZERO
var _dash_dir := Vector3.ZERO
var _dash_from_ground := false
var _air_dashes_left := 1
var _wall_normal := Vector3.ZERO
var _wall_run_dir := Vector3.ZERO
var _last_wall_normal := Vector3.ZERO
var _clock := 0.0
var _last_tap := {}

const TAP_DIRS := {
	"move_forward": Vector3(0, 0, -1),
	"move_back": Vector3(0, 0, 1),
	"move_left": Vector3(-1, 0, 0),
	"move_right": Vector3(1, 0, 0),
}


func _ready() -> void:
	_build_placeholder_body()
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(46.0)
	_air_dashes_left = air_dashes


func _physics_process(delta: float) -> void:
	_read_input(delta)
	state_time += delta

	if state != State.DASH:
		_try_dash()

	match state:
		State.GROUND: _state_ground(delta)
		State.AIR: _state_air(delta)
		State.WALL_RUN: _state_wall_run(delta)
		State.WALL_CLIMB: _state_wall_climb(delta)
		State.DASH: _state_dash(delta)

	move_and_slide()
	_after_move()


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
	var yaw := rotation.y
	if camera_rig:
		yaw = camera_rig.yaw
	rotation.y = yaw
	var yaw_basis := Basis(Vector3.UP, yaw)

	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	wish_dir = yaw_basis * Vector3(iv.x, 0.0, iv.y)

	_jump_buffer = maxf(_jump_buffer - delta, 0.0)
	_coyote = maxf(_coyote - delta, 0.0)
	_dash_cooldown = maxf(_dash_cooldown - delta, 0.0)
	if Input.is_action_just_pressed("jump"):
		_jump_buffer = jump_buffer_time

	# Dash: Shift + direction, or double-tap a direction.
	if Input.is_action_just_pressed("dash"):
		_dash_request = wish_dir.normalized() if wish_dir != Vector3.ZERO else -global_basis.z
	for action: String in TAP_DIRS:
		if Input.is_action_just_pressed(action):
			if _clock - _last_tap.get(action, -10.0) <= double_tap_window:
				_dash_request = yaw_basis * TAP_DIRS[action]
				_last_tap[action] = -10.0
			else:
				_last_tap[action] = _clock


# --- States ----------------------------------------------------------------

func _state_ground(delta: float) -> void:
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var input_dir := wish_dir.normalized()
	hv += input_dir * ground_accel * delta

	var speed := hv.length()
	var dir := hv / speed if speed > 0.0001 else Vector3.ZERO
	var facing := -global_basis.z
	var cap := run_speed if dir.dot(facing) > cos(deg_to_rad(forward_cone_deg)) else back_speed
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
	_try_ground_jump()


func _state_air(delta: float) -> void:
	_air_control(delta)
	velocity.y = maxf(velocity.y - gravity * delta, -max_fall_speed)
	if _try_ground_jump():
		return
	if is_on_wall():
		var n := _flat_wall_normal()
		if _jump_buffer > 0.0:
			_wall_jump(n)
		else:
			_try_start_wall_move(n)


func _state_wall_run(delta: float) -> void:
	var vy := velocity.y - gravity * wall_run_gravity_scale * delta
	velocity = _wall_run_dir * wall_run_speed - _wall_normal * 3.0
	velocity.y = vy
	if _jump_buffer > 0.0:
		_wall_jump(_wall_normal)
	elif state_time >= wall_run_duration:
		_leave_wall()


func _state_wall_climb(_delta: float) -> void:
	var t := state_time / wall_climb_duration
	velocity = -_wall_normal * 3.0
	velocity.y = wall_climb_speed * (1.0 - t * 0.5)
	if _jump_buffer > 0.0:
		_wall_jump(_wall_normal)
	elif state_time >= wall_climb_duration:
		_leave_wall()


func _state_dash(delta: float) -> void:
	velocity.x = _dash_dir.x * dash_speed
	velocity.z = _dash_dir.z * dash_speed
	if _dash_from_ground:
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0  # air dash holds altitude

	if _jump_buffer > 0.0 and state_time >= dash_jump_cancel_time:
		if is_on_floor():
			# Dash-jump cancel: keeps full dash speed. Core speed tech.
			velocity.y = jump_velocity
			_jump_buffer = 0.0
			_set_state(State.AIR)
			return
		if is_on_wall():
			_wall_jump(_flat_wall_normal())
			return

	if state_time >= dash_duration:
		var hv := Vector3(velocity.x, 0.0, velocity.z).limit_length(dash_exit_speed)
		velocity.x = hv.x
		velocity.z = hv.z
		_set_state(State.GROUND if is_on_floor() else State.AIR)


# --- Transitions -----------------------------------------------------------

func _after_move() -> void:
	match state:
		State.GROUND:
			if not is_on_floor():
				_coyote = coyote_time
				_set_state(State.AIR)
		State.AIR:
			if is_on_floor():
				_land()
				_set_state(State.GROUND)
		State.WALL_RUN, State.WALL_CLIMB:
			if is_on_floor():
				_land()
				_set_state(State.GROUND)
			elif not is_on_wall():
				_leave_wall()
			elif state == State.WALL_RUN:
				# Follow curved/angled walls.
				var n := _flat_wall_normal()
				if n != Vector3.ZERO:
					_wall_normal = n
					var along := _wall_run_dir - n * _wall_run_dir.dot(n)
					if along.length() > 0.1:
						_wall_run_dir = along.normalized()


func _try_ground_jump() -> bool:
	if _jump_buffer > 0.0 and (state == State.GROUND or _coyote > 0.0):
		# Jumping trades momentum for direction: keep part of your speed,
		# redirect part of it toward your input. Arcs are committed after this.
		var hv := Vector3(velocity.x, 0.0, velocity.z)
		hv = hv * jump_keep_ratio + wish_dir.normalized() * hv.length() * jump_redirect_ratio
		velocity = Vector3(hv.x, jump_velocity, hv.z)
		_jump_buffer = 0.0
		_coyote = 0.0
		_set_state(State.AIR)
		return true
	return false


func _try_start_wall_move(n: Vector3) -> void:
	if n == Vector3.ZERO or wish_dir == Vector3.ZERO:
		return
	# Can't re-grab the wall you just left until you land or touch another wall.
	if _last_wall_normal != Vector3.ZERO and n.dot(_last_wall_normal) > 0.9:
		return
	var dir := wish_dir.normalized()
	var into := -dir.dot(n)
	var along := dir - n * dir.dot(n)
	if into >= wall_climb_input_threshold and velocity.y > -3.0:
		_wall_normal = n
		_set_state(State.WALL_CLIMB)
	elif along.length() > 0.45:
		_wall_normal = n
		_wall_run_dir = along.normalized()
		velocity.y = maxf(velocity.y, wall_run_lift)
		_set_state(State.WALL_RUN)


func _wall_jump(n: Vector3) -> void:
	var hv := n * wall_jump_push
	if wish_dir != Vector3.ZERO:
		var along := wish_dir - n * wish_dir.dot(n)
		hv += along * run_speed * 0.6
	velocity = Vector3(hv.x, wall_jump_up, hv.z)
	_last_wall_normal = n
	_jump_buffer = 0.0
	_air_dashes_left = air_dashes  # wall jumps refresh the air dash
	_set_state(State.AIR)


func _leave_wall() -> void:
	_last_wall_normal = _wall_normal
	_set_state(State.AIR)


func _try_dash() -> void:
	if _dash_request == Vector3.ZERO:
		return
	var dir := _dash_request
	_dash_request = Vector3.ZERO
	if _dash_cooldown > 0.0:
		return
	var grounded := state == State.GROUND
	if not grounded:
		if _air_dashes_left <= 0:
			return
		_air_dashes_left -= 1
		if state == State.WALL_RUN or state == State.WALL_CLIMB:
			_last_wall_normal = _wall_normal
	_dash_dir = Vector3(dir.x, 0.0, dir.z).normalized()
	_dash_from_ground = grounded
	_dash_cooldown = dash_cooldown
	_set_state(State.DASH)


func _land() -> void:
	_air_dashes_left = air_dashes
	_last_wall_normal = Vector3.ZERO


func _set_state(s: State) -> void:
	if s == state:
		return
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


func _flat_wall_normal() -> Vector3:
	var n := get_wall_normal()
	n.y = 0.0
	return n.normalized() if n.length() > 0.01 else Vector3.ZERO


# --- Placeholder visuals (replaced by a real character in a later milestone) -

func _build_placeholder_body() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = 1.8
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = 0.9
	add_child(col)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.95, 0.42, 0.18)
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	var body := MeshInstance3D.new()
	body.mesh = capsule
	body.material_override = body_mat
	body.position.y = 0.9
	add_child(body)

	# Visor shows which way the player faces (-Z is forward in Godot).
	var visor_mat := StandardMaterial3D.new()
	visor_mat.albedo_color = Color(0.08, 0.1, 0.14)
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 0.14, 0.2)
	var visor := MeshInstance3D.new()
	visor.mesh = box
	visor.material_override = visor_mat
	visor.position = Vector3(0.0, 1.5, -0.33)
	add_child(visor)
