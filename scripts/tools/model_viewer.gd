extends Node3D
## Standalone model viewer for checking assets made with Sculta.
##
## Run:  ./tools/view.sh sword        (or any path to a .glb)
## Loads the GLB straight from disk (no editor import needed) and reloads it
## automatically whenever the file changes, so a re-export shows up live.
##
## Controls: left-drag orbit · right-drag pan · wheel zoom · F reframe
##           C toggle size-reference capsule · Esc quit

const DEFAULT_MODEL := "res://assets/models/sword.glb"
const PLAYER_RADIUS := 0.4   # matches Player's CapsuleShape3D
const PLAYER_HEIGHT := 1.8

var model_path := DEFAULT_MODEL
var _model: Node3D
var _mtime := 0
var _poll := 0.0

var _cam: Camera3D
var _pivot := Vector3(0, 0.6, 0)
var _yaw := PI + 0.5   # start in front: models face -Z (Godot forward)
var _pitch := -0.25
var _dist := 2.0
var _capsule: MeshInstance3D
var _label: Label


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		model_path = _resolve(args[0])
	_build_environment()
	_build_ui()
	_cam = Camera3D.new()
	_cam.fov = 40.0
	add_child(_cam)
	_load_model()
	_frame()
	# Optional camera overrides, for scripted screenshots:
	#   view.sh char_f yaw=3.14 pitch=-0.1 dist=0.6 focus=1.58
	for a in args.slice(1):
		var kv := a.split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"yaw": _yaw = kv[1].to_float()
			"pitch": _pitch = kv[1].to_float()
			"dist": _dist = kv[1].to_float()
			"focus": _pivot.y = kv[1].to_float()


func _resolve(arg: String) -> String:
	if arg.begins_with("res://") or arg.is_absolute_path():
		return arg
	if not arg.contains("/") and not arg.ends_with(".glb"):
		return "res://assets/models/%s.glb" % arg
	return "res://" + arg


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.17, 0.18, 0.2)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.57, 0.62)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 1.0
	env.glow_bloom = 0.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-45, 35, 0)
	key.light_energy = 1.2
	key.shadow_enabled = true
	add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, 210, 0)
	rim.light_energy = 0.5
	add_child(rim)

	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(6, 6)
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.24, 0.25, 0.28)
	floor_mat.roughness = 0.9
	floor_mesh.material = floor_mat
	var floor_node := MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	add_child(floor_node)

	var cap := CapsuleMesh.new()
	cap.radius = PLAYER_RADIUS
	cap.height = PLAYER_HEIGHT
	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = Color(0.9, 0.9, 1.0, 0.18)
	cap_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cap_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cap.material = cap_mat
	_capsule = MeshInstance3D.new()
	_capsule.mesh = cap
	_capsule.position = Vector3(-0.8, PLAYER_HEIGHT / 2.0, 0)
	add_child(_capsule)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(16, 28)
	_label.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	layer.add_child(_label)


func _load_model() -> void:
	var abs_path := ProjectSettings.globalize_path(model_path)
	if not FileAccess.file_exists(abs_path):
		_set_status("Not found: %s" % model_path)
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(abs_path, state)
	if err != OK:
		_set_status("Failed to load %s (error %d)" % [model_path, err])
		return
	var scene := doc.generate_scene(state)
	if scene == null:
		_set_status("Could not build scene from %s" % model_path)
		return
	if _model:
		_model.queue_free()
	_model = Node3D.new()
	_model.add_child(scene)
	add_child(_model)
	_mtime = FileAccess.get_modified_time(abs_path)

	# Stand the model on the floor and centre it horizontally.
	var box := _model_aabb()
	_model.position = Vector3(-box.get_center().x, -box.position.y, -box.get_center().z)
	_set_status("%s   size %.2f × %.2f × %.2f m" % [model_path.get_file(), box.size.x, box.size.y, box.size.z])


func _model_aabb() -> AABB:
	var box := AABB()
	var first := true
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var b: AABB = (_model.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _frame() -> void:
	if _model == null:
		return
	var box := _model_aabb()
	box.position += _model.position
	_pivot = box.get_center()
	_dist = maxf(box.size.length() * 2.6, 0.5)


func _set_status(text: String) -> void:
	_label.text = text + "\nleft-drag orbit · right-drag pan · wheel zoom · F frame · C capsule · Esc quit"


func _process(delta: float) -> void:
	_poll += delta
	if _poll > 0.5:
		_poll = 0.0
		var abs_path := ProjectSettings.globalize_path(model_path)
		if FileAccess.file_exists(abs_path) and FileAccess.get_modified_time(abs_path) != _mtime:
			_load_model()
	var offset := Vector3(0, 0, _dist).rotated(Vector3.RIGHT, _pitch).rotated(Vector3.UP, _yaw)
	_cam.position = _pivot + offset
	_cam.look_at(_pivot)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_yaw -= mm.relative.x * 0.01
			_pitch = clampf(_pitch - mm.relative.y * 0.01, -1.5, 1.5)
		elif mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			var basis := _cam.global_transform.basis
			var k := _dist * 0.0015
			_pivot += (-basis.x * mm.relative.x + basis.y * mm.relative.y) * k
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_dist = maxf(_dist * 0.9, 0.1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_dist = minf(_dist * 1.1, 50.0)
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_F:
				_frame()
			KEY_C:
				_capsule.visible = not _capsule.visible
			KEY_ESCAPE:
				get_tree().quit()
