extends "res://tests/test_m5_production.gd"

const H = preload("res://game/domain/hardware.gd")

func run(t: SceneTree) -> bool:
	# 1. Coldplate loop has valid k_w_per_c and does not crash Hardware.measure()
	var parts := H.definitions({
		"case": {"def_id": "server_case_2u"},
		"motherboard": {"def_id": "board_forge_a2"},
		"cpu": {"def_id": "cpu_server_c16"},
		"cooler": {"def_id": "coldplate_loop"},
		"ram1": {"def_id": "ram_cirrus_32"},
		"storage1": {"def_id": "ssd_flux_1024"},
		"psu": {"def_id": "psu_forge_750"}
	})
	var m := H.measure(parts)
	t.check(is_finite(m.temp) and m.temp > 22.0 and m.temp < 95.0 and H.errors(parts, true).is_empty(), "coldplate_loop + cpu_server_c16 valid")

	# 2. All recipes economically profitable vs buying finished output
	var all_profit := true
	for r: Dictionary in Cat.recipes().values():
		var in_c := 0
		var out_c := 0
		for k: String in r.inputs:
			in_c += int(Cat.get_def(k).buy_cents) * int(r.inputs[k])
		for k: String in r.outputs:
			out_c += int(Cat.get_def(k).buy_cents) * int(r.outputs[k])
		if in_c >= out_c:
			all_profit = false
	t.check(all_profit, "all recipes profitable")

	# 3. Tiered shop listing exposes T2 power/production items
	var t2_ids := Cat.sale_ids_tier(2)
	t.check("grid_supply_v1" in t2_ids and "crusher_basic" in t2_ids and "fuse_cartridge" in t2_ids, "T2 shop includes power/prod/spares")

	# 4. unlock_dc syncs prog.tier == 2
	if not setup():
		return false
	t.check(w.shop.prog.tier == 2, "unlock_dc synced prog.tier == 2")

	# 5. Expanded plot placement (x=18) saves & loads cleanly!
	w.shop.prog.tier = 5
	w.shop.cash = 1000000
	t.check(send("buy_plot", {"plot": "workshop_yard"}).ok, "buy workshop_yard")
	t.check(buy("rack_24u", 1).ok, "buy rack_24u")
	var r_idx := -1
	for i in w.shop.store.size():
		if w.shop.store[i] and w.shop.store[i].def_id == "rack_24u":
			r_idx = i
			break
	var far_rack: String = w.shop.store[r_idx].uid
	var r_bag: int = w.shop.bags.p1.find(null)
	t.check(send("move_item", {"src": "store", "from": r_idx, "dst": "bag", "to": r_bag, "qty": 1, "item": far_rack}).ok, "take rack_24u")
	var far_pos := Vector3(10.0, 1.0, 2.0)
	seq += 1
	var place_far: Dictionary = service.execute({"protocol": 5, "command_id": seq, "kind": "place_entity", "payload": {"slot": r_bag, "item": far_rack, "x": 18, "z": 10, "rotation": 0}},
		{"player_id": "p1", "session_id": "s1", "authenticated": true, "position": far_pos})
	t.check(place_far.ok and w.shop.placed.has(far_rack), "placed rack_24u on expanded plot x=18")
	var dto_far := w.to_dto()
	var load_far := WorldState.from_dto(JSON.parse_string(JSON.stringify(dto_far)))
	t.check(load_far.ok and load_far.state.shop.placed.has(far_rack), "expanded plot placement roundtrips save/load")

	# 6. Mount server in rack_24u at U20, route 3D cable, verify unmount blocked while cable attached & cleans up corp links
	var p_srv_bag: String = w.shop.bags.p1[0].uid
	seq += 1
	var m_far: Dictionary = service.execute({"protocol": 5, "command_id": seq, "kind": "mount", "payload": {"rack": far_rack, "item": p_srv_bag, "u": 20}},
		{"player_id": "p1", "session_id": "s1", "authenticated": true, "position": far_pos})
	t.check(m_far.ok, "mounted server in rack_24u at U20")
	var dto_24u := w.to_dto()
	t.check(WorldState.from_dto(JSON.parse_string(JSON.stringify(dto_24u))).ok, "rack_24u U20 saves & loads")
	w.shop.corp.miners[p_srv_bag] = "silcoin"
	var p_s: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, p_srv_bag)
	var p_h: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, hub)
	seq += 1
	var rt_far: Dictionary = service.execute({"protocol": 5, "command_id": seq, "kind": "route_cable", "payload": {"kind": "network", "a": p_srv_bag, "ap": 1, "b": hub, "bp": 1, "gauge": 1.0, "points": WorldState.Shop.Cabling.default_points(p_s, p_h)}},
		{"player_id": "p1", "session_id": "s1", "authenticated": true, "position": far_pos})
	t.check(rt_far.ok, "3D cable to U20 server")
	seq += 1
	var unm_blk: Dictionary = service.execute({"protocol": 5, "command_id": seq, "kind": "unmount", "payload": {"server": p_srv_bag}},
		{"player_id": "p1", "session_id": "s1", "authenticated": true, "position": far_pos})
	t.check(not unm_blk.ok, "unmount blocked by 3D cable")
	seq += 1
	var unr_far: Dictionary = service.execute({"protocol": 5, "command_id": seq, "kind": "unroute_cable", "payload": {"edge": "c2"}},
		{"player_id": "p1", "session_id": "s1", "authenticated": true, "position": far_pos})
	t.check(unr_far.ok, "unroute 3D cable")
	seq += 1
	var unm_ok: Dictionary = service.execute({"protocol": 5, "command_id": seq, "kind": "unmount", "payload": {"server": p_srv_bag}},
		{"player_id": "p1", "session_id": "s1", "authenticated": true, "position": far_pos})
	t.check(unm_ok.ok and not w.shop.corp.miners.has(p_srv_bag), "unmount succeeds and clears corp miner ref")

	# 7. Demolition blocked when machine has buffered items or logistics edge exists
	var cr := place_item("crusher_basic", 2, 10)
	var cv := place_item("conveyor_basic", 4, 10)
	t.check(take_mat("ore_copper", 2) and send("load_machine", {"machine": cr, "def_id": "ore_copper", "qty": 2}).ok, "loaded crusher")
	t.check(not send("remove_entity", {"item": cr}).ok, "cannot demolish machine with buffered items")
	t.check(send("link_logistics", {"src": cr, "dst": cv}).ok, "linked logistics")
	t.check(not send("remove_entity", {"item": cv}).ok, "cannot demolish conveyor with active logistics edge")

	# 8. Dual batteries do not double-count solar surplus
	var sb: Dictionary = w.shop.duplicate(true)
	sb.placed.clear()
	sb.dc.servers.clear()
	sb.cables3d.routes.clear()
	sb.placed["sol"] = {"def_id": "solar_v1", "x": 2, "z": 2, "rotation": 0}
	sb.placed["grd"] = {"def_id": "grid_supply_v1", "x": 4, "z": 2, "rotation": 0}
	sb.placed["b1"] = {"def_id": "battery_v1", "x": 6, "z": 2, "rotation": 0}
	sb.placed["b2"] = {"def_id": "battery_v1", "x": 8, "z": 2, "rotation": 0}
	sb.cables3d.routes["c1"] = {"kind": "power", "a": "sol", "ap": 1, "b": "grd", "bp": 1, "gauge": 4.0, "points": [[0,0,0],[1,0,0]], "length_m": 1.0}
	sb.cables3d.routes["c2"] = {"kind": "power", "a": "grd", "ap": 2, "b": "b1", "bp": 1, "gauge": 4.0, "points": [[0,0,0],[1,0,0]], "length_m": 1.0}
	sb.cables3d.routes["c3"] = {"kind": "power", "a": "grd", "ap": 3, "b": "b2", "bp": 1, "gauge": 4.0, "points": [[0,0,0],[1,0,0]], "length_m": 1.0}
	# At tick=3600, solar_factor == 1.0 -> solar gives 500W; 2 batteries want 800W+800W=1600W -> grid MUST supply 1100W (not 600W!)
	var pw := WorldState.Shop.Power.solve(sb, 3600, 1.0, true)
	t.check(absf(float(pw.grid_draw_w) - 1100.0) < 1.0, "dual batteries do not double-count solar surplus")
	return true
