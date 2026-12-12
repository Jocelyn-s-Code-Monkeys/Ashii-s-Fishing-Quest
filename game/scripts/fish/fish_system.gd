class_name FishSystem extends Node

# TODO: Fish can only stay under or slightly above water

enum EFishStateFlags {
	Dead = 0,
	Passive = 1,
	Detected = 2,
}

class FishInfo:
	var flags: EFishStateFlags
	var node: RigidBody3D
	var targetVel: Vector3
	# TODO: Maybe this will be exported
	var detectRange = 5
	var dashTimer: float = 0.0
	var dashCooldown: float = 0.0
	var in_water : bool = false


#layer spawnables
const GROUND_LAYER := 1 #ground/water
const PLAYER_LAYER := 2 #is a player
const INTERACTABLE_LAYER := 3 #will have on interact effect
const SPAWNABLE_LAYER := 4 #fish and bugs
const EQUIPMENT_LAYER := 5 #bobber

const FISH_COLL_LAYER := SPAWNABLE_LAYER
const ALL_LAYERS := 1 << GROUND_LAYER-1 | \
1 << PLAYER_LAYER-1 | 1 << INTERACTABLE_LAYER-1 | \
1 << EQUIPMENT_LAYER-1

# Idk if this should be just for the evil fish or for all of them

# All fishes, maybe alive, maybe not
@export var maxFishes: int
@export var maxAliveFishes: int
@export var baseFish: PackedScene
@export var world: WorldBackBone
@export var fishAttackRadius: float
@export var spawnFrequency: float
@export var fishSeparation: float
@export var fishCoherence: float
@export var fishSteerForce: float
@export var fishMaxSpeed: float
@export var fishAlignment: float
@export var fishBobberAttraction: float
@export var fishBoundsRadius: float
@export var fishAvoidCollisionWeight: float
@export var fishChaseForce: float
@export var fishDashSpeed: float
@export var fishDashDuration: float
@export var fishDashCooldown: float

var fishes: Array[FishInfo]
var fishesToRecycle: Queue
var spawners: Array[FishSpawner]
var rayDirections: Array[Vector3] = []
var avgFlockHeading: Vector3
var aliveFishCount: int = 0

func _ready() -> void:
	self.avgFlockHeading = Vector3.LEFT
	assert(self.world != null, "Can't execute fish system without a world!")
	self.spawners = self.world.evil_fish_spawners
	self.fishesToRecycle = Queue.new(self.maxFishes)
	for i in range(self.maxFishes):
		var fish := FishInfo.new()
		fish.flags = EFishStateFlags.Dead
		fish.node = baseFish.instantiate() as BaseFish
		fish.node.fish_info = fish
		fish.node.visible = false
		fish.node.gravity_scale = 0
		fish.node.add_to_group("fish")
		fish.node.collision_layer = 0
		fish.node.collision_mask = 0
		self.add_child(fish.node)
		self.fishesToRecycle.enqueue(i)
		self.fishes.append(fish)

	_generate_directions(50, self.rayDirections)



func get_flockmate_positions(fish: FishInfo, perceptionRadius: float) -> Array[Vector3]:
	var flockmates: Array[Vector3] = []
	var spaceState := self.world.get_world_3d().direct_space_state
	var query := _create_sphere_query(fish.node.global_position, perceptionRadius)
	query.collision_mask = FISH_COLL_LAYER
	var results := spaceState.intersect_shape(query, self.maxFishes)
	for result in results:
		var collider: Node = result["collider"]
		if collider == fish.node or not collider.is_in_group("fish"):
			continue
		flockmates.append(collider.global_position)
	return flockmates


func nearest_player(position: Vector3) -> Node3D:
	var distance : float = INF
	var closest_player : Node3D = null
	for player_metadata : Node3D in PlayerSpawner.instance.get_children():
		if closest_player == null:
			closest_player = player_metadata
			continue
		var dist = position.distance_squared_to(player_metadata.global_position)
		if dist < distance:
			distance = dist
			closest_player = player_metadata
	return closest_player


func nearest_attractor(position: Vector3) -> Node3D:
	var distance : float = INF
	var closest_attractor : Node3D = null
	var attractors := get_tree().get_nodes_in_group("FishAttractor")
	for attractor : Node3D in attractors:
		var is_active = attractor.get("is_active")
		if typeof(is_active) != TYPE_BOOL or is_active == false:
			continue
		if closest_attractor == null:
			closest_attractor = attractor
			continue
		var dist = position.distance_squared_to(closest_attractor.global_position)
		if dist < distance:
			distance = dist
			closest_attractor = attractor
	return closest_attractor


