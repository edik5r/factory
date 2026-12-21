extends RefCounted

func run(t: SceneTree) -> bool:
	var path := "res://game/domain/world_state.gd"
	if not ResourceLoader.exists(path):
		t.check(false,"missing world")
		return false
	var api: Script = load(path)
	var w: RefCounted = api.create_new("garage")
	t.check(not w.switch_on and w.revision == 0 and w.tick == 0,"initial")
	w.add_player("A","a".repeat(32))
	w.switch_on = true
	w.revision = 2
	w.lease_owner = "p1"
	var result: Dictionary = api.from_dto(w.to_dto())
	t.check(result.ok and result.state.lease_owner == "" and result.state.revision == 2 and result.state.switch_on,"roundtrip")
	result.state.players.p1.position[0] = 4
	t.check(w.players.p1.position[0] == 0,"detached")
	return true

