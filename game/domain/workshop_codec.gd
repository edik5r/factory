extends RefCounted

const Catalog = preload("res://game/domain/catalog.gd")
const Bench = preload("res://game/domain/bench.gd")
const H = Bench.H
const DC = preload("res://game/domain/datacenter.gd")
const Cabling = preload("res://game/sim/cabling.gd")
const Power = preload("res://game/sim/power.gd")
const Thermal = preload("res://game/sim/thermal.gd")
const Production = preload("res://game/sim/production.gd")
const Logistics = preload("res://game/sim/logistics.gd")
const Research = preload("res://game/domain/research.gd")
const Corp = preload("res://game/sim/corporation.gd")
const Grid = preload("res://game/domain/grid.gd")

# Rebuild a typed copy from JSON or a peer projection; never trust a saved occupancy map.
static func decode(raw: Variant, owners: Array, tick: int, projection: bool=false) -> Dictionary:
	if not raw is Dictionary or raw.size()<10 or raw.size()>18 or not Catalog.whole(raw.get("cash"),0,1000000000000) or not Catalog.whole(raw.get("next"),1,1000000000):
		return {}
	if not raw.get("bags") is Dictionary or raw.bags.size()!=owners.size() or not raw.get("placed") is Dictionary or raw.placed.size()>1500:
		return {}
	if not raw.get("links") is Array or raw.links.size()>128 or not raw.get("ledger") is Array or raw.ledger.size()>500:
		return {}
	var out := {"cash":int(raw.cash),"next":int(raw.next),"store":[],"bags":{},"placed":{},"links":[],"ledger":[],"cables3d":Cabling.initial(),"power":Power.initial(),"thermal":Thermal.initial(),"prod":Production.initial(),"auto":Logistics.initial(),"prog":Research.initial(),"corp":Corp.initial()}
	if not raw.get("dc") is Dictionary or not raw.dc.get("open") is bool:
		return {}
	var seen := {}
	if not read_container(raw.get("store"),48,out.store,seen,out.next,raw.dc.open):
		return {}
	for id: String in owners:
		out.bags[id] = []
		if not read_container(raw.bags.get(id),24,out.bags[id],seen,out.next,raw.dc.open):
			return {}
	if not prog_state(raw.get("prog"),out):
		return {}
	var plot_bounds: Rect2i = Research.max_bounds(out)
	for uid: Variant in raw.placed:
		var p: Variant = raw.placed[uid]
		if not unique(uid,seen,out.next) or not p is Dictionary or p.size()!=4 or not p.get("def_id") is String or not (Catalog.available(p.def_id) or raw.dc.open and Catalog.known(p.def_id)):
			return {}
		var obj := {"def_id":p.def_id}
		for k: String in ["x","z","rotation"]:
			if not Catalog.whole(p.get(k),0,270):
				return {}
			obj[k] = int(p[k])
		if not Catalog.get_def(p.def_id).has("port") or Grid.check(out.placed,obj,Grid.center(obj),{},plot_bounds)!="OK":
			return {}
		out.placed[uid] = obj
	var used := {}
	for link: Variant in raw.links:
		if not link is Array or link.size()!=2 or not link[0] is String or not link[1] is String or link[0]>=link[1]:
			return {}
		for id: String in link:
			if not out.placed.has(id) or used.has(id) or out.placed[id].def_id in DC.INFRA:
				return {}
			used[id] = true
		if Catalog.get_def(out.placed[link[0]].def_id).port!=Catalog.get_def(out.placed[link[1]].def_id).port:
			return {}
		out.links.append(link.duplicate())
	if not datacenter(raw.dc,out,seen,tick):
		return {}
	if not prod_state(raw.get("prod"),out):
		return {}
	if not auto_state(raw.get("auto"),out):
		return {}
	if not corp_state(raw.get("corp"),out):
		return {}
	if not business(raw.get("biz"),out,seen,tick,projection):
		return {}
	if not cables3d(raw.get("cables3d"),out):
		return {}
	if not power_state(raw.get("power"),out):
		return {}
	if not thermal_state(raw.get("thermal"),out):
		return {}
	var previous := 0
	var balance: int = Catalog.setting("starting_cash_cents")+out.dc.earned-int(out.power.get("billed_cents",0))-(Catalog.setting("dc_unlock_cents") if out.dc.open else 0)
	for row: Variant in raw.ledger:
		if not row is Array or row.size()!=5 or not Catalog.whole(row[0],previous,tick) or row[1] not in ["p1","p2"] or not row[2] is String:
			return {}
		if not Catalog.whole(row[3],1,99) or not Catalog.whole(row[4],-1000000000,1000000000000):
			return {}
		if row[4]<0:
			if not out.biz.jobs.has(row[2]) or row[3]!=1 or row[4]!=-Bench.order(row[2]).reward_cents:
				return {}
		elif not (Catalog.available(row[2]) or out.dc.open and Catalog.known(row[2])) or int(row[4])!=int(row[3])*Catalog.get_def(row[2]).buy_cents:
			return {}
		previous = int(row[0])
		balance -= int(row[4])
		out.ledger.append([previous,row[1],row[2],int(row[3]),int(row[4])])
	var prod_active: bool = not out.prod.machines.is_empty() or not out.prod.produced_types.is_empty() or not out.prod.circuits.is_empty()
	var auto_active: bool = not out.auto.edges.is_empty() or not out.auto.buffers.is_empty() or not out.auto.rules.is_empty()
	var prog_active: bool = int(out.prog.tier) > (2 if out.dc.open else 1) or out.prog.plots.size() > 1 or bool(out.prog.rescue_used) or int(out.prog.surplus_sold_cents) > 0 or not out.prog.deposits.is_empty()
	var corp_active: bool = not out.corp.miners.is_empty() or not out.corp.ai_models.is_empty() or not out.corp.products.is_empty() or int(out.corp.earned_mining) > 0 or int(out.corp.earned_ai) > 0 or int(out.corp.earned_products) > 0
	var advanced_econ: bool = int(out.power.get("billed_cents",0)) > 0 or bool(out.power.get("migrated_v4", false)) or prod_active or auto_active or prog_active or corp_active
	if not advanced_econ and out.ledger.size()<500 and out.cash!=balance:
		return {}
	# Check lifetime purchases against remaining inventory plus all delivered components.
	if not projection and not advanced_econ and not conserved(out,seen.size()):
		return {}
	return out

