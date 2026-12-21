extends RefCounted

var w: WorldState
var service: RefCounted
var seq := 0
var pos := Vector3(0,1,0)

func reset() -> void:
	w = WorldState.create_new("a".repeat(32))
	w.add_player("A","a".repeat(32))
	w.add_player("B","b".repeat(32))
	service = load("res://game/domain/command_service.gd").new(w)
	seq = 0

func send(kind: String, data: Dictionary, actor: String="p1", repeat: bool=false) -> Dictionary:
	if not repeat:
		seq += 1
	return service.execute({"protocol":2,"command_id":seq,"kind":kind,"payload":data},
		{"authenticated":true,"player_id":actor,"session_id":actor,"position":pos})

func buy(id: String, qty: Variant, actor: String="p1") -> Dictionary:
	return send("buy",{"def_id":id,"qty":qty},actor)

func take(index: int, qty: int, actor: String="p1") -> Dictionary:
	return send("move_item",{"src":"store","from":index,"dst":"bag","to":index,"qty":qty,"item":w.shop.store[index].uid},actor)

func run(t: SceneTree) -> bool:
	reset()
	if not "shop" in w:
		t.check(false,"missing shared state")
		return false
	t.check(w.shop.cash==150000 and w.shop.store.size()==48 and w.shop.bags.p1.size()==24,"start")
	w.shop.cash = 500
	var first := buy("fasteners",2)
	t.check(first.ok and w.shop.cash==300 and w.shop.store[0].qty==2 and w.shop.ledger.size()==1,"I01")
	t.check(send("buy",{"qty":2,"def_id":"fasteners"},"p1",true)==first,"unordered payload")
	t.check(send("buy",{"def_id":"fasteners","qty":2},"p1",true)==first,"cached purchase")
	t.check(not send("buy",{"def_id":"fasteners","qty":1},"p1",true).ok,"changed replay")
	var old: Dictionary = w.shop.duplicate(true)
	for qty: Variant in [-1,0,100,2.0,"2",true,null]:
		t.check(not buy("fasteners",qty).ok,"quantity")
	t.check(not send("buy",{"def_id":"fasteners","qty":1,"cost":0}).ok and not buy("rack_12u",1).ok,"spoof and tier")
	pos = Vector3(7,1,6)
	t.check(buy("fasteners",1).code=="OUT_OF_RANGE","terminal")
	pos = Vector3(0,1,0)
	t.check(old==w.shop and w.revision==1,"atomic rejections")
	t.check(buy("fasteners",3).ok and buy("fasteners",3,"p2").code=="INSUFFICIENT_FUNDS" and w.shop.cash==0,"I02")
	t.check(take(0,2).ok and w.shop.store[0].qty==3 and w.shop.bags.p1[0].qty==2,"split")
	t.check(not send("move_item",{"src":"p1","from":0,"dst":"bag","to":0,"qty":1,"item":"fasteners"},"p2").ok,"privacy")
	reset()
	t.check(buy("case_arc_s",1).ok and take(0,1).ok and w.shop.bags.p1[0].uid=="e1" and w.shop.cash==145000,"unique")
	for i in 48:
		w.shop.store[i] = {"def_id":"fasteners","qty":99,"uid":"fasteners"}
	old = w.shop.duplicate(true)
	t.check(buy("fasteners",1).code=="NO_SPACE" and buy("case_arc_s",1).code=="NO_SPACE" and w.shop==old,"I03")
	w.shop.store[0].qty = 98
	old = w.shop.duplicate(true)
	t.check(not buy("fasteners",2).ok and w.shop==old,"partial capacity rollback")
	return true



