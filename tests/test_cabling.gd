extends "res://tests/test_dc.gd"

func run(t: SceneTree) -> bool:
	if not setup() or not mount(1):
		return false
	# Route 3D network cables across floor, wall and ceiling
	var p_srv: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, server)
	var p_hub: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, hub)
	var p_gate: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, gate)
	var wall_pts := [[p_srv.x, p_srv.y, p_srv.z], [p_srv.x, 4.8, p_srv.z], [p_hub.x, 4.8, p_hub.z], [p_hub.x, p_hub.y, p_hub.z]]
	var r1 := send("route_cable", {"kind": "network", "a": server, "ap": 1, "b": hub, "bp": 1, "gauge": 1.0, "points": wall_pts})
	t.check(r1.ok and w.shop.cables3d.routes.has("c2") and w.shop.cables3d.routes.c2.length_m > 8.0, "3D ceiling route")
	# Duplicate port occupied rejected
	var dup := send("route_cable", {"kind": "network", "a": server, "ap": 1, "b": hub, "bp": 2, "gauge": 1.0, "points": wall_pts})
	t.check(not dup.ok and dup.code == "OCCUPIED", "port occupied")
	# Excessive length rejected
	var too_long := [[0.0, 0.1, 0.0], [30.0, 0.1, 0.0], [-30.0, 0.1, 0.0], [30.0, 0.1, 0.0]]
	var r_long := send("route_cable", {"kind": "network", "a": hub, "ap": 2, "b": gate, "bp": 1, "gauge": 1.0, "points": too_long})
	t.check(not r_long.ok and r_long.code == "OUT_OF_RANGE", "length limit")
	# Incompatible port kind rejected (liquid on switch)
	var bad_kind := send("route_cable", {"kind": "liquid", "a": hub, "ap": 1, "b": gate, "bp": 1, "gauge": 1.0, "points": [[p_hub.x, p_hub.y, p_hub.z], [p_gate.x, p_gate.y, p_gate.z]]})
	t.check(not bad_kind.ok and bad_kind.code == "WRONG_TYPE", "incompatible port type")
	# Connect hub -> gate via 3D floor cable and verify datacenter flow works over 3D cables!
	var floor_pts := [[p_hub.x, p_hub.y, p_hub.z], [p_hub.x, 0.05, p_hub.z], [p_gate.x, 0.05, p_gate.z], [p_gate.x, p_gate.y, p_gate.z]]
	t.check(send("route_cable", {"kind": "network", "a": hub, "ap": 2, "b": gate, "bp": 1, "gauge": 1.0, "points": floor_pts}).ok, "3D floor route")
	t.check(send("start_server", {"server": server}).ok, "server starts over 3D cables")
	t.check(send("assign_workload", {"server": server, "profile": "w_cloud_cpu"}).ok, "assign workload over 3D cables")
	ticks(50)
	t.check(w.shop.dc.earned == 50, "income via 3D cables")
	# Reroute c3 along wall
	var rerouted := [[p_hub.x, p_hub.y, p_hub.z], [p_hub.x, 2.35, 7.8], [p_gate.x, 2.35, 7.8], [p_gate.x, p_gate.y, p_gate.z]]
	t.check(send("reroute_cable", {"edge": "c3", "points": rerouted}).ok and w.shop.cables3d.routes.c3.points.size() == 4, "reroute cable")
	# Demolition protected while 3D cable attached
	t.check(not send("remove_entity", {"item": gate}).ok, "demolition blocked by 3D cable")
	# Save & reload preserves 3D routes
	var dto := w.to_dto()
	var loaded := WorldState.from_dto(JSON.parse_string(JSON.stringify(dto)))
	t.check(loaded.ok and loaded.state.shop.cables3d == w.shop.cables3d, "3D routes persist across save")
	# Unroute stops income
	t.check(send("unroute_cable", {"edge": "c3"}).ok and service.live.cps == 0.0, "unroute cuts service")
	# Smooth polyline produces smooth bend
	var smooth := WorldState.Shop.Cabling.smooth_polyline(rerouted, 3, 0.12)
	t.check(smooth.size() > rerouted.size(), "smooth bends generated")
	# v4 -> v5 migration check (with active DC auto-provisions starter power)
	var v4 := w.to_dto()
	v4.schema_version = 4
	v4.catalog_version = "datacenter-1"
	v4.shop.erase("cables3d")
	v4.shop.erase("power")
	v4.shop.erase("thermal")
	v4.shop.erase("prod")
	v4.shop.erase("auto")
	v4.shop.erase("prog")
	v4.shop.erase("corp")
	var mig := WorldState.from_dto(v4)
	t.check(mig.ok and mig.state.schema_version == 5 and mig.state.shop.cables3d.routes.size() >= 2, "v4 to v5 migration with starter power")
	return true
