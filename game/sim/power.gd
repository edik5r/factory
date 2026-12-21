extends RefCounted

const Cat = preload("res://game/domain/catalog.gd")

const VOLTAGES := {"V1": 240.0, "V2": 480.0, "V3": 1000.0}
const AMPACITY := {1.5: 16.0, 2.5: 25.0, 4.0: 32.0, 6.0: 45.0, 10.0: 63.0}
const RHO_COPPER := 0.0172 # Ohm * mm^2 / m
const MICRO := 1000000
const COMMANDS := ["reset_breaker", "toggle_relay", "refuel_generator"]

static func initial() -> Dictionary:
	return {
		"enforce": true,
		"bill_micro": 0,
		"billed_cents": 0,
		"energy_j": 0.0,
		"batteries": {},
		"generators": {},
		"breakers": {},
		"fuses": {},
		"relays": {},
		"meters": {}
	}

static func cable_resistance(length_m: float, gauge_mm2: float) -> float:
	var g := maxf(0.5, gauge_mm2)
	var l := maxf(0.05, length_m)
	# Round-trip 2-conductor resistance R = 2 * rho * L / A
	return 2.0 * RHO_COPPER * l / g

static func cable_max_current(gauge_mm2: float) -> float:
	return float(AMPACITY.get(gauge_mm2, 25.0))

static func node_tier(s: Dictionary, uid: String) -> String:
	if s.dc.servers.has(uid):
		return "V1"
	if not s.placed.has(uid):
		return "V1"
	var stats: Dictionary = Cat.get_def(s.placed[uid].def_id).stats
	return String(stats.get("tier", stats.get("output_tier", "V1")))

static func solar_factor(tick: int) -> float:
	# Deterministic 24-minute (14400 tick) day cycle, peak at midday
	var phase := fmod(float(tick), 14400.0) / 14400.0
	var s := sin(phase * TAU)
	return clampf(s, 0.0, 1.0)

static func has_any_source(s: Dictionary) -> bool:
	for uid: String in s.placed:
		var def_id: String = s.placed[uid].def_id
		if def_id in ["grid_supply_v1", "battery_v1", "solar_v1", "generator_v2", "ups_unit"]:
			return true
	return false

static func apply(s: Dictionary, kind: String, d: Dictionary, actor: String, pos: Vector3) -> String:
	var pw: Dictionary = s.power
	if not d.get("target") is String or not s.placed.has(d.target):
		return "UNKNOWN_ENTITY"
	var uid: String = d.target
	var def_id: String = s.placed[uid].def_id
	var center: Vector3 = preload("res://game/domain/grid.gd").center(s.placed[uid])
	if center.distance_to(pos) > 8.0:
		return "OUT_OF_RANGE"
	match kind:
		"reset_breaker":
			if def_id != "breaker_panel" or d.size() != 1:
				return "WRONG_TYPE"
			var st: Dictionary = pw.breakers.get(uid, {"tripped": false, "over_ticks": 0})
			if not st.tripped:
				return "NOT_READY"
			st.tripped = false
			st.over_ticks = 0
			pw.breakers[uid] = st
			return "OK"
		"toggle_relay":
			if def_id not in ["relay_unit", "contactor_unit"] or d.size() != 1:
				return "WRONG_TYPE"
			pw.relays[uid] = not bool(pw.relays.get(uid, true))
			return "OK"
		"refuel_generator":
			if def_id != "generator_v2" or d.size() != 1:
				return "WRONG_TYPE"
			var bag: Array = s.bags[actor]
			for i in bag.size():
				var st: Variant = bag[i]
				if st and st.def_id == "fuel_cell" and st.qty >= 1:
					st.qty -= 1
					if st.qty == 0:
						bag[i] = null
					var cur_j := float(pw.generators.get(uid, 0.0))
					var add_j := float(Cat.get_def("generator_v2").stats.get("joules_per_unit", 7200000.0))
					pw.generators[uid] = minf(cur_j + add_j, add_j * 10.0)
					return "OK"
			return "no_spare"
	return "INVALID"

