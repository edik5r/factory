extends RefCounted

const H = preload("res://game/domain/hardware.gd")

const COINS := {
	"silcoin": {"name": "SilCoin", "base_cents": 1200, "base_diff": 100.0, "w_cpu": 1.0, "w_gpu": 0.8, "w_ram": 0.2},
	"fluxhash": {"name": "FluxHash", "base_cents": 2800, "base_diff": 260.0, "w_cpu": 0.2, "w_gpu": 2.2, "w_ram": 0.1},
	"bytecore": {"name": "ByteCore", "base_cents": 800, "base_diff": 80.0, "w_cpu": 1.4, "w_gpu": 0.1, "w_ram": 1.5}
}
const AI_ARCHS := {
	"ai_nano_v1": {"tier": 3, "seed_cents": 25000, "train_work": 120.0, "req_gpu": 50.0, "req_vram": 6, "req_ram": 16, "req_mbps": 50.0, "base_cps": 6.0},
	"ai_atlas_v2": {"tier": 4, "seed_cents": 80000, "train_work": 360.0, "req_gpu": 110.0, "req_vram": 12, "req_ram": 32, "req_mbps": 100.0, "base_cps": 18.0},
	"ai_omni_v3": {"tier": 5, "seed_cents": 200000, "train_work": 800.0, "req_gpu": 180.0, "req_vram": 16, "req_ram": 32, "req_mbps": 150.0, "base_cps": 45.0}
}
const PRODUCT_CATS := {
	"saas_suite": {"tier": 2, "seed_cents": 15000, "dev_work": 100.0, "req_cpu": 12.0, "req_ram": 8, "base_cps": 5.0, "opex_cps": 1.0},
	"cloud_db": {"tier": 3, "seed_cents": 40000, "dev_work": 200.0, "req_cpu": 20.0, "req_ram": 16, "base_cps": 12.0, "opex_cps": 2.0},
	"game_engine": {"tier": 4, "seed_cents": 90000, "dev_work": 350.0, "req_cpu": 25.0, "req_ram": 32, "base_cps": 24.0, "opex_cps": 4.0},
	"analytics_hub": {"tier": 4, "seed_cents": 110000, "dev_work": 400.0, "req_cpu": 30.0, "req_ram": 32, "base_cps": 30.0, "opex_cps": 5.0}
}
const MICRO := 1000000
const COMMANDS := [
	"assign_mining", "sell_coin",
	"start_ai_model", "assign_ai_server", "deploy_ai_model", "upgrade_ai_model",
	"start_product", "assign_product_server", "release_product"
]

static func initial() -> Dictionary:
	return {
		"coins": {"silcoin": 0.0, "fluxhash": 0.0, "bytecore": 0.0},
		"miners": {},
		"ai_models": {},
		"ai_serial": 1,
		"products": {},
		"prod_serial": 1,
		"earned_mining": 0,
		"earned_ai": 0,
		"earned_products": 0,
		"carry_ai": 0,
		"carry_prod": 0
	}

static func market_rates(tick: int) -> Dictionary:
	var out := {}
	var t := float(tick) / 600.0
	var idx := 0
	for cid: String in COINS:
		var c: Dictionary = COINS[cid]
		var wave := 1.0 + 0.25 * sin(t * (0.7 + idx * 0.35) + float(idx) * 1.7)
		var diff_wave := 1.0 + 0.15 * cos(t * (0.5 + idx * 0.25))
		out[cid] = {
			"price_cents": maxi(100, roundi(float(c.base_cents) * wave)),
			"difficulty": snappedf(float(c.base_diff) * diff_wave, 0.1)
		}
		idx += 1
	return out

