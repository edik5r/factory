extends RefCounted

func run(t: SceneTree) -> bool:
	var main: Node = load("res://game/app/main.tscn").instantiate()
	t.root.add_child(main)
	var slot := "test_"+WorldState.token()
	main.menu.fields.slot = slot
	main.handle("solo")
	main.session.step(0.5)
	main.pause(true)
	main.handle("save")
	main.handle("leave")
	main.handle("solo")
	t.check(main.session == null,"reject occupied slot")
	if not main.session:
		main.handle("continue")
		t.check(main.session != null and main.session.world.tick==5,"continue no offline time")
		for i in 120:
			main.session.step(0.5)
		var loaded: Dictionary = load("res://game/persistence/save_service.gd").new().load_world(slot)
		t.check(loaded.ok and loaded.state.tick==605,"autosave")
	main.free()
	var dir := ProjectSettings.globalize_path("user://saves/"+slot)
	if DirAccess.dir_exists_absolute(dir):
		for file: String in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir+"/"+file)
		DirAccess.remove_absolute(dir)
	return true

