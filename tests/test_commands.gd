extends RefCounted

func cmd(id: Variant, kind: String = "toggle_switch") -> Dictionary:
	return {"protocol":2,"command_id":id,"kind":kind,"payload":{}}

func run(t: SceneTree) -> bool:
	var path := "res://game/domain/command_service.gd"
	if not ResourceLoader.exists(path):
		t.check(false,"missing commands")
		return false
	var w: RefCounted = load("res://game/domain/world_state.gd").create_new("w")
	w.add_player("A","a".repeat(32))
	w.add_player("B","b".repeat(32))
	var service: RefCounted = load(path).new(w)
	var a := {"player_id":"p1","authenticated":true,"session_id":"a","position":Vector3(0,1.1,-1)}
	var b := a.merged({"player_id":"p2","session_id":"b"},true)
	var first: Dictionary = service.execute(cmd(1),a)
	t.check(first.ok and first.switch_on and first.revision == 1,"toggle")
	t.check(service.execute(cmd(1),a) == first,"cached")
	t.check(not service.execute(cmd(1,"claim_lease"),a).ok and w.revision == 1,"changed")
	t.check(service.execute(cmd(2),a).ok and service.execute(cmd(1),a).code == "REPLAY","old")
	var prior: Dictionary = w.to_dto()
	for bad: Variant in [0,-1,1.0,"3",null,true]:
		t.check(service.execute(cmd(bad),a).code == "INVALID","id type")
	for bad: Dictionary in [{},{"protocol":1},{"payload":{"player_id":"p2"}},{"kind":"no"},{"position":Vector3.ZERO}]:
		t.check(not service.execute({} if bad.is_empty() else cmd(3).merged(bad,true),a).ok,"invalid command")
	for bad: Dictionary in [{"authenticated":false},{"position":Vector3.INF},{"player_id":"wrong"},{"session_id":""}]:
		t.check(not service.execute(cmd(4),a.merged(bad,true)).ok,"bad context")
	t.check(service.execute(cmd(5),a.merged({"position":Vector3(0,1.1,10)},true)).code == "OUT_OF_RANGE","range")
	t.check(not service.execute(cmd(5),a).ok and w.to_dto() == prior,"rejected id consumed")
	w.revision = 0
	service = load(path).new(w)
	t.check(service.execute(cmd(1,"claim_lease"),a).lease_owner == "p1","A owns")
	t.check(service.execute(cmd(1,"claim_lease"),b).code == "BUSY","busy")
	t.check(service.execute(cmd(2),b).code == "BUSY" and w.revision == 1,"deny toggle")
	t.check(service.execute(cmd(2,"release_lease"),a).revision == 2,"release")
	t.check(service.execute(cmd(3,"claim_lease"),b).revision == 3,"B owns")
	service.release_disconnected("p2")
	service.release_disconnected("p2")
	t.check(w.lease_owner == "" and w.revision == 4,"release once")
	return true


