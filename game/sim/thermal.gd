extends RefCounted

const Cat = preload("res://game/domain/catalog.gd")
const H = preload("res://game/domain/hardware.gd")

const BASE_AMBIENT := 22.0
const HEAT_CAPACITY_DEVICE := 100.0 # J/C
const HEAT_CAPACITY_ROOM := 12000.0 # J/C
const ROOM_PASSIVE_K := 35.0 # W/C passive ventilation to outdoors
const THROTTLE_START := 80.0
const SHUTDOWN_TEMP := 100.0
const RESET_TEMP := 75.0
const BASE_WEAR_S := 0.000002
const COMMANDS := ["reset_thermal"]

static func initial() -> Dictionary:
	return {
		"ambient_c": BASE_AMBIENT,
		"temps": {},
		"overheated": {},
		"health": {}
	}

static func throttle_for(temp_c: float, is_overheated: bool) -> float:
	if is_overheated or temp_c >= SHUTDOWN_TEMP:
		return 0.0
	if temp_c <= THROTTLE_START:
		return 1.0
	return clampf(1.0 - (temp_c - THROTTLE_START) / (SHUTDOWN_TEMP - THROTTLE_START), 0.0, 1.0)

static func apply(s: Dictionary, kind: String, d: Dictionary, pos: Vector3) -> String:
	if kind != "reset_thermal" or d.size() != 1 or not d.get("target") is String:
		return "INVALID"
	var uid: String = d.target
	var th: Dictionary = s.thermal
	if not th.overheated.get(uid, false):
		return "NOT_READY"
	var p := preload("res://game/sim/cabling.gd").endpoint_pos(s, uid)
	if p.distance_to(pos) > 8.0:
		return "OUT_OF_RANGE"
	var temp := float(th.temps.get(uid, th.ambient_c))
	if temp >= RESET_TEMP:
		return "overheated"
	th.overheated.erase(uid)
	return "OK"

# Find valid closed liquid cooling loops: pump (powered & healthy) + reservoir + radiator (powered) + cycle
static func liquid_loops(s: Dictionary, power_live: Dictionary) -> Dictionary:
	var adj := {}
	for r: Dictionary in s.get("cables3d", {}).get("routes", {}).values():
		if r.kind != "liquid":
			continue
		if not adj.has(r.a):
			adj[r.a] = []
		if not adj.has(r.b):
			adj[r.b] = []
		adj[r.a].append(r.b)
		adj[r.b].append(r.a)
	var visited := {}
	var device_cap := {}
	var loops := []
	for start: String in adj:
		if visited.has(start):
			continue
		var comp := []
		var edge_count := 0
		var q := [start]
		visited[start] = true
		while q:
			var cur: String = q.pop_front()
			comp.append(cur)
			for nxt: String in adj.get(cur, []):
				edge_count += 1
				if not visited.has(nxt):
					visited[nxt] = true
					q.append(nxt)
		edge_count /= 2
		var has_cycle := edge_count >= comp.size() and comp.size() >= 3
		var pump_flow := 0.0
		var rad_cap := 0.0
		var has_res := false
		var cooled := []
		for u: String in comp:
			if s.placed.has(u):
				var def := Cat.get_def(s.placed[u].def_id)
				var pfrac := float(power_live.get("nodes", {}).get(u, {}).get("fraction", 0.0))
				var hlth := float(s.thermal.health.get(u, {}).get("health", 1.0))
				if def.id == "pump_loop" and pfrac >= 0.5 and hlth > 0.0:
					pump_flow += float(def.stats.get("flow_l_s", 0.5)) * pfrac
				elif def.id == "radiator_loop" and pfrac >= 0.5 and hlth > 0.0:
					rad_cap += float(def.stats.get("removal_cap_w", 3000.0)) * pfrac
				elif def.id == "reservoir_loop":
					has_res = true
				elif def.id in ["rack_12u", "rack_24u"]:
					cooled.append(u)
			elif s.dc.servers.has(u):
				cooled.append(u)
		var valid := has_cycle and pump_flow > 0.0 and rad_cap > 0.0 and has_res
		var cap_w := minf(pump_flow * 4186.0 * 10.0, rad_cap) if valid else 0.0
		loops.append({"nodes": comp, "valid": valid, "cap_w": cap_w, "pump_flow": pump_flow, "rad_cap": rad_cap})
		if valid and cooled.size() > 0:
			var share := cap_w / float(cooled.size())
			for u: String in cooled:
				device_cap[u] = float(device_cap.get(u, 0.0)) + share
	return {"loops": loops, "device_cap": device_cap}

static func step_device(temp_c: float, ambient_c: float, heat_in_w: float, k_air: float, air_cap_w: float, liquid_w: float, heat_cap: float, dt: float) -> float:
	var q_air := clampf(k_air * maxf(0.0, temp_c - ambient_c), 0.0, air_cap_w)
	var q_total := q_air + maxf(0.0, liquid_w)
	var next_t := temp_c + (heat_in_w - q_total) * dt / maxf(heat_cap, 1.0)
	return clampf(maxf(ambient_c, next_t), ambient_c, 250.0)

