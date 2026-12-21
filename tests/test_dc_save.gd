extends "res://tests/test_dc.gd"

func run(t: SceneTree) -> bool:
	if not await super.run(t):
		return false
	send("release_bench",{"bench":"main"})
	ticks(7)
	var dto := w.to_dto()
	var loaded := WorldState.from_dto(JSON.parse_string(JSON.stringify(dto)))
	if not loaded.ok:
		t.check(false,"v4 active rack reload")
		return false
	t.check(loaded.state.shop==w.shop,"income, nested IDs, topology and fractions survive")
	var other: RefCounted = load("res://game/domain/command_service.gd").new(loaded.state)
	for i in 200:
		loaded.state.tick += 1
		other.advance()
	ticks(200)
	t.check(loaded.state.shop==w.shop,"replay equality")
	for delta: Dictionary in [{"open":false},{"servers":{}},{"earned":0},{"serial":1},{"cables":{"l1":[server,1,hub,99]}}]:
		var broken := dto.duplicate(true)
		broken.shop.dc.merge(delta,true)
		t.check(not WorldState.from_dto(broken).ok,"invalid datacenter")
	t.check(not send("unmount",{"server":server}).ok,"locked")
	send("stop_server",{"server":server})
	for id: String in ["w_storage","w_cloud_cpu"]:
		send("cancel_workload",{"server":server,"profile":id})
	send("unpatch",{"edge":"l1"})
	t.check(send("unmount",{"server":server}).ok and w.shop.bags.p1[0].uid==server and WorldState.from_dto(w.to_dto()).ok,"safe removal")
	reset()
	var old := w.to_dto()
	old.schema_version = 3
	old.catalog_version = "workshop-2"
	old.shop.erase("dc")
	old.shop.erase("cables3d")
	old.shop.erase("power")
	old.shop.erase("thermal")
	old.shop.erase("prod")
	old.shop.erase("auto")
	old.shop.erase("prog")
	old.shop.erase("corp")
	t.check(WorldState.from_dto(old).ok,"M2 migration")
	return true
