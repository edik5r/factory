extends RefCounted

const Cat = preload("res://game/domain/catalog.gd")
const Grid = preload("res://game/domain/grid.gd")
const Production = preload("res://game/sim/production.gd")

const COMMANDS := ["link_logistics", "unlink_logistics", "load_warehouse", "unload_warehouse"]
const BUFFER_MAX := 99
const WAREHOUSE_MAX := 999

static func initial() -> Dictionary:
	return {
		"edges": {},
		"edge_serial": 1,
		"buffers": {},
		"rr_index": {},
		"moved_total": 0,
		"rules": {},
		"rule_state": {},
		"robot_jobs": {},
		"alerts": [],
		"milestone_auto": false
	}

static func _is_logistics_node(s: Dictionary, uid: String) -> bool:
	if uid == "store":
		return true
	if not s.placed.has(uid):
		return false
	var def := Cat.get_def(s.placed[uid].def_id)
	return def.kind in ["logistics", "machine", "extractor"] or def.id == "storage_crate"

static func _node_pos(s: Dictionary, uid: String) -> Vector3:
	if uid == "store":
		return Vector3(-1.2, 1.0, -2.65)
	return Grid.center(s.placed[uid])

static func apply(s: Dictionary, kind: String, d: Dictionary, actor: String, pos: Vector3) -> String:
	var auto: Dictionary = s.auto
	match kind:
		"link_logistics":
			if d.size() < 2 or d.size() > 3 or not d.get("src") is String or not d.get("dst") is String or d.src == d.dst:
				return "INVALID"
			if not _is_logistics_node(s, d.src) or not _is_logistics_node(s, d.dst):
				return "WRONG_TYPE"
			if _node_pos(s, d.src).distance_to(pos) > 12.0 and _node_pos(s, d.dst).distance_to(pos) > 12.0:
				return "OUT_OF_RANGE"
			var filt: String = String(d.get("filter", ""))
			if filt != "" and not Cat.known(filt):
				return "INVALID"
			for e: Dictionary in auto.edges.values():
				if e.src == d.src and e.dst == d.dst:
					return "OCCUPIED"
			var eid := "lg%d" % int(auto.edge_serial)
			auto.edge_serial = int(auto.edge_serial) + 1
			auto.edges[eid] = {"src": d.src, "dst": d.dst, "filter": filt, "credits": 0.0}
			return "OK"
		"unlink_logistics":
			if d.size() != 1 or not d.get("edge") is String or not auto.edges.has(d.edge):
				return "STALE"
			auto.edges.erase(d.edge)
			return "OK"
		"load_warehouse":
			if d.size() != 3 or not d.get("target") is String or not d.get("def_id") is String or not d.get("qty") is int or d.qty < 1 or d.qty > 99:
				return "INVALID"
			if not s.placed.has(d.target) or s.placed[d.target].def_id not in ["auto_warehouse", "conveyor_basic", "splitter_basic", "sorter_basic"]:
				return "WRONG_TYPE"
			if Grid.center(s.placed[d.target]).distance_to(pos) > 8.0:
				return "OUT_OF_RANGE"
			var bag: Array = s.bags[actor]
			var have := 0
			for st: Variant in bag:
				if st and st.def_id == d.def_id:
					have += int(st.qty)
			if have < d.qty:
				return "STALE"
			var cap := WAREHOUSE_MAX if s.placed[d.target].def_id == "auto_warehouse" else BUFFER_MAX
			if not auto.buffers.has(d.target):
				auto.buffers[d.target] = {}
			var cur := int(auto.buffers[d.target].get(d.def_id, 0))
			if cur + d.qty > cap:
				return "NO_SPACE"
			var left: int = d.qty
			for i in bag.size():
				if left == 0:
					break
				if bag[i] and bag[i].def_id == d.def_id:
					var take := mini(left, int(bag[i].qty))
					bag[i].qty -= take
					left -= take
					if bag[i].qty == 0:
						bag[i] = null
			auto.buffers[d.target][d.def_id] = cur + d.qty
			return "OK"
		"unload_warehouse":
			if d.size() != 3 or not d.get("target") is String or not d.get("def_id") is String or not d.get("qty") is int or d.qty < 1 or d.qty > 99:
				return "INVALID"
			if not s.placed.has(d.target) or not auto.buffers.has(d.target):
				return "STALE"
			var cur := int(auto.buffers[d.target].get(d.def_id, 0))
			if cur < d.qty:
				return "STALE"
			var bag: Array = s.bags[actor]
			var idef := Cat.get_def(d.def_id)
			var limit := int(idef.stack_limit)
			var free_cap := 0
			for st: Variant in bag:
				if st == null:
					free_cap += limit
				elif limit > 1 and st.def_id == d.def_id:
					free_cap += limit - int(st.qty)
			if free_cap < d.qty:
				return "NO_SPACE"
			var left: int = d.qty
			if limit > 1:
				for st: Variant in bag:
					if left == 0:
						break
					if st and st.def_id == d.def_id:
						var add := mini(left, limit - int(st.qty))
						st.qty += add
						left -= add
			for i in bag.size():
				if left == 0:
					break
				if bag[i] != null:
					continue
				var add := mini(left, limit)
				var uid: String = d.def_id
				if limit == 1:
					uid = "e%d" % int(s.next)
					s.next = int(s.next) + 1
				bag[i] = {"def_id": d.def_id, "uid": uid, "qty": add}
				left -= add
			if left > 0:
				return "NO_SPACE"
			auto.buffers[d.target][d.def_id] = cur - d.qty
			if auto.buffers[d.target][d.def_id] <= 0:
				auto.buffers[d.target].erase(d.def_id)
			return "OK"
	return "INVALID"

