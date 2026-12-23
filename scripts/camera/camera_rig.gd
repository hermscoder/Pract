class_name CameraRig
extends Node3D
## Third-person over-the-shoulder camera. Owns aim (yaw/pitch); the player
## reads `yaw` so the character always faces where you aim.

@export var target: Node3D
@export var mouse_sensitivity := 0.0025
@export var distance := 4.0
@export var height := 1.6
@export var shoulder_offset := 0.6
@export var min_pitch := -1.35
@export var max_pitch := 1.1

var yaw := 0.0
var pitch := -0.2

var _spring: SpringArm3D
var _camera: Camera3D


func _ready() -> void:
	top_level = true
	# Moved every rendered frame from the target's interpolated transform.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	_spring = SpringArm3D.new()
	_spring.spring_length = distance
	_spring.margin = 0.2
	_spring.position.x = shoulder_offset
	add_child(_spring)

	_camera = Camera3D.new()
	_camera.fov = 75.0
	_spring.add_child(_camera)
	_camera.make_current()

	if target is CollisionObject3D:
		_spring.add_excluded_object((target as CollisionObject3D).get_rid())

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		yaw = wrapf(yaw - motion.relative.x * mouse_sensitivity, -PI, PI)
		pitch = clampf(pitch - motion.relative.y * mouse_sensitivity, min_pitch, max_pitch)
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Ray from the camera through the crosshair: [origin, direction].
func aim_ray() -> Array[Vector3]:
	return [_camera.global_position, -_camera.global_basis.z]


func _process(_delta: float) -> void:
	if target:
		global_position = target.get_global_transform_interpolated().origin + Vector3.UP * height
	rotation = Vector3(0.0, yaw, 0.0)
	_spring.rotation.x = pitch
