class_name Bobber extends RigidBody3D

@export var fish_on_hook_notification : Label3D
@export var hooked_on_grace_period : Timer
@export var should_freeze : bool = false
@export var ray_cast : RayCast3D
@export var shape_cast : ShapeCast3D
@export var mesh : MeshInstance3D

var is_active : bool = false
signal toggle_active(active : bool)
signal fish_bit_bobber(caught : bool)

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	body_entered.connect(_bobber_hit)
	fish_on_hook_notification.visible = false
	hooked_on_grace_period.timeout.connect(_timeout)
	toggle_active.connect(_update_active_state)

func _update_active_state(new_state : bool) -> void:
	is_active = new_state

func hit_water() -> void:
	_stop_moving_bobber()
	toggle_active.emit(true)

func leave_water() -> void:
	toggle_active.emit(false)

## TODO[Ethan]: Should just move this label into living on the player so we
## don't have to worry about setting a position
func notify_fish_on_hook(start_location : Vector3):
	fish_on_hook_notification.visible = true
	fish_on_hook_notification.global_position = start_location # set to where the bobber is at
	fish_on_hook_notification.global_position.y += 3
	await get_tree().create_timer(1).timeout
	fish_on_hook_notification.visible = false


func reel_in_bobber(start_location : Vector3):
	hooked_on_grace_period.stop()
	toggle_active.emit(false)
	freeze = true
	top_level = false
	set_physics_process(false)
	global_position = start_location
	fish_on_hook_notification.visible = false


## Sometimes this isn't enough to detect colliding with the ground, see _physics_process
func _bobber_hit(body: Node) -> void:
	print("[bobber] hit something ", body.name)
	if body is CollisionObject3D:
		# Get the raw bitmask integers
		var other_layer: int = body.collision_layer
		var other_mask: int = body.collision_mask
		
		#if we hit a spawnable
		if other_layer & 4:
			hooked_on_grace_period.start(randf_range(4, 10))
			#TODO make fish swim around bobber and play animation + sound for splashing
			fish_bit_bobber.emit(true)
	_stop_moving_bobber()


#TODO dont reel in automatically when a fish breaks off hook we need something to happen though here
#presumably the fish would swim away and bobber would stay.
func _timeout() -> void:
	fish_bit_bobber.emit(false)

func _stop_moving_bobber() -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	set_deferred("freeze", should_freeze)
