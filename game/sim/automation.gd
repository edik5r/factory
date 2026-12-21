extends RefCounted

const Cat = preload("res://game/domain/catalog.gd")
const Grid = preload("res://game/domain/grid.gd")

const MAX_RULES := 8
const METRICS := ["ambient_c", "device_temp", "power_demand_w", "grid_draw_w", "stock_qty"]
const OPS := [">", "<", ">=", "<="]
const ACTIONS := ["relay_on", "relay_off", "start_server", "stop_server"]
const COMMANDS := ["set_controller_rules"]

static func apply(s: Dictionary, kind: String, d: Dictionary, pos: Vector3) -> String:
	if kind != "set_controller_rules" or d.size() != 2 or not d.get("controller") is String or not d.get("rules") is Array:
		return "INVALID"
	var uid: String = d.controller
	if not s.placed.has(uid) or s.placed[uid].def_id != "controller_basic":
		return "WRONG_TYPE"
	if Grid.center(s.placed[uid]).distance_to(pos) > 8.0:
		return "OUT_OF_RANGE"
	if d.rules.size() > MAX_RULES:
		return "INVALID"
	var clean := []
	for raw: Variant in d.rules:
		if not raw is Dictionary:
			return "INVALID"
		var metric: Variant = raw.get("metric")
		var op: Variant = raw.get("op")
		var action: Variant = raw.get("action")
		var target: Variant = raw.get("target", "")
		var act_target: Variant = raw.get("action_target", "")
		var thr: Variant = raw.get("threshold")
		var hyst: Variant = raw.get("hysteresis", 1.0)
		var hold_s: Variant = raw.get("hold_s", 1.0)
		var cd_s: Variant = raw.get("cooldown_s", 5.0)
		if not metric is String or metric not in METRICS:
			return "INVALID"
		if not op is String or op not in OPS:
			return "INVALID"
		if not action is String or action not in ACTIONS:
			return "INVALID"
		if not target is String or not act_target is String or act_target.is_empty():
			return "INVALID"
		if not (thr is float or thr is int) or not is_finite(thr):
			return "INVALID"
		if not (hyst is float or hyst is int) or not is_finite(hyst) or float(hyst) < 0.0:
			return "INVALID"
		if not (hold_s is float or hold_s is int) or not is_finite(hold_s) or float(hold_s) < 0.0 or float(hold_s) > 300.0:
			return "INVALID"
		if not (cd_s is float or cd_s is int) or not is_finite(cd_s) or float(cd_s) < 1.0 or float(cd_s) > 600.0:
			return "INVALID"
		clean.append({
			"metric": metric,
			"target": target,
			"op": op,
			"threshold": float(thr),
			"hysteresis": float(hyst),
			"hold_s": float(hold_s),
			"cooldown_s": float(cd_s),
			"action": action,
			"action_target": act_target
		})
	s.auto.rules[uid] = clean
	return "OK"

static func _read_metric(s: Dictionary, power_live: Dictionary, metric: String, target: String) -> float:
	match metric:
		"ambient_c":
			return float(s.thermal.get("ambient_c", 22.0))
		"device_temp":
			return float(s.thermal.temps.get(target, s.thermal.get("ambient_c", 22.0)))
		"power_demand_w":
			return float(power_live.get("total_demand_w", 0.0))
		"grid_draw_w":
			return float(power_live.get("grid_draw_w", 0.0))
		"stock_qty":
			var total := 0
			for st: Variant in s.store:
				if st and st.def_id == target:
					total += int(st.qty)
			for buf: Dictionary in s.auto.buffers.values():
				total += int(buf.get(target, 0))
			return float(total)
	return 0.0

static func _compare(val: float, op: String, thr: float) -> bool:
	match op:
		">": return val > thr
		"<": return val < thr
		">=": return val >= thr
		"<=": return val <= thr
	return false

static func _rearmed(val: float, op: String, thr: float, hyst: float) -> bool:
	match op:
		">", ">=": return val <= thr - hyst
		"<", "<=": return val >= thr + hyst
	return true

