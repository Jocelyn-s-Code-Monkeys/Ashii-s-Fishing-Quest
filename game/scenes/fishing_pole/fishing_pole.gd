class_name FishingPole extends Node3D

@export var item_resource: Item

@export var bobber: Bobber
@export var line: MeshInstance3D

@export var fishing_line_start: Marker3D
@export var bobber_marker: Marker3D
@export var bobber_start_position: Marker3D

@export var hit_location : Node3D
@export var aiming_timer : Timer
var old_camera : Camera3D

# ----Sound----
@export var audio_player: AudioStreamPlayer
var hook_sfx = preload("res://audio/sfx/ui_exclaim.mp3")

var bobber_cast: bool = false
var fish_currently_hooked: bool = false
const CASTING_SPEED : float = 10
var should_update_aim : bool = false

func _ready() -> void:
	bobber.set_physics_process(false)
	bobber.fish_bit_bobber.connect(fish_hooked)
	
	audio_player.stream = hook_sfx
	
	aiming_timer.one_shot = true
	aiming_timer.timeout.connect(_swap_to_aiming_camera)
	
	var player := LobbyManager.instance.get_player_from_peer_id(multiplayer.get_unique_id())
	var starting_aim_location : Vector3 = player.player_controller.visuals.global_position
	starting_aim_location -= player.player_controller.visuals.global_basis.z * CASTING_SPEED
	player.player_controller.aim_location.global_position = starting_aim_location
	hit_location.global_position = starting_aim_location


func _process(_delta: float) -> void:
	_update_aim()
	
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



#TODO make it so we can interrupt this.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cast", false):
		##if we just threw it we should attempt to pull it back in if it is out.
		aiming_timer.start(0.5)

	elif event.is_action_released("cast"):
		if should_update_aim:
			reel_in.rpc_id(1, multiplayer.get_unique_id())
		
		aiming_timer.stop()
		_swap_camera_back()
		_on_player_attempt_cast.rpc_id(1, multiplayer.get_unique_id())


func _update_aim():
	if not should_update_aim:
		return
	var player := LobbyManager.instance.get_player_from_peer_id(multiplayer.get_unique_id())
	# INTERACT WITH ITEMS
	var space_state = get_world_3d().direct_space_state
	# use global coordinates, not local to node
	var interact_look_direction = -player.player_controller.third_person_cam.global_transform.basis.z
	var query = PhysicsRayQueryParameters3D.create(player.player_controller.third_person_cam.global_position,
	player.player_controller.third_person_cam.global_position + interact_look_direction * player.player_controller.INTERACT_RAYCAST_LENGTH)
	query.collision_mask = 4 | 1;
	query.collide_with_bodies = true
	query.collide_with_areas = true
	var result = space_state.intersect_ray(query)
	if result:
		_on_attempt_to_move_aim(result.position)


func _swap_to_aiming_camera() -> void:
	var player := LobbyManager.instance.get_player_from_peer_id(multiplayer.get_unique_id())
	if player.player_controller.active_camera == null:
		await player.player_controller.active_camera_changed
	old_camera = player.player_controller.active_camera
	player.player_controller.active_camera = player.player_controller.first_person_cam
	should_update_aim = true


func _swap_camera_back() -> void:
	var player := LobbyManager.instance.get_player_from_peer_id(multiplayer.get_unique_id())
	player.player_controller.active_camera = old_camera
	should_update_aim = false


@rpc("reliable", "any_peer", "call_local")
func _on_player_attempt_cast(peer_id : int) -> void:
	if reel_in(peer_id):
		return
	
	print("casting: bobber_cast ", bobber_cast)
	var player := LobbyManager.instance.get_player_from_peer_id(peer_id)
	bobber_cast = true
	# Yeet that bobber
	var starting_velocity : Vector3 = _cast_toward_aim_location(player.player_controller.aim_location.global_position)
	bobber.freeze = false
	bobber.top_level = true
	bobber.set_physics_process(true)
	bobber.linear_velocity = starting_velocity
	hit_location.visible = false
	
	# fishing_line.show()
	print_rich("[color=yellow][b]Trying to cast bobber!", starting_velocity)


@rpc("reliable", "any_peer", "call_local")
func reel_in(peer_id : int) -> bool:
	print("reeling: bobber_cast ", bobber_cast)
	if not bobber_cast:
		return false
	var player := LobbyManager.instance.get_player_from_peer_id(peer_id)
	if fish_currently_hooked:
		## TODO, this needs to be replaced with a fish LUT
		var its_a_fish_scene = preload("res://scenes/critters/rolly_polly_pollie.tscn")
		var fake_fish = its_a_fish_scene.instantiate()
		var fish_resource : Item = fake_fish.get("item_resource")
		player.add_item_if_possible(fish_resource)
		ChaosSystem.instance._decrease_chaos()

	bobber_cast = false
	hit_location.visible = false
	bobber.reel_in_bobber(bobber_start_position.global_position)
	return true