static func conserved(state: Dictionary, unique_count: int) -> bool:
	for n: int in state.biz.sold.values():
		unique_count += n
	if state.next!=unique_count+1:
		return false
	var value: int = state.cash-state.dc.earned+(Catalog.setting("dc_unlock_cents") if state.dc.open else 0)
	var counts: Dictionary = state.biz.sold.duplicate()
	var jobs: Dictionary = state.biz.jobs.duplicate()
	for id: String in jobs:
		value -= jobs[id]*Bench.order(id).reward_cents
	var locations: Array = state.bags.values()
	locations.append(state.store)
	for b: Dictionary in state.biz.tables.values():
		if b.order!="repair":
			locations.append(b.parts.values())
	for items: Dictionary in state.biz.packed.values():
		locations.append(items.values())
	for container: Array in locations:
		for item: Variant in container:
			if item:
				counts[item.def_id] = counts.get(item.def_id,0)+item.qty
	for p: Dictionary in state.placed.values():
		counts[p.def_id] = counts.get(p.def_id,0)+1
	if state.dc.servers:
		counts[DC.SHELL] = counts.get(DC.SHELL,0)+state.dc.servers.size()
	for id: String in counts:
		value += Catalog.get_def(id).buy_cents*counts[id]
	if value!=Catalog.setting("starting_cash_cents"):
		return false
	for record: Array in state.ledger:
		if not state.bags.has(record[1]):
			return false
		if record[4]<0:
			if jobs.get(record[2],0)<=0:
				return false
			jobs[record[2]] -= 1
			continue
		if counts.get(record[2],0)<record[3]:
			return false
		counts[record[2]] -= record[3]
	return true

