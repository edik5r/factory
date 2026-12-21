extends RefCounted

const Cat = preload("res://game/domain/catalog.gd")

const PLOTS := {
	"garage": {"tier": 1, "cost_cents": 0, "bounds": [1, 1, 14, 14]},
	"workshop_yard": {"tier": 2, "cost_cents": 200000, "bounds": [1, 1, 22, 14]},
	"factory_hall": {"tier": 3, "cost_cents": 500000, "bounds": [1, 1, 26, 22]},
	"dc_wing": {"tier": 4, "cost_cents": 1200000, "bounds": [1, 1, 30, 26]},
	"mining_ridge": {"tier": 5, "cost_cents": 2500000, "bounds": [1, 1, 32, 32]}
}
const COMMANDS := ["unlock_tier", "buy_plot", "sell_item", "claim_rescue", "start_final_contract"]

static func initial() -> Dictionary:
	return {
		"tier": 1,
		"plots": ["garage"],
		"milestones": {},
		"sla_streak_s": 0.0,
		"adv_streak_s": 0.0,
		"final_contract": {"active": false, "completed": false, "streak_s": 0.0, "target_s": 900.0, "reward_cents": 2500000},
		"rescue_used": false,
		"deposits": {},
		"surplus_sold_cents": 0
	}

static func max_bounds(s: Dictionary) -> Rect2i:
	var max_w := 14
	var max_h := 14
	for pid: String in s.get("prog", {}).get("plots", ["garage"]):
		if PLOTS.has(pid):
			var b: Array = PLOTS[pid].bounds
			max_w = maxi(max_w, int(b[2]))
			max_h = maxi(max_h, int(b[3]))
	return Rect2i(1, 1, max_w, max_h)

static func can_unlock_tier(s: Dictionary, target_tier: int) -> Dictionary:
	var prog: Dictionary = s.prog
	var cur := maxi(int(prog.tier), 2 if s.dc.open else 1)
	if target_tier != cur + 1 or target_tier < 2 or target_tier > 5:
		return {"ok": false, "code": "INVALID"}
	var tiers := Cat.tiers()
	var tdef: Dictionary = tiers[target_tier - 1]
	if int(s.biz.rp) < int(tdef.rp_threshold):
		return {"ok": false, "code": "dc_locked"}
	if int(s.cash) < int(tdef.cash_cost_cents):
		return {"ok": false, "code": "INSUFFICIENT_FUNDS"}
	match target_tier:
		2:
			if not s.biz.jobs.has_all(Cat.orders().keys()):
				return {"ok": false, "code": "dc_locked"}
		3:
			if not s.dc.started or not bool(s.prod.get("milestone_5prod", false)):
				return {"ok": false, "code": "dc_locked"}
		4:
			if not bool(prog.milestones.get("four_servers_sla_1800s", false)):
				return {"ok": false, "code": "dc_locked"}
		5:
			if not bool(s.auto.get("milestone_auto", false)) or not bool(prog.milestones.get("advanced_contract", false)):
				return {"ok": false, "code": "dc_locked"}
	return {"ok": true, "cost": int(tdef.cash_cost_cents)}