func _generate_directions(numDirections: int, arrayToFill: Array[Vector3]) -> void:
	const GOLDEN_RATIO := (1.0 + sqrt(5.0)) / 2.0
	const angleIncrement := PI * 2.0 * GOLDEN_RATIO
	for i in range(numDirections):
		var t := float(i) / numDirections
		var inclination := acos(1.0 - 2.0 * t)
		var azimuth := angleIncrement * i

		var result := Vector3()
		result.x = sin(inclination) * cos(azimuth)
		result.y = sin(inclination) * sin(azimuth)
		result.z = cos(inclination)
		arrayToFill.append(result)


func _create_sphere_query(pos: Vector3, radius: float, offset: Vector3 = Vector3.ZERO) -> PhysicsShapeQueryParameters3D:
	var query := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	query.shape = sphere
	query.collision_mask = 0xFFFFFFFF & ~(FISH_COLL_LAYER)
	query.collide_with_bodies = true
	query.transform.origin = pos + offset
	return query


# Thx Sebastian Lague
func _fish_find_unobstructed_direction(fish: FishInfo) -> Vector3:
	for rayDir in self.rayDirections:
		var dir := fish.node.global_transform.basis * (rayDir)
		DebugDraw3D.draw_line(fish.node.global_position, fish.node.global_position + dir, Color.RED)
		var sphereQuery := _create_sphere_query(fish.node.global_position, self.fishBoundsRadius, dir * 2.0)
		var space := self.world.get_world_3d().direct_space_state
		var results : Array[Dictionary] = space.intersect_shape(sphereQuery, 1)

		if results == null or results.is_empty():
			return dir

	return fish.targetVel


func _spawn_fish_at(pos: Vector3, radius: float):
	var spawnPos := Vector3(
		randf_range(pos.x - radius, pos.x + radius),
		randf_range(pos.y - radius, pos.y + radius),
		randf_range(pos.z - radius, pos.z + radius)
	)

	var fishIdx : int = self.fishesToRecycle.dequeue()
	var fish := self.fishes[fishIdx]
	fish.node.collision_layer = FISH_COLL_LAYER
	fish.node.collision_mask = ALL_LAYERS
	fish.node.visible = true
	# TODO: Randomize around the radius
	fish.node.global_position = spawnPos
	fish.flags = EFishStateFlags.Passive
	fish.targetVel = Vector3.LEFT


func spawn_fish_subsystem(delta: float):
	for spawner in self.spawners:
		if not spawner._initialized:
			continue

		spawner.spawnTimer -= delta

		if spawner.spawnTimer > 0:
			continue

		var maxNewFish := clampi(self.maxAliveFishes - self.aliveFishCount, 0, self.fishesToRecycle._length)
		if maxNewFish <= 0:
			continue

		var fishToSpawn := randi_range(spawner.minFishesPerSpawn, spawner.maxFishesPerSpawn)
		fishToSpawn = clampi(fishToSpawn, 0, maxNewFish)
		if fishToSpawn <= 0:
			continue

		spawner.spawnTimer = spawner.spawnFrequency
		for i in range(fishToSpawn):
			_spawn_fish_at(spawner.global_position, spawner.spawnRadius)


func _fish_movement(_delta: float, fish: FishInfo):
	#var oceanSurfaceY := WaterSystem.s_instance.get_water_height_at(fish.node.global_position)
	#if fish.node.global_position.y >= oceanSurfaceY + 5.0:
	#	fish.targetVel.y = minf(fish.targetVel.y, 0.0)
	fish.node.linear_velocity = fish.targetVel
	# DebugDraw3D.draw_line(fish.node.global_position, fish.node.global_position + fish.node.linear_velocity, Color.LIGHT_BLUE)

func _steer_towards(vector: Vector3, fish: FishInfo) -> Vector3:
	var v : Vector3 = vector.normalized() * self.fishMaxSpeed - fish.node.linear_velocity
	return v.limit_length(self.fishSteerForce)

func _is_heading_for_collision(pos: Vector3, fwd: Vector3) -> bool:
	var query := _create_sphere_query(pos, self.fishBoundsRadius, fwd)
	var space := self.world.get_world_3d().direct_space_state
	var results : Array[Dictionary] = space.intersect_shape(query, 5)
	var collided := results != null && !results.is_empty()
	if collided:
		DebugDraw3D.draw_sphere(pos, self.fishBoundsRadius, Color.RED)
		return true
	DebugDraw3D.draw_sphere(pos, self.fishBoundsRadius, Color.CADET_BLUE)
	return false