@rpc("reliable", "call_local", "any_peer")
func remove_from_server_control() -> void:
	if not multiplayer.get_unique_id() == 1:
		remove_from_server_control.rpc_id(1)
		return
	self.queue_free()


##assumes there is NO dampening
func _cast_toward_aim_location(aim_location : Vector3) -> Vector3:
	var starting_velocity : Vector3 = Vector3.ZERO
	var gravity_scalar : float = bobber.gravity_scale * ProjectSettings.get_setting("physics/3d/default_gravity")
	var difference := aim_location - bobber_start_position.global_position
	var dx := Vector3(difference.x, 0, difference.z)
	var horizontal_dist : float = dx.length()
	var vertical_dist : float = difference.y
	var discriminate : float = (CASTING_SPEED ** 2) - (gravity_scalar * (gravity_scalar * (horizontal_dist ** 2) + 2 * vertical_dist * (CASTING_SPEED ** 2)))
	##there are no solutions we cannot throw that far ever
	if discriminate < 0 or is_zero_approx(horizontal_dist):
		#printerr("no valid discriminate cannot reach distance")
		return starting_velocity
	
	##use - for low arc, + for high arc
	var radians = atan2((CASTING_SPEED ** 2) + sqrt(discriminate), gravity_scalar * horizontal_dist)
	dx = dx.normalized()
	starting_velocity = dx * (CASTING_SPEED * cos(radians))
	starting_velocity.y = CASTING_SPEED * sin(radians)
	return starting_velocity


##TODO call this when we try to move aim location - we will swap to first person on "hold" otherwise we keep this aim location relative to player forward.
## then we can aim with mouse (should freeze player rotation)
func _on_attempt_to_move_aim(new_aim_location : Vector3) -> void:
	##trace arc looking for collisions
	var peer_id : int = multiplayer.get_unique_id()
	var player := LobbyManager.instance.get_player_from_peer_id(peer_id)
	var current_velocity = _cast_toward_aim_location(new_aim_location)
	if current_velocity.is_zero_approx():
		return
	var original_transform := bobber.transform
	var current_location := bobber_start_position.global_position
	const TIME_STEP : float = 0.3
	var MAX_STEPS : int = 300
	var gravity_scalar : float = bobber.gravity_scale * ProjectSettings.get_setting("physics/3d/default_gravity")
	#print("bobber location ", bobber.global_position, " vs player location ", player.player_controller.visuals.global_position)
	#print("current_velocity ", current_velocity)
	
	for i in MAX_STEPS:
		current_velocity.y -= gravity_scalar * TIME_STEP
		var motion : Vector3 = current_velocity * TIME_STEP
		var next_position := current_location + motion
		
		bobber.shape_cast.global_position = current_location
		bobber.shape_cast.target_position = bobber.shape_cast.to_local(next_position)
		bobber.shape_cast.force_shapecast_update()
		
		if bobber.shape_cast.is_colliding():
			#var collider := bobber.shape_cast.get_collider(0)
			#print("[intercepted] collider: ", collider.owner.name)
			var intercepted_location := bobber.shape_cast.get_collision_point(0)
			bobber.global_position = intercepted_location
			hit_location.global_position = intercepted_location
			align_to_normal(hit_location, bobber.shape_cast)
			#print("[intercepted] ", hit_location)
			break
		current_location = next_position
	hit_location.visible = true
	bobber.transform = original_transform
	player.player_controller.aim_location.global_position = new_aim_location


#thank you godot stack exchange <3
func align_to_normal(node: Node3D, shapecast: ShapeCast3D) -> void:
	if not shapecast.is_colliding():
		return

	# Get the collision normal from the first hit
	var normal: Vector3 = shapecast.get_collision_normal(0).normalized()
	
	# Use the node's current forward (-Z) or right (X) to maintain heading
	var current_forward: Vector3 = -node.global_transform.basis.z
	
	# Handle the edge case where the forward vector is parallel to the wall normal
	var right: Vector3
	if abs(normal.dot(current_forward)) > 0.999:
		# Fallback to the node's current right vector if looking straight at/away from the wall
		right = node.global_transform.basis.x
	else:
		right = current_forward.cross(normal).normalized()
	
	# Recalculate an exact perpendicular forward vector
	var forward: Vector3 = right.cross(normal).normalized()
	
	# Construct the new Basis (X = right, Y = up/normal, Z = back) and preserve scale
	var target_basis := Basis(right, normal, forward).orthonormalized()
	node.global_transform.basis = target_basis.scaled(node.scale)
