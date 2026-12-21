extends RefCounted

const Cat = preload("res://game/domain/catalog.gd")
const Grid = preload("res://game/domain/grid.gd")

const KINDS := ["power", "network", "liquid"]
const GAUGES := [1.5, 2.5, 4.0, 6.0, 10.0]
const MAX_LENGTH := {"power": 60.0, "network": 80.0, "liquid": 50.0}
const MAX_POINTS := 32
const COMMANDS := ["route_cable", "unroute_cable", "reroute_cable"]

static func initial() -> Dictionary:
	return {"serial": 1, "routes": {}}

static func quantize(v: float) -> float:
	return roundf(v * 20.0) / 20.0

static func port_count(s: Dictionary, id: String, kind: String) -> int:
	if s.dc.servers.has(id):
		if kind == "network":
			return 1
		if kind == "power":
			return 1
		if kind == "liquid":
			var parts: Dictionary = s.biz.packed.get(id, {})
			if parts.has("cooler") and Cat.get_def(parts.cooler.def_id).stats.get("cooler_type", "") == "liquid":
				return 2
		return 0
	if not s.placed.has(id):
		return 0
	var def := Cat.get_def(s.placed[id].def_id)
	var k: String = def.kind
	var stats: Dictionary = def.stats
	match kind:
		"power":
			if k == "power" or def.id == "junction_power":
				return maxi(2, int(stats.get("ports", 4)))
			if k in ["rack", "network", "cooling", "machine", "logistics", "extractor", "fixture"]:
				return 1
			return 0
		"network":
			if k == "network" or def.id == "junction_net":
				return int(stats.get("ports", 4))
			if def.id in ["rack_12u", "rack_24u"]:
				return 2
			return 0
		"liquid":
			if def.id == "pipe_manifold":
				return int(stats.get("ports", 6))
			if def.id in ["pump_loop", "radiator_loop", "reservoir_loop"]:
				return 2
			if def.id in ["rack_12u", "rack_24u"]:
				return 2
			return 0
	return 0

static func endpoint_pos(s: Dictionary, id: String) -> Vector3:
	if s.dc.servers.has(id):
		var b: Dictionary = s.dc.servers[id]
		if s.placed.has(b.rack):
			var c := Grid.center(s.placed[b.rack])
			return Vector3(c.x, 0.34 + (b.u - 1) * 0.15, c.z)
	if s.placed.has(id):
		var c := Grid.center(s.placed[id])
		return Vector3(c.x, 0.9, c.z)
	return Vector3.ZERO

static func route_at(cables3d: Dictionary, id: String, port: int, kind: String) -> String:
	for key: String in cables3d.routes:
		var r: Dictionary = cables3d.routes[key]
		if r.kind != kind:
			continue
		if (r.a == id and (port == 0 or r.ap == port)) or (r.b == id and (port == 0 or r.bp == port)):
			return key
	return ""

static func has_routes(s: Dictionary, id: String) -> bool:
	if not s.has("cables3d"):
		return false
	for r: Dictionary in s.cables3d.routes.values():
		if r.a == id or r.b == id:
			return true
	return false

static func valid_points(raw: Variant, max_len: float, bounds: float = 32.0) -> Dictionary:
	if not raw is Array or raw.size() < 2 or raw.size() > MAX_POINTS:
		return {"ok": false, "code": "INVALID"}
	var pts := []
	var length := 0.0
	var prev := Vector3.ZERO
	for i in raw.size():
		var pt: Variant = raw[i]
		if not pt is Array or pt.size() != 3:
			return {"ok": false, "code": "INVALID"}
		for v: Variant in pt:
			if not (v is int or v is float) or not is_finite(v):
				return {"ok": false, "code": "INVALID"}
		var x := quantize(float(pt[0]))
		var y := quantize(float(pt[1]))
		var z := quantize(float(pt[2]))
		if absf(x) > bounds or absf(z) > bounds or y < 0.0 or y > 5.0:
			return {"ok": false, "code": "BOUNDS"}
		var cur := Vector3(x, y, z)
		if i > 0:
			length += prev.distance_to(cur)
		prev = cur
		pts.append([x, y, z])
	if length < 0.05 or length > max_len:
		return {"ok": false, "code": "OUT_OF_RANGE"}
	return {"ok": true, "points": pts, "length_m": snappedf(length, 0.01)}

static func default_points(start: Vector3, end: Vector3) -> Array:
	var a := [quantize(start.x), quantize(clampf(start.y, 0.05, 4.9)), quantize(start.z)]
	var b := [quantize(end.x), quantize(clampf(end.y, 0.05, 4.9)), quantize(end.z)]
	return [a, [a[0], 0.05, a[2]], [b[0], 0.05, b[2]], b]

