extends RefCounted

const DC = preload("res://game/domain/datacenter.gd")
const Cabling = preload("res://game/sim/cabling.gd")
const Power = preload("res://game/sim/power.gd")
const Thermal = preload("res://game/sim/thermal.gd")
const Repair = preload("res://game/domain/repair.gd")
const Production = preload("res://game/sim/production.gd")
const Circuit = preload("res://game/sim/circuit.gd")
const Logistics = preload("res://game/sim/logistics.gd")
const Automation = preload("res://game/sim/automation.gd")
const Research = preload("res://game/domain/research.gd")
const Extraction = preload("res://game/sim/extraction.gd")
const Corp = preload("res://game/sim/corporation.gd")
const Bench = preload("res://game/domain/bench.gd")
const Grid = preload("res://game/domain/grid.gd")
const Catalog = preload("res://game/domain/catalog.gd")
const TERMINAL := Vector3(1.2,1,-2.65)
const DELIVERY := Vector3(-1.2,1,-2.65)

static func slots(count: int) -> Array:
	var result := []
	result.resize(count)
	return result

static func initial() -> Dictionary:
	return {"dc":DC.initial(),"cables3d":Cabling.initial(),"power":Power.initial(),"thermal":Thermal.initial(),"prod":Production.initial(),"auto":Logistics.initial(),"prog":Research.initial(),"corp":Corp.initial(),"biz":Bench.initial(),"cash":Catalog.setting("starting_cash_cents"),"ledger":[],"next":1,
		"store":slots(Catalog.setting("crate_slots")),"bags":{},"placed":{},"links":[]}

static func _remove_blocked(state: Dictionary, uid: String) -> bool:
	if DC.protected(state, uid) or Cabling.has_routes(state, uid):
		return true
	if state.has("prod") and state.prod.machines.has(uid):
		var m: Dictionary = state.prod.machines[uid]
		if not m.inputs.is_empty() or not m.reserved.is_empty() or not m.outputs.is_empty():
			return true
	if state.has("auto"):
		if not state.auto.buffers.get(uid, {}).is_empty():
			return true
		for e: Dictionary in state.auto.edges.values():
			if e.src == uid or e.dst == uid:
				return true
	if state.has("prog"):
		for dep: Dictionary in state.prog.deposits.values():
			if dep.get("extractor", "") == uid:
				return true
	return false

static func near_store(state: Dictionary, pos: Vector3) -> bool:
	for p: Dictionary in state.placed.values():
		if p.def_id=="storage_crate" and Grid.center(p).distance_to(pos)<=3:
			return true
	return pos.distance_to(DELIVERY)<=3 or pos.distance_to(TERMINAL)<=3

static func apply(state: Dictionary, kind: String, data: Dictionary, actor: String, pos: Vector3, tick: int, players: Dictionary) -> String:
	if kind in Cabling.COMMANDS:
		return Cabling.apply(state,kind,data,pos)
	if kind in Power.COMMANDS:
		return Power.apply(state,kind,data,actor,pos)
	if kind in Thermal.COMMANDS:
		return Thermal.apply(state,kind,data,pos)
	if kind in Repair.COMMANDS:
		return Repair.apply(state,kind,data,actor,pos)
	if kind in Production.COMMANDS:
		return Production.apply(state,kind,data,actor,pos,max_tier(state))
	if kind in Circuit.COMMANDS:
		return Circuit.apply(state,kind,data,actor,pos)
	if kind in Logistics.COMMANDS:
		return Logistics.apply(state,kind,data,actor,pos)
	if kind in Automation.COMMANDS:
		return Automation.apply(state,kind,data,pos)
	if kind in Research.COMMANDS:
		return Research.apply(state,kind,data,actor)
	if kind in Extraction.COMMANDS:
		return Extraction.apply(state,kind,data)
	if kind in Corp.COMMANDS:
		return Corp.apply(state,kind,data,tick,max_tier(state))
	if kind in DC.COMMANDS:
		return DC.apply(state,kind,data,actor,pos,tick)
	if kind=="remove_entity" and data.get("item") is String and _remove_blocked(state,data.item):
		return "BUSY"
	if kind in ["connect_ports","disconnect_ports"]:
		for key: String in ["a","b"]:
			if state.placed.get(data.get(key),{}).get("def_id") in DC.INFRA:
				return "dc_use_panel"
	if kind in ["buy_server","buy_infra"]:
		if not state.dc.open or data:
			return "dc_locked"
		if pos.distance_to(TERMINAL)>3:
			return "OUT_OF_RANGE"
		for id: String in (DC.kit() if kind=="buy_server" else DC.INFRA):
			var result := buy(state,{"def_id":id,"qty":1},actor,tick)
			if result!="OK":
				return result
		return "OK"
	if kind in Bench.COMMANDS:
		return Bench.apply(state,kind,data,actor,pos,tick)
	if kind=="remove_entity" and state.biz.tables.has(data.get("item")):
		return "BUSY"
	match kind:
		"buy_kit":
			if pos.distance_to(TERMINAL)>3:
				return "OUT_OF_RANGE"
			if data.size()!=1 or not data.get("order") is String or not Catalog.orders().has(data.order):
				return "INVALID"
			for id: String in Catalog.orders()[data.order].reference_build:
				var code := buy(state,{"def_id":id,"qty":1},actor,tick)
				if code!="OK":
					return code
			return "OK"
		"buy":
			if pos.distance_to(TERMINAL)>3:
				return "OUT_OF_RANGE"
			return buy(state,data,actor,tick)
		"move_item":
			return move_item(state,data,actor,pos)
	return Grid.apply(state,kind,data,actor,pos,players)