static func datacenter(raw: Variant, out: Dictionary, seen: Dictionary, tick: int) -> bool:
	if not raw is Dictionary or raw.size()!=8 or not raw.get("servers") is Dictionary or not raw.get("cables") is Dictionary:
		return false
	if not Catalog.whole(raw.get("serial"),1,1000000000) or not Catalog.whole(raw.get("earned"),0,9007199254740991):
		return false
	var dc := DC.initial()
	out.dc = dc
	for k: String in ["started","routed","open"]:
		if not raw.get(k) is bool:
			return false
		dc[k] = raw[k]
	if not dc.open and raw!=DC.initial():
		# Numeric types differ between JSON and the live projection.
		if raw.started or raw.routed or raw.earned!=0 or raw.servers or raw.cables or raw.serial!=1:
			return false
	if dc.routed and not dc.started or raw.earned and not dc.routed:
		return false
	dc.serial = int(raw.serial)
	dc.earned = int(raw.earned)
	if not raw.get("history") is Array or raw.history.size()>60:
		return false
	var last := -1
	var total := 0
	for entry: Variant in raw.history:
		if not entry is Array or entry.size()!=2 or not Catalog.whole(entry[0],last+1,floori(tick/10.0)) or not Catalog.whole(entry[1],1,dc.earned):
			return false
		last = int(entry[0])
		total += int(entry[1])
		dc.history.append([last,int(entry[1])])
	if total>dc.earned or (dc.earned>0 and not total):
		return false
	var paid := 0
	for id: Variant in raw.servers:
		var b: Variant = raw.servers[id]
		if not unique(id,seen,out.next) or not b is Dictionary or b.size()!=4 or not b.get("rack") is String or not b.get("on") is bool:
			return false
		if b.on and not dc.started or not Catalog.whole(b.get("u"),1,23) or not DC.fits(out,b.rack,int(b.u)):
			return false
		if not b.get("jobs") is Dictionary or b.jobs.size()>2:
			return false
		var node := {"rack":b.rack,"on":b.on,"u":int(b.u),"jobs":{}}
		dc.servers[id] = node
		for key: Variant in b.jobs:
			var j: Variant = b.jobs[key]
			if not key is String or not Catalog.profiles().has(key) or not j is Dictionary or j.size()!=2:
				return false
			if not Catalog.whole(j.get("carry"),0,51000000) or not Catalog.whole(j.get("paid"),0,dc.earned):
				return false
			node.jobs[key] = {"carry":int(j.carry),"paid":int(j.paid)}
			paid += int(j.paid)
	if paid>dc.earned:
		return false
	for key: Variant in raw.cables:
		if not key is String or key.length()>11:
			return false
		var n: int = key.substr(1).to_int()
		var c: Variant = raw.cables[key]
		if key!="l%d"%n or n<1 or n>=dc.serial or not c is Array or c.size()!=4 or not Catalog.whole(c[1],1,8) or not Catalog.whole(c[3],1,8):
			return false
		var line := [c[0],int(c[1]),c[2],int(c[3])]
		if DC.check_line(out,line)!="OK":
			return false
		dc.cables[key] = line
	return true