static func apply(s: Dictionary, kind: String, d: Dictionary, actor: String) -> String:
	var prog: Dictionary = s.prog
	match kind:
		"unlock_tier":
			if d.size() != 1 or not d.get("tier") is int:
				return "INVALID"
			var chk := can_unlock_tier(s, d.tier)
			if not chk.ok:
				return chk.code
			s.cash -= int(chk.cost)
			prog.tier = d.tier
			if d.tier >= 2:
				s.dc.open = true
			return "OK"
		"buy_plot":
			if d.size() != 1 or not d.get("plot") is String or not PLOTS.has(d.plot):
				return "INVALID"
			if d.plot in prog.plots:
				return "OCCUPIED"
			var pdef: Dictionary = PLOTS[d.plot]
			var cur := maxi(int(prog.tier), 2 if s.dc.open else 1)
			if cur < int(pdef.tier):
				return "dc_locked"
			if int(s.cash) < int(pdef.cost_cents):
				return "INSUFFICIENT_FUNDS"
			s.cash -= int(pdef.cost_cents)
			prog.plots.append(d.plot)
			return "OK"
		"sell_item":
			if d.size() != 2 or not d.get("def_id") is String or not d.get("qty") is int or d.qty < 1 or d.qty > 99:
				return "INVALID"
			var idef := Cat.get_def(d.def_id)
			if idef.is_empty() or not bool(idef.get("sellable", false)):
				return "WRONG_TYPE"
			var bag: Array = s.bags[actor]
			var have := 0
			for st: Variant in bag:
				if st and st.def_id == d.def_id:
					have += int(st.qty)
			if have < d.qty:
				return "STALE"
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
			# Sell at 50% of buy price -> prevents buy-then-sell arbitrage loop (R04)
			var unit_price := floori(float(idef.buy_cents) * 0.5)
			var gain: int = unit_price * int(d.qty)
			s.cash = mini(1000000000000, int(s.cash) + gain)
			prog.surplus_sold_cents = int(prog.get("surplus_sold_cents", 0)) + gain
			return "OK"
		"claim_rescue":
			if not d.is_empty():
				return "INVALID"
			if bool(prog.get("rescue_used", false)):
				return "BUSY"
			if int(s.cash) >= 10000:
				return "NOT_READY"
			prog.rescue_used = true
			s.cash += int(Cat.setting("rescue_grant_cents"))
			return "OK"
		"start_final_contract":
			if not d.is_empty():
				return "INVALID"
			var fc: Dictionary = prog.final_contract
			if int(prog.tier) < 5 or bool(fc.active) or bool(fc.completed):
				return "NOT_READY"
			fc.active = true
			fc.streak_s = 0.0
			return "OK"
	return "INVALID"

static func advance(s: Dictionary, live: Dictionary, dt: float = 0.1) -> bool:
	var prog: Dictionary = s.prog
	var changed := false
	# Count active healthy servers earning SLA work
	var active_servers := 0
	for uid: String in live.get("nodes", {}):
		var nd: Dictionary = live.nodes[uid]
		if float(nd.get("cps", 0.0)) > 0.0 and float(nd.get("power_fraction", 0.0)) >= 0.5 and float(nd.get("throttle", 1.0)) > 0.0:
			active_servers += 1

	# T4 milestone: 4 servers continuous 1800s SLA (+35 RP once)
	if not bool(prog.milestones.get("four_servers_sla_1800s", false)):
		if active_servers >= 4:
			prog.sla_streak_s = snappedf(float(prog.get("sla_streak_s", 0.0)) + dt, 0.1)
			if float(prog.sla_streak_s) >= 1800.0:
				prog.milestones["four_servers_sla_1800s"] = true
				s.biz.rp += int(Cat.rp_awards().get("four_servers_sla_1800s", 35))
				changed = true
		elif float(prog.get("sla_streak_s", 0.0)) > 0.0:
			prog.sla_streak_s = 0.0
			changed = true

	# T5 prerequisite milestone: advanced T4 contract (4 servers + AI/Enterprise active for 60s continuous -> +50 RP once)
	var cur_tier := maxi(int(prog.tier), 2 if s.dc.open else 1)
	if cur_tier >= 4 and not bool(prog.milestones.get("advanced_contract", false)):
		if active_servers >= 4 and float(live.get("cps", 0.0)) >= 20.0:
			prog.adv_streak_s = snappedf(float(prog.get("adv_streak_s", 0.0)) + dt, 0.1)
			if float(prog.adv_streak_s) >= 60.0:
				prog.milestones["advanced_contract"] = true
				s.biz.rp += int(Cat.rp_awards().get("advanced_contract", 50))
				changed = true
		elif float(prog.get("adv_streak_s", 0.0)) > 0.0:
			prog.adv_streak_s = 0.0
			changed = true

	# T5 Final multi-system contract: 900s continuous SLA with >=4 servers + own high-tech production (`chip_die`)
	var fc: Dictionary = prog.final_contract
	if bool(fc.get("active", false)) and not bool(fc.get("completed", false)):
		var has_chip := bool(s.prod.produced_types.get("chip_die", false))
		if active_servers >= 4 and has_chip:
			fc.streak_s = snappedf(float(fc.streak_s) + dt, 0.1)
			if float(fc.streak_s) >= float(fc.target_s):
				fc.completed = true
				fc.active = false
				s.cash = mini(1000000000000, int(s.cash) + int(fc.reward_cents))
				changed = true
		elif float(fc.streak_s) > 0.0:
			fc.streak_s = 0.0
			changed = true
	return changed
