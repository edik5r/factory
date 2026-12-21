extends RefCounted

func write(path: String, data: String) -> void:
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(data)
	file.close()

func run(t: SceneTree) -> bool:
	var path := "res://game/persistence/save_service.gd"
	if not ResourceLoader.exists(path):
		t.check(false,"missing persistence")
		return false
	var base := ProjectSettings.globalize_path("user://sf-test-"+WorldState.token())
	var service: RefCounted = load(path).new(base)
	var w := WorldState.create_new("a".repeat(32))
	w.add_player("A","b".repeat(32))
	w.tick = 123
	w.lease_owner = "p1"
	t.check(service.load_world("slot").code=="NO_SAVE","no save")
	for slot: String in ["../escape","a/b","", "a".repeat(41),"foo\n","CON"]:
		t.check(not service.save_world(w,slot).ok,"invalid slot")
	t.check(service.save_world(w,"slot").ok,"first write")
	w.revision = 1
	w.switch_on = true
	t.check(service.save_world(w,"slot").ok,"second write")
	var file := base+"/slot/world.json"
	var backup := base+"/slot/world.bak.json"
	var before := FileAccess.get_file_as_string(file)
	var loaded: Dictionary = service.load_world("slot")
	t.check(loaded.ok and loaded.state.tick==123 and loaded.state.next_id==2 and loaded.state.lease_owner=="" and loaded.state.switch_on,"restore")
	t.check(loaded.state.players.p1.token==w.players.p1.token,"identity")
	DirAccess.make_dir_absolute(file+".tmp")
	t.check(not service.save_world(w,"slot").ok and FileAccess.get_file_as_string(file)==before,"write failure")
	DirAccess.remove_absolute(file+".tmp")
	for data: Dictionary in [{"world_id":"bad"},{"schema_version":3},{"revision":-1},{"switch_on":"false"},{"tick":1.5},{"players":{}}]:
		write(file,JSON.stringify(w.to_dto().merged(data,true)))
		t.check(not service.load_world("slot").ok and not service.save_world(w,"slot").ok,"bad schema")
		if data.has("schema_version"):
			t.check(not service.load_world("slot",true).ok,"future protected")
	write(file,"{")
	t.check(service.load_world("slot").backup_available and not service.save_world(w,"slot").ok,"explicit only")
	var recovered: Dictionary = service.load_world("slot",true)
	t.check(recovered.ok and not recovered.state.switch_on,"previous switch")
	t.check(service.save_world(recovered.state,"slot").ok,"save after recovery")
	t.check(not FileAccess.file_exists(file+".tmp") and FileAccess.file_exists(backup),"temp cleaned")
	for name: String in DirAccess.get_files_at(base+"/slot"):
		DirAccess.remove_absolute(base+"/slot/"+name)
	DirAccess.remove_absolute(base+"/slot")
	DirAccess.remove_absolute(base)
	return true



