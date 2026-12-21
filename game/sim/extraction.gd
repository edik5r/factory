extends RefCounted

const Cat = preload("res://game/domain/catalog.gd")
const Logistics = preload("res://game/sim/logistics.gd")

const COMMANDS := ["buy_deposit", "bind_extractor"]

static func apply(s: Dictionary, kind: String, d: Dictionary) -> String:
	var prog: Dictionary = s.prog
	var deps: Dictionary = prog.deposits
	match kind:
		"buy_deposit":
			if d.size() != 1 or not d.get("deposit") is String:
				return "INVALID"
			var ddef: Dictionary = Cat.deposits().get(d.deposit, {})
			if ddef.is_empty():
				return "UNKNOWN_ENTITY"
			if deps.has(d.deposit):
				return "OCCUPIED"
			if int(prog.tier) < int(ddef.tier):
				return "dc_locked"
			var cost := int(ddef.plot_cost_cents)
			if int(s.cash) < cost:
				return "INSUFFICIENT_FUNDS"
			s.cash -= cost
			deps[d.deposit] = {
				"resource_id": ddef.resource_id,
				"reserve": int(ddef.reserve_units),
				"extractor": "",
				"dst": "store",
				"progress": 0.0
			}
			return "OK"
		"bind_extractor":
			if d.size() != 3 or not d.get("extractor") is String or not d.get("deposit") is String or not d.get("dst") is String:
				return "INVALID"
			if not s.placed.has(d.extractor) or s.placed[d.extractor].def_id != "extractor_basic":
				return "WRONG_TYPE"
			if not deps.has(d.deposit):
				return "UNKNOWN_ENTITY"
			if not Logistics._is_logistics_node(s, d.dst):
				return "WRONG_TYPE"
			# Ensure 1 extractor per deposit and extractor not already bound elsewhere
			for key: String in deps:
				if deps[key].extractor == d.extractor and key != d.deposit:
					return "BUSY"
			if deps[d.deposit].extractor != "" and deps[d.deposit].extractor != d.extractor:
				return "OCCUPIED"
			deps[d.deposit].extractor = d.extractor
			deps[d.deposit].dst = d.dst
			return "OK"
	return "INVALID"

static func advance(s: Dictionary, power_live: Dictionary, dt: float = 0.1) -> bool:
	var prog: Dictionary = s.prog
	var deps: Dictionary = prog.deposits
	if deps.is_empty():
		return false
	var changed := false
	var keys: Array = deps.keys()
	keys.sort()
	for did: String in keys:
		var dep: Dictionary = deps[did]
		var ext_id: String = String(dep.get("extractor", ""))
		if ext_id == "" or not s.placed.has(ext_id):
			continue
		var reserve := int(dep.get("reserve", 0))
		if reserve <= 0:
			continue
		var hlth := float(s.thermal.health.get(ext_id, {}).get("health", 1.0))
		if hlth <= 0.0:
			continue
		var pf := float(power_live.get("nodes", {}).get(ext_id, {}).get("fraction", 0.0))
		if pf < 0.5:
			continue
		var rate := float(Cat.get_def("extractor_basic").stats.get("rate_items_s", 0.5))
		dep.progress = snappedf(float(dep.get("progress", 0.0)) + rate * pf * dt, 0.001)
		var whole := mini(floori(float(dep.progress)), reserve)
		if whole <= 0:
			continue
		var res_id: String = dep.resource_id
		var dst: String = String(dep.get("dst", "store"))
		var emitted := 0
		for _i in whole:
			if Logistics._can_accept(s, dst, res_id):
				Logistics._add_one(s, dst, res_id)
				emitted += 1
			else:
				break
		if emitted > 0:
			dep.reserve = reserve - emitted
			dep.progress = snappedf(maxf(0.0, float(dep.progress) - float(emitted)), 0.001)
			if not bool(prog.milestones.get("first_extraction", false)):
				prog.milestones["first_extraction"] = true
				s.biz.rp += int(Cat.rp_awards().get("first_extraction", 25))
			changed = true
	return changed
