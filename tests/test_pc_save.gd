extends "res://tests/test_pc.gd"

func run(t: SceneTree) -> bool:
	reset()
	buy("case_arc_s",1)
	take(0,1)
	var old := w.to_dto()
	old.schema_version = 2
	old.shop.erase("biz")
	old.shop.erase("dc")
	old.catalog_version = "workshop-1"
	old.shop.erase("cables3d")
	old.shop.erase("power")
	old.shop.erase("thermal")
	var migrated := WorldState.from_dto(old)
	t.check(migrated.ok and migrated.state.schema_version==5 and migrated.state.shop==w.shop,"M1 v2 intact")
	act("claim_bench")
	act("install_part",{"slot":"","item":"e1"})
	buy("board_arc_a1",1)
	take(0,1)
	act("install_part",{"slot":"","item":"e2"})
	t.check(act("pack_pc").ok and w.shop.biz.packed.e1.motherboard.uid=="e2","packed tree")
	t.check(WorldState.from_dto(w.to_dto()).ok,"packed save")
	act("install_part",{"slot":"","item":"e1"})
	t.check(w.shop.biz.tables.main.parts.size()==2,"unpack")
	t.check(act("accept_contract",{"order":"c_gaming_basic"}).ok and act("cancel_contract").ok and w.shop.cash==137000,"cancel retains parts")
	await super.run(t)
	act("accept_contract",{"order":"repair"})
	act("remove_part",{"slot":"ram1"})
	act("install_part",{"slot":"ram1","item":"advance"})
	act("start_test")
	var dto := w.to_dto()
	var loaded := WorldState.from_dto(JSON.parse_string(JSON.stringify(dto)))
	t.check(loaded.ok and loaded.state.shop.biz.tables.main.owner=="" and loaded.state.shop.biz.tables.main.due==w.tick+100 and loaded.state.shop.biz.rp==5,"resume repair without lease")
	for field: Dictionary in [{"rp":8},{"jobs":{}},{"sold":{}},{"packed":{"e1":{}}}]:
		var broken := dto.duplicate(true)
		broken.shop.biz.merge(field,true)
		t.check(not WorldState.from_dto(broken).ok,"invalid business state")
	return true