func fish_update(delta: float, fish: FishInfo) -> void:
	if fish.dashTimer > 0:
		fish.dashTimer -= delta
		if fish.dashTimer <= 0:
			fish.dashCooldown = self.fishDashCooldown
	elif fish.dashCooldown > 0:
		fish.dashCooldown -= delta

	if fish.dashTimer <= 0:
		var acceleration := Vector3.ZERO
		var flockMates := get_flockmate_positions(fish, 2)
		var centre := Vector3.ZERO
		for pos in flockMates:
			centre += pos

		if (!flockMates.is_empty()):
			centre /= flockMates.size()
		else:
			centre = fish.node.global_position
		var offsetToFlockmatesCentre := (centre - fish.node.global_position)

		var separationOffset := Vector3.ZERO
		for pos in flockMates:
			separationOffset += (fish.node.global_position - pos).normalized()

		var alignmentForce := _steer_towards(self.avgFlockHeading, fish) * self.fishAlignment
		var cohesionForce := _steer_towards(offsetToFlockmatesCentre, fish) * self.fishCoherence
		var separationForce := _steer_towards(separationOffset, fish) * self.fishSeparation

		var steer_back_into_water_force := Vector3.ZERO
		#var fish_height : float = fish.node.mesh.get_height()
		#WaterSystem.s_instance.get_submerged(0, fish.node.global_position.y, fish_height)
		if not fish.in_water:
			alignmentForce = Vector3.ZERO
			cohesionForce = Vector3.ZERO
			separationForce = Vector3.ZERO
			steer_back_into_water_force = -Vector3.UP * 2.5

		var attractor = nearest_attractor(fish.node.global_position)
		var bobberForce : Vector3 = Vector3.ZERO
		if attractor != null:
			bobberForce = _steer_towards((attractor.global_position - fish.node.global_position).normalized(), fish) * self.fishBobberAttraction

		DebugDraw3D.draw_line(fish.node.global_position, fish.node.global_position + alignmentForce, Color.YELLOW)
		DebugDraw3D.draw_line(fish.node.global_position, fish.node.global_position + cohesionForce, Color.CHOCOLATE)
		DebugDraw3D.draw_line(fish.node.global_position, fish.node.global_position + separationForce, Color.SALMON)
		DebugDraw3D.draw_line(fish.node.global_position, fish.node.global_position + bobberForce, Color.AQUAMARINE)
		DebugDraw3D.draw_line(fish.node.global_position, fish.node.global_position + steer_back_into_water_force, Color.RED)

		acceleration += alignmentForce
		acceleration += cohesionForce
		acceleration += separationForce
		acceleration += bobberForce
		acceleration += steer_back_into_water_force

		# Collision detection
		if _is_heading_for_collision(fish.node.global_position, -fish.node.global_basis.z):
			var unobstructedDir := _fish_find_unobstructed_direction(fish)
			var collisionAvoidForce := _steer_towards(unobstructedDir, fish) * self.fishAvoidCollisionWeight
			acceleration += collisionAvoidForce

		if (fish.flags & EFishStateFlags.Detected) != 0:
			var player := nearest_player(fish.node.global_position)
			if player != null:
				acceleration += _steer_towards(player.global_position - fish.node.global_position, fish) * self.fishChaseForce

		fish.targetVel += acceleration * delta
		fish.targetVel = fish.targetVel.limit_length(self.fishMaxSpeed)

	# Detect the player
	if fish.flags == EFishStateFlags.Passive:
		var player := nearest_player(fish.node.global_position)
		if player == null:
			return
		var toPlayerV := player.global_position - fish.node.global_position
		if toPlayerV.length_squared() > fish.detectRange * fish.detectRange:
			return
		fish.flags |= EFishStateFlags.Detected
		# TODO: Move this to the physics update
		return
	if (fish.flags & EFishStateFlags.Detected) != 0:
		var player := nearest_player(fish.node.global_position)
		# We can't detect a player, we should turn off our aggressive flags
		if player == null:
			fish.flags = (int(fish.flags) & ~int(EFishStateFlags.Detected)) as EFishStateFlags
			fish.dashTimer = 0.0
			fish.dashCooldown = 0.0
			return
		var toPlayerV := player.global_position - fish.node.global_position
		var playerDistSqr := toPlayerV.length_squared()
		if playerDistSqr > fish.detectRange * fish.detectRange:
			fish.flags = (int(fish.flags) & ~int(EFishStateFlags.Detected)) as EFishStateFlags
			return
		if playerDistSqr < (self.fishAttackRadius * self.fishAttackRadius) and fish.dashCooldown <= 0 and fish.dashTimer <= 0:
			fish.targetVel = toPlayerV.normalized() * self.fishDashSpeed
			fish.dashTimer = self.fishDashDuration

func _physics_process(delta: float) -> void:
	for fish in self.fishes:
		if fish.flags == EFishStateFlags.Dead:
			continue
		_fish_movement(delta, fish)


func _process(delta: float) -> void:
	spawn_fish_subsystem(delta)
	var localAvgHeading := Vector3.ZERO
	self.aliveFishCount = 0
	for spawner in self.spawners:
		DebugDraw3D.draw_sphere(spawner.global_position, spawner.spawnRadius, Color.GREEN)
		
	for fish in self.fishes:
		if fish.flags == EFishStateFlags.Dead:
			continue
		fish_update(delta, fish)
		self.aliveFishCount += 1
		localAvgHeading += fish.node.linear_velocity
	if self.aliveFishCount != 0:
		self.avgFlockHeading = localAvgHeading / self.aliveFishCount
