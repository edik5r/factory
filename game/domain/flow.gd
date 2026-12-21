extends RefCounted

const H = preload("res://game/domain/hardware.gd")
const Cat = H.Catalog

static func route(source: String, delay: Dictionary, cables: Dictionary, gateways: Array) -> Dictionary:
	# Positive per-hop delay. Settle each node once, breaking ties by cable sequence.
	var queue := [{"node":source,"ms":0.0,"path":[]}]
	var seen := {}
	while queue:
		queue.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
			return a.path<b.path if is_equal_approx(a.ms,b.ms) else a.ms<b.ms)
		var cur: Dictionary = queue.pop_front()
		if seen.has(cur.node):
			continue
		seen[cur.node] = true
		if cur.node in gateways:
			cur.path.append(cur.node)
			return cur
		for id: String in cables:
			var c: Array = cables[id]
			if cur.node!=c[0] and cur.node!=c[2]:
				continue
			var other: String = c[2] if c[0]==cur.node else c[0]
			if not seen.has(other):
				queue.append({"node":other,"ms":cur.ms+.1+delay[other],"path":cur.path+[id]})
	return {"node":"","ms":0.0,"path":[]}

static func share(flows: Array, capacity: Dictionary) -> void:
	var left := capacity.duplicate()
	var bands := {}
	for f: Dictionary in flows:
		f.mbps = 0.0
		if not bands.has(f.priority):
			bands[f.priority] = []
		if f.path and f.demand>0:
			bands[f.priority].append(f)
	var priorities := bands.keys()
	priorities.sort()
	priorities.reverse()
	for priority: Variant in priorities:
		var active: Array = bands[priority]
		# Increase all eligible request fractions together until an edge fills.
		while active:
			var totals := {}
			for f: Dictionary in active:
				for edge: String in f.path:
					totals[edge] = totals.get(edge,0.0)+f.demand-f.mbps
			var step := 1.0
			for edge: String in totals:
				step = minf(step,left[edge]/totals[edge])
			for edge: String in totals:
				left[edge] = maxf(0,left[edge]-step*totals[edge])
			var more := []
			for f: Dictionary in active:
				f.mbps += step*(f.demand-f.mbps)
				if step<1 and f.mbps<f.demand-1e-8 and f.path.all(func(e: String) -> bool: return left[e]>1e-8):
					more.append(f)
			active = more

static func rate(nominal: float, compute: float, network: float, power: float) -> float:
	return nominal*minf(minf(1,compute),minf(power,network))

static func hardware(parts: Dictionary) -> Dictionary:
	var p := H.definitions(parts)
	var m := H.measure(p)
	m.vram_gb = H.stats(p,"gpu").get("vram_gb",0)
	m.iops = 0
	for slot: String in H.SLOTS:
		if slot.begins_with("storage") and p.has(slot):
			m.iops = p[slot].stats.iops
			break
	return m

static func reserve(m: Dictionary, req: Dictionary, f: Dictionary) -> void:
	for key: String in ["ram_gb","vram_gb","storage_gb"]:
		if m[key]<req[key]:
			f.reason = key
			f.compute = 0.0
			return
	for key: String in ["cpu_score","gpu_score","iops"]:
		if req[key]>0 and float(m[key])/req[key]<f.compute:
			f.compute = float(m[key])/req[key]
			f.reason = key
	if f.compute<=0:
		return
	for key: String in ["ram_gb","vram_gb","storage_gb"]:
		m[key] -= req[key]
	for key: String in ["cpu_score","gpu_score","iops"]:
		m[key] = maxf(0,m[key]-req[key]*f.compute)