# Solve electrical network for current tick (dt = 0.1s). Mutates battery/generator/breaker/fuse/billing state when commit=true.
static func solve(s: Dictionary, tick: int, dt: float = 0.1, commit: bool = false) -> Dictionary:
	var pw: Dictionary = s.power
	var thermal: Dictionary = s.get("thermal", {})
	var out := {
		"nodes": {},
		"cables": {},
		"hot_cables": {},
		"total_demand_w": 0.0,
		"total_delivered_w": 0.0,
		"total_loss_w": 0.0,
		"total_supply_w": 0.0,
		"grid_draw_w": 0.0,
		"billed_now": 0
	}
	# Collect power edges from cables3d
	var adj := {}
	var edges := {}
	for key: String in s.get("cables3d", {}).get("routes", {}):
		var r: Dictionary = s.cables3d.routes[key]
		if r.kind != "power":
			continue
		edges[key] = r
		if not adj.has(r.a):
			adj[r.a] = []
		if not adj.has(r.b):
			adj[r.b] = []
		adj[r.a].append({"to": r.b, "edge": key})
		adj[r.b].append({"to": r.a, "edge": key})

	# Implicit rack -> mounted server internal PDU link (0.5m, 4.0mm^2)
	for srv_id: String in s.dc.servers:
		var rack_id: String = s.dc.servers[srv_id].rack
		if s.placed.has(rack_id):
			var ek := "_pdu_" + srv_id
			edges[ek] = {"a": rack_id, "b": srv_id, "gauge": 4.0, "length_m": 0.5, "kind": "power"}
			if not adj.has(rack_id):
				adj[rack_id] = []
			if not adj.has(srv_id):
				adj[srv_id] = []
			adj[rack_id].append({"to": srv_id, "edge": ek})
			adj[srv_id].append({"to": rack_id, "edge": ek})

	# Identify active sources and demands
	var sources := []
	var batteries := []
	var loads := {}
	for uid: String in s.placed:
		var def := Cat.get_def(s.placed[uid].def_id)
		var st_health: float = float(thermal.get("health", {}).get(uid, {}).get("health", 1.0))
		if st_health <= 0.0:
			continue
		if def.id == "grid_supply_v1":
			var cap := float(def.stats.max_output_w) if s.cash > 0 else 0.0
			sources.append({"uid": uid, "kind": "grid", "tier": "V1", "cap_w": cap, "tariff": float(def.stats.get("tariff_cents_kwh", 20))})
		elif def.id == "solar_v1":
			sources.append({"uid": uid, "kind": "solar", "tier": "V1", "cap_w": float(def.stats.max_output_w) * solar_factor(tick), "tariff": 0.0})
		elif def.id == "generator_v2":
			var fuel_j := float(pw.generators.get(uid, 0.0))
			var cap := minf(float(def.stats.max_output_w), fuel_j / maxf(dt, 0.001))
			sources.append({"uid": uid, "kind": "gen", "tier": "V2", "cap_w": cap, "tariff": 0.0})
		elif def.id in ["battery_v1", "ups_unit"]:
			var stored := float(pw.batteries.get(uid, 0.0))
			batteries.append({"uid": uid, "def": def, "stored": stored})
		else:
			var pw_w := float(def.stats.get("peak_w", 0.0))
			if def.id == "relay_unit" or def.id == "contactor_unit":
				pw_w = float(def.stats.get("coil_w", 5.0)) if bool(pw.relays.get(uid, true)) else 0.0
			elif def.kind == "machine":
				var mstate: Dictionary = s.get("prod", {}).get("machines", {}).get(uid, {})
				var rid: String = String(mstate.get("recipe", ""))
				if rid != "" and not mstate.get("reserved", {}).is_empty():
					pw_w = float(Cat.recipe(rid).get("power_w", pw_w))
				else:
					pw_w = maxf(10.0, pw_w * 0.05)
			if pw_w > 0.0:
				loads[uid] = {"demand_w": pw_w, "priority": 2 if def.kind in ["cooling", "network"] else 1, "min_frac": float(def.stats.get("min_power_fraction", 0.5))}

	# Server loads
	var H := preload("res://game/domain/hardware.gd")
	for srv_id: String in s.dc.servers:
		var srv: Dictionary = s.dc.servers[srv_id]
		if not srv.on:
			loads[srv_id] = {"demand_w": 0.0, "priority": 2, "min_frac": 0.5}
			continue
		var st_health: float = float(thermal.get("health", {}).get(srv_id, {}).get("health", 1.0))
		if st_health <= 0.0 or bool(thermal.get("overheated", {}).get(srv_id, false)):
			loads[srv_id] = {"demand_w": 0.0, "priority": 2, "min_frac": 0.5}
			continue
		var m := H.measure(H.definitions(s.biz.packed[srv_id]))
		var draw := float(m.input) if m.input > 0.0 else float(m.peak)
		loads[srv_id] = {"demand_w": draw, "priority": 3, "min_frac": 0.5}

	# If no power sources exist and enforce is false, grant fixture power (unused when enforce=true)
	if not pw.get("enforce", true):
		for uid: String in loads:
			out.nodes[uid] = {"voltage_v": 240.0, "current_a": loads[uid].demand_w / 240.0, "delivered_w": loads[uid].demand_w, "fraction": 1.0, "drop_v": 0.0, "status": "ok"}
		return out

	# Partition into connected electrical islands (respecting open relays, tripped breakers, blown fuses, and voltage tiers)
	var visited := {}
	var all_ids: Array = s.placed.keys() + s.dc.servers.keys()
	all_ids.sort()
	for root_id: String in all_ids:
		if visited.has(root_id):
			continue
		# BFS island
		var island := []
		var island_edges := {}
		var q := [root_id]
		visited[root_id] = true
		while q:
			var cur: String = q.pop_front()
			island.append(cur)
			if not _conducts(s, pw, cur):
				continue
			for step: Dictionary in adj.get(cur, []):
				var nxt: String = step.to
				var ek: String = step.edge
				if not _tier_compatible(s, cur, nxt):
					continue
				island_edges[ek] = true
				if not visited.has(nxt):
					visited[nxt] = true
					q.append(nxt)
		_solve_island(s, pw, island, island_edges, edges, adj, sources, batteries, loads, dt, commit, out)

	# Billing settlement for grid draw
	if commit and out.grid_draw_w > 0.0 and s.cash > 0:
		var energy_j: float = out.grid_draw_w * dt
		pw.energy_j = snappedf(float(pw.get("energy_j", 0.0)) + energy_j, 0.01)
		var tariff := float(Cat.setting("grid_tariff_cents_kwh"))
		var add_micro := roundi((energy_j / 3600000.0) * tariff * float(MICRO))
		pw.bill_micro = int(pw.get("bill_micro", 0)) + add_micro
		var charge := mini(floori(float(pw.bill_micro) / float(MICRO)), s.cash)
		if charge > 0:
			pw.bill_micro -= charge * MICRO
			pw.billed_cents = int(pw.get("billed_cents", 0)) + charge
			s.cash -= charge
			out.billed_now = charge
	return out

