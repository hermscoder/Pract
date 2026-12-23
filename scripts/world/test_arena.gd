class_name TestArena
extends Node3D
## Movement test course built from code (greybox). Each section exercises
## one movement skill. Replace with a real hand-built map in M4.

const GRID_SHADER := preload("res://shaders/proto_grid.gdshader")

var _materials := {}


func _ready() -> void:
	var floor_col := Color(0.5, 0.53, 0.58)
	var wall_col := Color(0.62, 0.6, 0.68)
	var accent := Color(0.35, 0.55, 0.75)
	var warm := Color(0.75, 0.55, 0.35)

	# Floor and boundary.
	_box(Vector3(0, -0.5, 0), Vector3(120, 1, 120), floor_col)
	for side: Vector3 in [Vector3(60, 0, 0), Vector3(-60, 0, 0)]:
		_box(side + Vector3(0, 6, 0), Vector3(1, 12, 120), wall_col)
	for side: Vector3 in [Vector3(0, 0, 60), Vector3(0, 0, -60)]:
		_box(side + Vector3(0, 6, 0), Vector3(120, 12, 1), wall_col)

	# 1) Wall-run lane: long single walls to run along, with gaps between them.
	for i in 3:
		_box(Vector3(-20, 3.5, -10 - i * 14), Vector3(0.6, 7, 10), accent)

	# 2) Wall-jump chimney: two parallel walls to chain jumps upward.
	_box(Vector3(10, 7, -30), Vector3(0.6, 14, 8), accent)
	_box(Vector3(15, 7, -30), Vector3(0.6, 14, 8), accent)
	_box(Vector3(12.5, 14.25, -36), Vector3(6, 0.5, 4), warm)  # reward ledge

	# 3) Climb wall: face it and climb, then wall-jump back to the platform.
	_box(Vector3(30, 5, -20), Vector3(8, 10, 0.6), accent)
	_box(Vector3(30, 4, -14), Vector3(6, 0.5, 4), warm)

	# 3b) Wall-walk ledges: run straight at them, Space, hold W to pop on top.
	_box(Vector3(38, 1.5, -5), Vector3(6, 3, 4), warm)
	_box(Vector3(38, 2.5, 5), Vector3(6, 5, 4), warm)

	# 4) Platform stairs: gaps that need a dash-jump to clear.
	for i in 6:
		_box(Vector3(-35 + i * 7, 1 + i * 1.2, 25), Vector3(3, 0.5, 3), warm)

	# 5) Pillars for tight wall-hop chains and dodging.
	for x in 4:
		for z in 3:
			_box(Vector3(15 + x * 6, 4, 15 + z * 6), Vector3(1.5, 8, 1.5), wall_col)

	# 6) Ramp.
	var ramp := _box(Vector3(-40, 1.5, -40), Vector3(8, 0.5, 14), floor_col)
	ramp.rotation.x = deg_to_rad(-20)

	# Speed-test straight: markers every 5 m.
	for i in 9:
		_box(Vector3(45, 0.05, -40 + i * 5), Vector3(4, 0.1, 0.3), warm)


func _box(pos: Vector3, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _material(color)
	body.add_child(mi)
	add_child(body)
	return body


func _material(color: Color) -> ShaderMaterial:
	if not _materials.has(color):
		var mat := ShaderMaterial.new()
		mat.shader = GRID_SHADER
		mat.set_shader_parameter("base_color", color)
		mat.set_shader_parameter("line_color", color.darkened(0.35))
		_materials[color] = mat
	return _materials[color]
