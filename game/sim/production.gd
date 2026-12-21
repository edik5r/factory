extends RefCounted

const Cat = preload("res://game/domain/catalog.gd")
const Grid = preload("res://game/domain/grid.gd")

const COMMANDS := ["set_recipe", "load_machine", "unload_machine", "cancel_batch"]
const MAX_STACKS := 4
const MAX_PER_STACK := 99

static func initial() -> Dictionary:
	return {
		"machines": {},
		"produced_types": {},
		"milestone_5prod": false,
		"circuits": {},
		"circuit_serial": 1
	}

static func empty_machine() -> Dictionary:
	return {
		"recipe": "",
		"auto_repeat": false,
		"inputs": {},
		"reserved": {},
		"outputs": {},
		"progress_s": 0.0,
		"quality": "normal",
		"status": "idle"
	}

static func ensure_machine(s: Dictionary, uid: String) -> Dictionary:
	if not s.prod.machines.has(uid):
		s.prod.machines[uid] = empty_machine()
	return s.prod.machines[uid]

static func apply(s: Dictionary, kind: String, d: Dictionary, actor: String, pos: Vector3, max_tier: int) -> String:
	if not d.get("machine") is String or not s.placed.has(d.machine):
		return "UNKNOWN_ENTITY"
	var uid: String = d.machine
	var p: Dictionary = s.placed[uid]
	var mdef := Cat.get_def(p.def_id)
	if mdef.kind != "machine":
		return "WRONG_TYPE"
	if Grid.center(p).distance_to(pos) > 8.0:
		return "OUT_OF_RANGE"
	var m := ensure_machine(s, uid)
	match kind:
		"set_recipe":
			if d.size() < 2 or d.size() > 3 or not d.get("recipe") is String:
				return "INVALID"
			var rid: String = d.recipe
			if rid != "":
				var rec := Cat.recipe(rid)
				if rec.is_empty() or rec.machine_id != p.def_id:
					return "WRONG_TYPE"
				if int(rec.tier) > max_tier:
					return "dc_locked"
			if not m.reserved.is_empty():
				return "BUSY"
			m.recipe = rid
			m.auto_repeat = bool(d.get("auto_repeat", false))
			m.progress_s = 0.0
			m.status = "idle"
			return "OK"
		"load_machine":
			if d.size() != 3 or not d.get("def_id") is String or not d.get("qty") is int or d.qty < 1 or d.qty > 99:
				return "INVALID"
			var item_id: String = d.def_id
			var qty: int = d.qty
			var cur_in := int(m.inputs.get(item_id, 0))
			if cur_in == 0 and m.inputs.size() >= MAX_STACKS:
				return "NO_SPACE"
			if cur_in + qty > MAX_PER_STACK:
				return "NO_SPACE"
			var bag: Array = s.bags[actor]
			var avail := 0
			for st: Variant in bag:
				if st and st.def_id == item_id:
					avail += int(st.qty)
			if avail < qty:
				return "STALE"
			var left := qty
			for i in bag.size():
				if left == 0:
					break
				if bag[i] and bag[i].def_id == item_id:
					var take := mini(left, int(bag[i].qty))
					bag[i].qty -= take
					left -= take
					if bag[i].qty == 0:
						bag[i] = null
			m.inputs[item_id] = cur_in + qty
			return "OK"
		"unload_machine":
			if d.size() != 3 or not d.get("def_id") is String or not d.get("qty") is int or d.qty < 1 or d.qty > 99:
				return "INVALID"
			var item_id: String = d.def_id
			var qty: int = d.qty
			var src_buf: Dictionary = m.outputs if int(m.outputs.get(item_id, 0)) > 0 else m.inputs
			var avail := int(src_buf.get(item_id, 0))
			if avail < qty:
				return "STALE"
			var idef := Cat.get_def(item_id)
			var bag: Array = s.bags[actor]
			var limit := int(idef.stack_limit)
			# Verify space in bag before mutating
			var free_cap := 0
			for st: Variant in bag:
				if st == null:
					free_cap += limit
				elif limit > 1 and st.def_id == item_id:
					free_cap += limit - int(st.qty)
			if free_cap < qty:
				return "NO_SPACE"
			var left := qty
			if limit > 1:
				for st: Variant in bag:
					if left == 0:
						break
					if st and st.def_id == item_id:
						var add := mini(left, limit - int(st.qty))
						st.qty += add
						left -= add
			for i in bag.size():
				if left == 0:
					break
				if bag[i] != null:
					continue
				var add := mini(left, limit)
				var new_uid := item_id
				if limit == 1:
					new_uid = "e%d" % int(s.next)
					s.next = int(s.next) + 1
				bag[i] = {"def_id": item_id, "uid": new_uid, "qty": add}
				left -= add
			src_buf[item_id] = avail - qty
			if src_buf[item_id] <= 0:
				src_buf.erase(item_id)
			return "OK"
		"cancel_batch":
			if d.size() != 1:
				return "INVALID"
			if m.reserved.is_empty():
				return "NOT_READY"
			# Atomically return reserved inputs back to inputs buffer exactly once
			for k: String in m.reserved:
				m.inputs[k] = int(m.inputs.get(k, 0)) + int(m.reserved[k])
			m.reserved.clear()
			m.progress_s = 0.0
			m.status = "idle"
			return "OK"
	return "INVALID"