static func _conducts(s: Dictionary, pw: Dictionary, uid: String) -> bool:
	if not s.placed.has(uid):
		return true
	var def_id: String = s.placed[uid].def_id
	if def_id in ["relay_unit", "contactor_unit"] and not bool(pw.relays.get(uid, true)):
		return false
	if def_id == "breaker_panel" and bool(pw.breakers.get(uid, {}).get("tripped", false)):
		return false
	if def_id == "fuse_box" and bool(pw.fuses.get(uid, {}).get("blown", false)):
		return false
	return true

static func _tier_compatible(s: Dictionary, a: String, b: String) -> bool:
	var da := String(s.placed.get(a, {}).get("def_id", ""))
	var db := String(s.placed.get(b, {}).get("def_id", ""))
	if da in ["transformer_v2_v1", "converter_dc"] or db in ["transformer_v2_v1", "converter_dc"]:
		return true
	return node_tier(s, a) == node_tier(s, b)

static func _solve_island(s: Dictionary, pw: Dictionary, island: Array, island_edges: Dictionary, edges: Dictionary, adj: Dictionary, sources: Array, batteries: Array, loads: Dictionary, dt: float, commit: bool, out: Dictionary) -> void:
	var isl_set := {}
	for u: String in island:
		isl_set[u] = true
	var isl_sources := []
	var isl_bats := []
	var isl_loads := []
	var supply_solar := 0.0
	var supply_gen := 0.0
	var supply_grid := 0.0
	var bat_discharge_cap := 0.0
	var nominal_v := 240.0
	for src: Dictionary in sources:
		if isl_set.has(src.uid):
			isl_sources.append(src)
			nominal_v = maxf(nominal_v, float(VOLTAGES.get(src.tier, 240.0)))
			if src.kind == "solar":
				supply_solar += src.cap_w
			elif src.kind == "gen":
				supply_gen += src.cap_w
			else:
				supply_grid += src.cap_w
	for bat: Dictionary in batteries:
		if isl_set.has(bat.uid):
			isl_bats.append(bat)
			var eff_d := float(bat.def.stats.eff_d)
			var max_d := float(bat.def.stats.max_discharge_w)
			var avail := minf(max_d, (bat.stored * eff_d) / maxf(dt, 0.001))
			bat_discharge_cap += avail
	for u: String in island:
		if loads.has(u) and loads[u].demand_w > 0.0:
			isl_loads.append({"uid": u, "demand_w": loads[u].demand_w, "priority": loads[u].priority, "min_frac": loads[u].min_frac})

	var total_cap := supply_solar + supply_gen + supply_grid + bat_discharge_cap
	out.total_supply_w += total_cap

	# Compute shortest resistance path from any source/battery to each load (series resistance along path)
	var source_ids := []
	for src: Dictionary in isl_sources:
		if src.cap_w > 0.0:
			source_ids.append(src.uid)
	for bat: Dictionary in isl_bats:
		if bat.stored > 0.0:
			source_ids.append(bat.uid)

	var path_info := _min_resistance_paths(s, pw, source_ids, edges, adj, isl_set)
	isl_loads.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.uid < b.uid if a.priority == b.priority else a.priority > b.priority)

	var remaining_w := total_cap
	var edge_current := {}
	var total_drawn_from_sources := 0.0
	var total_delivered := 0.0
	var total_loss := 0.0

	for ld: Dictionary in isl_loads:
		var uid: String = ld.uid
		out.total_demand_w += ld.demand_w
		if not path_info.has(uid) or remaining_w <= 0.0:
			out.nodes[uid] = {"voltage_v": 0.0, "current_a": 0.0, "delivered_w": 0.0, "fraction": 0.0, "drop_v": 0.0, "resistance_ohm": 0.0, "status": "no_power"}
			continue
		var info: Dictionary = path_info[uid]
		var r_path: float = info.r_ohm
		var eff_path: float = info.eff
		var u_nom: float = float(VOLTAGES.get(node_tier(s, uid), 240.0))
		# Estimate current I = P / U_nom, compute dU = I * R and P_loss = I^2 * R
		var i_req: float = ld.demand_w / maxf(u_nom, 1.0)
		var drop_v: float = minf(i_req * r_path, u_nom * 0.45)
		var u_actual: float = maxf(u_nom - drop_v, u_nom * 0.55)
		var i_actual: float = ld.demand_w / u_actual
		var line_loss_w: float = i_actual * i_actual * r_path
		var source_need_w: float = (ld.demand_w + line_loss_w) / maxf(eff_path, 0.5)
		var frac := 1.0
		if source_need_w > remaining_w:
			frac = remaining_w / maxf(source_need_w, 0.001)
		if frac < ld.min_frac:
			out.nodes[uid] = {"voltage_v": u_actual, "current_a": 0.0, "delivered_w": 0.0, "fraction": 0.0, "drop_v": drop_v, "resistance_ohm": r_path, "status": "brownout"}
			continue
		var delivered: float = float(ld.demand_w) * frac
		var loss: float = line_loss_w * frac * frac + (source_need_w * frac - delivered - line_loss_w * frac * frac)
		var drawn: float = source_need_w * frac
		remaining_w = maxf(0.0, remaining_w - drawn)
		total_drawn_from_sources += drawn
		total_delivered += delivered
		total_loss += maxf(0.0, loss)
		var i_load: float = delivered / u_actual
		for ek: String in info.edges:
			edge_current[ek] = float(edge_current.get(ek, 0.0)) + i_load
		out.nodes[uid] = {
			"voltage_v": snappedf(u_actual, 0.1),
			"current_a": snappedf(i_load, 0.01),
			"delivered_w": snappedf(delivered, 0.1),
			"fraction": frac,
			"drop_v": snappedf(drop_v * frac, 0.01),
			"resistance_ohm": snappedf(r_path, 0.001),
			"status": "ok" if frac >= 0.999 else "limited"
		}

	out.total_delivered_w += total_delivered
	out.total_loss_w += total_loss

	# Dispatch sources in merit order: solar -> generator -> grid -> battery discharge
	var left_draw := total_drawn_from_sources
	var used_solar := minf(left_draw, supply_solar)
	left_draw -= used_solar
	var used_gen := minf(left_draw, supply_gen)
	left_draw -= used_gen
	var used_grid := minf(left_draw, supply_grid)
	left_draw -= used_grid
	var used_bat := minf(left_draw, bat_discharge_cap)
	out.grid_draw_w += used_grid

	# Surplus renewable/grid power charges batteries (only if batteries are NOT discharging this tick!)
	var surplus_for_bat := maxf(0.0, (supply_solar - used_solar) + (supply_grid - used_grid))
	if commit:
		# Consume generator fuel
		if used_gen > 0.0 and supply_gen > 0.0:
			for src: Dictionary in isl_sources:
				if src.kind == "gen" and src.cap_w > 0.0:
					var share: float = used_gen * (float(src.cap_w) / supply_gen)
					pw.generators[src.uid] = maxf(0.0, float(pw.generators.get(src.uid, 0.0)) - share * dt)
		# Battery discharge OR charge (mutually exclusive!)
		if used_bat > 0.0 and bat_discharge_cap > 0.0:
			for bat: Dictionary in isl_bats:
				var eff_d := float(bat.def.stats.eff_d)
				var max_d := float(bat.def.stats.max_discharge_w)
				var avail := minf(max_d, (bat.stored * eff_d) / maxf(dt, 0.001))
				if avail > 0.0:
					var deliv_j := used_bat * (avail / bat_discharge_cap) * dt
					pw.batteries[bat.uid] = maxf(0.0, bat.stored - deliv_j / eff_d)
		elif surplus_for_bat > 0.0:
			var solar_left := maxf(0.0, supply_solar - used_solar)
			for bat: Dictionary in isl_bats:
				var cap_j := float(bat.def.stats.capacity_j)
				var eff_c := float(bat.def.stats.eff_c)
				var max_c := float(bat.def.stats.max_charge_w)
				var room_j := maxf(0.0, cap_j - bat.stored)
				if room_j > 0.0 and surplus_for_bat > 0.0:
					var in_w := minf(surplus_for_bat, max_c)
					var stored_add := minf(in_w * dt * eff_c, room_j)
					var actual_in_w := (stored_add / eff_c) / maxf(dt, 0.001)
					pw.batteries[bat.uid] = bat.stored + stored_add
					surplus_for_bat = maxf(0.0, surplus_for_bat - actual_in_w)
					var from_solar := minf(actual_in_w, solar_left)
					solar_left = maxf(0.0, solar_left - from_solar)
					out.grid_draw_w += maxf(0.0, actual_in_w - from_solar)

	# Evaluate cable ampacity, heating, breakers, fuses, and meters
	for ek: String in island_edges:
		var r: Dictionary = edges[ek]
		var cur_a := float(edge_current.get(ek, 0.0))
		var r_ohm := cable_resistance(float(r.length_m), float(r.gauge))
		var max_a := cable_max_current(float(r.gauge))
		var loss_w := cur_a * cur_a * r_ohm
		var temp_c := 22.0 + loss_w * 0.8
		var hot := cur_a > max_a * 0.85 or temp_c > 65.0
		out.cables[ek] = {"current_a": snappedf(cur_a, 0.01), "max_a": max_a, "r_ohm": snappedf(r_ohm, 0.001), "loss_w": snappedf(loss_w, 0.1), "temp_c": snappedf(temp_c, 0.1), "hot": hot}
		if hot:
			out.hot_cables[ek] = true

	# Protection devices (breakers & fuses) & meters
	for uid: String in island:
		if not s.placed.has(uid):
			continue
		var def_id: String = s.placed[uid].def_id
		var def := Cat.get_def(def_id)
		var thru_a := 0.0
		for step: Dictionary in adj.get(uid, []):
			thru_a = maxf(thru_a, float(edge_current.get(step.edge, 0.0)))
		if def_id == "breaker_panel":
			var rated_a := float(def.stats.get("rated_a", 25.0))
			var st: Dictionary = pw.breakers.get(uid, {"tripped": false, "over_ticks": 0})
			if commit and not st.tripped:
				if thru_a > rated_a * 1.1:
					st.over_ticks = int(st.over_ticks) + 1
					if st.over_ticks >= 20:
						st.tripped = true
				else:
					st.over_ticks = 0
				pw.breakers[uid] = st
			out.nodes[uid] = {"voltage_v": nominal_v, "current_a": snappedf(thru_a, 0.01), "rated_a": rated_a, "tripped": bool(st.tripped), "status": "breaker_tripped" if st.tripped else "ok"}
		elif def_id == "fuse_box":
			var rated_a := float(def.stats.get("rated_a", 16.0))
			var blow_f := float(def.stats.get("blow_factor", 1.25))
			var st: Dictionary = pw.fuses.get(uid, {"blown": false})
			if commit and not st.blown and thru_a > rated_a * blow_f:
				st.blown = true
				pw.fuses[uid] = st
				if s.has("thermal"):
					if not s.thermal.health.has(uid):
						s.thermal.health[uid] = {"health": 1.0, "parts": {"fuse": 1.0}}
					s.thermal.health[uid].parts["fuse"] = 0.0
					s.thermal.health[uid].health = 0.0
			out.nodes[uid] = {"voltage_v": nominal_v, "current_a": snappedf(thru_a, 0.01), "rated_a": rated_a, "blown": bool(st.blown), "status": "fuse_blown" if st.blown else "ok"}
		elif def_id == "power_meter":
			var kwh := float(pw.meters.get(uid, 0.0))
			if commit and thru_a > 0.0:
				kwh += (thru_a * nominal_v * dt) / 3600000.0
				pw.meters[uid] = kwh
			out.nodes[uid] = {"voltage_v": nominal_v, "current_a": snappedf(thru_a, 0.01), "kwh": snappedf(kwh, 0.0001), "status": "ok"}

