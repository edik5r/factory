extends RefCounted

const Cat = preload("res://game/domain/catalog.gd")
const Cabling = preload("res://game/sim/cabling.gd")

const SPARE_FOR_PART := {
	"fuse": "fuse_cartridge",
	"fan": "fan_module",
	"board": "control_board",
	"pump": "pump_seal"
}
const COMMANDS := ["repair_device", "inject_fault"]

static func default_parts_for(def_id: String) -> Dictionary:
	if def_id == "fuse_box":
		return {"fuse": 1.0}
	if def_id == "pump_loop":
		return {"pump": 1.0, "board": 1.0}
	if def_id in ["ac_basic", "radiator_loop", "server_case_2u"]:
		return {"fan": 1.0, "board": 1.0}
	return {"board": 1.0}

static func inspect(s: Dictionary, power_live: Dictionary, thermal_live: Dictionary, uid: String) -> Dictionary:
	var exists: bool = s.placed.has(uid) or s.dc.servers.has(uid)
	if not exists:
		return {"ok": false, "code": "UNKNOWN_ENTITY"}
	var def_id: String = "server_case_2u" if s.dc.servers.has(uid) else String(s.placed[uid].def_id)
	var pn: Dictionary = power_live.get("nodes", {}).get(uid, {})
	var tn: Dictionary = thermal_live.get("devices", {}).get(uid, {})
	var rec: Dictionary = s.thermal.health.get(uid, {"health": 1.0, "parts": default_parts_for(def_id)})
	var faults := []
	if bool(s.power.fuses.get(uid, {}).get("blown", false)):
		faults.append("fuse")
	if bool(s.power.breakers.get(uid, {}).get("tripped", false)):
		faults.append("breaker")
	if bool(s.thermal.overheated.get(uid, false)):
		faults.append("overheated")
	for pk: String in rec.get("parts", {}):
		if float(rec.parts[pk]) < 0.25 and pk not in faults:
			faults.append(pk)
	return {
		"ok": true,
		"uid": uid,
		"def_id": def_id,
		"voltage_v": float(pn.get("voltage_v", 0.0)),
		"current_a": float(pn.get("current_a", 0.0)),
		"resistance_ohm": float(pn.get("resistance_ohm", 0.0)),
		"power_w": float(pn.get("delivered_w", 0.0)),
		"temp_c": float(tn.get("temp_c", s.thermal.get("ambient_c", 22.0))),
		"health": float(rec.get("health", 1.0)),
		"parts": rec.get("parts", {}).duplicate(),
		"faults": faults
	}

static func apply(s: Dictionary, kind: String, d: Dictionary, actor: String, pos: Vector3) -> String:
	if not d.get("target") is String:
		return "INVALID"
	var uid: String = d.target
	if not s.placed.has(uid) and not s.dc.servers.has(uid):
		return "UNKNOWN_ENTITY"
	if Cabling.endpoint_pos(s, uid).distance_to(pos) > 8.0:
		return "OUT_OF_RANGE"
	var def_id: String = "server_case_2u" if s.dc.servers.has(uid) else String(s.placed[uid].def_id)
	if kind == "repair_device":
		if d.size() != 2 or not d.get("part") is String or not SPARE_FOR_PART.has(d.part):
			return "INVALID"
		var part: String = d.part
		var spare_id: String = SPARE_FOR_PART[part]
		var bag: Array = s.bags[actor]
		var slot := -1
		for i in bag.size():
			if bag[i] and bag[i].def_id == spare_id and bag[i].qty >= 1:
				slot = i
				break
		if slot < 0:
			return "no_spare"
		if not s.thermal.health.has(uid):
			s.thermal.health[uid] = {"health": 1.0, "parts": default_parts_for(def_id)}
		var rec: Dictionary = s.thermal.health[uid]
		# Consume exactly 1 spare from real inventory
		bag[slot].qty -= 1
		if bag[slot].qty == 0:
			bag[slot] = null
		rec.parts[part] = 1.0
		var min_p := 1.0
		for pv: Variant in rec.parts.values():
			min_p = minf(min_p, float(pv))
		rec.health = maxf(min_p, 1.0 if min_p >= 0.99 else min_p)
		if part == "fuse" and s.power.fuses.has(uid):
			s.power.fuses[uid].blown = false
		return "OK"
	return "INVALID"
