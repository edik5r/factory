extends RefCounted

const Cat = preload("res://game/domain/catalog.gd")
const Grid = preload("res://game/domain/grid.gd")

const MAX_COMPONENTS := 24
const MAX_NODES := 24
const MAX_STEPS := 32
const COMP_TYPES := [
	"source", "resistor", "capacitor", "inductor", "diode", "led",
	"transistor", "fuse", "switch", "relay", "sensor", "controller", "logic"
]
const CRAFT_RECIPES := {
	"sensor_unit": {"required_types": ["source", "resistor", "sensor"], "inputs": {"electronic_parts": 1, "plate_iron": 1}},
	"control_board": {"required_types": ["source", "resistor", "transistor"], "inputs": {"pcb_basic": 1, "electronic_parts": 1}},
	"controller_basic": {"required_types": ["source", "controller", "logic"], "inputs": {"control_board": 1, "electronic_parts": 2, "plate_iron": 2}},
	"psu_forge_350": {"required_types": ["source", "diode", "capacitor", "fuse"], "inputs": {"plate_iron": 4, "wire_copper": 4, "electronic_parts": 2}}
}
const COMMANDS := ["save_circuit", "craft_circuit"]

static func validate_spec(components: Variant) -> Dictionary:
	if not components is Array or components.is_empty() or components.size() > MAX_COMPONENTS:
		return {"ok": false, "code": "INVALID"}
	var nodes := {"gnd": true}
	var ids := {}
	var has_source := false
	for raw: Variant in components:
		if not raw is Dictionary:
			return {"ok": false, "code": "INVALID"}
		var cid: Variant = raw.get("id")
		var ctype: Variant = raw.get("type")
		var a: Variant = raw.get("a")
		var b: Variant = raw.get("b")
		if not cid is String or cid.is_empty() or ids.has(cid) or not ctype is String or ctype not in COMP_TYPES:
			return {"ok": false, "code": "INVALID"}
		if not a is String or not b is String or a.is_empty() or b.is_empty() or a == b:
			return {"ok": false, "code": "INVALID"}
		ids[cid] = true
		nodes[a] = true
		nodes[b] = true
		if raw.has("c") and raw.c is String and not raw.c.is_empty():
			nodes[raw.c] = true
		if ctype == "source":
			has_source = true
	if not has_source or nodes.size() > MAX_NODES:
		return {"ok": false, "code": "circuit_fail"}
	return {"ok": true, "nodes": nodes.keys()}

