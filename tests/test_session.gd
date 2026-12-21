extends RefCounted

func run(t: SceneTree) -> bool:
	var main: Node = load("res://game/app/main.tscn").instantiate()
	t.root.add_child(main)
	main.menu.fields.slot = "test_"+WorldState.token()
	main.handle("solo")
	if not main.hud.visible:
		t.check(false,"solo active")
		main.free()
		return false
	var s: Node = main.session
	s.submit_command("toggle_switch",{})
	t.check(s.world.revision == 0,"spawn too far")
	Input.action_press("move_forward")
	for i in 16:
		await t.physics_frame
	Input.action_release("move_forward")
	s.submit_command("toggle_switch",{})
	t.check(s.world.switch_on and s.world.revision==1,"solo accepted")
	main.pause(true)
	var z: float = s.local.position.z
	var tick: int = s.world.tick
	Input.action_press("move_forward")
	for i in 12:
		await t.physics_frame
	Input.action_release("move_forward")
	t.check(s.world.tick > tick and absf(s.local.position.z-z)<0.01,"pause local only")
	main.free()
	return true