static func business(raw: Variant, out: Dictionary, seen: Dictionary, tick: int, projection: bool) -> bool:
	if not raw is Dictionary or raw.size()!=5 or not Catalog.whole(raw.get("rp"),0,1000):
		return false
	for field: String in ["jobs","sold","tables","packed"]:
		if not raw.get(field) is Dictionary:
			return false
	var biz := Bench.initial()
	out.biz = biz
	var completed := 0
	for field: String in ["jobs","sold","tables","packed"]:
		for k: Variant in raw[field]:
			if not k is String:
				return false
	for key: String in raw.jobs:
		var order := Bench.order(key)
		if not order or not Catalog.whole(raw.jobs[key],1,100000000):
			return false
		biz.jobs[key] = int(raw.jobs[key])
		biz.rp += order.first_rp
		if key!="repair":
			completed += biz.jobs[key]
	if out.dc.open and biz.rp!=5:
		return false
	biz.rp += (5 if out.dc.started else 0)+(5 if out.dc.routed else 0)+(10 if out.prod.get("milestone_5prod",false) else 0)+(40 if out.auto.get("milestone_auto",false) else 0)
	if out.prog.milestones.get("four_servers_sla_1800s", false):
		biz.rp += 35
	if out.prog.milestones.get("advanced_contract", false):
		biz.rp += 50
	if out.prog.milestones.get("first_extraction", false):
		biz.rp += 25
	if biz.rp!=int(raw.rp):
		return false
	var kinds := {}
	for id: String in raw.sold:
		if not (Catalog.available(id) or out.dc.open and Catalog.known(id)) or not Catalog.whole(raw.sold[id],1,1000000000):
			return false
		var kind: String = Catalog.get_def(id).kind
		if not H.slot_for({},kind):
			return false
		biz.sold[id] = int(raw.sold[id])
		kinds[kind] = kinds.get(kind,0)+biz.sold[id]
	for kind: String in H.REQUIRED:
		var n: int = kinds.get(kind,0)
		if n<completed or n>completed*(4 if kind in ["ram","storage"] else 1):
			return false
	if kinds.get("gpu",0)>completed:
		return false
	var shells := {}
	for bag: Array in out.bags.values()+[out.store]:
		for stack: Variant in bag:
			if stack:
				shells[stack.uid] = stack
	for uid: String in out.placed:
		shells[uid] = out.placed[uid]
	for uid: String in out.dc.servers:
		if not raw.packed.has(uid):
			return false
		shells[uid] = {"def_id":DC.SHELL}
	for uid: String in raw.packed:
		if not shells.has(uid) or Catalog.get_def(shells[uid].def_id).kind!="case":
			return false
		var items: Variant = raw.packed[uid]
		if not items is Dictionary or not items or items.has("case") or not read_parts(items,out,seen):
			return false
		var p := H.definitions(items)
		p.case = Catalog.get_def(shells[uid].def_id)
		if H.errors(p,shells[uid].def_id==DC.SHELL):
			return false
		biz.packed[uid] = items.duplicate(true)
	for key: String in raw.tables:
		if key!="main" and out.placed.get(key,{}).get("def_id")!="workbench_basic":
			return false
		var b: Variant = raw.tables[key]
		if not b is Dictionary or b.size()!=6 or not b.get("parts") is Dictionary or not b.get("fault") is bool:
			return false
		if not b.get("order") is String or (b.order!="" and not Bench.order(b.order)):
			return false
		if b.get("owner") not in ["","p1","p2"] or not Catalog.whole(b.get("expires"),0,tick+Bench.LEASE):
			return false
		if not Catalog.whole(b.get("due"),-1,tick+100) or (b.due>0 and b.due<=tick):
			return false
		if b.order=="repair":
			var expected := Bench.client_parts(key)
			expected.ram1.health = 0
			if not b.fault:
				expected.ram1.uid = "advance_"+key
				expected.ram1.health = 1
			elif not b.parts.has("ram1"):
				expected.erase("ram1")
			for item: Variant in b.parts.values():
				if not item is Dictionary or not Catalog.whole(item.get("qty"),1,1) or not Catalog.whole(item.get("health"),0,1):
					return false
				item.health = int(item.health)
				item.qty = 1
			if b.parts!=expected or (b.fault and b.due!=0):
				return false
		elif b.fault or not read_parts(b.parts,out,seen):
			return false
		if H.errors(H.definitions(b.parts),b.due!=0):
			return false
		var copy: Dictionary = b.duplicate(true)
		copy.due = int(b.due)
		copy.expires = int(b.expires)
		biz.tables[key] = copy
		if not projection:
			Bench.release(biz,key)
	return true

static func read_parts(items: Dictionary, out: Dictionary, seen: Dictionary) -> bool:
	for slot: Variant in items:
		var item: Variant = items[slot]
		if slot not in H.SLOTS or not item is Dictionary or item.size()!=3 or not Catalog.whole(item.get("qty"),1,1):
			return false
		if not item.get("def_id") is String or not (Catalog.available(item.def_id) or out.dc.open and Catalog.known(item.def_id)) or not unique(item.get("uid"),seen,out.next):
			return false
		item.qty = 1
		if Catalog.get_def(item.def_id).kind!=slot.rstrip("1234"):
			return false
	return true

static func unique(uid: Variant, seen: Dictionary, next: int) -> bool:
	if not uid is String or uid.length()>11 or not uid.begins_with("e") or seen.has(uid):
		return false
	var serial: int = uid.substr(1).to_int()
	if serial<=0 or serial>=next or uid!="e%d"%serial:
		return false
	seen[uid] = true
	return true

static func read_container(raw: Variant, size: int, dest: Array, seen: Dictionary, next: int, unlocked: bool) -> bool:
	if not raw is Array or raw.size()!=size:
		return false
	for stack: Variant in raw:
		if stack==null:
			dest.append(null)
			continue
		if not stack is Dictionary or stack.size()!=3 or not stack.get("def_id") is String or not stack.get("uid") is String or not (Catalog.available(stack.def_id) or unlocked and Catalog.known(stack.def_id)):
			return false
		var limit: int = Catalog.get_def(stack.def_id).stack_limit
		if not Catalog.whole(stack.get("qty"),1,limit):
			return false
		if limit==1:
			if not unique(stack.uid,seen,next):
				return false
		elif stack.uid!=stack.def_id:
			return false
		dest.append({"def_id":stack.def_id,"uid":stack.uid,"qty":int(stack.qty)})
	return true