# Stable nodal solver (Kirchhoff KCL + Ohm's law + backward-Euler RC/RL + nonlinear diode/LED/transistor/fuse/relay/logic)
static func simulate(components: Array, steps: int = 16, dt: float = 0.01) -> Dictionary:
	var chk := validate_spec(components)
	if not chk.ok:
		return {"ok": false, "code": chk.code}
	var n_steps := clampi(steps, 1, MAX_STEPS)
	var step_dt := clampf(dt, 0.001, 0.1)
	var node_list: Array = []
	for nk: String in chk.nodes:
		if nk != "gnd":
			node_list.append(nk)
	node_list.sort()
	var n_idx := {}
	for i in node_list.size():
		n_idx[node_list[i]] = i

	var voltages := {"gnd": 0.0}
	for nk: String in node_list:
		voltages[nk] = 0.0
	var cap_v := {}
	var ind_i := {}
	var blown := {}
	var waveforms := {}
	for nk: String in node_list:
		waveforms[nk] = []

	var currents := {}
	var powers := {}
	var leds := {}

	for _step in n_steps:
		# 4 nonlinear iterations per time step for diodes, LEDs, transistors, relays, logic
		for _iter in 4:
			var n := node_list.size()
			var G := []
			var I_rhs := []
			for r in n:
				var row := []
				row.resize(n)
				row.fill(0.0)
				row[r] = 1e-6 # tiny Gmin to prevent singular matrices
				G.append(row)
				I_rhs.append(0.0)

			for comp: Dictionary in components:
				var cid: String = comp.id
				var ctype: String = comp.type
				var a: String = comp.a
				var b: String = comp.b
				var val := float(comp.get("value", 100.0))
				match ctype:
					"source":
						# Norton equivalent with 0.1 Ohm internal resistance for bounded short-circuit current
						var v_src := clampf(val, -48.0, 48.0)
						_stamp_g(G, n_idx, a, b, 10.0)
						_stamp_i(I_rhs, n_idx, a, b, v_src * 10.0)
					"resistor":
						var r_ohm := maxf(0.1, val)
						_stamp_g(G, n_idx, a, b, 1.0 / r_ohm)
					"capacitor":
						var c_f := maxf(1e-9, val * 1e-6) # uF -> F
						var g_eq := clampf(c_f / step_dt, 1e-6, 1e3)
						var v_prev := float(cap_v.get(cid, 0.0))
						_stamp_g(G, n_idx, a, b, g_eq)
						_stamp_i(I_rhs, n_idx, a, b, g_eq * v_prev)
					"inductor":
						var l_h := maxf(1e-6, val * 1e-3) # mH -> H
						var g_eq := clampf(step_dt / l_h, 1e-6, 1e3)
						var i_prev := float(ind_i.get(cid, 0.0))
						_stamp_g(G, n_idx, a, b, g_eq)
						_stamp_i(I_rhs, n_idx, b, a, i_prev)
					"diode", "led":
						var vf := 2.0 if ctype == "led" else 0.7
						var vd := float(voltages.get(a, 0.0)) - float(voltages.get(b, 0.0))
						if vd > vf:
							var g_on := 0.2 # 5 Ohm on-resistance
							_stamp_g(G, n_idx, a, b, g_on)
							_stamp_i(I_rhs, n_idx, a, b, vf * g_on)
						else:
							_stamp_g(G, n_idx, a, b, 1e-6)
					"switch":
						var closed := bool(comp.get("closed", true))
						_stamp_g(G, n_idx, a, b, 100.0 if closed else 1e-6)
					"fuse":
						var is_blown := bool(blown.get(cid, false))
						_stamp_g(G, n_idx, a, b, 1e-6 if is_blown else 100.0)
					"transistor":
						# a = collector, b = emitter, c = base
						var base_n := String(comp.get("c", "gnd"))
						var vbe := float(voltages.get(base_n, 0.0)) - float(voltages.get(b, 0.0))
						var g_ce := 2.0 if vbe >= 0.7 else 1e-6
						_stamp_g(G, n_idx, a, b, g_ce)
						_stamp_g(G, n_idx, base_n, b, 0.001)
					"relay":
						# c = coil node referenced to gnd
						var coil_n := String(comp.get("c", "gnd"))
						var energized := absf(float(voltages.get(coil_n, 0.0))) >= 3.0
						_stamp_g(G, n_idx, a, b, 100.0 if energized else 1e-6)
						_stamp_g(G, n_idx, coil_n, "gnd", 0.01)
					"sensor":
						var stim := clampf(float(comp.get("stimulus", 5.0)), 0.0, 10.0)
						_stamp_g(G, n_idx, a, b, 1.0)
						_stamp_i(I_rhs, n_idx, a, b, stim)
					"controller":
						var ref_n := String(comp.get("c", "gnd"))
						var thresh := float(comp.get("threshold", 2.5))
						var out_v := 5.0 if float(voltages.get(ref_n, 0.0)) >= thresh else 0.0
						_stamp_g(G, n_idx, a, b, 1.0)
						_stamp_i(I_rhs, n_idx, a, b, out_v)
					"logic":
						var gate := String(comp.get("gate", "AND"))
						var in1 := float(voltages.get(a, 0.0)) >= 2.5
						var in2 := float(voltages.get(String(comp.get("c", "gnd")), 0.0)) >= 2.5
						var res := false
						match gate:
							"AND": res = in1 and in2
							"OR": res = in1 or in2
							"NOT": res = not in1
							"XOR": res = in1 != in2
						_stamp_g(G, n_idx, b, "gnd", 1.0)
						_stamp_i(I_rhs, n_idx, b, "gnd", 5.0 if res else 0.0)

			var sol := _solve_linear(G, I_rhs)
			for i in n:
				voltages[node_list[i]] = clampf(sol[i], -100.0, 100.0)

		# Update dynamic states, currents, fuses, LEDs, waveforms
		for nk: String in node_list:
			waveforms[nk].append(snappedf(voltages[nk], 0.001))
		for comp: Dictionary in components:
			var cid: String = comp.id
			var ctype: String = comp.type
			var va := float(voltages.get(comp.a, 0.0))
			var vb := float(voltages.get(comp.b, 0.0))
			var dv := va - vb
			var cur := 0.0
			match ctype:
				"resistor":
					cur = dv / maxf(0.1, float(comp.get("value", 100.0)))
				"capacitor":
					var c_f := maxf(1e-9, float(comp.get("value", 100.0)) * 1e-6)
					cur = c_f * (dv - float(cap_v.get(cid, 0.0))) / step_dt
					cap_v[cid] = dv
				"inductor":
					var l_h := maxf(1e-6, float(comp.get("value", 10.0)) * 1e-3)
					cur = float(ind_i.get(cid, 0.0)) + dv * step_dt / l_h
					ind_i[cid] = cur
				"fuse":
					if not blown.get(cid, false):
						cur = dv * 100.0
						if absf(cur) > maxf(0.05, float(comp.get("value", 1.0))):
							blown[cid] = true
				"led":
					cur = maxf(0.0, (dv - 2.0) * 0.2)
					leds[cid] = "burned" if cur > 0.04 else ("lit" if cur >= 0.005 else "off")
				"diode":
					cur = maxf(0.0, (dv - 0.7) * 0.2)
				"source":
					cur = (float(comp.get("value", 5.0)) - dv) * 10.0
				_:
					cur = dv * 0.1
			currents[cid] = snappedf(cur, 0.0001)
			powers[cid] = snappedf(absf(dv * cur), 0.0001)

	var types_present := {}
	for comp: Dictionary in components:
		types_present[comp.type] = true
	var valid_for := []
	if blown.is_empty():
		for dev_id: String in CRAFT_RECIPES:
			var ok_dev := true
			for req_t: String in CRAFT_RECIPES[dev_id].required_types:
				if not types_present.has(req_t):
					ok_dev = false
					break
			if ok_dev:
				valid_for.append(dev_id)

	var v_clean := {}
	for nk: String in voltages:
		v_clean[nk] = snappedf(voltages[nk], 0.001)
	return {
		"ok": blown.is_empty(),
		"code": "circuit_ok" if blown.is_empty() else "fuse_blown",
		"node_voltages": v_clean,
		"branch_currents": currents,
		"branch_power": powers,
		"led_states": leds,
		"blown_fuses": blown.keys(),
		"waveforms": waveforms,
		"valid_for": valid_for
	}

