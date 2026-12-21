extends RefCounted

static func intent(d: Dictionary, previous: int) -> Dictionary:
	if d.size()!=6 or not d.get("seq") is int or d.seq <= previous or not d.get("move") is Array or d.move.size()!=2:
		return {}
	if not d.get("jump") is bool or not d.get("sprint") is bool:
		return {}
	for n: Variant in d.move:
		if not WorldState.number(n) or absf(n)>1:
			return {}
	for key: String in ["yaw","pitch"]:
		if not WorldState.number(d.get(key)) or absf(d[key])>TAU:
			return {}
	var move := Vector2(d.move[0],d.move[1]).limit_length()
	return {"seq":d.seq,"move":[move.x,move.y],"jump":d.jump,"sprint":d.sprint,
		"yaw":wrapf(d.yaw,-PI,PI),"pitch":clampf(d.pitch,-deg_to_rad(85),deg_to_rad(85))}

static func snapshot(w: WorldState, bodies: Dictionary) -> Dictionary:
	var players := {}
	for id: String in bodies:
		var b: CharacterBody3D = bodies[id]
		players[id] = {"display_name":w.players[id].display_name,"position":b.position,"yaw":b.rotation.y}
	return {"world_id":w.world_id,"revision":w.revision,"tick":w.tick,"switch_on":w.switch_on,
		"lease_owner":w.lease_owner,"players":players}

static func valid(d: Dictionary, prior: Dictionary) -> bool:
	if d.size()!=6 or not WorldState.valid_token(d.get("world_id")) or var_to_bytes(d).size()>32768:
		return false
	if not d.get("revision") is int or not d.get("tick") is int or d.tick<0 or d.revision<0:
		return false
	if prior and (prior.world_id!=d.world_id or d.revision<prior.revision or d.tick<prior.tick):
		return false
	if not d.get("switch_on") is bool or not d.get("players") is Dictionary or d.players.size()!=2 or not d.get("lease_owner") in ["","p1","p2"]:
		return false
	for id: String in ["p1","p2"]:
		var p: Variant = d.players.get(id)
		if not p is Dictionary or p.size()!=3 or not WorldState.valid_name(p.get("display_name")):
			return false
		if not p.get("position") is Vector3 or not p.position.is_finite() or p.position.length()>16 or not WorldState.number(p.get("yaw")):
			return false
	return true

static func projection(w: WorldState, owner: String) -> Dictionary:
	var stock := w.shop.duplicate(true)
	for id: String in stock.bags:
		if id!=owner:
			for item: Variant in stock.bags[id]:
				if item:
					stock.biz.packed.erase(item.uid)
	stock.bags = {owner:stock.bags[owner]}
	return stock

static func payment(w: WorldState) -> Dictionary:
	var dc: Dictionary = w.shop.dc
	var jobs := {}
	for uid: String in dc.servers:
		jobs[uid] = dc.servers[uid].jobs.duplicate(true)
	return {"cash":w.shop.cash,"earned":dc.earned,"history":dc.history.duplicate(true),"jobs":jobs}

static func bundle(w: WorldState, frame: Dictionary, live: Dictionary) -> Dictionary:
	# Structural state travels reliably; pose packets stay independent of warehouse size.
	return {"live":live,"frame":frame,"stock":projection(w,"p2")}
