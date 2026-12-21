class_name WorldState
extends RefCounted

const Shop = preload("res://game/domain/workshop.gd")
var shop := Shop.initial()
const Codec = preload("res://game/domain/workshop_codec.gd")
var schema_version := 5
var revision := 0
var tick := 0
var world_id := ""
var switch_on := false
var lease_owner := ""
var players := {}
var next_id := 1

static func create_new(id: String) -> WorldState:
	var w := WorldState.new()
	w.world_id = id
	return w

static func token() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

static func valid_name(value: Variant) -> bool:
	if not value is String or value.strip_edges().is_empty() or value.length() > 24:
		return false
	for i in value.length():
		var c: int = value.unicode_at(i)
		if c < 32 or c in range(127,160) or (c >= 0x2028 and c <= 0x202e):
			return false
	return true

static func valid_token(value: Variant) -> bool:
	if not value is String or value.length() != 32:
		return false
	for c: String in value:
		if not c in "0123456789abcdef":
			return false
	return true

func add_player(display_name: String, secret: String) -> String:
	if next_id > 2 or not valid_name(display_name) or not valid_token(secret):
		return ""
	var id := "p%d" % next_id
	var pos := [0,1,0] if next_id == 1 else [2,1,0]
	players[id] = {"display_name":display_name,"position":pos,"token":secret}
	shop.bags[id] = Shop.slots(Shop.Catalog.setting("player_inventory_slots"))
	next_id += 1
	return id

func to_dto() -> Dictionary:
	var copy := shop.duplicate(true)
	for key: String in copy.biz.tables.keys():
		Shop.Bench.release(copy.biz,key)
	return {"shop":copy,"catalog_version":Shop.Catalog.VERSION,"schema_version":schema_version,"world_id":world_id,"tick":tick,"revision":revision,
		"switch_on":switch_on,"players":players.duplicate(true),"next_id":next_id}

static func number(n: Variant) -> bool:
	return (n is float or n is int) and is_finite(n)

static func counter(n: Variant) -> bool:
	return number(n) and n >= 0 and n <= 9007199254740991 and int(n) == n

static func valid_position(pos: Variant) -> bool:
	return pos is Array and pos.size() == 3 and number(pos[0]) and number(pos[1]) and number(pos[2]) and absf(pos[0]) <= 25.0 and absf(pos[2]) <= 25.0 and pos[1] >= 0.9 and pos[1] <= 4.1

static func from_dto(d: Dictionary) -> Dictionary:
	var bad := {"ok":false,"code":"CORRUPT"}
	if not counter(d.get("schema_version")):
		return bad
	var sv := int(d.schema_version)
	if sv not in [1,2,3,4,5]:
		return {"ok":false,"code":"VERSION_MISMATCH"}
	if sv>=2:
		var expected_cat := "workshop-1" if sv==2 else "workshop-2" if sv==3 else "datacenter-1" if sv==4 else Shop.Catalog.VERSION
		if not d.get("catalog_version") is String or d.catalog_version!=expected_cat:
			return {"ok":false,"code":"VERSION_MISMATCH"}
	if d.size()!=(7 if sv==1 else 9) or not d.get("world_id") is String or d.world_id.is_empty() or d.world_id.length()>80:
		return bad
	if not counter(d.get("revision")) or not counter(d.get("tick")) or not counter(d.get("next_id")):
		return bad
	if not d.get("switch_on") is bool or not d.get("players") is Dictionary or d.players.size()>2 or d.next_id != d.players.size()+1:
		return bad
	var w := create_new(d.world_id)
	for i in d.players.size():
		var id := "p%d" % (i+1)
		var p: Variant = d.players.get(id)
		if not p is Dictionary or p.size()!=3 or not valid_name(p.get("display_name")) or not valid_position(p.get("position")) or not valid_token(p.get("token")):
			return bad
		if i == 1 and p.token == w.players.p1.token:
			return bad
		w.add_player(p.display_name,p.token)
		w.players[id].position = p.position.duplicate()
	w.revision = int(d.revision)
	w.tick = int(d.tick)
	w.switch_on = d.switch_on
	# v1 has no inventory or wallet. create_new and add_player supplied defaults.
	if d.schema_version>=2:
		if not d.get("shop") is Dictionary:
			return bad
		var stock: Dictionary = d.shop.duplicate(true)
		if d.schema_version==2:
			if stock.has("biz"):
				return bad
			stock["biz"] = Shop.Bench.initial()
		if d.schema_version<4:
			if stock.has("dc"):
				return bad
			stock["dc"] = Shop.DC.initial()
		if d.schema_version<5:
			if stock.has("cables3d") or stock.has("power") or stock.has("thermal"):
				return bad
			stock["cables3d"] = Shop.Cabling.initial()
			stock["power"] = Shop.Power.initial()
			stock["thermal"] = Shop.Thermal.initial()
			stock["prod"] = Shop.Production.initial()
			stock["auto"] = Shop.Logistics.initial()
			stock["prog"] = Shop.Research.initial()
			stock["corp"] = Shop.Corp.initial()
			# M4.4 migration: v4 worlds with an active datacenter receive starter power & AC so they remain playable
			if stock.dc.get("open", false) and not stock.dc.get("servers", {}).is_empty():
				stock.power["migrated_v4"] = true
				var gid := "e%d" % int(stock.next)
				stock.next = int(stock.next) + 1
				stock.placed[gid] = {"def_id": "grid_supply_v1", "x": 1, "z": 13, "rotation": 0}
				var aid := "e%d" % int(stock.next)
				stock.next = int(stock.next) + 1
				stock.placed[aid] = {"def_id": "ac_basic", "x": 2, "z": 13, "rotation": 0}
				var p_grid := Shop.Grid.center(stock.placed[gid])
				var p_ac := Shop.Grid.center(stock.placed[aid])
				var c3: Dictionary = stock.cables3d
				var port_idx := 1
				var ac_pts := Shop.Cabling.default_points(p_grid, p_ac)
				var ac_chk := Shop.Cabling.valid_points(ac_pts, 60.0)
				c3.routes["c%d" % c3.serial] = {"kind": "power", "a": gid, "ap": port_idx, "b": aid, "bp": 1, "gauge": 2.5, "points": ac_chk.points, "length_m": ac_chk.length_m}
				c3.serial += 1
				port_idx += 1
				for uid: String in stock.placed:
					if stock.placed[uid].def_id == "rack_12u" and port_idx <= 4:
						var p_rack := Shop.Grid.center(stock.placed[uid])
						var r_pts := Shop.Cabling.default_points(p_grid, p_rack)
						var r_chk := Shop.Cabling.valid_points(r_pts, 60.0)
						c3.routes["c%d" % c3.serial] = {"kind": "power", "a": gid, "ap": port_idx, "b": uid, "bp": 1, "gauge": 2.5, "points": r_chk.points, "length_m": r_chk.length_m}
						c3.serial += 1
						port_idx += 1
		w.shop = Codec.decode(stock,w.players.keys(),w.tick)
		if w.shop.is_empty():
			return bad
	return {"ok":true,"code":"OK","state":w}