static func advance(s: Dictionary, power_live: Dictionary, dt: float = 0.1, commit: bool = true) -> Dictionary:
	var th: Dictionary = s.thermal
	var amb := float(th.get("ambient_c", BASE_AMBIENT))
	var liq := liquid_loops(s, power_live)
	var ac_cap := 0.0
	for uid: String in s.placed:
		var def := Cat.get_def(s.placed[uid].def_id)
		if def.id == "ac_basic":
			var pfrac := float(power_live.get("nodes", {}).get(uid, {}).get("fraction", 0.0))
			var hlth := float(th.health.get(uid, {}).get("health", 1.0))
			if pfrac >= 0.5 and hlth > 0.0:
				ac_cap += float(def.stats.get("removal_cap_w", 1800.0)) * pfrac

	var total_room_heat := float(power_live.get("total_loss_w", 0.0))
	var report := {"ambient_c": amb, "ac_cap_w": ac_cap, "devices": {}, "loops": liq.loops}

	# Step mounted servers
	for srv_id: String in s.dc.servers:
		var srv: Dictionary = s.dc.servers[srv_id]
		var parts := H.definitions(s.biz.packed[srv_id])
		var m := H.measure(parts)
		var cooler_stats: Dictionary = parts.get("cooler", {}).get("stats", {})
		var k_air := float(cooler_stats.get("k_w_per_c", 4.0))
		var air_cap := float(cooler_stats.get("removal_cap_w", 145.0))
		var fan_h := float(th.health.get(srv_id, {}).get("parts", {}).get("fan", 1.0))
		k_air *= fan_h
		air_cap *= fan_h
		var p_node: Dictionary = power_live.get("nodes", {}).get(srv_id, {})
		var heat_in := float(p_node.get("delivered_w", 0.0)) if srv.on else 0.0
		var liq_w := float(liq.device_cap.get(srv_id, 0.0)) + float(liq.device_cap.get(srv.rack, 0.0))
		var cur_t := float(th.temps.get(srv_id, amb))
		var next_t := step_device(cur_t, amb, heat_in, k_air, air_cap, liq_w, HEAT_CAPACITY_DEVICE, dt)
		var ov := bool(th.overheated.get(srv_id, false))
		if next_t >= SHUTDOWN_TEMP:
			ov = true
		if commit:
			th.temps[srv_id] = snappedf(next_t, 0.01)
			if ov:
				th.overheated[srv_id] = true
			if srv.on and heat_in > 0.0:
				_apply_wear(th, srv_id, next_t, dt)
		total_room_heat += heat_in
		report.devices[srv_id] = {"temp_c": snappedf(next_t, 0.1), "throttle": throttle_for(next_t, ov), "overheated": ov, "liquid_w": liq_w}

	# Step active machines
	for uid: String in s.placed:
		var def := Cat.get_def(s.placed[uid].def_id)
		if def.kind not in ["machine", "extractor", "cooling"]:
			continue
		var p_node: Dictionary = power_live.get("nodes", {}).get(uid, {})
		var heat_in := float(p_node.get("delivered_w", 0.0))
		var cur_t := float(th.temps.get(uid, amb))
		var next_t := step_device(cur_t, amb, heat_in, 12.0, 2600.0, 0.0, HEAT_CAPACITY_DEVICE * 2.0, dt)
		if commit:
			th.temps[uid] = snappedf(next_t, 0.01)
			if heat_in > 0.0:
				_apply_wear(th, uid, next_t, dt)
		total_room_heat += heat_in * 0.4
		report.devices[uid] = {"temp_c": snappedf(next_t, 0.1), "throttle": throttle_for(next_t, false), "overheated": false}

	# Update ambient room temperature
	var q_room_passive := ROOM_PASSIVE_K * (amb - BASE_AMBIENT)
	var q_ac := minf(ac_cap, maxf(0.0, total_room_heat + maxf(0.0, amb - BASE_AMBIENT) * 100.0))
	var next_amb := clampf(amb + (total_room_heat - q_room_passive - q_ac) * dt / HEAT_CAPACITY_ROOM, 16.0, 65.0)
	if commit:
		th.ambient_c = snappedf(next_amb, 0.01)
	report.ambient_c = snappedf(next_amb, 0.1)
	return report

static func _apply_wear(th: Dictionary, uid: String, temp_c: float, dt: float) -> void:
	if not th.health.has(uid):
		th.health[uid] = {"health": 1.0, "parts": {"fan": 1.0, "board": 1.0}}
	var rec: Dictionary = th.health[uid]
	var wear := BASE_WEAR_S * dt * (1.0 + maxf(0.0, temp_c - 70.0) / 20.0)
	rec.health = snappedf(maxf(0.0, float(rec.health) - wear), 0.000001)
	for pk: String in rec.parts:
		rec.parts[pk] = snappedf(maxf(0.0, float(rec.parts[pk]) - wear * 1.1), 0.000001)
