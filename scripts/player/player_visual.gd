class_name PlayerVisual
extends Node3D
## Placeholder body that shows what the movement is doing: leaning into wall
## runs, running up walls, and flipping off them. Purely cosmetic; it never
## affects collision. Replaced by a rigged character later.

@export var wall_run_tilt_deg := 60.0
@export var wall_walk_lean_deg := 20.0
@export var flip_duration := 0.6
@export var bounce_flip_duration := 0.5
## How quickly the body eases into a new pose (higher = snappier).
@export var pose_sharpness := 22.0

var player: Player

var _hand: Node3D       # weapon pivot, at the right hand
var _sword: MeshInstance3D
var _gun: MeshInstance3D
var _blade_mat := StandardMaterial3D.new()

var _flip_t := -1.0
var _flip_len := 0.6
var _flip_axis := Vector3.FORWARD
var _flip_from := 0.0
var _flip_sign := 1.0
var _flip_base := Basis.IDENTITY


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_build_meshes()
	player.wall_flipped.connect(_on_wall_flipped)
	player.state_changed.connect(_on_state_changed)
	player.combat.shot_fired.connect(_on_shot_fired)


func _process(delta: float) -> void:
	var xf := player.get_global_transform_interpolated()
	global_position = xf.origin + Vector3.UP * 0.9
	_pose_weapon(delta)

	if _flip_t >= 0.0:
		_flip_t += delta
		var k := clampf(_flip_t / _flip_len, 0.0, 1.0)
		var eased := 1.0 - pow(1.0 - k, 2.0)  # fast start, soft landing
		basis = Basis(_flip_axis, _flip_sign * lerpf(_flip_from, TAU, eased)) * _flip_base
		if k >= 1.0:
			_flip_t = -1.0
		return

	var target := _pose_for_state(xf.basis.orthonormalized())
	var w := 1.0 - exp(-pose_sharpness * delta)
	basis = Basis(basis.get_rotation_quaternion().slerp(target.get_rotation_quaternion(), w))


func _pose_for_state(upright: Basis) -> Basis:
	match player.state:
		Player.State.WALL_RUN:
			return _lean(player.wall_run_dir, player.wall_normal, deg_to_rad(wall_run_tilt_deg))
		Player.State.WALL_WALK:
			var f := -player.wall_normal
			var right := f.cross(Vector3.UP).normalized()
			return _lean_about(right, Basis.looking_at(f, Vector3.UP), player.wall_normal,
				deg_to_rad(wall_walk_lean_deg))
	return upright


## Upright body facing `forward`, rolled about `forward` so the head tips
## toward `away` (feet toward the wall).
func _lean(forward: Vector3, away: Vector3, angle: float) -> Basis:
	return _lean_about(forward, Basis.looking_at(forward, Vector3.UP), away, angle)


func _lean_about(axis: Vector3, base: Basis, away: Vector3, angle: float) -> Basis:
	return Basis(axis, _sign_toward(axis, away) * angle) * base


## Rotation sign about `axis` that moves the head (UP) toward `away`.
func _sign_toward(axis: Vector3, away: Vector3) -> float:
	return 1.0 if axis.cross(Vector3.UP).dot(away) >= 0.0 else -1.0


func _on_state_changed(s: Player.State) -> void:
	if s == Player.State.DASH:
		# Tumble (sword) / roll (gun): one full roll in the dash direction.
		var d := player.dash_dir()
		var axis := d.cross(Vector3.UP).normalized()
		_start_flip(axis, basis.orthonormalized(), d, 0.0, player.dash_duration)
	elif _flip_t >= 0.0 and _flip_len == player.dash_duration and not player.is_on_wall_move():
		_flip_t = -1.0  # a slash cut the tumble short


