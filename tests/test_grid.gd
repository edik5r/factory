extends "res://tests/test_economy.gd"

func place(slot: int, uid: String, x: int, z: int, rotation: int=0, actor: String="p1") -> Dictionary:
	return send("place_entity",{"slot":slot,"item":uid,"x":x,"z":z,"rotation":rotation},actor)

func run(t: SceneTree) -> bool:
	reset()
	for id: String in ["workbench_basic","workbench_basic","case_arc_s","rack_frame"]:
		buy(id,1)
	for i in 4:
		t.check(take(i,1,"p2" if i==1 else "p1").ok,"equip")
	var old: Dictionary = w.shop.duplicate(true)
	t.check(not place(0,"e1",15,10).ok and not place(0,"e1",1,1).ok and not place(0,"e1",8,8).ok and not place(0,"e1",10,10,45).ok and old==w.shop,"bounds, reach, player and angle")
	if not place(0,"e1",10,10,90).ok:
		t.check(false,"missing rotated placement")
		return false
	t.check(w.shop.bags.p1[0]==null and w.shop.placed.e1.rotation==90,"unique on grid")
	t.check(place(1,"e2",10,11,0,"p2").code=="OCCUPIED","I04 collision second actor")
	t.check(place(1,"e2",11,10,0,"p2").ok,"rotation clears adjacent")
	t.check(place(2,"e3",9,12).ok and place(3,"e4",10,12).ok,"rack and case")
	t.check(send("connect_ports",{"a":"e1","b":"e3"}).code=="WRONG_TYPE","port mismatch")
	var pair := {"a":"e3","b":"e4"}
	t.check(send("connect_ports",pair).ok and not send("connect_ports",pair).ok,"link once")
	t.check(not send("remove_entity",{"item":"e3"}).ok,"connected")
	t.check(send("disconnect_ports",pair).ok,"unlink")
	for i in 24:
		w.shop.bags.p1[i] = {"def_id":"fasteners","uid":"fasteners","qty":99}
	t.check(send("remove_entity",{"item":"e3"}).code=="NO_SPACE" and w.shop.placed.has("e3"),"full bag")
	w.shop.bags.p1[5] = null
	t.check(send("remove_entity",{"item":"e3"}).ok and w.shop.bags.p1[5].uid=="e3" and not w.shop.placed.has("e3"),"same identity")
	return true