static func apply(s: Dictionary, kind: String, d: Dictionary, tick: int, max_tier: int) -> String:
	var corp: Dictionary = s.corp
	match kind:
		"assign_mining":
			if d.size() != 2 or not d.get("server") is String or not d.get("coin") is String:
				return "INVALID"
			if not s.dc.servers.has(d.server):
				return "UNKNOWN_ENTITY"
			if d.coin == "":
				corp.miners.erase(d.server)
				return "OK"
			if not COINS.has(d.coin):
				return "INVALID"
			corp.miners[d.server] = d.coin
			return "OK"
		"sell_coin":
			if d.size() != 2 or not d.get("coin") is String or not COINS.has(d.coin):
				return "INVALID"
			var amt_v: Variant = d.get("amount")
			if not (amt_v is float or amt_v is int) or not is_finite(amt_v) or float(amt_v) <= 0.0:
				return "INVALID"
			var have := float(corp.coins.get(d.coin, 0.0))
			var amt := minf(float(amt_v), have)
			if amt <= 0.0001:
				return "STALE"
			var price := int(market_rates(tick)[d.coin].price_cents)
			var gain := floori(amt * float(price))
			if gain <= 0:
				return "STALE"
			corp.coins[d.coin] = snappedf(maxf(0.0, have - amt), 0.0001)
			s.cash = mini(1000000000000, int(s.cash) + gain)
			corp.earned_mining = int(corp.get("earned_mining", 0)) + gain
			return "OK"
		"start_ai_model":
			if d.size() != 2 or not d.get("arch") is String or not AI_ARCHS.has(d.arch) or not d.get("name") is String or d.name.strip_edges().is_empty():
				return "INVALID"
			var adef: Dictionary = AI_ARCHS[d.arch]
			if max_tier < int(adef.tier):
				return "dc_locked"
			if int(s.cash) < int(adef.seed_cents):
				return "INSUFFICIENT_FUNDS"
			s.cash -= int(adef.seed_cents)
			var mid := "ai%d" % int(corp.ai_serial)
			corp.ai_serial = int(corp.ai_serial) + 1
			corp.ai_models[mid] = {
				"name": d.name.strip_edges().left(24),
				"arch": d.arch,
				"phase": "training",
				"progress": 0.0,
				"quality": 0.7,
				"servers": [],
				"users": 0,
				"tokens_s": 0.0
			}
			return "OK"
		"assign_ai_server":
			if d.size() != 2 or not d.get("model_id") is String or not d.get("server") is String:
				return "INVALID"
			if not corp.ai_models.has(d.model_id) or not s.dc.servers.has(d.server):
				return "UNKNOWN_ENTITY"
			var m: Dictionary = corp.ai_models[d.model_id]
			if d.server in m.servers:
				m.servers.erase(d.server)
			else:
				m.servers.append(d.server)
			return "OK"
		"deploy_ai_model":
			if d.size() != 1 or not d.get("model_id") is String or not corp.ai_models.has(d.model_id):
				return "UNKNOWN_ENTITY"
			var m: Dictionary = corp.ai_models[d.model_id]
			if m.phase != "training" or float(m.progress) < 1.0:
				return "NOT_READY"
			m.phase = "serving"
			m.users = 50
			return "OK"
		"upgrade_ai_model":
			if d.size() != 1 or not d.get("model_id") is String or not corp.ai_models.has(d.model_id):
				return "UNKNOWN_ENTITY"
			var m: Dictionary = corp.ai_models[d.model_id]
			var cost := 30000
			if int(s.cash) < cost:
				return "INSUFFICIENT_FUNDS"
			s.cash -= cost
			m.quality = snappedf(minf(2.0, float(m.quality) + 0.15), 0.01)
			return "OK"
		"start_product":
			if d.size() != 2 or not d.get("category") is String or not PRODUCT_CATS.has(d.category) or not d.get("name") is String or d.name.strip_edges().is_empty():
				return "INVALID"
			var pdef: Dictionary = PRODUCT_CATS[d.category]
			if max_tier < int(pdef.tier):
				return "dc_locked"
			if int(s.cash) < int(pdef.seed_cents):
				return "INSUFFICIENT_FUNDS"
			s.cash -= int(pdef.seed_cents)
			var pid := "pr%d" % int(corp.prod_serial)
			corp.prod_serial = int(corp.prod_serial) + 1
			corp.products[pid] = {
				"name": d.name.strip_edges().left(24),
				"category": d.category,
				"phase": "dev",
				"progress": 0.0,
				"qa": 0.0,
				"interest": 0.5,
				"servers": []
			}
			return "OK"
		"assign_product_server":
			if d.size() != 2 or not d.get("product_id") is String or not d.get("server") is String:
				return "INVALID"
			if not corp.products.has(d.product_id) or not s.dc.servers.has(d.server):
				return "UNKNOWN_ENTITY"
			var pr: Dictionary = corp.products[d.product_id]
			if d.server in pr.servers:
				pr.servers.erase(d.server)
			else:
				pr.servers.append(d.server)
			return "OK"
		"release_product":
			if d.size() != 1 or not d.get("product_id") is String or not corp.products.has(d.product_id):
				return "UNKNOWN_ENTITY"
			var pr: Dictionary = corp.products[d.product_id]
			if pr.phase != "dev" or float(pr.progress) < 1.0 or float(pr.qa) < 0.8:
				return "NOT_READY"
			pr.phase = "live"
			pr.interest = 1.0
			return "OK"
	return "INVALID"

