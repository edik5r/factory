extends "res://tests/test_dc.gd"

const Circuit = preload("res://game/sim/circuit.gd")
const Cat = preload("res://game/domain/catalog.gd")

func place_item(def_id: String, x: int, z: int) -> String:
	if not buy(def_id, 1).ok:
		return ""
	var idx := -1
	for i in w.shop.store.size():
		if w.shop.store[i] and w.shop.store[i].def_id == def_id:
			idx = i
			break
	if idx < 0:
		return ""
	var uid: String = w.shop.store[idx].uid
	var bslot: int = w.shop.bags.p1.find(null)
	if not send("move_item", {"src": "store", "from": idx, "dst": "bag", "to": bslot, "qty": 1, "item": uid}).ok:
		return ""
	if not send("place_entity", {"slot": bslot, "item": uid, "x": x, "z": z, "rotation": 0}).ok:
		return ""
	return uid

func take_mat(def_id: String, qty: int) -> bool:
	if not buy(def_id, qty).ok:
		return false
	for i in w.shop.store.size():
		if w.shop.store[i] and w.shop.store[i].def_id == def_id:
			var bslot: int = w.shop.bags.p1.find(null)
			return send("move_item", {"src": "store", "from": i, "dst": "bag", "to": bslot, "qty": qty, "item": def_id}).ok
	return false

