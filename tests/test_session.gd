extends RefCounted

func run(t: SceneTree) -> bool:
	var main: Node = load("res://game/app/main.tscn").instantiate()
	t.root.add_child(main)
	main.handle("join")
	main.handle("cancel_join")
	t.check(main.multiplayer.multiplayer_peer is OfflineMultiplayerPeer,"cancel clears connecting peer")
	main.menu.fields.slot = "test_"+WorldState.token()
	main.handle("solo")
	if not main.hud.visible:
		t.check(false,"solo active")
		main.free()
		return false
	var s: Node = main.session
	t.check(s.has_method("store_key"),"verified key write")
	if s.has_method("store_key"):
		var key := "user://"+WorldState.token()+".key"
		t.check(s.store_key(key,"a".repeat(32)) and s.store_key(key,"a".repeat(32)),"reuse key")
		t.check(not s.store_key(key,"b".repeat(32)) and FileAccess.get_file_as_string(key)=="a".repeat(32),"protect previous key")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(key))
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




