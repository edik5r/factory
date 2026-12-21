extends RefCounted

const Flow = preload("res://game/domain/flow.gd")
const Cabling = preload("res://game/sim/cabling.gd")
const Cat = Flow.Cat
const Grid = preload("res://game/domain/grid.gd")
const INFRA := ["rack_12u","switch_1g","gateway_100"]
const SWITCH_TYPES := ["switch_1g","router_core","nic_10g","junction_net"]
const RACK_TYPES := ["rack_12u","rack_24u"]
const SHELL := "server_case_2u"
const COMMANDS := ["unlock_dc","mount","unmount","patch","unpatch","start_server","stop_server","assign_workload","cancel_workload"]
const MICRO := 1000000

static func initial() -> Dictionary:
	return {"open":false,"started":false,"routed":false,"earned":0,"servers":{},"cables":{},"serial":1,"history":[]}

static func kit() -> Array:
	var items: Array = Cat.orders().c_gaming_basic.reference_build
	items[0] = SHELL
	items[items.find("ssd_flux_512")] = "ssd_flux_1024"
	return items

static func price(items: Array) -> int:
	var total := 0
	for id: String in items:
		total += Cat.get_def(id).buy_cents
	return total

static func port_count(s: Dictionary, id: String) -> int:
	if s.dc.servers.has(id):
		return 1
	if not s.placed.has(id):
		return 0
	return int(Cat.get_def(s.placed[id].def_id).stats.get("ports",0))

static func base(s: Dictionary, id: String) -> String:
	return s.dc.servers[id].rack if s.dc.servers.has(id) else id

static func near(s: Dictionary, id: String, pos: Vector3) -> bool:
	var key := base(s,id)
	return s.placed.has(key) and Grid.center(s.placed[key]).distance_to(pos)<=8.0

static func edge_at(dc: Dictionary, id: String, port: int=0) -> String:
	for key: String in dc.cables:
		var c: Array = dc.cables[key]
		if (c[0]==id and (not port or c[1]==port)) or (c[2]==id and (not port or c[3]==port)):
			return key
	return ""

static func check_line(s: Dictionary, c: Array) -> String:
	if c.size()!=4 or not c[0] is String or not c[2] is String or c[0]==c[2]:
		return "INVALID"
	for i in [0,2]:
		if not c[i+1] is int or c[i+1]<1 or c[i+1]>port_count(s,c[i]):
			return "INVALID"
		if edge_at(s.dc,c[i],c[i+1]):
			return "OCCUPIED"
	if s.placed.get(c[0],{}).get("def_id") not in SWITCH_TYPES and s.placed.get(c[2],{}).get("def_id") not in SWITCH_TYPES:
		return "dc_need_switch"
	return "OK"

static func fits(s: Dictionary, rack: String, u: int) -> bool:
	var def_id: String = String(s.placed.get(rack,{}).get("def_id",""))
	if def_id not in RACK_TYPES:
		return false
	var cap_u: int = int(Cat.get_def(def_id).stats.get("capacity_u",12))
	if u<1 or u>cap_u-1:
		return false
	for node: Dictionary in s.dc.servers.values():
		if node.rack==rack and absi(node.u-u)<2:
			return false
	return true

static func protected(s: Dictionary, id: String) -> bool:
	if edge_at(s.dc,id):
		return true
	for node: Dictionary in s.dc.servers.values():
		if node.rack==id:
			return true
	return false

