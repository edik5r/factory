extends RefCounted

func run(t: SceneTree) -> bool:
	var path := "res://game/player/player.tscn"
	t.check(ResourceLoader.exists(path), "player scene exists")
	if not ResourceLoader.exists(path):
		return false
	var p: CharacterBody3D = load(path).instantiate()
	p.set_input_intent(Vector2.ONE, true, true, 0, PI)
	t.check(is_equal_approx(p.axis.length(), 1), "normalized")
	t.check(absf(p.pitch) <= deg_to_rad(85), "pitch limit")
	p.set_input_intent(Vector2.INF, false, false, NAN, 0)
	t.check(p.axis == Vector2.ZERO and is_finite(p.rotation.y), "nonfinite")
	Input.action_press("move_forward")
	t.check(p.read_input(false).move == [0.0,0.0], "menu neutral")
	Input.action_release("move_forward")
	var room: Node = load("res://game/world/workshop.tscn").instantiate()
	t.root.add_child(room)
	room.add_child(p)
	p.position = Vector3(0,1,-1)
	p.set_input_intent(Vector2.ZERO,false,false,0,-0.25)
	for i in 12:
		await t.physics_frame
		p.simulate_motion(1.0/60)
	t.check(p.is_on_floor(), "grounded")
	t.check(p.interaction_target() != null, "switch reachable")
	p.set_input_intent(Vector2.RIGHT,true,true,0,0)
	for i in 100:
		await t.physics_frame
		p.simulate_motion(1.0/60)
		if i == 6:
			t.check(p.position.y > 1.15 and p.velocity.x <= 6.001, "jump and speed")
	t.check(p.position.x < 8 and p.position.x > 6, "wall stops sprint")
	t.check(p.interaction_target() == null, "no distant target")
	room.free()
	return true

