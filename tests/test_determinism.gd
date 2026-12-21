extends RefCounted

func run(t: SceneTree) -> bool:
	var a := fixture(t)
	var b := fixture(t)
	t.check(a==b and a.tick==200 and a.revision>0,"same seed, commands and ticks")
	return true

func fixture(t: SceneTree) -> Dictionary:
	var s: Node = load("res://game/app/session.gd").new()
	s.world = WorldState.create_new("a".repeat(32))
	s.world.add_player("A","b".repeat(32))
	s.world.add_player("B","c".repeat(32))
	var service: RefCounted = load("res://game/domain/command_service.gd").new(s.world)
	var rng := RandomNumberGenerator.new()
	rng.seed = 24567
	var kinds := ["toggle_switch","claim_lease","release_lease","invalid"]
	for i in 200:
		var id := "p%d" % rng.randi_range(1,2)
		var prev: int = s.world.revision
		var cmd := {"protocol":2,"kind":kinds[rng.randi_range(0,3)],"payload":{},"command_id":i+1}
		var ctx := {"player_id":id,"session_id":id,"authenticated":true,"position":Vector3(0,1,-1)}
		var reply: Dictionary = service.execute(cmd,ctx)
		var rev: int = s.world.revision
		t.check(rev in [prev,prev+1] and (reply.ok or rev==prev) and s.world.lease_owner in ["","p1","p2"] and WorldState.from_dto(s.world.to_dto()).ok,"invariants %d" % i)
		s.step(0.1)
	var dto: Dictionary = s.world.to_dto()
	s.free()
	return dto


