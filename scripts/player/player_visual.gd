class_name PlayerVisual
extends Node3D
## The player's look. Purely cosmetic; never affects collision or gameplay.
##
## Without a model: a placeholder capsule with procedural poses (wall-run lean,
## flips, sword dash lean, gun roll, sword swings).
## With a model: drop it at res://assets/characters/player.glb (or .gltf/.tscn)
## and it replaces the capsule; animations play by the names in
## docs/ANIMATION_CONTRACT.md, retimed to match gameplay.

const MODEL_PATHS := ["res://assets/characters/player.tscn",
	"res://assets/characters/player.glb", "res://assets/characters/player.gltf"]
## Bones the weapon placeholders attach to, if the model has no weapons of its own.
const HAND_BONES := ["hand_r", "hand.R", "RightHand", "mixamorig:RightHand", "Hand_R"]
## Weapon models on the character's grip bone: weapon id → [scene, offset down
## the bone]. Offsets from the model viewer. Weapons without one keep the
## placeholder box.
const GRIP_BONE := "mixamorig:RightHandGrip"
const WEAPON_MODELS := {
	&"sword": ["res://assets/models/katana.glb", 0.16],
	&"shotgun": ["res://assets/models/shotgun.glb", 0.055],
}

## Character model. Empty = look in MODEL_PATHS, else use the capsule.
@export var model_scene: PackedScene
## glTF models face +Z; Pract's forward is -Z, so they're turned around.
@export var model_faces_plus_z := true
## Lean / flip / roll the whole body procedurally. On for the capsule; off by
## default with a model (its animations should do this).
@export var procedural_poses := true
## Blend time between animations.
@export var anim_blend := 0.08

@export var wall_run_tilt_deg := 60.0
@export var wall_walk_lean_deg := 20.0
## How far the body leans into a sword dash.
@export var sword_dash_lean_deg := 30.0
@export var flip_duration := 0.6
@export var bounce_flip_duration := 0.5
## How quickly the body eases into a new pose (higher = snappier).
@export var pose_sharpness := 22.0

var player: Player

var _hand: Node3D       # weapon pivot, at the right hand
var _sword: MeshInstance3D
var _gun: MeshInstance3D
## Weapon id → weapon model node on the grip bone (with a character model).
var _weapon_models := {}
## False while the model lacks the clip for what the player is doing: the
## whole body then leans and flips like the capsule, so states stay readable.
var _body_from_clip := true
var _blade_mat := StandardMaterial3D.new()

var _model: Node3D
var _anim: AnimationPlayer
var _current_anim: StringName = &""
var _restart_anim := false
var _flip_anim: StringName = &""
var _placeholder_body: Array[Node3D] = []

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
	player.combat.action_started.connect(func(_a: StringName) -> void: _restart_anim = true)
	player.wall_flip_cancelled.connect(_on_flip_cancelled)
	if model_scene == null:
		for path: String in MODEL_PATHS:
			if ResourceLoader.exists(path):
				model_scene = load(path)
				break
	if model_scene:
		_load_model()


## Swap the capsule for a character model after start (loadout menu).
func use_model(scene: PackedScene) -> void:
	if _model or scene == null:
		return
	model_scene = scene
	_load_model()


## Name of the clip playing now ("" without a model). Handy for tests and debugging.
func current_animation() -> StringName:
	return _current_anim


func _load_model() -> void:
	_model = model_scene.instantiate() as Node3D
	_model.position = Vector3(0.0, -0.9, 0.0)  # model origin at the feet
	if model_faces_plus_z:
		_model.rotation.y = PI
	add_child(_model)
	for n in _placeholder_body:
		n.visible = false
	procedural_poses = false
	_anim = _find_anim_player(_model)
	var skeleton := _find_skeleton(_model)
	if skeleton:
		for want: String in HAND_BONES:
			var bone := _bone_named(skeleton, want)
			if bone != "":
				var attach := BoneAttachment3D.new()
				attach.bone_name = bone
				skeleton.add_child(attach)
				_hand.reparent(attach, false)
				_hand.transform = Transform3D.IDENTITY
				break
		var grip_bone := _bone_named(skeleton, GRIP_BONE)
		if grip_bone != "":
			var grip := BoneAttachment3D.new()
			grip.bone_name = grip_bone
			skeleton.add_child(grip)
			for id: StringName in WEAPON_MODELS:
				var spec: Array = WEAPON_MODELS[id]
				if not ResourceLoader.exists(spec[0]):
					continue
				var w := (load(spec[0]) as PackedScene).instantiate() as Node3D
				w.position = Vector3(0.0, -float(spec[1]), 0.0)
				w.visible = false
				grip.add_child(w)
				_weapon_models[id] = w


