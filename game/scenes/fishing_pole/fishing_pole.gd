class_name FishingPole extends Node3D

@export var item_resource: Item

@export var bobber: Bobber
@export var line: MeshInstance3D

@export var fishing_line_start: Marker3D
@export var bobber_marker: Marker3D
@export var bobber_start_position: Marker3D
@export var aim_location : Marker3D
@export var hit_location : Node3D

# ----Sound----
@export var audio_player: AudioStreamPlayer
var hook_sfx = preload("res://audio/sfx/ui_exclaim.mp3")

var bobber_cast: bool = false
var fish_currently_hooked: bool = false
const CASTING_SPEED : float = 1500

func _ready() -> void:
	bobber.set_physics_process(false)
	bobber.fish_bit_bobber.connect(fish_hooked)
	
	audio_player.stream = hook_sfx


func _process(_delta: float) -> void:
	## Docs: https://docs.godotengine.org/en/stable/tutorials/3d/procedural_geometry/immediatemesh.html
	# Clean up before drawing.
	line.mesh.clear_surfaces()

	# Only draw the line when the bobber is actually out
	if not bobber_cast:
		return

	# Begin draw.
	line.mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)

	# Draw mesh.
	# line.mesh.surface_add_vertex(fishing_line_start.global_position) # Start
	# line.mesh.surface_add_vertex(bobber_marker.global_position) # End
	# line.mesh.surface_end()

	var start = fishing_line_start.global_position
	var end = bobber_marker.global_position

	var distance = start.distance_to(end)

	# This will still clip into the ground but I think adding sag generally looks better than a strait line
	var total_line_points = clampf(distance, 5.0, 20.0)
	var sag : float = 3
	for t in range(total_line_points):
		var t_percent = t/total_line_points
		var point = start.lerp(end, t_percent)
		var sag_amount = sag * t_percent * (1.0 - t_percent)
		point.y -= sag_amount
		line.mesh.surface_add_vertex(point)
		t += 1
	line.mesh.surface_add_vertex(end)

	# End drawing.
	line.mesh.surface_end()


func fish_hooked(hooked) -> void:
	fish_currently_hooked = hooked
	
	if hooked:
		audio_player.play()
		_on_player_hooked_fish.rpc_id(1, multiplayer.get_unique_id())
	else:
		if bobber_cast:
			# Force reel it back in if you missed the time window
			_on_player_attempt_cast.rpc_id(1, multiplayer.get_unique_id())


@rpc("reliable", "any_peer", "call_local")
func _on_player_hooked_fish(peer_id : int) -> void:
	var player := LobbyManager.instance.get_player_from_peer_id(peer_id)
	bobber.notify_fish_on_hook(player.player_controller.global_position)



func _unhandled_input(event: InputEvent) -> void:
	if event.is_released() and event.is_action("cast"):
		_on_player_attempt_cast.rpc_id(1, multiplayer.get_unique_id())


@rpc("reliable", "any_peer", "call_local")
func _on_player_attempt_cast(peer_id : int) -> void:
	var player := LobbyManager.instance.get_player_from_peer_id(peer_id)
	if bobber_cast:
		reel_in(player)
		return

	bobber_cast = true
	print_rich("[color=yellow][b]Trying to cast bobber!")
	# fishing_line.show()

	# Yeet that bobber
	var starting_velocity : Vector3 = _cast_toward_aim_location(player)
	bobber.freeze = false
	bobber.top_level = true
	bobber.set_physics_process(true)
	bobber.linear_velocity = starting_velocity


func reel_in(player : PlayerMetadata) -> void:
	if fish_currently_hooked:
		## TODO, this needs to be replaced with a fish LUT
		var its_a_fish_scene = preload("res://scenes/critters/rolly_polly_pollie.tscn")
		var fake_fish = its_a_fish_scene.instantiate()
		var fish_resource : Item = fake_fish.get("item_resource")
		player.add_item_if_possible(fish_resource)
		ChaosSystem.instance._decrease_chaos()

	bobber_cast = false
	bobber.reel_in_bobber(bobber_start_position.global_position)

@rpc("reliable", "call_local", "any_peer")
func remove_from_server_control() -> void:
	if not multiplayer.get_unique_id() == 1:
		remove_from_server_control.rpc_id(1)
		return
	self.queue_free()


##assumes there is NO dampening
func _cast_toward_aim_location(player : PlayerMetadata) -> Vector3:
	var starting_velocity : Vector3 = Vector3.ZERO
	var gravity_scalar : float = bobber.gravity_scale
	var horizontal_dist : float = sqrt((aim_location.x - bobber_start_position.global_position.x) ** 2 + (aim_location.z - bobber_start_position.global_position.z) ** 2)
	var vertical_dist : float = aim_location.y - bobber_start_position.global_position.y
	var discriminate : float = (CASTING_SPEED ** 4) - gravity_scalar * (gravity_scalar * (horizontal_dist ** 2) + 2 * vertical_dist * (CASTING_SPEED ** 2))
	
	##there are no solutions we cannot throw that far ever
	if discriminate < 0 or is_zero_approx(horizontal_dist):
		return starting_velocity
	
	##use - for low arc, + for high arc
	var radians = atan(((CASTING_SPEED ** 2) + sqrt(discriminate)) / (gravity_scalar * horizontal_dist))
	var player_forward := player.player_controller.visuals.global_transform.basis.z
	var player_right := player.player_controller.visuals.global_transform.basis.x
	starting_velocity = player_forward.rotated(player_right, radians) * CASTING_SPEED
	return starting_velocity


##TODO call this when we try to move aim location - we will swap to first person on "hold" otherwise we keep this aim location relative to player forward.
## then we can aim with mouse (should freeze player rotation)
func _on_attempt_to_move_aim(new_aim_location : Vector3) -> void:
	##trace arc looking for collisions
	var peer_id : int = multiplayer.get_unique_id()
	var player := LobbyManager.instance.get_player_from_peer_id(peer_id)
	var current_velocity = _cast_toward_aim_location(player)
	if current_velocity.is_zero_approx():
		return
	var original_transform := bobber.transform
	var current_location := bobber_start_position.global_position
	const TIME_STEP : float = 0.3
	var MAX_STEPS : int = 300
	
	for i in MAX_STEPS:
		current_velocity.y -= bobber.gravity_scale * TIME_STEP
		var motion : Vector3 = current_velocity * TIME_STEP
		bobber.global_position = current_location
		var collision := bobber.move_and_collide(motion, true)
		if collision:
			hit_location.global_position = collision.get_position()
			##TODO rotate marker so the up = normal 
			collision.get_normal()
			break
		else:
			current_location += motion
	bobber.transform = original_transform
	aim_location.global_position = new_aim_location
