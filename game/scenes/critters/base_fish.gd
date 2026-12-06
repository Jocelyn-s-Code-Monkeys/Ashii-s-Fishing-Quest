class_name BaseFish extends RigidBody3D

var fish_info : FishSystem.FishInfo

func _ready() -> void:
	body_entered.connect(_collide_with_body)

func enter_water() -> void:
	fish_info.in_water = true

func exit_water() -> void:
	fish_info.in_water = false

@export var collision_shape : CollisionShape3D
func get_height() -> float:
	var box := collision_shape.shape as BoxShape3D
	return box.size.y

func _collide_with_body(body : Node3D) -> void:
	print("colliding with")
	if not body is Bobber:
		return
	var bobber := body as Bobber
	bobber.fish_bit_bobber.emit(true)
