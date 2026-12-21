extends RefCounted

const Catalog = preload("res://game/domain/catalog.gd")

static func footprint(p: Dictionary) -> Vector2i:
	var size: Array = Catalog.get_def(p.def_id).stats.footprint
	return Vector2i(size[1],size[0]) if p.rotation in [90,270] else Vector2i(size[0],size[1])

static func center(p: Dictionary) -> Vector3:
	var size := footprint(p)
	return Vector3(p.x-8+size.x*0.5,1,p.z-8+size.y*0.5)

static func rect(p: Dictionary) -> Rect2i:
	return Rect2i(Vector2i(p.x,p.z),footprint(p))

static func reserved(area: Rect2i, bounds: Rect2i = Rect2i(1,1,14,14)) -> bool:
	# Leave the frame, existing shelves, fixed bench and its access aisle clear.
	return not bounds.encloses(area) or area.intersects(Rect2i(5,3,6,6)) or area.intersects(Rect2i(1,1,3,1)) or area.intersects(Rect2i(12,1,3,1))

static func check(placed: Dictionary, p: Dictionary, pos: Vector3, players: Dictionary, bounds: Rect2i = Rect2i(1,1,14,14)) -> String:
	if not p.get("def_id") is String or not Catalog.get_def(p.def_id).has("port"):
		return "WRONG_TYPE"
	for k: String in ["x","z","rotation"]:
		if not p.get(k) is int or p[k]<0 or p[k]>270:
			return "INVALID"
	if p.rotation not in [0,90,180,270]:
		return "INVALID"
	var area := rect(p)
	if reserved(area, bounds):
		return "BOUNDS"
	if center(p).distance_to(pos)>8:
		return "OUT_OF_RANGE"
	for other: Dictionary in placed.values():
		if rect(other).intersects(area):
			return "OCCUPIED"
	var margin := Rect2(area).grow(0.33)
	for profile: Dictionary in players.values():
		var v: Variant = profile.position
		var point := Vector2(v.x,v.z) if v is Vector3 else Vector2(v[0],v[2])
		if margin.has_point(point+Vector2(8,8)):
			return "OCCUPIED"
	return "OK"

static func apply(s: Dictionary, kind: String, d: Dictionary, actor: String, pos: Vector3, players: Dictionary) -> String:
	var bag: Array = s.bags[actor]
	match kind:
		"place_entity":
			if d.size()!=5 or not d.get("item") is String or not d.get("slot") is int or d.slot<0 or d.slot>=bag.size():
				return "INVALID"
			var stack: Variant = bag[d.slot]
			if not stack or stack.uid!=d.item:
				return "STALE"
			var p := {"def_id":stack.def_id,"x":d.get("x"),"z":d.get("z"),"rotation":d.get("rotation")}
			var bounds: Rect2i = preload("res://game/domain/research.gd").max_bounds(s)
			var code := check(s.placed,p,pos,players,bounds)
			if code!="OK":
				return code
			s.placed[stack.uid] = p
			bag[d.slot] = null
		"remove_entity":
			if d.size()!=1 or not d.get("item") is String or not s.placed.has(d.item):
				return "UNKNOWN_ENTITY"
			var p: Dictionary = s.placed[d.item]
			if center(p).distance_to(pos)>8:
				return "OUT_OF_RANGE"
			for link: Array in s.links:
				if d.item in link:
					return "BUSY_LINK"
			var slot := bag.find(null)
			if slot<0:
				return "NO_SPACE"
			bag[slot] = {"def_id":p.def_id,"uid":d.item,"qty":1}
			s.placed.erase(d.item)
		"connect_ports","disconnect_ports":
			if d.size()!=2 or not d.get("a") is String or not d.get("b") is String or d.a==d.b:
				return "INVALID"
			for id: String in [d.a,d.b]:
				if not s.placed.has(id):
					return "UNKNOWN_ENTITY"
				if center(s.placed[id]).distance_to(pos)>8:
					return "OUT_OF_RANGE"
			if Catalog.get_def(s.placed[d.a].def_id).port!=Catalog.get_def(s.placed[d.b].def_id).port:
				return "WRONG_TYPE"
			var pair := [d.a,d.b]
			pair.sort()
			if kind=="disconnect_ports":
				if not s.links.has(pair):
					return "UNKNOWN_ENTITY"
				s.links.erase(pair)
			else:
				for link: Array in s.links:
					if d.a in link or d.b in link:
						return "BUSY_LINK"
				s.links.append(pair)
		_:
			return "INVALID"
	return "OK"