## Placeholder weapon poses driven by the combat action. A real model plays
## animations instead (see docs/ANIMATION_CONTRACT.md).
func _pose_weapon(delta: float) -> void:
	var c := player.combat
	var is_gun := c.weapon().kind == Weapon.Kind.GUN
	_sword.visible = not is_gun
	_gun.visible = is_gun
	var t: Dictionary = Moves.timing(c.action)
	var dur: float = t.get("duration", 0.0)
	var k := clampf(c.action_time / dur, 0.0, 1.0) if dur > 0.0 else 0.0
	var rest := Basis.from_euler(Vector3(-0.5, 0.3, 0.0))
	var target := rest
	var pos := Vector3(0.45, 0.05, -0.15)
	match c.action:
		&"slash1", &"slash3", &"jump_slash":
			target = Basis.from_euler(Vector3(-0.2, lerpf(1.4, -1.6, k), lerpf(0.6, -0.4, k)))
		&"slash2", &"slash4":
			target = Basis.from_euler(Vector3(-0.2, lerpf(-1.6, 1.4, k), lerpf(-0.4, 0.6, k)))
		&"guard", &"guard_end":
			target = Basis.from_euler(Vector3(0.0, PI / 2.0, 0.2))
			pos = Vector3(0.0, 0.45, -0.45)
		&"charge":
			target = Basis.from_euler(Vector3(1.2, 0.2, 0.0))
			pos = Vector3(0.35, 0.6, 0.1)
		&"uppercut":
			target = Basis.from_euler(Vector3(lerpf(-1.4, 1.4, k), 0.0, 0.0))
		&"charged_slash", &"air_massive":
			target = Basis.from_euler(Vector3(0.0, lerpf(0.0, TAU, k), 0.0))
	if is_gun:
		target = Basis.IDENTITY
		pos = Vector3(0.4, 0.25, -0.35)
	var w := 1.0 if String(c.action).begins_with("slash") or c.action == &"jump_slash" else 1.0 - exp(-30.0 * delta)
	_hand.basis = Basis(_hand.basis.get_rotation_quaternion().slerp(target.get_rotation_quaternion(), w))
	_hand.position = _hand.position.lerp(pos, 1.0 - exp(-30.0 * delta))
	var glow := c.is_charged() or c.action == &"charge"
	_blade_mat.emission_enabled = glow
	_blade_mat.emission = Color(0.4, 0.8, 1.0)
	_blade_mat.emission_energy_multiplier = 2.0


## Brief tracer line per pellet (yellow when it hit something damageable).
func _on_shot_fired(from: Vector3, to: Vector3, hit: bool) -> void:
	var start := _gun.global_position if _gun.is_inside_tree() else from
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.3) if hit else Color(0.9, 0.9, 0.9, 0.6)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	im.surface_add_vertex(start)
	im.surface_add_vertex(to)
	im.surface_end()
	var line := MeshInstance3D.new()
	line.mesh = im
	line.top_level = true
	get_tree().current_scene.add_child(line) if get_tree().current_scene else add_child(line)
	get_tree().create_timer(0.08).timeout.connect(line.queue_free)


func _on_wall_flipped(kind: Player.WallFlip) -> void:
	var n := player.wall_normal
	match kind:
		Player.WallFlip.SIDE:
			# Cartwheel off the wall around the running direction.
			var f := player.wall_run_dir
			_start_flip(f, Basis.looking_at(f, Vector3.UP), n,
				deg_to_rad(wall_run_tilt_deg), flip_duration)
		Player.WallFlip.BACK:
			# Backflip off a wall you ran up.
			var f := -n
			var right := f.cross(Vector3.UP).normalized()
			_start_flip(right, Basis.looking_at(f, Vector3.UP), n,
				deg_to_rad(wall_walk_lean_deg), flip_duration)
		Player.WallFlip.BOUNCE:
			var axis := Vector3.UP.cross(n).normalized()
			_start_flip(axis, basis.orthonormalized(), n, 0.0, bounce_flip_duration)
		Player.WallFlip.POP:
			pass  # popping up onto a ledge: no flip


func _start_flip(axis: Vector3, base: Basis, away: Vector3, from_angle: float, length: float) -> void:
	_flip_axis = axis
	_flip_base = base
	_flip_sign = _sign_toward(axis, away)
	_flip_from = from_angle
	_flip_len = length
	_flip_t = 0.0


func _build_meshes() -> void:
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.95, 0.42, 0.18)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.08, 0.1, 0.14)

	var capsule := CapsuleMesh.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	_add_mesh(capsule, body_mat, Vector3.ZERO)

	# Visor = face direction (-Z is forward). Boots = where the feet are.
	var visor := BoxMesh.new()
	visor.size = Vector3(0.5, 0.14, 0.2)
	_add_mesh(visor, dark, Vector3(0.0, 0.6, -0.33))
	var boots := BoxMesh.new()
	boots.size = Vector3(0.55, 0.16, 0.5)
	_add_mesh(boots, dark, Vector3(0.0, -0.8, -0.08))

	# Weapons hang off a hand pivot; the blade points along the pivot's -Z.
	_hand = Node3D.new()
	_hand.position = Vector3(0.45, 0.05, -0.15)
	add_child(_hand)
	_blade_mat.albedo_color = Color(0.85, 0.88, 0.95)
	_blade_mat.metallic = 0.6
	var blade := BoxMesh.new()
	blade.size = Vector3(0.05, 0.12, 1.1)
	_sword = MeshInstance3D.new()
	_sword.mesh = blade
	_sword.material_override = _blade_mat
	_sword.position = Vector3(0.0, 0.0, -0.6)
	_hand.add_child(_sword)
	var gun_mesh := BoxMesh.new()
	gun_mesh.size = Vector3(0.1, 0.16, 0.45)
	_gun = MeshInstance3D.new()
	_gun.mesh = gun_mesh
	_gun.material_override = dark
	_hand.add_child(_gun)


func _add_mesh(mesh: Mesh, mat: Material, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