static func _exec_action(s: Dictionary, action: String, target: String) -> bool:
	match action:
		"relay_on":
			if s.placed.has(target) and s.placed[target].def_id in ["relay_unit", "contactor_unit"]:
				if not bool(s.power.relays.get(target, true)):
					s.power.relays[target] = true
					return true
		"relay_off":
			if s.placed.has(target) and s.placed[target].def_id in ["relay_unit", "contactor_unit"]:
				if bool(s.power.relays.get(target, true)):
					s.power.relays[target] = false
					return true
		"start_server":
			if s.dc.servers.has(target) and not bool(s.dc.servers[target].on):
				s.dc.servers[target].on = true
				return true
		"stop_server":
			if s.dc.servers.has(target) and bool(s.dc.servers[target].on):
				s.dc.servers[target].on = false
				return true
	return false

static func advance(s: Dictionary, power_live: Dictionary, tick: int, dt: float = 0.1) -> bool:
	var changed := false
	var auto: Dictionary = s.auto
	# 1. Evaluate programmable controllers once per simulated second (tick % 10 == 0)
	if tick % 10 == 0:
		var cids: Array = auto.rules.keys()
		cids.sort()
		for cid: String in cids:
			if not s.placed.has(cid):
				auto.rules.erase(cid)
				continue
			var pf := float(power_live.get("nodes", {}).get(cid, {}).get("fraction", 0.0))
			if pf < 0.5:
				continue
			var rules: Array = auto.rules[cid]
			for i in rules.size():
				var r: Dictionary = rules[i]
				var rkey := "%s:%d" % [cid, i]
				var st: Dictionary = auto.rule_state.get(rkey, {"hold": 0.0, "cd": 0.0, "latched": false})
				if float(st.cd) > 0.0:
					st.cd = maxf(0.0, float(st.cd) - 1.0)
				var val := _read_metric(s, power_live, r.metric, r.target)
				if bool(st.latched):
					if _rearmed(val, r.op, float(r.threshold), float(r.hysteresis)):
						st.latched = false
						st.hold = 0.0
				else:
					if _compare(val, r.op, float(r.threshold)):
						st.hold = float(st.hold) + 1.0
						if float(st.hold) >= float(r.hold_s) and float(st.cd) <= 0.0:
							if _exec_action(s, r.action, r.action_target):
								changed = true
							st.latched = true
							st.cd = float(r.cooldown_s)
							st.hold = 0.0
					else:
						st.hold = 0.0
				auto.rule_state[rkey] = st

	# 2. Maintenance robots: claim & repair degraded equipment without double-claiming
	var claimed := {}
	var robots := []
	for uid: String in s.placed:
		if s.placed[uid].def_id == "maint_robot":
			robots.append(uid)
	robots.sort()
	for rid: String in robots:
		var pf := float(power_live.get("nodes", {}).get(rid, {}).get("fraction", 0.0))
		if pf < 0.5:
			auto.robot_jobs.erase(rid)
			continue
		var cur_target := String(auto.robot_jobs.get(rid, ""))
		if cur_target != "":
			var rec: Dictionary = s.thermal.health.get(cur_target, {})
			if rec.is_empty() or float(rec.get("health", 1.0)) >= 0.999 or claimed.has(cur_target):
				auto.robot_jobs.erase(rid)
				cur_target = ""
		if cur_target == "":
			# Pick lowest health unclaimed device < 0.9
			var best := ""
			var best_h := 0.9
			var hids: Array = s.thermal.health.keys()
			hids.sort()
			for hid: String in hids:
				if claimed.has(hid):
					continue
				var h := float(s.thermal.health[hid].get("health", 1.0))
				if h < best_h:
					best_h = h
					best = hid
			if best != "":
				cur_target = best
				auto.robot_jobs[rid] = best
		if cur_target != "":
			claimed[cur_target] = rid
			var rec: Dictionary = s.thermal.health[cur_target]
			var rate := float(Cat.get_def("maint_robot").stats.get("repair_rate", 0.05))
			rec.health = snappedf(minf(1.0, float(rec.health) + rate * dt), 0.0001)
			for pk: String in rec.get("parts", {}):
				rec.parts[pk] = snappedf(minf(1.0, float(rec.parts[pk]) + rate * dt), 0.0001)
			changed = true
	return changed