static func apply(s: Dictionary, kind: String, d: Dictionary, actor: String, pos: Vector3, tick: int) -> String:
	var dc: Dictionary = s.dc
	if kind=="unlock_dc":
		if d or dc.open or s.biz.rp<5 or not s.biz.jobs.has_all(Cat.orders().keys()):
			return "dc_locked"
		if s.cash<Cat.setting("dc_unlock_cents"):
			return "INSUFFICIENT_FUNDS"
		s.cash -= Cat.setting("dc_unlock_cents")
		dc.open = true
		if s.has("prog"):
			s.prog.tier = maxi(int(s.prog.get("tier",1)), 2)
		return "OK"
	if not dc.open:
		return "dc_locked"
	var bag: Array = s.bags[actor]
	match kind:
		"mount":
			if d.size()!=3 or not d.get("item") is String or not d.get("rack") is String or not d.get("u") is int:
				return "INVALID"
			if not fits(s,d.rack,d.u):
				return "OCCUPIED"
			if not near(s,d.rack,pos):
				return "OUT_OF_RANGE"
			for i in bag.size():
				if bag[i] and bag[i].uid==d.item and bag[i].def_id==SHELL:
					if not s.biz.packed.has(d.item):
						return "NOT_READY"
					dc.servers[d.item] = {"rack":d.rack,"u":d.u,"on":false,"jobs":{}}
					bag[i] = null
					return "OK"
			return "STALE"
		"patch":
			if d.size()!=4:
				return "INVALID"
			var c := [d.get("a"),d.get("ap"),d.get("b"),d.get("bp")]
			var reason := check_line(s,c)
			if reason!="OK":
				return reason
			if not near(s,c[0],pos) or not near(s,c[2],pos):
				return "OUT_OF_RANGE"
			dc.cables["l%d"%dc.serial] = c
			dc.serial += 1
			return "OK"
		"unpatch":
			if d.size()!=1 or not d.get("edge") is String or not dc.cables.has(d.edge):
				return "STALE"
			var c: Array = dc.cables[d.edge]
			if not near(s,c[0],pos) and not near(s,c[2],pos):
				return "OUT_OF_RANGE"
			dc.cables.erase(d.edge)
			return "OK"
	if not d.get("server") is String or not dc.servers.has(d.server):
		return "UNKNOWN_ENTITY"
	var node: Dictionary = dc.servers[d.server]
	if kind in ["assign_workload","cancel_workload"]:
		if d.size()!=2 or not d.get("profile") is String or not Cat.profiles().has(d.profile):
			return "INVALID"
		if kind=="assign_workload":
			if node.jobs.size()>=2 or node.jobs.has(d.profile):
				return "BUSY"
			node.jobs[d.profile] = {"carry":0,"paid":0}
		else:
			if not node.jobs.has(d.profile):
				return "STALE"
			pay(s,node.jobs[d.profile],tick)
			node.jobs.erase(d.profile)
		return "OK"
	if d.size()!=1:
		return "INVALID"
	match kind:
		"unmount":
			if not near(s,d.server,pos):
				return "OUT_OF_RANGE"
			if node.on or node.jobs or edge_at(dc,d.server) or Cabling.has_routes(s,d.server):
				return "BUSY"
			var i := bag.find(null)
			if i<0:
				return "NO_SPACE"
			bag[i] = {"uid":d.server,"def_id":SHELL,"qty":1}
			dc.servers.erase(d.server)
			if s.has("corp"):
				s.corp.miners.erase(d.server)
				for m: Dictionary in s.corp.ai_models.values():
					m.servers.erase(d.server)
				for pr: Dictionary in s.corp.products.values():
					pr.servers.erase(d.server)
		"start_server":
			if node.on or not Flow.solve(s).nodes[d.server].route.path:
				return "NOT_READY"
			node.on = true
			if not dc.started:
				dc.started = true
				s.biz.rp += 5
		"stop_server":
			if not node.on:
				return "NOT_READY"
			node.on = false
		_:
			return "INVALID"
	return "OK"

static func pay(s: Dictionary, job: Dictionary, tick: int) -> void:
	var amount := mini(floori(float(job.carry)/MICRO),1000000000000-s.cash)
	if amount<=0:
		return
	job.carry -= amount*MICRO
	job.paid += amount
	s.dc.earned += amount
	s.cash += amount
	var history: Array = s.dc.history
	var second := floori(tick/10.0)
	if history and history.back()[0]==second:
		history.back()[1] += amount
	else:
		history.append([second,amount])
		if history.size()>60:
			history.pop_front()

static func advance(s: Dictionary, live: Dictionary, tick: int) -> bool:
	var changed := false
	for id: String in live.nodes:
		var node: Dictionary = live.nodes[id]
		for key: String in node.tasks:
			var job: Dictionary = s.dc.servers[id].jobs[key]
			var cents: float = node.tasks[key].cps
			if cents>0 and s.cash<1000000000000:
				job.carry += roundi(cents*MICRO/10.0)
				if not s.dc.routed:
					s.dc.routed = true
					s.biz.rp += 5
					changed = true
			if tick%10==0 and job.carry>=MICRO:
				pay(s,job,tick)
				changed = true
	return changed