static func cables3d(raw: Variant, out: Dictionary) -> bool:
	if not raw is Dictionary or raw.size()!=2 or not Catalog.whole(raw.get("serial"),1,1000000000) or not raw.get("routes") is Dictionary or raw.routes.size()>512:
		return false
	out.cables3d.serial = int(raw.serial)
	for key: Variant in raw.routes:
		if not key is String or key.length()>11 or not key.begins_with("c"):
			return false
		var n: int = key.substr(1).to_int()
		if key!="c%d"%n or n<1 or n>=out.cables3d.serial:
			return false
		var r: Variant = raw.routes[key]
		if not r is Dictionary or r.size()!=8 or not r.get("kind") is String or not r.get("a") is String or not r.get("b") is String:
			return false
		if not Catalog.whole(r.get("ap"),1,16) or not Catalog.whole(r.get("bp"),1,16) or not (r.get("gauge") is float or r.get("gauge") is int):
			return false
		var g := float(r.gauge)
		var chk := Cabling.check_route(out,r.kind,r.a,int(r.ap),r.b,int(r.bp),g,r.get("points"))
		if not chk.ok:
			return false
		out.cables3d.routes[key] = {
			"kind": r.kind,
			"a": r.a, "ap": int(r.ap),
			"b": r.b, "bp": int(r.bp),
			"gauge": g,
			"points": chk.points,
			"length_m": chk.length_m
		}
	return true

static func power_state(raw: Variant, out: Dictionary) -> bool:
	if raw == null:
		return true
	if not raw is Dictionary:
		return false
	var pw := Power.initial()
	pw.enforce = bool(raw.get("enforce", true))
	if raw.get("migrated_v4", false):
		pw["migrated_v4"] = true
	if not Catalog.whole(raw.get("bill_micro", 0), 0, 1000000000000) or not Catalog.whole(raw.get("billed_cents", 0), 0, 1000000000000):
		return false
	pw.bill_micro = int(raw.get("bill_micro", 0))
	pw.billed_cents = int(raw.get("billed_cents", 0))
	var ej: Variant = raw.get("energy_j", 0.0)
	if not (ej is float or ej is int) or not is_finite(ej) or float(ej) < 0.0:
		return false
	pw.energy_j = float(ej)
	for k: String in ["batteries", "generators", "breakers", "fuses", "relays", "meters"]:
		var d: Variant = raw.get(k, {})
		if not d is Dictionary:
			return false
		pw[k] = d.duplicate(true)
	out.power = pw
	return true

static func thermal_state(raw: Variant, out: Dictionary) -> bool:
	if raw == null:
		return true
	if not raw is Dictionary:
		return false
	var th := Thermal.initial()
	var amb: Variant = raw.get("ambient_c", Thermal.BASE_AMBIENT)
	if not (amb is float or amb is int) or not is_finite(amb) or float(amb) < 10.0 or float(amb) > 100.0:
		return false
	th.ambient_c = float(amb)
	for k: String in ["temps", "overheated", "health"]:
		var d: Variant = raw.get(k, {})
		if not d is Dictionary:
			return false
		th[k] = d.duplicate(true)
	out.thermal = th
	return true

static func prod_state(raw: Variant, out: Dictionary) -> bool:
	if raw == null:
		return true
	if not raw is Dictionary:
		return false
	var pr := Production.initial()
	pr.milestone_5prod = bool(raw.get("milestone_5prod", false))
	pr.circuit_serial = int(raw.get("circuit_serial", 1))
	if pr.circuit_serial < 1:
		return false
	for k: String in ["machines", "produced_types", "circuits"]:
		var d: Variant = raw.get(k, {})
		if not d is Dictionary:
			return false
		pr[k] = d.duplicate(true)
	for uid: String in pr.machines:
		var m: Dictionary = pr.machines[uid]
		m.progress_s = snappedf(float(m.get("progress_s", 0.0)), 0.001)
		for bk: String in ["inputs", "reserved", "outputs"]:
			var clean := {}
			for ik: String in m.get(bk, {}):
				clean[ik] = int(m[bk][ik])
			m[bk] = clean
	out.prod = pr
	return true