func run(t: SceneTree) -> bool:
	if not setup():
		return false
	w.shop.cash = 500000
	# F11: 2 ore_copper -> 2 concentrate_copper -> 2 ingot_copper -> 4 wire_copper
	var crusher := place_item("crusher_basic", 2, 10)
	var smelter := place_item("smelter_basic", 4, 10)
	var former := place_item("former_basic", 6, 10)
	var pcb_m := place_item("pcb_station", 2, 12)
	var bus := place_item("bus_v1", 5, 11)
	t.check(crusher != "" and smelter != "" and former != "" and pcb_m != "" and bus != "", "placed M5 machines")

	# Power bus -> machines
	var p_grid: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, grid_src)
	var p_bus: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, bus)
	t.check(send("route_cable", {"kind": "power", "a": grid_src, "ap": 2, "b": bus, "bp": 1, "gauge": 4.0, "points": WorldState.Shop.Cabling.default_points(p_grid, p_bus)}).ok, "grid to bus")
	var bp := 2
	for mid: String in [crusher, smelter, former, pcb_m]:
		var pm: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, mid)
		t.check(send("route_cable", {"kind": "power", "a": bus, "ap": bp, "b": mid, "bp": 1, "gauge": 2.5, "points": WorldState.Shop.Cabling.default_points(p_bus, pm)}).ok, "bus to " + mid)
		bp += 1

	# Set recipe & load 2 ore_copper
	t.check(send("set_recipe", {"machine": crusher, "recipe": "crush_copper", "auto_repeat": false}).ok, "set crush_copper")
	t.check(take_mat("ore_copper", 2), "buy & take 2 ore_copper")
	t.check(send("load_machine", {"machine": crusher, "def_id": "ore_copper", "qty": 2}).ok, "load crusher")
	# Run halfway (2.5s = 25 ticks), save mid-batch, reload, finish remaining 25 ticks!
	ticks(25)
	t.check(w.shop.prod.machines[crusher].reserved.get("ore_copper", 0) == 2 and w.shop.prod.machines[crusher].outputs.is_empty(), "F12 mid-batch reserved")
	var mid_dto := w.to_dto()
	var reloaded := WorldState.from_dto(JSON.parse_string(JSON.stringify(mid_dto)))
	t.check(reloaded.ok and reloaded.state.shop.prod.machines[crusher].reserved.ore_copper == 2, "F12 save mid-batch intact")
	ticks(30)
	t.check(w.shop.prod.machines[crusher].outputs.get("concentrate_copper", 0) == 2 and w.shop.prod.machines[crusher].reserved.is_empty(), "F11 2 ore -> 2 concentrate")

	# Test cancel_batch returns reserved inputs once
	t.check(take_mat("ore_copper", 2) and send("load_machine", {"machine": crusher, "def_id": "ore_copper", "qty": 2}).ok, "load second batch")
	ticks(5)
	t.check(send("cancel_batch", {"machine": crusher}).ok, "cancel batch")
	t.check(w.shop.prod.machines[crusher].inputs.get("ore_copper", 0) == 2 and w.shop.prod.machines[crusher].reserved.is_empty(), "cancel returned inputs once")
	t.check(not send("cancel_batch", {"machine": crusher}).ok, "cannot cancel twice")

	# Complete chain: concentrate -> ingot -> wire, plus plate & pcb (5 unique T2 products -> +10 RP!)
	t.check(send("unload_machine", {"machine": crusher, "def_id": "concentrate_copper", "qty": 2}).ok, "unload concentrate")
	t.check(send("set_recipe", {"machine": smelter, "recipe": "smelt_copper"}).ok, "set smelt_copper")
	t.check(send("load_machine", {"machine": smelter, "def_id": "concentrate_copper", "qty": 2}).ok, "load smelter")
	ticks(85)
	t.check(w.shop.prod.machines[smelter].outputs.get("ingot_copper", 0) == 2, "F11 2 concentrate -> 2 ingot")
	t.check(send("unload_machine", {"machine": smelter, "def_id": "ingot_copper", "qty": 2}).ok, "unload ingot")
	t.check(send("set_recipe", {"machine": former, "recipe": "form_wire"}).ok, "set form_wire")
	t.check(send("load_machine", {"machine": former, "def_id": "ingot_copper", "qty": 2}).ok, "load former")
	ticks(65)
	t.check(w.shop.prod.machines[former].outputs.get("wire_copper", 0) == 4, "F11 2 ingot -> 4 wire")
	# Economics check: 2 ore_copper (600c) produces 4 wire_copper (worth 2000c)
	t.check(Cat.get_def("ore_copper").buy_cents * 2 < Cat.get_def("wire_copper").buy_cents * 4, "production cheaper than buying")

	# 4th product: plate_iron; 5th product: pcb_basic
	t.check(send("unload_machine", {"machine": former, "def_id": "wire_copper", "qty": 4}).ok, "unload wire")
	t.check(send("set_recipe", {"machine": former, "recipe": "form_plate"}).ok and take_mat("ingot_iron", 1) and send("load_machine", {"machine": former, "def_id": "ingot_iron", "qty": 1}).ok, "start plate")
	ticks(65)
	t.check(w.shop.prod.machines[former].outputs.get("plate_iron", 0) == 2, "plate produced")
	t.check(send("set_recipe", {"machine": pcb_m, "recipe": "make_pcb"}).ok and take_mat("polymer", 1) and send("load_machine", {"machine": pcb_m, "def_id": "wire_copper", "qty": 2}).ok and send("load_machine", {"machine": pcb_m, "def_id": "polymer", "qty": 1}).ok, "start pcb")
	var rp_before: int = w.shop.biz.rp
	ticks(125)
	t.check(w.shop.prod.machines[pcb_m].outputs.get("pcb_basic", 0) == 1, "pcb produced")
	t.check(w.shop.prod.milestone_5prod and w.shop.biz.rp == rp_before + 10, "5 unique T2 products awards +10 RP once")

	# M5 Electronics Circuit Workbench tests
	# 1) Voltage divider: 10V -> R1(100) -> mid -> R2(100) -> gnd => V(mid) == 5.0V, I == 0.05A
	var divider := [
		{"id": "v1", "type": "source", "a": "vcc", "b": "gnd", "value": 10.0},
		{"id": "r1", "type": "resistor", "a": "vcc", "b": "mid", "value": 100.0},
		{"id": "r2", "type": "resistor", "a": "mid", "b": "gnd", "value": 100.0}
	]
	var sim_div := Circuit.simulate(divider, 4, 0.01)
	t.check(sim_div.ok and absf(float(sim_div.node_voltages.mid) - 5.0) < 0.05 and absf(float(sim_div.branch_currents.r1) - 0.05) < 0.005, "Ohm/Kirchhoff voltage divider")

	# 2) RC charging circuit + Oscilloscope waveform
	var rc := [
		{"id": "v1", "type": "source", "a": "vcc", "b": "gnd", "value": 5.0},
		{"id": "r1", "type": "resistor", "a": "vcc", "b": "cap_n", "value": 1000.0},
		{"id": "c1", "type": "capacitor", "a": "cap_n", "b": "gnd", "value": 100.0}
	]
	var sim_rc := Circuit.simulate(rc, 12, 0.02)
	var wf: Array = sim_rc.waveforms.cap_n
	t.check(sim_rc.ok and wf.size() == 12 and wf[11] > wf[0] and wf[11] < 5.0, "RC transient waveform for oscilloscope")

	# 3) LED + Diode + Fuse blowout check
	var led_c := [
		{"id": "v1", "type": "source", "a": "vcc", "b": "gnd", "value": 5.0},
		{"id": "r1", "type": "resistor", "a": "vcc", "b": "n1", "value": 150.0},
		{"id": "d1", "type": "led", "a": "n1", "b": "gnd", "value": 2.0}
	]
	var sim_led := Circuit.simulate(led_c, 4, 0.01)
	t.check(sim_led.ok and sim_led.led_states.d1 == "lit", "LED lights up with proper resistor")

	var short_c := [
		{"id": "v1", "type": "source", "a": "vcc", "b": "gnd", "value": 12.0},
		{"id": "f1", "type": "fuse", "a": "vcc", "b": "n1", "value": 0.5},
		{"id": "r1", "type": "resistor", "a": "n1", "b": "gnd", "value": 2.0}
	]
	var sim_fuse := Circuit.simulate(short_c, 4, 0.01)
	t.check(not sim_fuse.ok and "f1" in sim_fuse.blown_fuses, "circuit fuse blows on overload")

	# 4) Logic gate + Transistor + Save blueprint + Craft real PSU on circuit_bench!
	var psu_circuit := [
		{"id": "v1", "type": "source", "a": "vcc", "b": "gnd", "value": 12.0},
		{"id": "f1", "type": "fuse", "a": "vcc", "b": "n1", "value": 5.0},
		{"id": "d1", "type": "diode", "a": "n1", "b": "out", "value": 0.7},
		{"id": "c1", "type": "capacitor", "a": "out", "b": "gnd", "value": 470.0},
		{"id": "r1", "type": "resistor", "a": "out", "b": "gnd", "value": 100.0}
	]
	var bench_id := place_item("circuit_bench", 8, 12)
	t.check(bench_id != "", "placed circuit_bench")
	t.check(send("save_circuit", {"name": "PSU 350", "components": psu_circuit, "target_device": "psu_forge_350"}).ok, "save verified PSU blueprint")
	t.check(w.shop.prod.circuits.has("bp1"), "blueprint persisted")
	# Give inputs & craft PSU 350 (unique hardware item!)
	w.shop.bags.p1[w.shop.bags.p1.find(null)] = {"def_id": "plate_iron", "uid": "plate_iron", "qty": 4}
	w.shop.bags.p1[w.shop.bags.p1.find(null)] = {"def_id": "wire_copper", "uid": "wire_copper", "qty": 4}
	w.shop.bags.p1[w.shop.bags.p1.find(null)] = {"def_id": "electronic_parts", "uid": "electronic_parts", "qty": 2}
	t.check(send("craft_circuit", {"blueprint": "bp1", "bench": bench_id}).ok, "craft PSU from verified circuit")
	var found_psu := false
	for st: Variant in w.shop.bags.p1:
		if st and st.def_id == "psu_forge_350" and st.uid.begins_with("e"):
			found_psu = true
	t.check(found_psu, "crafted unique PSU instance in bag")
	return true