static func solve(s: Dictionary, power_live: Dictionary = {}, thermal_live: Dictionary = {}) -> Dictionary:
	var dc: Dictionary = s.dc
	var delays := {}
	var gates := []
	var caps := {}
	var result := {"nodes":{},"edges":{},"cps":0.0}
	var flows := []
	for id: String in s.placed:
		var def := Cat.get_def(s.placed[id].def_id)
		if def.kind!="network" and def.id!="junction_net":
			continue
		delays[id] = float(def.stats.get("latency_ms",0.1))
		if def.stats.has("uplink_mbps"):
			gates.append(id)
			caps[id] = float(def.stats.uplink_mbps)
		else:
			caps[id] = float(def.stats.get("capacity_mbps",1000.0))
	var all_cables: Dictionary = dc.cables.duplicate()
	for key: String in s.get("cables3d",{}).get("routes",{}):
		var r: Dictionary = s.cables3d.routes[key]
		if r.kind=="network":
			all_cables[key] = [r.a,r.ap,r.b,r.bp]
	for id: String in all_cables:
		caps[id] = 1000.0
	for uid: String in dc.servers:
		delays[uid] = 0.0
	var profiles := Cat.profiles()
	var ids: Array = dc.servers.keys()
	ids.sort()
	for uid: String in ids:
		var server: Dictionary = dc.servers[uid]
		var path := route(uid,delays,all_cables,gates)
		var m := hardware(s.biz.packed[uid])
		var free := m.duplicate()
		var p_node: Dictionary = power_live.get("nodes",{}).get(uid,{})
		var p_frac: float = float(p_node.get("fraction", 1.0 if power_live.is_empty() else 0.0))
		var t_node: Dictionary = thermal_live.get("devices",{}).get(uid,{})
		var throttle: float = float(t_node.get("throttle", 1.0))
		var is_ov: bool = bool(t_node.get("overheated", false))
		var node := {"route":path,"hardware":m,"tasks":{},"status":"dc_off","cps":0.0,"mbps":0.0,"power_fraction":p_frac,"throttle":throttle,"temp_c":float(t_node.get("temp_c",m.temp))}
		result.nodes[uid] = node
		if server.on:
			if is_ov:
				node.status = "dc_overheat"
			elif p_frac < 0.5:
				node.status = "dc_no_power"
			else:
				node.status = "dc_ready" if path.path else "dc_isolated"
		var jobs: Array = server.jobs.keys()
		jobs.sort_custom(func(a: String,b: String) -> bool:
			return a<b if profiles[a].priority==profiles[b].priority else profiles[a].priority>profiles[b].priority)
		for job: String in jobs:
			var w: Dictionary = profiles[job]
			var f := {"uid":uid,"job":job,"priority":w.priority,"demand":w.required.network_mbps,"compute":1.0,
				"reason":"","path":path.path.duplicate(),"work":0.0,"mbps":0.0,"cps":0.0}
			node.tasks[job] = f
			if not server.on or not path.path or p_frac < 0.5 or is_ov:
				f.reason = node.status
				continue
			if path.ms>w.max_latency_ms:
				f.reason = "dc_latency"
				node.status = "dc_fault"
				continue
			reserve(free,w.required,f)
			if f.compute<=0:
				node.status = "dc_block"
				continue
			for edge: String in path.path:
				if all_cables.has(edge):
					var c: Array = all_cables[edge]
					for endpoint: String in [c[0],c[2]]:
						if caps.has(endpoint) and endpoint not in f.path:
							f.path.append(endpoint)
			flows.append(f)
		node.free = free
	for id: String in caps:
		result.edges[id] = {"limit":caps[id],"used":0.0}
	share(flows,caps)
	for f: Dictionary in flows:
		var node: Dictionary = result.nodes[f.uid]
		var w: Dictionary = profiles[f.job]
		var fraction: float = f.mbps/f.demand
		var eff_compute: float = f.compute * float(node.throttle)
		if node.throttle < 1.0 and eff_compute < fraction:
			f.reason = "dc_throttled"
		elif fraction < eff_compute:
			f.reason = "dc_network"
		f.work = rate(w.nominal_units_s,eff_compute,fraction,float(node.power_fraction))
		f.cps = f.work*w.rate_cents_unit
		node.mbps += f.mbps
		node.cps += f.cps
		result.cps += f.cps
		for edge: String in f.path:
			result.edges[edge].used += f.mbps
	for node: Dictionary in result.nodes.values():
		if node.cps>0:
			node.status = "dc_slow" if node.tasks.values().any(func(f: Dictionary) -> bool: return f.reason!="") else "dc_run"
		elif node.tasks and node.status=="dc_ready":
			node.status = "dc_block"
	return result