static func quantity(n: Variant) -> bool:
	return n is int and n>0 and n<=99

static func max_tier(state: Dictionary) -> int:
	var t := 1
	if state.dc.open:
		t = maxi(t, 2)
	if state.has("prog"):
		t = maxi(t, int(state.prog.get("tier", 1)))
	return t

static func buy(state: Dictionary, data: Dictionary, actor: String, tick: int) -> String:
	if data.size()!=2 or not data.get("def_id") is String or not quantity(data.get("qty")):
		return "INVALID"
	if not Catalog.available_tier(data.def_id, max_tier(state)):
		return "UNKNOWN_ENTITY"
	var item := Catalog.get_def(data.def_id)
	var price: int = item.buy_cents*data.qty
	if state.cash<price:
		return "INSUFFICIENT_FUNDS"
	# Mutate only the transaction copy. Fill partial stacks before empty cells.
	var left: int = data.qty
	for stack: Variant in state.store:
		if stack and stack.def_id==item.id:
			var add := mini(item.stack_limit-stack.qty,left)
			stack.qty += add
			left -= add
	for i in state.store.size():
		if left==0:
			break
		if state.store[i]!=null:
			continue
		var amount := mini(left,item.stack_limit)
		var uid: String = item.id
		if item.stack_limit==1:
			uid = "e%d" % state.next
			state.next += 1
		state.store[i] = {"def_id":item.id,"uid":uid,"qty":amount}
		left -= amount
	if left:
		return "NO_SPACE"
	state.cash -= price
	state.ledger.append([tick,actor,item.id,data.qty,price])
	if state.ledger.size()>500:
		state.ledger.pop_front()
	return "OK"

static func index_ok(i: Variant, container: Array) -> bool:
	return i is int and i>=0 and i<container.size()

static func move_item(state: Dictionary, d: Dictionary, actor: String, pos: Vector3) -> String:
	if d.size()!=6 or d.get("src") not in ["bag","store"] or d.get("dst") not in ["bag","store"] or not quantity(d.get("qty")) or not d.get("item") is String:
		return "INVALID"
	if "store" in [d.src,d.dst] and not near_store(state,pos):
		return "OUT_OF_RANGE"
	var src: Array = state.store if d.src=="store" else state.bags[actor]
	var dst: Array = state.store if d.dst=="store" else state.bags[actor]
	if not index_ok(d.get("from"),src) or not index_ok(d.get("to"),dst) or (d.src==d.dst and d.from==d.to):
		return "INVALID"
	var stack: Variant = src[d.from]
	if not stack or stack.uid!=d.item or stack.qty<d.qty:
		return "STALE"
	var other: Variant = dst[d.to]
	if other:
		if other.def_id!=stack.def_id or other.qty+d.qty>Catalog.get_def(stack.def_id).stack_limit:
			return "NO_SPACE"
		other.qty += d.qty
	else:
		dst[d.to] = stack.duplicate()
		dst[d.to].qty = d.qty
	stack.qty -= d.qty
	if stack.qty==0:
		src[d.from] = null
	return "OK"