static func _stamp_g(G: Array, n_idx: Dictionary, a: String, b: String, g: float) -> void:
	var ia: int = n_idx.get(a, -1)
	var ib: int = n_idx.get(b, -1)
	if ia >= 0:
		G[ia][ia] += g
	if ib >= 0:
		G[ib][ib] += g
	if ia >= 0 and ib >= 0:
		G[ia][ib] -= g
		G[ib][ia] -= g

static func _stamp_i(I_rhs: Array, n_idx: Dictionary, a: String, b: String, cur: float) -> void:
	var ia: int = n_idx.get(a, -1)
	var ib: int = n_idx.get(b, -1)
	if ia >= 0:
		I_rhs[ia] += cur
	if ib >= 0:
		I_rhs[ib] -= cur

static func _solve_linear(A: Array, b: Array) -> Array:
	var n := b.size()
	var M := []
	for i in n:
		var row: Array = A[i].duplicate()
		row.append(float(b[i]))
		M.append(row)
	for col in n:
		var pivot := col
		var best := absf(float(M[col][col]))
		for r in range(col + 1, n):
			if absf(float(M[r][col])) > best:
				best = absf(float(M[r][col]))
				pivot = r
		if best < 1e-12:
			continue
		if pivot != col:
			var tmp: Array = M[col]
			M[col] = M[pivot]
			M[pivot] = tmp
		var diag := float(M[col][col])
		for r in range(col + 1, n):
			var factor := float(M[r][col]) / diag
			if absf(factor) < 1e-12:
				continue
			for c in range(col, n + 1):
				M[r][c] = float(M[r][c]) - factor * float(M[col][c])
	var x := []
	x.resize(n)
	x.fill(0.0)
	for i in range(n - 1, -1, -1):
		var diag := float(M[i][i])
		if absf(diag) < 1e-12:
			continue
		var sum := float(M[i][n])
		for j in range(i + 1, n):
			sum -= float(M[i][j]) * float(x[j])
		var val := sum / diag
		x[i] = val if is_finite(val) else 0.0
	return x