static func check_route(s: Dictionary, kind: String, a: String, ap: int, b: String, bp: int, gauge: float, points: Variant, bounds: float = 32.0, ignore_edge: String = "") -> Dictionary:
	if kind not in KINDS or a == b or a.is_empty() or b.is_empty():
		return {"ok": false, "code": "INVALID"}
	if kind == "power" and gauge not in GAUGES:
		return {"ok": false, "code": "INVALID"}
	if ap < 1 or ap > port_count(s, a, kind) or bp < 1 or bp > port_count(s, b, kind):
		return {"ok": false, "code": "WRONG_TYPE"}
	for key: String in s.cables3d.routes:
		if key == ignore_edge:
			continue
		var r: Dictionary = s.cables3d.routes[key]
		if r.kind != kind:
			continue
		if (r.a == a and r.ap == ap) or (r.b == a and r.bp == ap) or (r.a == b and r.ap == bp) or (r.b == b and r.bp == bp):
			return {"ok": false, "code": "OCCUPIED"}
	var checked := valid_points(points, MAX_LENGTH[kind], bounds)
	if not checked.ok:
		return checked
	return {"ok": true, "points": checked.points, "length_m": checked.length_m}

static func apply(s: Dictionary, kind: String, d: Dictionary, pos: Vector3, bounds: float = 32.0) -> String:
	var c3: Dictionary = s.cables3d
	match kind:
		"route_cable":
			if d.size() != 7 or not d.get("kind") is String or not d.get("a") is String or not d.get("b") is String:
				return "INVALID"
			if not d.get("ap") is int or not d.get("bp") is int or not (d.get("gauge") is float or d.get("gauge") is int):
				return "INVALID"
			var pa := endpoint_pos(s, d.a)
			var pb := endpoint_pos(s, d.b)
			if pa.distance_to(pos) > 12.0 and pb.distance_to(pos) > 12.0:
				return "OUT_OF_RANGE"
			var g := float(d.gauge) if d.kind == "power" else 1.0
			var chk := check_route(s, d.kind, d.a, d.ap, d.b, d.bp, g, d.get("points"), bounds)
			if not chk.ok:
				return chk.code
			var edge := "c%d" % c3.serial
			c3.serial += 1
			c3.routes[edge] = {
				"kind": d.kind,
				"a": d.a, "ap": d.ap,
				"b": d.b, "bp": d.bp,
				"gauge": g,
				"points": chk.points,
				"length_m": chk.length_m
			}
			return "OK"
		"unroute_cable":
			if d.size() != 1 or not d.get("edge") is String or not c3.routes.has(d.edge):
				return "STALE"
			var r: Dictionary = c3.routes[d.edge]
			if endpoint_pos(s, r.a).distance_to(pos) > 12.0 and endpoint_pos(s, r.b).distance_to(pos) > 12.0:
				return "OUT_OF_RANGE"
			c3.routes.erase(d.edge)
			return "OK"
		"reroute_cable":
			if d.size() != 2 or not d.get("edge") is String or not c3.routes.has(d.edge):
				return "STALE"
			var r: Dictionary = c3.routes[d.edge]
			if endpoint_pos(s, r.a).distance_to(pos) > 12.0 and endpoint_pos(s, r.b).distance_to(pos) > 12.0:
				return "OUT_OF_RANGE"
			var chk := check_route(s, r.kind, r.a, r.ap, r.b, r.bp, r.gauge, d.get("points"), bounds, d.edge)
			if not chk.ok:
				return chk.code
			r.points = chk.points
			r.length_m = chk.length_m
			return "OK"
	return "INVALID"

static func smooth_polyline(points: Array, corner_steps: int = 4, radius: float = 0.14) -> PackedVector3Array:
	var raw := PackedVector3Array()
	for p: Variant in points:
		if p is Array and p.size() == 3:
			raw.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
		elif p is Vector3:
			raw.append(p)
	if raw.size() <= 2:
		return raw
	var out := PackedVector3Array()
	out.append(raw[0])
	for i in range(1, raw.size() - 1):
		var a := raw[i - 1]
		var b := raw[i]
		var c := raw[i + 1]
		var ab := b - a
		var bc := c - b
		var lab := ab.length()
		var lbc := bc.length()
		if lab < 0.02 or lbc < 0.02:
			out.append(b)
			continue
		var r := minf(radius, minf(lab * 0.4, lbc * 0.4))
		var p1 := b - ab.normalized() * r
		var p2 := b + bc.normalized() * r
		for s in range(corner_steps + 1):
			var t := float(s) / float(corner_steps)
			var omt := 1.0 - t
			out.append(omt * omt * p1 + 2.0 * omt * t * b + t * t * p2)
	out.append(raw[raw.size() - 1])
	return out
