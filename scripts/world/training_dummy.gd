class_name TrainingDummy
extends CharacterBody3D
## A target for practising combos. Flashes and shows damage when hit, gets
## launched by uppercuts and knocked back by massives. Never dies: health
## refills after a few seconds without being hit.

signal hit_taken(info: Dictionary)

@export var max_health := 200
@export var gravity := 25.0
@export var refill_delay := 3.0

var health := 200
var hits_taken := 0
var last_hit: Dictionary = {}

var _mat := StandardMaterial3D.new()
var _flash := 0.0
var _since_hit := 0.0
var _label: Label3D


func _ready() -> void:
	add_to_group(&"damageable")
	health = max_health
	var shape := CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = 1.8
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = 0.9
	add_child(col)

	_mat.albedo_color = Color(0.85, 0.82, 0.7)
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.4
	mesh.height = 1.8
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat
	mi.position.y = 0.9
	add_child(mi)

	_label = Label3D.new()
	_label.position.y = 2.3
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 48
	_label.outline_size = 8
	add_child(_label)
	_update_label()


func take_hit(info: Dictionary) -> void:
	var dmg: int = info.get("damage", 0)
	health = maxi(health - dmg, 0)
	hits_taken += 1
	last_hit = info
	_flash = 0.15
	_since_hit = 0.0
	var dir: Vector3 = info.get("dir", Vector3.ZERO)
	velocity += Vector3(dir.x, 0.0, dir.z) * float(info.get("knockback", 0.0))
	var launch: float = info.get("launch", 0.0)
	if launch > 0.0:
		velocity.y = launch
	_update_label("-%d" % dmg)
	hit_taken.emit(info)


func _physics_process(delta: float) -> void:
	velocity.y -= gravity * delta
	if is_on_floor():
		velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
	move_and_slide()

	_since_hit += delta
	if _since_hit > refill_delay and health < max_health:
		health = max_health
		_update_label()


func _process(delta: float) -> void:
	_flash = maxf(_flash - delta, 0.0)
	_mat.albedo_color = Color(1.0, 0.25, 0.2) if _flash > 0.0 else Color(0.85, 0.82, 0.7)


func _update_label(extra := "") -> void:
	_label.text = "%d / %d%s" % [health, max_health, ("\n" + extra) if extra != "" else ""]