static func auto_state(raw: Variant, out: Dictionary) -> bool:
	if raw == null:
		return true
	if not raw is Dictionary:
		return false
	var au := Logistics.initial()
	au.edge_serial = int(raw.get("edge_serial", 1))
	au.moved_total = int(raw.get("moved_total", 0))
	au.milestone_auto = bool(raw.get("milestone_auto", false))
	if au.edge_serial < 1 or au.moved_total < 0:
		return false
	for k: String in ["edges", "buffers", "rr_index", "rules", "rule_state", "robot_jobs"]:
		var d: Variant = raw.get(k, {})
		if not d is Dictionary:
			return false
		au[k] = d.duplicate(true)
	for uid: String in au.buffers:
		var clean := {}
		for ik: String in au.buffers[uid]:
			clean[ik] = int(au.buffers[uid][ik])
		au.buffers[uid] = clean
	out.auto = au
	return true

static func prog_state(raw: Variant, out: Dictionary) -> bool:
	if raw == null:
		return true
	if not raw is Dictionary:
		return false
	var pr := Research.initial()
	pr.tier = int(raw.get("tier", 1))
	if pr.tier < 1 or pr.tier > 5:
		return false
	pr.sla_streak_s = snappedf(float(raw.get("sla_streak_s", 0.0)), 0.1)
	pr.adv_streak_s = snappedf(float(raw.get("adv_streak_s", 0.0)), 0.1)
	pr.rescue_used = bool(raw.get("rescue_used", false))
	pr.surplus_sold_cents = int(raw.get("surplus_sold_cents", 0))
	var pl: Variant = raw.get("plots", ["garage"])
	if not pl is Array or pl.is_empty():
		return false
	pr.plots = pl.duplicate()
	for k: String in ["milestones", "final_contract", "deposits"]:
		var d: Variant = raw.get(k, pr[k])
		if not d is Dictionary:
			return false
		pr[k] = d.duplicate(true)
	pr.final_contract.reward_cents = int(pr.final_contract.get("reward_cents", 2500000))
	pr.final_contract.streak_s = snappedf(float(pr.final_contract.get("streak_s", 0.0)), 0.1)
	pr.final_contract.target_s = snappedf(float(pr.final_contract.get("target_s", 900.0)), 0.1)
	for did: String in pr.deposits:
		pr.deposits[did].reserve = int(pr.deposits[did].get("reserve", 0))
		pr.deposits[did].progress = snappedf(float(pr.deposits[did].get("progress", 0.0)), 0.001)
	out.prog = pr
	return true

static func corp_state(raw: Variant, out: Dictionary) -> bool:
	if raw == null:
		return true
	if not raw is Dictionary:
		return false
	var cp := Corp.initial()
	for ik: String in ["ai_serial", "prod_serial", "earned_mining", "earned_ai", "earned_products", "carry_ai", "carry_prod"]:
		cp[ik] = int(raw.get(ik, cp[ik]))
	if cp.ai_serial < 1 or cp.prod_serial < 1:
		return false
	for dk: String in ["coins", "miners", "ai_models", "products"]:
		var d: Variant = raw.get(dk, cp[dk])
		if not d is Dictionary:
			return false
		cp[dk] = d.duplicate(true)
	for ck: String in cp.coins:
		cp.coins[ck] = snappedf(float(cp.coins[ck]), 0.0001)
	for mid: String in cp.ai_models:
		cp.ai_models[mid].users = int(cp.ai_models[mid].get("users", 0))
		cp.ai_models[mid].progress = snappedf(float(cp.ai_models[mid].get("progress", 0.0)), 0.001)
		cp.ai_models[mid].quality = snappedf(float(cp.ai_models[mid].get("quality", 0.7)), 0.01)
		cp.ai_models[mid].tokens_s = snappedf(float(cp.ai_models[mid].get("tokens_s", 0.0)), 0.1)
	for pid: String in cp.products:
		cp.products[pid].progress = snappedf(float(cp.products[pid].get("progress", 0.0)), 0.001)
		cp.products[pid].qa = snappedf(float(cp.products[pid].get("qa", 0.0)), 0.001)
		cp.products[pid].interest = snappedf(float(cp.products[pid].get("interest", 0.5)), 0.001)
	out.corp = cp
	return true