static func _source_items(s: Dictionary, uid: String) -> Dictionary:
	if uid == "store" or (s.placed.has(uid) and s.placed[uid].def_id == "storage_crate"):
		var counts := {}
		for st: Variant in s.store:
			if st and Cat.get_def(st.def_id).stack_limit > 1:
				counts[st.def_id] = int(counts.get(st.def_id, 0)) + int(st.qty)
		return counts
	if not s.placed.has(uid):
		return {}
	var def := Cat.get_def(s.placed[uid].def_id)
	if def.kind == "machine":
		return s.prod.machines.get(uid, {}).get("outputs", {}).duplicate()
	return s.auto.buffers.get(uid, {}).duplicate()

static func _can_accept(s: Dictionary, uid: String, item_id: String) -> bool:
	if uid == "store" or (s.placed.has(uid) and s.placed[uid].def_id == "storage_crate"):
		var limit := int(Cat.get_def(item_id).stack_limit)
		for st: Variant in s.store:
			if st == null:
				return true
			if limit > 1 and st.def_id == item_id and int(st.qty) < limit:
				return true
		return false
	if not s.placed.has(uid):
		return false
	var def := Cat.get_def(s.placed[uid].def_id)
	if def.kind == "machine":
		var m: Dictionary = Production.ensure_machine(s, uid)
		var cur := int(m.inputs.get(item_id, 0))
		if cur == 0 and m.inputs.size() >= Production.MAX_STACKS:
			return false
		return cur + 1 <= Production.MAX_PER_STACK
	var cap := WAREHOUSE_MAX if def.id == "auto_warehouse" else BUFFER_MAX
	var max_types := 96 if def.id == "auto_warehouse" else 4
	var buf: Dictionary = s.auto.buffers.get(uid, {})
	if not buf.has(item_id) and buf.size() >= max_types:
		return false
	return int(buf.get(item_id, 0)) + 1 <= cap

static func _remove_one(s: Dictionary, uid: String, item_id: String) -> bool:
	if uid == "store" or (s.placed.has(uid) and s.placed[uid].def_id == "storage_crate"):
		for i in s.store.size():
			if s.store[i] and s.store[i].def_id == item_id and int(s.store[i].qty) >= 1:
				s.store[i].qty -= 1
				if s.store[i].qty == 0:
					s.store[i] = null
				return true
		return false
	var def := Cat.get_def(s.placed[uid].def_id)
	if def.kind == "machine":
		var m: Dictionary = s.prod.machines[uid]
		if int(m.outputs.get(item_id, 0)) >= 1:
			m.outputs[item_id] = int(m.outputs[item_id]) - 1
			if m.outputs[item_id] <= 0:
				m.outputs.erase(item_id)
			return true
		return false
	var buf: Dictionary = s.auto.buffers.get(uid, {})
	if int(buf.get(item_id, 0)) >= 1:
		buf[item_id] = int(buf[item_id]) - 1
		if buf[item_id] <= 0:
			buf.erase(item_id)
		return true
	return false