static func _server_perf(s: Dictionary, live: Dictionary, uid: String) -> Dictionary:
	if not s.dc.servers.has(uid) or not s.dc.servers[uid].on:
		return {"ok": false, "cpu": 0.0, "gpu": 0.0, "ram": 0, "vram": 0, "eff": 0.0}
	var nd: Dictionary = live.get("nodes", {}).get(uid, {})
	var pf := float(nd.get("power_fraction", 0.0))
	var th := float(nd.get("throttle", 1.0))
	var has_net: bool = not nd.get("route", {}).get("path", []).is_empty()
	var eff := pf * th if (pf >= 0.5 and th > 0.0 and has_net) else 0.0
	if eff <= 0.0:
		return {"ok": false, "cpu": 0.0, "gpu": 0.0, "ram": 0, "vram": 0, "eff": 0.0}
	var hw: Dictionary = nd.get("hardware", {})
	return {
		"ok": true,
		"cpu": float(hw.get("cpu_score", 0.0)) * eff,
		"gpu": float(hw.get("gpu_score", 0.0)) * eff,
		"ram": int(hw.get("ram_gb", 0)),
		"vram": int(hw.get("vram_gb", 0)),
		"eff": eff
	}

static func advance(s: Dictionary, live: Dictionary, tick: int, dt: float = 0.1) -> bool:
	var corp: Dictionary = s.corp
	var changed := false
	var rates := market_rates(tick)

	# 1. Fictional Mining
	for srv_id: String in corp.miners.keys():
		if not s.dc.servers.has(srv_id):
			corp.miners.erase(srv_id)
			continue
		var cid: String = corp.miners[srv_id]
		var cdef: Dictionary = COINS[cid]
		var perf := _server_perf(s, live, srv_id)
		if not perf.ok:
			continue
		var hashrate: float = perf.cpu * float(cdef.w_cpu) + perf.gpu * float(cdef.w_gpu) + float(perf.ram) * float(cdef.w_ram)
		var diff := float(rates[cid].difficulty)
		var mined := (hashrate / maxf(diff, 1.0)) * dt * 0.05
		if mined > 0.0:
			corp.coins[cid] = snappedf(float(corp.coins.get(cid, 0.0)) + mined, 0.0001)
			changed = true

	# 2. Simulated AI Platforms
	var ai_cps := 0.0
	for mid: String in corp.ai_models:
		var m: Dictionary = corp.ai_models[mid]
		var adef: Dictionary = AI_ARCHS[m.arch]
		var sum_gpu := 0.0
		var max_vram := 0
		var max_ram := 0
		for sid: String in m.servers:
			var perf := _server_perf(s, live, sid)
			if perf.ok:
				sum_gpu += perf.gpu
				max_vram = maxi(max_vram, perf.vram)
				max_ram = maxi(max_ram, perf.ram)
		var meets := sum_gpu >= float(adef.req_gpu) * 0.5 and max_vram >= int(adef.req_vram) and max_ram >= int(adef.req_ram)
		if m.phase == "training":
			if meets and float(m.progress) < 1.0:
				var gain := (sum_gpu / float(adef.train_work)) * dt
				m.progress = snappedf(minf(1.0, float(m.progress) + gain), 0.001)
				changed = true
		elif m.phase == "serving":
			if meets:
				var cap_ratio := minf(2.0, sum_gpu / maxf(float(adef.req_gpu), 1.0))
				m.tokens_s = snappedf(cap_ratio * 80.0 * float(m.quality), 0.1)
				m.users = mini(10000, int(m.users) + (1 if tick % 20 == 0 else 0))
				ai_cps += float(adef.base_cps) * cap_ratio * float(m.quality)
			else:
				m.tokens_s = 0.0

	if ai_cps > 0.0:
		corp.carry_ai = int(corp.get("carry_ai", 0)) + roundi(ai_cps * float(MICRO) * dt)
		if tick % 10 == 0 and int(corp.carry_ai) >= MICRO:
			var pay := mini(floori(float(corp.carry_ai) / float(MICRO)), 1000000000000 - int(s.cash))
			if pay > 0:
				corp.carry_ai -= pay * MICRO
				corp.earned_ai = int(corp.get("earned_ai", 0)) + pay
				s.cash += pay
				changed = true

	# 3. Digital Products (strictly compute-dependent: 0 infra -> 0 revenue + interest decay!)
	var prod_cps := 0.0
	for pid: String in corp.products:
		var pr: Dictionary = corp.products[pid]
		var pdef: Dictionary = PRODUCT_CATS[pr.category]
		var sum_cpu := 0.0
		var max_ram := 0
		for sid: String in pr.servers:
			var perf := _server_perf(s, live, sid)
			if perf.ok:
				sum_cpu += perf.cpu
				max_ram = maxi(max_ram, perf.ram)
		var infra_ratio := minf(1.0, sum_cpu / maxf(float(pdef.req_cpu), 1.0)) if max_ram >= int(pdef.req_ram) else 0.0
		if pr.phase == "dev":
			if infra_ratio > 0.0:
				if float(pr.progress) < 1.0:
					pr.progress = snappedf(minf(1.0, float(pr.progress) + (sum_cpu / float(pdef.dev_work)) * dt), 0.001)
					changed = true
				elif float(pr.qa) < 1.0:
					pr.qa = snappedf(minf(1.0, float(pr.qa) + 0.1 * infra_ratio * dt), 0.001)
					changed = true
		elif pr.phase == "live":
			if infra_ratio >= 0.5:
				pr.interest = snappedf(minf(1.5, float(pr.interest) + 0.002 * dt), 0.001)
				var net_cps := maxf(0.0, float(pdef.base_cps) * infra_ratio * float(pr.interest) - float(pdef.opex_cps))
				prod_cps += net_cps
			else:
				pr.interest = snappedf(maxf(0.0, float(pr.interest) - 0.02 * dt), 0.001)

	if prod_cps > 0.0:
		corp.carry_prod = int(corp.get("carry_prod", 0)) + roundi(prod_cps * float(MICRO) * dt)
		if tick % 10 == 0 and int(corp.carry_prod) >= MICRO:
			var pay := mini(floori(float(corp.carry_prod) / float(MICRO)), 1000000000000 - int(s.cash))
			if pay > 0:
				corp.carry_prod -= pay * MICRO
				corp.earned_products = int(corp.get("earned_products", 0)) + pay
				s.cash += pay
				changed = true
	return changed
