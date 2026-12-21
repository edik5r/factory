extends "res://tests/test_pc.gd"

func run(t: SceneTree) -> bool:
	reset()
	for i in 15:
		buy("fasteners",99)
	buy("fasteners",15)
	t.check(w.shop.cash==0,"rescue fixture")
	act("claim_bench")
	act("accept_contract",{"order":"repair"})
	t.check(w.shop.biz.tables.main.parts.ram1.get("health")==0,"specific component condition")
	act("remove_part",{"slot":"ram1"})
	act("install_part",{"slot":"ram1","item":"advance"})
	t.check(w.shop.biz.tables.main.parts.ram1.get("health")==1,"replacement condition")
	act("start_test")
	w.tick += 100
	service.advance()
	t.check(act("deliver_pc").ok and w.shop.cash==7500 and WorldState.from_dto(w.to_dto()).ok,"rescue with no cash")
	var before := w.to_dto()
	t.check(not send("buy_kit",{"order":"c_office_basic"}).ok and w.to_dto()==before,"atomic kit denial")
	reset()
	act("claim_bench")
	for id: String in ["case_arc_s","board_arc_a1","cpu_forge_c8"]:
		buy(id,1)
		take(0,1)
		var r := act("install_part",{"item":w.shop.bags.p1[0].uid,"slot":""})
		if id=="cpu_forge_c8":
			t.check(r.code=="SOCKET" and w.shop.bags.p1[0].uid=="e3","socket refusal retains item")
	t.check(not act("accept_contract",{"order":"c_office_basic","reward":999999}).ok,"forged reward")
	t.check(act("accept_contract",{"order":"c_gaming_basic"}).ok,"reserve")
	t.check(not act("pack_pc").ok and act("cancel_contract").ok and act("pack_pc").ok,"cancel releases")
	var rep: Script = load("res://game/net/replication.gd")
	t.check(rep.projection(w,"p2").biz.packed.is_empty(),"private tree")
	var old := w.to_dto()
	old.shop.biz.packed.e1.motherboard.uid = "e3"
	t.check(not WorldState.from_dto(old).ok,"duplicate nested ID")
	return true
