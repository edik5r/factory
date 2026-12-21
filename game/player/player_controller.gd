extends CharacterBody3D

var axis := Vector2.ZERO
var pitch := 0.0
var jump_pending := false
var running := false
var yaw := 0.0
var look := -0.18

func read_input(enabled: bool) -> Dictionary:
	var move := Input.get_vector("move_left","move_right","move_forward","move_back") if enabled else Vector2.ZERO
	return {"move":[move.x,move.y],"jump":enabled and Input.is_action_just_pressed("jump"),
		"sprint":enabled and Input.is_action_pressed("sprint"),"yaw":yaw,"pitch":look}

func set_input_intent(move: Vector2, jump: bool, sprint: bool, heading: float, tilt: float) -> void:
	axis = Vector2.ZERO
	jump_pending = false
	if not move.is_finite() or not is_finite(heading) or not is_finite(tilt):
		return
	axis = move.limit_length()
	jump_pending = jump
	running = sprint
	rotation.y = wrapf(heading,-PI,PI)
	pitch = clampf(tilt, -deg_to_rad(85), deg_to_rad(85))
	$Eye.rotation.x = pitch

func simulate_motion(dt: float) -> void:
	var motion := basis * Vector3(axis.x,0,axis.y) * (6.0 if running else 4.0)
	velocity.x = motion.x
	velocity.z = motion.z
	velocity.y = (4.0 if jump_pending and is_on_floor() else velocity.y - 9.8 * dt)
	jump_pending = false
	move_and_slide()

func interaction_target(max_distance: float = 3.0) -> Node:
	var eye: Camera3D = $Eye
	var start := eye.global_position
	var ray := PhysicsRayQueryParameters3D.create(start,start-eye.global_basis.z*max_distance,1,[get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit and hit.collider.is_in_group("switch") and global_position.distance_to(hit.collider.global_position) <= max_distance:
		return hit.collider
	return null