static func _min_resistance_paths(s: Dictionary, pw: Dictionary, source_ids: Array, edges: Dictionary, adj: Dictionary, isl_set: Dictionary) -> Dictionary:
	var best := {}
	var queue := []
	for src: String in source_ids:
		best[src] = {"r_ohm": 0.0, "eff": 1.0, "edges": []}
		queue.append(src)
	while queue:
		queue.sort_custom(func(a: String, b: String) -> bool: return best[a].r_ohm < best[b].r_ohm)
		var cur: String = queue.pop_front()
		if not _conducts(s, pw, cur):
			continue
		var cur_info: Dictionary = best[cur]
		for step: Dictionary in adj.get(cur, []):
			var nxt: String = step.to
			if not isl_set.has(nxt) or not _tier_compatible(s, cur, nxt):
				continue
			var ek: String = step.edge
			var r: Dictionary = edges[ek]
			var step_r := cable_resistance(float(r.length_m), float(r.gauge))
			var step_eff := 1.0
			if s.placed.has(nxt):
				var def := Cat.get_def(s.placed[nxt].def_id)
				if def.id in ["transformer_v2_v1", "converter_dc"]:
					step_eff = float(def.stats.get("efficiency", 0.92))
			var new_r: float = cur_info.r_ohm + step_r
			if not best.has(nxt) or new_r < best[nxt].r_ohm - 1e-6:
				best[nxt] = {"r_ohm": new_r, "eff": cur_info.eff * step_eff, "edges": cur_info.edges + [ek]}
				queue.append(nxt)
	return best