static func _add_one(s: Dictionary, uid: String, item_id: String) -> void:
	if uid == "store" or (s.placed.has(uid) and s.placed[uid].def_id == "storage_crate"):
		var limit := int(Cat.get_def(item_id).stack_limit)
		if limit > 1:
			for st: Variant in s.store:
				if st and st.def_id == item_id and int(st.qty) < limit:
					st.qty += 1
					return
		for i in s.store.size():
			if s.store[i] == null:
				var new_uid := item_id
				if limit == 1:
					new_uid = "e%d" % int(s.next)
					s.next = int(s.next) + 1
				s.store[i] = {"def_id": item_id, "uid": new_uid, "qty": 1}
				return
		return
	var def := Cat.get_def(s.placed[uid].def_id)
	if def.kind == "machine":
		var m: Dictionary = Production.ensure_machine(s, uid)
		m.inputs[item_id] = int(m.inputs.get(item_id, 0)) + 1
		return
	if not s.auto.buffers.has(uid):
		s.auto.buffers[uid] = {}
	s.auto.buffers[uid][item_id] = int(s.auto.buffers[uid].get(item_id, 0)) + 1

static func _edge_rate(s: Dictionary, src: String, dst: String) -> float:
	var rate := 2.0
	for uid: String in [src, dst]:
		if s.placed.has(uid):
			var st: Dictionary = Cat.get_def(s.placed[uid].def_id).stats
			if st.has("rate_items_s"):
				rate = maxf(rate, float(st.rate_items_s))
	return rate

# Two-phase integer transfer: no item advances more than 1 edge per tick, cycle-safe, fair round-robin on splitters
static func advance(s: Dictionary, power_live: Dictionary, dt: float = 0.1) -> bool:
	var auto: Dictionary = s.auto
	if auto.edges.is_empty():
		return false
	# Phase 1: Snapshot eligible items per source node BEFORE any mutation
	var snap := {}
	var by_src := {}
	var edge_ids: Array = auto.edges.keys()
	edge_ids.sort()
	for eid: String in edge_ids:
		var e: Dictionary = auto.edges[eid]
		if not _is_logistics_node(s, e.src) or not _is_logistics_node(s, e.dst):
			auto.edges.erase(eid)
			continue
		if not snap.has(e.src):
			snap[e.src] = _source_items(s, e.src)
		if not by_src.has(e.src):
			by_src[e.src] = []
		by_src[e.src].append(eid)

	# Phase 2: Reserve and commit transfers using snapshot availability only
	var moved := false
	var srcs: Array = by_src.keys()
	srcs.sort()
	for src: String in srcs:
		# Check power if source is a powered logistics device
		if s.placed.has(src):
			var sdef := Cat.get_def(s.placed[src].def_id)
			if sdef.kind == "logistics" and float(sdef.stats.get("peak_w", 0.0)) > 0.0:
				var pf := float(power_live.get("nodes", {}).get(src, {}).get("fraction", 0.0))
				if pf < 0.5:
					continue
		var out_edges: Array = by_src[src]
		var is_splitter: bool = s.placed.has(src) and s.placed[src].def_id == "splitter_basic"
		var start_i := int(auto.rr_index.get(src, 0)) % out_edges.size() if is_splitter else 0
		var ordered := []
		for k in out_edges.size():
			ordered.append(out_edges[(start_i + k) % out_edges.size()])
		for eid: String in ordered:
			var e: Dictionary = auto.edges[eid]
			var rate := _edge_rate(s, e.src, e.dst)
			e.credits = minf(float(e.get("credits", 0.0)) + rate * dt, rate + 1.0)
			if float(e.credits) < 1.0:
				continue
			var avail: Dictionary = snap[src]
			var chosen := ""
			var filt: String = String(e.get("filter", ""))
			if filt != "":
				if int(avail.get(filt, 0)) > 0 and _can_accept(s, e.dst, filt):
					chosen = filt
			else:
				var keys: Array = avail.keys()
				keys.sort()
				for ik: String in keys:
					if int(avail[ik]) > 0 and _can_accept(s, e.dst, ik):
						chosen = ik
						break
			if chosen == "":
				continue
			if _remove_one(s, src, chosen):
				_add_one(s, e.dst, chosen)
				avail[chosen] = int(avail[chosen]) - 1
				e.credits = snappedf(float(e.credits) - 1.0, 0.001)
				auto.moved_total = int(auto.get("moved_total", 0)) + 1
				moved = true
				if is_splitter:
					var idx := out_edges.find(eid)
					auto.rr_index[src] = (idx + 1) % out_edges.size()
					break
	# Check M6 stable_automation milestone (+40 RP once after 50 automated transfers)
	if not bool(auto.get("milestone_auto", false)) and int(auto.get("moved_total", 0)) >= 50:
		auto.milestone_auto = true
		s.biz.rp += int(Cat.rp_awards().get("stable_automation", 40))
		moved = true
	return moved
