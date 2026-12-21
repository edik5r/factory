extends RefCounted

const Catalog = preload("res://game/domain/catalog.gd")
const SLOTS := ["case","motherboard","cpu","cooler","ram1","ram2","ram3","ram4","gpu","storage1","storage2","storage3","storage4","psu"]
const REQUIRED := {"case":"CASE","motherboard":"BOARD","cpu":"CPU","cooler":"COOLER","ram":"RAM","storage":"DISK","psu":"PSU"}

static func slot_for(parts: Dictionary, kind: String) -> String:
	for slot: String in SLOTS:
		if slot.rstrip("1234")==kind and not parts.has(slot):
			return slot
	return ""

static func definitions(items: Dictionary) -> Dictionary:
	var result := {}
	for key: String in items:
		result[key] = Catalog.get_def(items[key].def_id)
	return result

static func cpu_score(cores: int, threads: int, ghz: float, ipc: float) -> float:
	return cores*ghz*ipc*(1.0+0.15*maxf(0,float(threads)/cores-1))

static func enough(peak: int, rated: int) -> bool:
	return rated*5>=peak*6

static func input_w(peak: int, efficiency: float) -> float:
	return peak/efficiency

static func stats(p: Dictionary, key: String) -> Dictionary:
	return p.get(key,{}).get("stats",{})

static func measure(p: Dictionary) -> Dictionary:
	var board := stats(p,"motherboard")
	var cpu := stats(p,"cpu")
	var cooler := stats(p,"cooler")
	var psu := stats(p,"psu")
	var speed := mini(board.get("max_mtps",0),cpu.get("max_mtps",0))
	var cas := 0
	var m := {"cpu_score":0.0,"gpu_score":stats(p,"gpu").get("gpu_score",0),"ram_gb":0,"storage_gb":0,
		"drives":0,"dimms":0,"peak":0,"cost":0,"mb_s":0,"temp":22.0,"rated":int(psu.get("rated_w",0))}
	for slot: String in SLOTS:
		if not p.has(slot):
			continue
		var s := stats(p,slot)
		m.peak += int(s.get("peak_w",0))
		m.cost += p[slot].buy_cents
		if slot.begins_with("ram"):
			speed = mini(speed,s.speed_mtps)
			cas = maxi(cas,s.cas)
			m.dimms += 1
			m.ram_gb += int(s.capacity_gb)
		if slot.begins_with("storage"):
			if not m.drives:
				m.mb_s = int(s.throughput_mb_s)
			m.drives += 1
			m.storage_gb += int(s.capacity_gb)
	if cpu:
		m.cpu_score = cpu_score(cpu.cores,cpu.threads,cpu.ghz,cpu.ipc)
		if cooler:
			m.temp += float(cpu.peak_w)/maxf(1.0,float(cooler.get("k_w_per_c",10.0)))
	m.input = input_w(m.peak,psu.efficiency) if psu else 0.0
	m.bandwidth = mini(board.get("channels",0),m.dimms)*speed*0.008
	m.latency = 2000.0*cas/speed if speed else 0.0
	return m

static func errors(p: Dictionary, post: bool) -> Array:
	var result := []
	var shell := stats(p,"case")
	var board := stats(p,"motherboard")
	var cpu := stats(p,"cpu")
	var fan := stats(p,"cooler")
	var gpu := stats(p,"gpu")
	var psu := stats(p,"psu")
	var m := measure(p)
	if post:
		for key: String in REQUIRED:
			if not p.has(key) and not (key=="ram" and m.dimms or key=="storage" and m.drives):
				result.append(REQUIRED[key])
	if not shell:
		return result if not p else ["CASE"]
	if not board:
		return result if p.size()==1 else ["BOARD"]
	if board.form_factor not in shell.form_factors:
		result.append("FORM")
	if cpu and cpu.socket!=board.socket:
		result.append("SOCKET")
	if fan and not cpu:
		result.append("CPU")
	if fan and (board.socket not in fan.sockets or fan.cooler_type not in shell.cooler_types):
		result.append("MOUNT")
	if fan and cpu and (fan.removal_cap_w<cpu.peak_w or m.temp>=cpu.max_temp_c):
		result.append("COOLING")
	if m.ram_gb>board.max_memory_gb:
		result.append("CAPACITY")
	for key: String in p:
		if key.begins_with("ram"):
			if int(key.right(1))>board.ram_slots:
				result.append("DIMMS")
			if p[key].stats.generation!=board.ram_generation:
				result.append("GEN")
		if key.begins_with("storage") and int(key.right(1))>minf(board.storage_ports,shell.storage_bays):
			result.append("BAYS")
	if gpu and (gpu.length_mm>shell.gpu_clearance_mm or gpu.slots>board.gpu_slots):
		result.append("CLEARANCE")
	if post and not shell.get("headless",false) and cpu and not cpu.igpu and not gpu:
		result.append("DISPLAY")
	if psu and psu.form_factor not in shell.psu_form_factors:
		result.append("PSU_FORM")
	if psu and not enough(m.peak,m.rated):
		result.append("POWER")
	return result

static func unmet(p: Dictionary, order: Dictionary) -> Array:
	var issues := errors(p,true)
	if order:
		var m := measure(p)
		for key: String in ["cpu_score","gpu_score","ram_gb","storage_gb"]:
			if m[key]<order.requirements[key+"_min"]:
				issues.append(key)
	return issues
