extends RefCounted

const Catalog = preload("res://game/domain/catalog.gd")
const Grid = preload("res://game/domain/grid.gd")

# Rebuild a typed copy from JSON or a peer projection; never trust a saved occupancy map.
static func decode(raw: Variant, owners: Array, tick: int, projection: bool=false) -> Dictionary:
	if not raw is Dictionary or raw.size()!=7 or not Catalog.whole(raw.get("cash"),0,1000000000000) or not Catalog.whole(raw.get("next"),1,1000000000):
		return {}
	if not raw.get("bags") is Dictionary or raw.bags.size()!=owners.size() or not raw.get("placed") is Dictionary or raw.placed.size()>256:
		return {}
	if not raw.get("links") is Array or raw.links.size()>128 or not raw.get("ledger") is Array or raw.ledger.size()>500:
		return {}
	var out := {"cash":int(raw.cash),"next":int(raw.next),"store":[],"bags":{},"placed":{},"links":[],"ledger":[]}
	var seen := {}
	if not read_container(raw.get("store"),48,out.store,seen,out.next):
		return {}
	for id: String in owners:
		out.bags[id] = []
		if not read_container(raw.bags.get(id),24,out.bags[id],seen,out.next):
			return {}
	for uid: Variant in raw.placed:
		var p: Variant = raw.placed[uid]
		if not unique(uid,seen,out.next) or not p is Dictionary or p.size()!=4 or not p.get("def_id") is String or not Catalog.available(p.def_id):
			return {}
		var obj := {"def_id":p.def_id}
		for k: String in ["x","z","rotation"]:
			if not Catalog.whole(p.get(k),0,270):
				return {}
			obj[k] = int(p[k])
		if not Catalog.get_def(p.def_id).has("port") or Grid.check(out.placed,obj,Grid.center(obj),{})!="OK":
			return {}
		out.placed[uid] = obj
	var used := {}
	for link: Variant in raw.links:
		if not link is Array or link.size()!=2 or not link[0] is String or not link[1] is String or link[0]>=link[1]:
			return {}
		for id: String in link:
			if not out.placed.has(id) or used.has(id):
				return {}
			used[id] = true
		if Catalog.get_def(out.placed[link[0]].def_id).port!=Catalog.get_def(out.placed[link[1]].def_id).port:
			return {}
		out.links.append(link.duplicate())
	var previous := 0
	var balance := Catalog.setting("starting_cash_cents")
	for row: Variant in raw.ledger:
		if not row is Array or row.size()!=5 or not Catalog.whole(row[0],previous,tick) or row[1] not in ["p1","p2"] or not row[2] is String or not Catalog.available(row[2]):
			return {}
		if not Catalog.whole(row[3],1,99) or not Catalog.whole(row[4],0,1000000000000) or int(row[4])!=int(row[3])*Catalog.get_def(row[2]).buy_cents:
			return {}
		previous = int(row[0])
		balance -= int(row[4])
		out.ledger.append([previous,row[1],row[2],int(row[3]),int(row[4])])
	if out.cash>balance or (out.ledger.size()<500 and out.cash!=balance):
		return {}
	# Only a full host DTO contains every personal bag. In M1 each purchase is
	# still owned somewhere, even when older receipts have rolled off.
	if not projection and not conserved(out,seen.size()):
		return {}
	return out

static func conserved(state: Dictionary, unique_count: int) -> bool:
	if state.next!=unique_count+1:
		return false
	var value: int = state.cash
	var counts := {}
	var locations: Array = state.bags.values()
	locations.append(state.store)
	for container: Array in locations:
		for item: Variant in container:
			if item:
				counts[item.def_id] = counts.get(item.def_id,0)+item.qty
	for p: Dictionary in state.placed.values():
		counts[p.def_id] = counts.get(p.def_id,0)+1
	for id: String in counts:
		value += Catalog.get_def(id).buy_cents*counts[id]
	if value!=Catalog.setting("starting_cash_cents"):
		return false
	for record: Array in state.ledger:
		if not state.bags.has(record[1]) or counts.get(record[2],0)<record[3]:
			return false
		counts[record[2]] -= record[3]
	return true

static func unique(uid: Variant, seen: Dictionary, next: int) -> bool:
	if not uid is String or uid.length()>11 or not uid.begins_with("e") or seen.has(uid):
		return false
	var serial: int = uid.substr(1).to_int()
	if serial<=0 or serial>=next or uid!="e%d"%serial:
		return false
	seen[uid] = true
	return true

static func read_container(raw: Variant, size: int, dest: Array, seen: Dictionary, next: int) -> bool:
	if not raw is Array or raw.size()!=size:
		return false
	for stack: Variant in raw:
		if stack==null:
			dest.append(null)
			continue
		if not stack is Dictionary or stack.size()!=3 or not stack.get("def_id") is String or not stack.get("uid") is String or not Catalog.available(stack.def_id):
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

