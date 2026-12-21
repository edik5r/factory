extends "res://tests/test_economy.gd"

func run(t: SceneTree) -> bool:
	reset()
	for i in 510:
		w.tick += 1
		if not buy("fasteners",1,"p1" if i%2 else "p2").ok:
			t.check(false,"purchase %d failed"%i)
			return false
	t.check(w.shop.ledger.size()==500 and w.shop.ledger[0][0]==11 and w.shop.cash==99000,"bounded ledger")
	var rep: Script = load("res://game/net/replication.gd")
	var project: Dictionary = rep.projection(w,"p2")
	t.check(var_to_bytes(project).size()<125000 and not project.bags.has("p1") and WorldState.Codec.decode(project,["p2"],w.tick,true)==project,"large projection")
	var rng := RandomNumberGenerator.new()
	rng.seed = 24567
	for step in 150:
		var actor := "p1" if rng.randi_range(0,1)==1 else "p2"
		var area := "store" if rng.randi_range(0,1)==1 else "bag"
		var old: Dictionary = w.shop
		var amount := rng.randi_range(1,8)
		var d := {"src":area,"dst":"bag" if area=="store" else "store","from":rng.randi_range(0,5),"to":rng.randi_range(0,5),"item":"fasteners","qty":amount}
		var reply := send("move_item",d,actor)
		var total := 0
		for stack: Variant in w.shop.store+w.shop.bags.p1+w.shop.bags.p2:
			if stack:
				total += stack.qty
		t.check(total==510 and (reply.ok or w.shop==old),"conserve %d"%step)
	var dto := w.to_dto()
	var loaded := WorldState.from_dto(JSON.parse_string(JSON.stringify(dto)))
	t.check(loaded.ok and loaded.state.shop==w.shop,"save after ledger rollover")
	var dir := ProjectSettings.globalize_path("user://test_"+WorldState.token())
	var service_save: RefCounted = load("res://game/persistence/save_service.gd").new(dir)
	var legacy := w.to_dto()
	legacy.erase("shop")
	legacy.erase("catalog_version")
	legacy.schema_version = 1
	DirAccess.make_dir_recursive_absolute(dir+"/old")
	var path := dir+"/old/world.json"
	var initial := JSON.stringify(legacy)
	FileAccess.open(path,FileAccess.WRITE).store_string(initial)
	var migrated: Dictionary = service_save.load_world("old")
	t.check(migrated.ok and migrated.state.shop.cash==150000 and FileAccess.get_file_as_string(path)==initial,"read-only migration")
	t.check(service_save.save_world(migrated.state,"old").ok and FileAccess.get_file_as_string(dir+"/old/world.bak.json")==initial,"v1 preserved on first write")
	for file: String in DirAccess.get_files_at(dir+"/old"):
		DirAccess.remove_absolute(dir+"/old/"+file)
	DirAccess.remove_absolute(dir+"/old")
	DirAccess.remove_absolute(dir)
	return true