static func _can_output(m: Dictionary, outputs: Dictionary) -> bool:
	var distinct: int = m.outputs.size()
	for k: String in outputs:
		var cur := int(m.outputs.get(k, 0))
		if cur == 0:
			distinct += 1
		if cur + int(outputs[k]) > MAX_PER_STACK:
			return false
	return distinct <= MAX_STACKS

static func advance(s: Dictionary, power_live: Dictionary, dt: float = 0.1) -> bool:
	var changed := false
	var prod: Dictionary = s.prod
	var ids: Array = prod.machines.keys()
	ids.sort()
	for uid: String in ids:
		if not s.placed.has(uid):
			prod.machines.erase(uid)
			continue
		var m: Dictionary = prod.machines[uid]
		if m.recipe == "":
			m.status = "idle"
			continue
		var rec := Cat.recipe(m.recipe)
		if rec.is_empty():
			m.status = "idle"
			continue
		var hlth := float(s.thermal.health.get(uid, {}).get("health", 1.0))
		if hlth <= 0.0:
			m.status = "fault"
			continue
		var p_node: Dictionary = power_live.get("nodes", {}).get(uid, {})
		var p_frac := float(p_node.get("fraction", 0.0))
		var min_f := float(Cat.get_def(s.placed[uid].def_id).stats.get("min_power_fraction", 0.5))
		if p_frac < min_f:
			m.status = "no_power"
			continue
		# Reserve inputs atomically if idle
		if m.reserved.is_empty():
			var has_all := true
			for k: String in rec.inputs:
				if int(m.inputs.get(k, 0)) < int(rec.inputs[k]):
					has_all = false
					break
			if not has_all:
				m.status = "idle"
				continue
			if not _can_output(m, rec.outputs):
				m.status = "output_full"
				continue
			for k: String in rec.inputs:
				var need := int(rec.inputs[k])
				m.inputs[k] = int(m.inputs[k]) - need
				if m.inputs[k] <= 0:
					m.inputs.erase(k)
				m.reserved[k] = need
			m.progress_s = 0.0
			var temp_c := float(s.thermal.temps.get(uid, s.thermal.ambient_c))
			m.quality = "precision" if (hlth >= 0.85 and temp_c < 75.0) else "normal"
			m.status = "running"
			changed = true
		# Advance active batch
		if not m.reserved.is_empty():
			m.status = "running"
			m.progress_s = snappedf(float(m.progress_s) + dt * p_frac, 0.001)
			if float(m.progress_s) >= float(rec.duration_s) - 1e-6:
				if not _can_output(m, rec.outputs):
					m.status = "output_full"
					continue
				# Complete batch atomically once
				m.reserved.clear()
				m.progress_s = 0.0
				for k: String in rec.outputs:
					m.outputs[k] = int(m.outputs.get(k, 0)) + int(rec.outputs[k])
					prod.produced_types[k] = true
				# Check T2 5-unique-products milestone (+10 RP once)
				if not bool(prod.get("milestone_5prod", false)) and prod.produced_types.size() >= 5:
					prod.milestone_5prod = true
					s.biz.rp += int(Cat.rp_awards().get("five_t2_products", 10))
				m.status = "idle"
				changed = true
	return changed
