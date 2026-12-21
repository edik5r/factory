extends "res://tests/test_economy.gd"

const Cat = preload("res://game/domain/catalog.gd")
func act(kind: String, data: Dictionary={}, actor: String="p1") -> Dictionary:
	data["bench"] = "main"
	return send(kind,data,actor)

func run(t: SceneTree) -> bool:
	reset()
	var r := act("claim_bench")
	if not r.ok:
		t.check(false,"claim bench")
		return false
	t.check(act("claim_bench",{},"p2").code=="BUSY","bench race")
	service.release_disconnected("p1")
	t.check(act("claim_bench",{},"p2").ok,"released")
	w.tick += 601
	service.advance()
	t.check(act("claim_bench").ok,"expiry")
	pos = Vector3(6,1,6)
	t.check(act("start_test").code=="OUT_OF_RANGE","distance")
	pos = Vector3(0,1,0)
	for id: String in ["c_office_basic","c_gaming_basic","c_workstation_basic","c_office_basic"]:
		var o: Dictionary = Cat.orders()[id]
		var before: int = w.shop.cash
		t.check(act("accept_contract",{"order":id}).ok,"accept "+id)
		for item: String in o.reference_build:
			t.check(buy(item,1).ok and take(0,1).ok,"source "+item)
			var uid: String = w.shop.bags.p1[0].uid
			var d := {"item":uid,"slot":""}
			t.check(act("install_part",d).ok,item)
			t.check(not act("install_part",d).ok,"no reuse")
		if before==150000:
			t.check(w.shop.cash==104500,"office cost")
			t.check(not act("pack_pc").ok,"reserved")
		t.check(act("start_test").ok,"post")
		w.tick += 99
		service.advance()
		t.check(not act("deliver_pc").ok,"too early")
		w.tick += 1
		service.advance()
		if before==150000:
			t.check(act("remove_part",{"slot":"cooler"}).ok and not act("deliver_pc").ok and not act("start_test").ok,"P04")
			t.check(act("install_part",{"slot":"cooler","item":w.shop.bags.p1[0].uid}).ok,"restore")
			act("start_test")
			w.tick += 100
			service.advance()
		t.check(act("deliver_pc").ok and w.shop.cash>before,"profitable "+id)
		var cash: int = w.shop.cash
		t.check(not act("deliver_pc").ok and w.shop.cash==cash,"duplicate")
		if before==150000:
			t.check(cash==163000,"office net")
	t.check(w.shop.biz.rp==5,"unique RP")
	t.check(act("accept_contract",{"order":"repair"}).ok,"rescue")
	t.check(not act("start_test").ok and not act("remove_part",{"slot":"cpu"}).ok,"fault isolation")
	t.check(act("remove_part",{"slot":"ram1"}).ok and act("install_part",{"slot":"ram1","item":"advance"}).ok,"advance")
	t.check(act("start_test").ok,"retest")
	w.tick += 100
	service.advance()
	t.check(act("deliver_pc").ok and w.shop.biz.rp==5,"repair")
	return true