## The skeleton's name for `want`. Godot may rename "mixamorig:X" on import,
## so an exact match is tried first, then any bone ending in X.
func _bone_named(skeleton: Skeleton3D, want: String) -> String:
	if skeleton.find_bone(want) >= 0:
		return want
	var tail := want.get_slice(":", 1) if want.contains(":") else ""
	if tail == "":
		return ""
	for i in skeleton.get_bone_count():
		var n := skeleton.get_bone_name(i)
		if n.ends_with(":" + tail) or n.ends_with("_" + tail) or n == tail:
			return n
	return ""


func _find_anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for child in n.get_children():
		var found := _find_anim_player(child)
		if found:
			return found
	return null


func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for child in n.get_children():
		var found := _find_skeleton(child)
		if found:
			return found
	return null


func _update_animation() -> void:
	if player.state != Player.State.AIR:
		_flip_anim = &""
	var want := AnimationContract.resolve(player, _flip_anim)
	var clip: StringName = &""
	for n: StringName in want["names"]:
		if _anim.has_animation(n):
			clip = n
			break
	_body_from_clip = _covers(want["names"], clip)
	if clip == &"":
		clip = &"idle" if _anim.has_animation(&"idle") else &""
	if clip == &"":
		return
	if clip == _current_anim and not _restart_anim:
		return
	_restart_anim = false
	_current_anim = clip
	var a := _anim.get_animation(clip)
	a.loop_mode = Animation.LOOP_LINEAR if want["loop"] else Animation.LOOP_NONE
	var speed := 1.0
	var dur: float = want["duration"]
	if dur > 0.0 and a.length > 0.0 and not want["loop"]:
		speed = a.length / dur  # retime the clip to the gameplay length
	_anim.play(clip, anim_blend, speed)
	if _anim.current_animation == String(clip):
		_anim.seek(0.0, true)


## True if `clip` is a real animation of what was asked for: the first name
## or a variant of it (same family, e.g. roll_forward for roll_left), not a
## generic stand-in like jump_up for a wall flip or idle for a dash.
func _covers(names: Array, clip: StringName) -> bool:
	if clip == &"" or names.is_empty():
		return false
	var family := String(names[0]).get_slice("_", 0)
	for n: StringName in names:
		if not String(n).begins_with(family):
			return false
		if n == clip:
			return true
	return false


func _process(delta: float) -> void:
	var xf := player.get_global_transform_interpolated()
	global_position = xf.origin + Vector3.UP * 0.9
	if _anim:
		_update_animation()
	if _model:
		var w := player.combat.weapon()
		var has_model := _weapon_models.has(w.id)
		for id: StringName in _weapon_models:
			_weapon_models[id].visible = id == w.id
		_sword.visible = not has_model and w.kind == Weapon.Kind.SWORD
		_gun.visible = not has_model and w.kind == Weapon.Kind.GUN
	else:
		_pose_weapon(delta)
	if not procedural_poses and _body_from_clip:
		basis = Basis(Vector3.UP, player.rotation.y)
		_flip_t = -1.0  # the clip moves the body (e.g. a roll clip): no body spin
		return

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
		Player.State.DASH:
			if not player.dash_is_roll:
				# Sword dash: no roll, a low forward-leaning lunge into the dash direction.
				var d := player.dash_dir()
				return _lean_about(d.cross(Vector3.UP).normalized(), upright, d,
					deg_to_rad(sword_dash_lean_deg))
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
	if s == Player.State.DASH and player.dash_is_roll:
		# Gun out: one full roll in the dash direction. (Sword dash leans instead.)
		var d := player.dash_dir()
		var axis := d.cross(Vector3.UP).normalized()
		_start_flip(axis, basis.orthonormalized(), d, 0.0, player.current_dash_duration())
	elif _flip_t >= 0.0 and _flip_len == player.current_dash_duration() and not player.is_on_wall_move():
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


## (ref) An air slash cancels a wall jump-off flip (not a gun roll).
func _on_flip_cancelled() -> void:
	if _flip_t >= 0.0 and _flip_len != player.current_dash_duration():
		_flip_t = -1.0
		_flip_anim = &""


func _on_wall_flipped(kind: Player.WallFlip) -> void:
	var n := player.wall_normal
	match kind:
		Player.WallFlip.SIDE:
			var right := player.wall_run_dir.cross(Vector3.UP)
			_flip_anim = &"wall_flip_right" if n.dot(right) < 0.0 else &"wall_flip_left"
		Player.WallFlip.BACK:
			_flip_anim = &"wall_flip_back"
		Player.WallFlip.POP:
			_flip_anim = &"wall_pop"
		Player.WallFlip.BOUNCE:
			_flip_anim = &"wall_bounce"
	_restart_anim = true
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
	_placeholder_body.append(mi)