static func apply(s: Dictionary, kind: String, d: Dictionary, actor: String, pos: Vector3) -> String:
	var prod: Dictionary = s.prod
	match kind:
		"save_circuit":
			if d.size() != 3 or not d.get("name") is String or not d.get("components") is Array or not d.get("target_device") is String:
				return "INVALID"
			if not CRAFT_RECIPES.has(d.target_device) or d.name.strip_edges().is_empty() or d.name.length() > 32:
				return "INVALID"
			var sim := simulate(d.components, 8, 0.01)
			if not sim.ok or d.target_device not in sim.valid_for:
				return "circuit_fail"
			var bp_id := "bp%d" % int(prod.circuit_serial)
			prod.circuit_serial = int(prod.circuit_serial) + 1
			prod.circuits[bp_id] = {
				"name": d.name.strip_edges(),
				"target_device": d.target_device,
				"components": d.components.duplicate(true)
			}
			return "OK"
		"craft_circuit":
			if d.size() != 2 or not d.get("blueprint") is String or not d.get("bench") is String:
				return "INVALID"
			if not prod.circuits.has(d.blueprint) or not s.placed.has(d.bench) or s.placed[d.bench].def_id != "circuit_bench":
				return "UNKNOWN_ENTITY"
			if Grid.center(s.placed[d.bench]).distance_to(pos) > 8.0:
				return "OUT_OF_RANGE"
			var bp: Dictionary = prod.circuits[d.blueprint]
			var dev_id: String = bp.target_device
			var inputs: Dictionary = CRAFT_RECIPES[dev_id].inputs
			var bag: Array = s.bags[actor]
			# Verify all required inputs exist in bag
			for req_id: String in inputs:
				var need := int(inputs[req_id])
				var have := 0
				for st: Variant in bag:
					if st and st.def_id == req_id:
						have += int(st.qty)
				if have < need:
					return "STALE"
			var idef := Cat.get_def(dev_id)
			var limit := int(idef.stack_limit)
			var has_space := false
			if limit > 1:
				for st: Variant in bag:
					if st and st.def_id == dev_id and int(st.qty) < limit:
						has_space = true
						break
			if not has_space and bag.find(null) < 0:
				return "NO_SPACE"
			# Consume inputs
			for req_id: String in inputs:
				var left := int(inputs[req_id])
				for i in bag.size():
					if left == 0:
						break
					if bag[i] and bag[i].def_id == req_id:
						var take := mini(left, int(bag[i].qty))
						bag[i].qty -= take
						left -= take
						if bag[i].qty == 0:
							bag[i] = null
			# Place output in bag
			var placed_out := false
			if limit > 1:
				for st: Variant in bag:
					if st and st.def_id == dev_id and int(st.qty) < limit:
						st.qty += 1
						placed_out = true
						break
			if not placed_out:
				var slot := bag.find(null)
				if slot < 0:
					return "NO_SPACE"
				var new_uid := dev_id
				if limit == 1:
					new_uid = "e%d" % int(s.next)
					s.next = int(s.next) + 1
				bag[slot] = {"def_id": dev_id, "uid": new_uid, "qty": 1}
			prod.produced_types[dev_id] = true
			return "OK"
	return "INVALID"
