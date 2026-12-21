extends "res://tests/test_m5_production.gd"

func run(t: SceneTree) -> bool:
	if not setup():
		return false
	# Unlock T4 temporarily in test fixture to test all M6 automation devices (conveyors T3, controllers/robots T4)
	w.shop["prog"] = {"tier": 4}
	w.shop.cash = 500000
	var bus := place_item("bus_v1", 5, 11)
	var conv_a := place_item("conveyor_basic", 2, 10)
	var conv_b := place_item("conveyor_basic", 3, 10)
	var conv_c := place_item("conveyor_basic", 4, 10)
	var split := place_item("splitter_basic", 2, 11)
	var b1 := place_item("conveyor_basic", 3, 11)
	var b2 := place_item("conveyor_basic", 4, 11)
	var ctrl := place_item("controller_basic", 2, 12)
	var relay := place_item("relay_unit", 3, 12)
	var rob1 := place_item("maint_robot", 4, 12)
	var rob2 := place_item("maint_robot", 5, 12)
	t.check(conv_a != "" and conv_b != "" and conv_c != "" and split != "" and ctrl != "" and rob1 != "", "placed M6 automation")

	# Power bus -> all devices
	var p_grid: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, grid_src)
	var p_bus: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, bus)
	t.check(send("route_cable", {"kind": "power", "a": grid_src, "ap": 2, "b": bus, "bp": 1, "gauge": 4.0, "points": WorldState.Shop.Cabling.default_points(p_grid, p_bus)}).ok, "grid->bus")
	var bp := 2
	for uid: String in [conv_a, conv_b, conv_c, split, ctrl, rob1, rob2]:
		var pm: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, uid)
		t.check(send("route_cable", {"kind": "power", "a": bus, "ap": bp, "b": uid, "bp": 1, "gauge": 2.5, "points": WorldState.Shop.Cabling.default_points(p_bus, pm)}).ok, "power " + uid)
		bp += 1

	# L01: Two-phase transfer A -> B -> C (1 item in A -> after 1 transfer tick in B only -> next in C)
	t.check(send("link_logistics", {"src": conv_a, "dst": conv_b}).ok and send("link_logistics", {"src": conv_b, "dst": conv_c}).ok, "chain A->B->C")
	w.shop.auto.buffers[conv_a] = {"ore_copper": 1}
	# Pre-fill credits to 1.0 on both edges to test exact single-tick phase isolation!
	w.shop.auto.edges.lg1.credits = 1.0
	w.shop.auto.edges.lg2.credits = 1.0
	ticks(1)
	t.check(w.shop.auto.buffers.get(conv_a, {}).get("ore_copper", 0) == 0 and w.shop.auto.buffers.get(conv_b, {}).get("ore_copper", 0) == 1 and w.shop.auto.buffers.get(conv_c, {}).get("ore_copper", 0) == 0, "L01 A->B only in 1 tick")
	ticks(5)
	t.check(w.shop.auto.buffers.get(conv_b, {}).get("ore_copper", 0) == 0 and w.shop.auto.buffers.get(conv_c, {}).get("ore_copper", 0) == 1, "L01 B->C on subsequent tick")

	# L02: Splitter fair round-robin + blocked branch skipped without swallowing
	t.check(send("link_logistics", {"src": split, "dst": b1}).ok and send("link_logistics", {"src": split, "dst": b2}).ok, "splitter branches")
	w.shop.auto.buffers[split] = {"ore_iron": 4}
	ticks(30)
	t.check(w.shop.auto.buffers.get(b1, {}).get("ore_iron", 0) == 2 and w.shop.auto.buffers.get(b2, {}).get("ore_iron", 0) == 2, "L02 fair round-robin 2+2")
	# Fill b1 to cap -> splitter routes remaining items cleanly to b2 without losing any
	w.shop.auto.buffers[b1]["ore_iron"] = 99
	w.shop.auto.buffers[split]["ore_iron"] = 2
	ticks(20)
	t.check(w.shop.auto.buffers.get(b2, {}).get("ore_iron", 0) == 4 and w.shop.auto.buffers.get(split, {}).get("ore_iron", 0) == 0, "L02 blocked branch skips cleanly")

	# Programmable controller: reject unsafe action, accept safe rule with hold + hysteresis + cooldown
	var bad_rule := [{"metric": "ambient_c", "target": "", "op": ">", "threshold": 30.0, "action": "exec_shell", "action_target": relay}]
	t.check(not send("set_controller_rules", {"controller": ctrl, "rules": bad_rule}).ok, "reject arbitrary action")
	var good_rule := [{"metric": "ambient_c", "target": "", "op": ">", "threshold": 30.0, "hysteresis": 5.0, "hold_s": 2.0, "cooldown_s": 5.0, "action": "relay_off", "action_target": relay}]
	t.check(send("set_controller_rules", {"controller": ctrl, "rules": good_rule}).ok, "set safe rule")
	w.shop.power.relays[relay] = true
	w.shop.thermal.ambient_c = 35.0
	ticks(10) # 1s hold (not yet 2s)
	t.check(w.shop.power.relays[relay] == true, "hold_s prevents premature trigger")
	ticks(15) # >=2s hold -> triggers once
	t.check(w.shop.power.relays[relay] == false, "controller triggered relay_off")
	# Manually turn relay back on while ambient still 32C (> 30-5=25C hysteresis) -> must NOT retrigger yet
	w.shop.power.relays[relay] = true
	w.shop.thermal.ambient_c = 32.0
	ticks(60)
	t.check(w.shop.power.relays[relay] == true, "hysteresis prevents chatter")

	# Maintenance robots: 2 robots cannot double-claim the same degraded device
	w.shop.thermal.health[relay] = {"health": 0.4, "parts": {"board": 0.4}}
	ticks(5)
	var claimed_by := 0
	for rid: String in [rob1, rob2]:
		if w.shop.auto.robot_jobs.get(rid, "") == relay:
			claimed_by += 1
	t.check(claimed_by == 1, "only 1 robot claims a degraded device")
	ticks(150)
	t.check(float(w.shop.thermal.health[relay].health) >= 0.99, "maintenance robot restored health")
	w.shop.erase("prog")
	return true
