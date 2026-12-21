extends SceneTree
func _initialize() -> void:
	var service: RefCounted = load("res://game/persistence/save_service.gd").new()
	if "make" in OS.get_cmdline_user_args():
		var w := WorldState.create_new(WorldState.token())
		w.add_player("Host",WorldState.token())
		w.add_player("Peer",WorldState.token())
		w.tick = 123
		w.switch_on = true
		var commands: RefCounted = load("res://game/domain/command_service.gd").new(w)
		var c := {"command_id":1,"protocol":2,"kind":"buy","payload":{"def_id":"case_arc_s","qty":1}}
		var ctx := {"authenticated":true,"session_id":"abc","position":Vector3(0,1,0),"player_id":"p2"}
		if commands.execute(c,ctx).ok and service.save_world(w,"fixture").ok:
			print("PASS created v",w.schema_version)
			quit()
			return
	else:
		var r: Dictionary = service.load_world("fixture")
		if r.ok:
			var w: WorldState = r.state
			if w.shop.store[0].uid=="e1" and w.shop.cash==145000 and w.tick==123 and w.switch_on and w.players.size()==2 and service.save_world(w,"fixture").ok and service.load_world("fixture").ok:
				print("PASS migrated v",w.schema_version," saved and read")
				quit()
				return
	print("FAIL legacy")
	quit(1)
