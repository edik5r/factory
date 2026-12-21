extends RefCounted

func run(t: SceneTree) -> bool:
	var path := "res://game/net/replication.gd"
	if not ResourceLoader.exists(path):
		t.check(false,"missing replication")
		return false
	var api: Script = load(path)
	var input := {"seq":2,"move":[1,1],"jump":false,"sprint":true,"yaw":0,"pitch":2}
	var valid: Dictionary = api.intent(input,1)
	t.check(valid.move[0]<0.71 and valid.pitch<=deg_to_rad(85),"normalized and clamped")
	for bad: Dictionary in [{"seq":1},{"move":[NAN,0]},{"yaw":INF},{"move":[99999,0]},{"position":[1,0,1]},{"pitch":null},{"jump":1}]:
		t.check(api.intent(input.merged(bad,true),1).is_empty(),"invalid input")
	t.check(api.intent({},0).is_empty(),"missing")
	var p := {"display_name":"A","position":Vector3.ZERO,"yaw":0}
	var snapshot := {"world_id":"a".repeat(32),"revision":2,"tick":20,"players":{"p1":p,"p2":p},"lease_owner":"","switch_on":true}
	t.check(api.valid(snapshot,{}),"baseline")
	t.check(not api.valid(snapshot.merged({"revision":1},true),snapshot),"stale")
	t.check(api.valid(snapshot.merged({"revision":9},true),snapshot),"gap via complete snapshot")
	t.check(api.has_method("projection"),"missing filtered M1 snapshot")
	p.token = "secret"
	t.check(not api.valid(snapshot,{}),"private field")
	return true



