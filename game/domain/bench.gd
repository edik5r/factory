extends RefCounted

const H = preload("res://game/domain/hardware.gd")
const Cat = preload("res://game/domain/catalog.gd")
const Grid = preload("res://game/domain/grid.gd")
const COMMANDS := ["claim_bench","release_bench","install_part","remove_part","pack_pc","start_test","accept_contract","cancel_contract","deliver_pc"]
const OFFICE := "c_office_basic"
const LEASE := 600

static func initial() -> Dictionary:
	return {"tables":{},"packed":{},"sold":{},"jobs":{},"rp":0}

static func empty() -> Dictionary:
	return {"owner":"","expires":0,"parts":{},"order":"","due":0,"fault":false}

static func order(id: String) -> Dictionary:
	var o: Dictionary = Cat.orders().get(OFFICE if id=="repair" else id,{})
	if id=="repair":
		o.id = id
		o.reward_cents = Cat.setting("repair_fee_cents")
		o.first_rp = 0
	return o

static func release(biz: Dictionary, key: String) -> void:
	var b: Dictionary = biz.tables[key]
	b.owner = ""
	b.expires = 0
	if not b.parts and not b.order:
		biz.tables.erase(key)

static func advance(biz: Dictionary, tick: int, disconnected: String="") -> bool:
	var changed := false
	for key: String in biz.tables.keys():
		var b: Dictionary = biz.tables[key]
		if b.due>0 and b.due<=tick:
			b.due = -1
			changed = true
		if b.owner!="" and (b.expires<=tick or b.owner==disconnected):
			release(biz,key)
			changed = true
	return changed

static func apply(s: Dictionary, kind: String, d: Dictionary, actor: String, pos: Vector3, tick: int) -> String:
	if not d.get("bench") is String:
		return "INVALID"
	var key: String = d.bench
	var target := Vector3(0,1,-2.65)
	if key!="main":
		if s.placed.get(key,{}).get("def_id")!="workbench_basic":
			return "UNKNOWN_ENTITY"
		target = Grid.center(s.placed[key])
	if pos.distance_to(target)>3:
		return "OUT_OF_RANGE"
	var biz: Dictionary = s.biz
	var b: Dictionary = biz.tables.get(key,empty())
	if b.owner!="" and b.owner!=actor:
		return "BUSY"
	if kind!="claim_bench" and b.owner!=actor:
		return "UNAUTHORIZED"
	b.owner = actor
	b.expires = tick+LEASE
	biz.tables[key] = b
	if kind=="install_part":
		if d.size()!=3 or not d.get("item") is String or not d.get("slot") is String:
			return "INVALID"
		return install(biz,b,s.bags[actor],d.item,d.slot,key)
	if kind=="remove_part":
		if d.size()!=2 or not d.get("slot") is String or not b.parts.has(d.slot):
			return "INVALID"
		return detach(b,s.bags[actor],d.slot)
	if kind=="accept_contract":
		if d.size()!=2 or not d.get("order") is String or not order(d.order):
			return "INVALID"
		if b.order or b.due>0 or (d.order=="repair" and b.parts):
			return "BUSY"
		b.order = d.order
		if b.order=="repair":
			b.parts = client_parts(key)
			b.parts.ram1.health = 0
			b.fault = true
		return "OK"
	if d.size()!=1:
		return "INVALID"
	match kind:
		"claim_bench":
			pass
		"release_bench":
			release(biz,key)
		"pack_pc":
			var slot: int = s.bags[actor].find(null)
			if not b.parts or b.order or b.due>0:
				return "BUSY"
			if slot<0:
				return "NO_SPACE"
			var shell: Dictionary = b.parts.case
			if shell.def_id=="server_case_2u" and b.due!=-1:
				return "NOT_READY"
			s.bags[actor][slot] = shell
			b.parts.erase("case")
			if b.parts:
				biz.packed[shell.uid] = b.parts
			b.parts = {}
			b.due = 0
		"cancel_contract":
			if not b.order or b.due>0:
				return "BUSY"
			if b.order=="repair":
				b.parts = {}
				b.fault = false
				b.due = 0
			b.order = ""
		"start_test":
			if b.due>0:
				return "BUSY"
			if b.fault and b.parts.has("ram1") and b.parts.ram1.health==0:
				return "E_RAM"
			var issues := H.errors(H.definitions(b.parts),true)
			if issues:
				return issues[0]
			b.due = tick+Cat.setting("bench_test_duration_s")*10
		"deliver_pc":
			if not b.order or b.due!=-1 or b.fault:
				return "NOT_READY"
			var o := order(b.order)
			if b.parts.case.def_id=="server_case_2u" or H.unmet(H.definitions(b.parts),o):
				return "INCOMPATIBLE"
			if not biz.jobs.has(b.order):
				biz.rp += o.first_rp
			biz.jobs[b.order] = biz.jobs.get(b.order,0)+1
			if b.order!="repair":
				for item: Dictionary in b.parts.values():
					biz.sold[item.def_id] = biz.sold.get(item.def_id,0)+1
			s.cash += o.reward_cents
			s.ledger.append([tick,actor,b.order,1,-o.reward_cents])
			if s.ledger.size()>500:
				s.ledger.pop_front()
			b.parts = {}
			b.order = ""
			b.due = 0
		_:
			return "INVALID"
	return "OK"

# Client-owned equipment and the replacement DIMM never enter company inventory.
static func client_parts(key: String="main") -> Dictionary:
	var parts := {}
	for id: String in order(OFFICE).reference_build:
		var slot := H.slot_for(parts,Cat.get_def(id).kind)
		parts[slot] = {"def_id":id,"uid":"client_"+key+"_"+slot,"qty":1,"health":1}
	return parts

static func install(biz: Dictionary, b: Dictionary, bag: Array, uid: String, slot: String, key: String) -> String:
	if b.due>0:
		return "BUSY"
	if b.order=="repair":
		if uid!="advance" or slot not in ["","ram1"] or b.parts.has("ram1"):
			return "WRONG_TYPE"
		b.parts.ram1 = client_parts().ram1
		b.parts.ram1.uid = "advance_"+key
		b.fault = false
		return "OK"
	for i in bag.size():
		var item: Variant = bag[i]
		if not item or item.uid!=uid:
			continue
		var kind: String = Cat.get_def(item.def_id).kind
		if slot=="":
			slot = H.slot_for(b.parts,kind)
		if slot not in H.SLOTS or slot.rstrip("1234")!=kind:
			return "WRONG_TYPE"
		if b.parts.has(slot):
			return "OCCUPIED"
		b.parts[slot] = item
		if biz.packed.has(uid):
			b.parts.merge(biz.packed[uid])
			biz.packed.erase(uid)
		var issues := H.errors(H.definitions(b.parts),false)
		if issues:
			return issues[0]
		bag[i] = null
		b.due = 0
		return "OK"
	return "STALE"

static func detach(b: Dictionary, bag: Array, slot: String) -> String:
	if b.due>0:
		return "BUSY"
	if b.order=="repair":
		if slot!="ram1" or not b.fault:
			return "BUSY"
		b.parts.erase(slot)
		return "OK"
	if slot=="case" and b.order:
		return "BUSY"
	var i := bag.find(null)
	if i<0:
		return "NO_SPACE"
	bag[i] = b.parts[slot]
	b.parts.erase(slot)
	if H.errors(H.definitions(b.parts),false):
		return "DEPENDENCY"
	b.due = 0
	return "OK"
