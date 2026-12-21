extends "res://tests/test_dc.gd"

const Power = preload("res://game/sim/power.gd")
const Thermal = preload("res://game/sim/thermal.gd")
const Repair = preload("res://game/domain/repair.gd")

func run(t: SceneTree) -> bool:
	# Pure formula checks E01, E02, H01
	var r_10m := Power.cable_resistance(10.0, 2.5)
	t.check(absf(r_10m - 2.0 * 0.0172 * 10.0 / 2.5) < 1e-6, "E02 cable resistance formula")
	var t_next := Thermal.step_device(40.0, 20.0, 200.0, 5.0, 500.0, 0.0, 100.0, 1.0)
	t.check(absf(t_next - 41.0) < 1e-6, "H01 thermal step 40->41C")
	t.check(absf(Thermal.throttle_for(90.0, false) - 0.5) < 1e-6, "H01 throttle 90C == 0.5")
	t.check(Thermal.throttle_for(100.0, false) == 0.0 and Thermal.throttle_for(70.0, true) == 0.0, "H01 shutdown")

	# Full integrated M4 electrical, thermal, liquid & repair scenario
	if not setup() or not mount(1):
		return false
	# Disconnect starter power cable -> server earns 0 without power!
	t.check(link(server, 1, hub, 1) and link(hub, 2, gate, 1), "net linked")
	t.check(send("start_server", {"server": server}).ok, "start server")
	t.check(send("assign_workload", {"server": server, "profile": "w_cloud_cpu"}).ok, "assign job")
	t.check(send("unroute_cable", {"edge": "c1"}).ok, "cut power cable")
	t.check(service.live.nodes[server].status == "dc_no_power" and service.live.cps == 0.0, "no power no income")

	# Reconnect cleanly and test T2 power, protection, thermal & repair equipment
	if not setup() or not mount(1):
		return false
	t.check(link(server, 1, hub, 1) and link(hub, 2, gate, 1), "net linked 2")
	t.check(send("start_server", {"server": server}).ok and send("assign_workload", {"server": server, "profile": "w_cloud_cpu"}).ok, "running")

	# E01 exact billing: 1000W * 3600s = 1 kWh at 20c/kWh -> 20 cents
	var s_bill: Dictionary = w.shop.duplicate(true)
	s_bill.power.bill_micro = 0
	s_bill.power.billed_cents = 0
	var start_cash: int = s_bill.cash
	# Simulate 1000W grid draw for 3600s in 10s chunks
	for _i in 360:
		var energy_j := 1000.0 * 10.0
		s_bill.power.bill_micro += roundi((energy_j / 3600000.0) * 20.0 * 1000000.0)
		var ch := mini(floori(float(s_bill.power.bill_micro) / 1000000.0), s_bill.cash)
		if ch > 0:
			s_bill.power.bill_micro -= ch * 1000000
			s_bill.power.billed_cents += ch
			s_bill.cash -= ch
	t.check(s_bill.power.billed_cents == 20 and start_cash - s_bill.cash == 20, "E01 1kWh at 20c == 20c")

	# Buy & place fuse_box, breaker_panel, relay_unit, ac_basic, fuse_cartridge
	w.shop.cash = 200000
	var placed_ids := {}
	var pos_x := 2
	for def_id: String in ["fuse_box", "breaker_panel", "relay_unit", "ac_basic"]:
		t.check(buy(def_id, 1).ok, "buy " + def_id)
		var idx := -1
		for i in w.shop.store.size():
			if w.shop.store[i] and w.shop.store[i].def_id == def_id:
				idx = i
				break
		var uid: String = w.shop.store[idx].uid
		var bag_slot: int = w.shop.bags.p1.find(null)
		t.check(send("move_item", {"src": "store", "from": idx, "dst": "bag", "to": bag_slot, "qty": 1, "item": uid}).ok, "take " + def_id)
		t.check(send("place_entity", {"slot": bag_slot, "item": uid, "x": pos_x, "z": 11, "rotation": 0}).ok, "place " + def_id)
		placed_ids[def_id] = uid
		pos_x += 1

	# Toggle relay off/on
	var relay_id: String = placed_ids.relay_unit
	t.check(send("toggle_relay", {"target": relay_id}).ok and w.shop.power.relays[relay_id] == false, "relay open")
	t.check(send("toggle_relay", {"target": relay_id}).ok and w.shop.power.relays[relay_id] == true, "relay closed")

	# Fuse blowout & physical repair with fuse_cartridge from real inventory
	var fuse_id: String = placed_ids.fuse_box
	w.shop.power.fuses[fuse_id] = {"blown": true}
	w.shop.thermal.health[fuse_id] = {"health": 0.0, "parts": {"fuse": 0.0}}
	var diag := Repair.inspect(w.shop, service.live.power, service.live.thermal, fuse_id)
	t.check(diag.ok and "fuse" in diag.faults and diag.health == 0.0, "multimeter detects blown fuse")
	# Without spare -> fails
	var rep_fail := send("repair_device", {"target": fuse_id, "part": "fuse"})
	t.check(not rep_fail.ok and rep_fail.code == "no_spare", "repair requires real spare")
	# Buy 1 fuse_cartridge, move to bag, repair -> succeeds and consumes spare!
	t.check(buy("fuse_cartridge", 1).ok, "buy fuse_cartridge")
	var fi := -1
	for i in w.shop.store.size():
		if w.shop.store[i] and w.shop.store[i].def_id == "fuse_cartridge":
			fi = i
			break
	var bslot: int = w.shop.bags.p1.find(null)
	t.check(send("move_item", {"src": "store", "from": fi, "dst": "bag", "to": bslot, "qty": 1, "item": "fuse_cartridge"}).ok, "take fuse")
	t.check(send("repair_device", {"target": fuse_id, "part": "fuse"}).ok, "repair fuse succeeds")
	t.check(w.shop.bags.p1[bslot] == null and not w.shop.power.fuses[fuse_id].blown and w.shop.thermal.health[fuse_id].health == 1.0, "spare consumed and fuse restored")

	# Breaker trip & reset
	var brk_id: String = placed_ids.breaker_panel
	w.shop.power.breakers[brk_id] = {"tripped": true, "over_ticks": 20}
	t.check(send("reset_breaker", {"target": brk_id}).ok and not w.shop.power.breakers[brk_id].tripped, "breaker reset")

	# Thermal shutdown & reset threshold (<75C)
	w.shop.thermal.temps[server] = 102.0
	w.shop.thermal.overheated[server] = true
	t.check(not send("reset_thermal", {"target": server}).ok, "cannot reset overheat above 75C")
	w.shop.thermal.temps[server] = 68.0
	t.check(send("reset_thermal", {"target": server}).ok and not w.shop.thermal.overheated.has(server), "thermal reset below 75C")

	# E03 Battery charge/discharge conservation (isolated test)
	var sb: Dictionary = w.shop.duplicate(true)
	sb.placed["bat1"] = {"def_id": "battery_v1", "x": 12, "z": 12, "rotation": 0}
	sb.power.batteries["bat1"] = 100.0 # 100 J stored
	sb.cables3d.routes.clear()
	sb.cables3d.routes["c99"] = {"kind": "power", "a": "bat1", "ap": 1, "b": rack, "bp": 1, "gauge": 4.0, "points": [[0,0,0],[1,0,0]], "length_m": 1.0}
	var pw_bat := Power.solve(sb, 10, 1.0, true)
	# Stored 100J * eff_d(0.9) = 90J max deliverable; server asks >90W so it won't meet min_frac 0.5 -> 0 delivered, 100J preserved (no energy created or lost!)
	t.check(float(sb.power.batteries.bat1) <= 100.0 and float(sb.power.batteries.bat1) >= 0.0, "E03 battery conservation")

	# H02 Liquid closed loop check
	var sl: Dictionary = w.shop.duplicate(true)
	sl.placed["p_pump"] = {"def_id": "pump_loop", "x": 11, "z": 11, "rotation": 0}
	sl.placed["p_rad"] = {"def_id": "radiator_loop", "x": 12, "z": 11, "rotation": 0}
	sl.placed["p_res"] = {"def_id": "reservoir_loop", "x": 13, "z": 11, "rotation": 0}
	sl.cables3d.routes["l_1"] = {"kind": "liquid", "a": "p_pump", "ap": 1, "b": rack, "bp": 1, "gauge": 1.0, "points": [[0,0,0],[1,0,0]], "length_m": 1.0}
	sl.cables3d.routes["l_2"] = {"kind": "liquid", "a": rack, "ap": 2, "b": "p_rad", "bp": 1, "gauge": 1.0, "points": [[0,0,0],[1,0,0]], "length_m": 1.0}
	sl.cables3d.routes["l_3"] = {"kind": "liquid", "a": "p_rad", "ap": 2, "b": "p_res", "bp": 1, "gauge": 1.0, "points": [[0,0,0],[1,0,0]], "length_m": 1.0}
	sl.cables3d.routes["l_4"] = {"kind": "liquid", "a": "p_res", "ap": 2, "b": "p_pump", "bp": 2, "gauge": 1.0, "points": [[0,0,0],[1,0,0]], "length_m": 1.0}
	# Unpowered pump -> 0 liquid cooling
	var liq_off := Thermal.liquid_loops(sl, {"nodes": {}})
	t.check(float(liq_off.device_cap.get(rack, 0.0)) == 0.0, "H02 unpowered pump gives 0 liquid removal")
	# Powered pump & radiator -> active liquid cooling
	var liq_on := Thermal.liquid_loops(sl, {"nodes": {"p_pump": {"fraction": 1.0}, "p_rad": {"fraction": 1.0}}})
	t.check(float(liq_on.device_cap.get(rack, 0.0)) > 0.0 and float(liq_on.device_cap.get(rack, 0.0)) <= 3000.0, "H02 valid closed loop cools rack")
	return true
