extends SceneTree

func _initialize() -> void:
	var service: RefCounted = load("res://game/persistence/save_service.gd").new()
	var args := OS.get_cmdline_user_args()
	var version := int(args[1])
	var slot := "fixture_v%d"%version
	if args[0]=="make":
		var w := WorldState.create_new(WorldState.token())
		w.add_player("Host",WorldState.token())
		w.add_player("Peer",WorldState.token())
		w.tick = 123
		w.switch_on = true
		if version==2:
			var commands: RefCounted = load("res://game/domain/command_service.gd").new(w)
			var c := {"command_id":1,"protocol":2,"kind":"buy","payload":{"def_id":"case_arc_s","qty":1}}
			var ctx := {"authenticated":true,"session_id":"abc","position":Vector3(0,1,0),"player_id":"p2"}
			if not commands.execute(c,ctx).ok:
				quit(1)
				return
		if w.schema_version==version and service.save_world(w,slot).ok:
			print("PASS created v",version)
			quit()
			return
	else:
		var r: Dictionary = service.load_world(slot)
		if r.ok:
			var w: Variant = r.state
			var inventory: bool = w.shop.cash==150000 if version==1 else w.shop.store[0].uid=="e1" and w.shop.cash==145000
			if inventory and w.tick==123 and w.switch_on and w.players.size()==2 and w.schema_version==4 and service.save_world(w,slot).ok and service.load_world(slot).ok:
				var previous: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://saves/"+slot+"/world.bak.json"))
				if previous.schema_version==version:
					print("PASS migrated v",version," to v4 and preserved v",version," backup")
					quit()
					return
	print("FAIL legacy")
	quit(1)
