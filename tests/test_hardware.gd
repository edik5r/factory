extends RefCounted

func run(t: SceneTree) -> bool:
	var h: Script = load("res://game/domain/hardware.gd")
	if not h:
		return false
	t.check(is_equal_approx(h.cpu_score(4,8,3,1),13.8),"P01 cpu")
	t.check(not h.enough(300,359) and h.enough(300,360) and is_equal_approx(h.input_w(300,.9),333.333333),"P02 power")
	var parts := {}
	var cat: Script = load("res://game/domain/catalog.gd")
	for id: String in cat.orders().c_office_basic.reference_build:
		var item: Dictionary = cat.get_def(id)
		parts[h.slot_for(parts,item.kind)] = item
	parts.ram1.stats.capacity_gb = 8
	parts.ram2 = parts.ram1.duplicate(true)
	var m: Dictionary = h.measure(parts)
	t.check(m.ram_gb==16 and is_equal_approx(m.bandwidth,51.2) and is_equal_approx(m.latency,10.0),"P01 memory")
	parts.ram2.stats.speed_mtps = 2400
	parts.ram2.stats.cas = 18
	m = h.measure(parts)
	t.check(is_equal_approx(m.latency,15) and is_equal_approx(m.bandwidth,38.4),"mixed DIMMs")
	for pair: Array in [["ram2","generation","g5","GEN"],["cpu","socket","s2","SOCKET"],["ram2","capacity_gb",32,"CAPACITY"],["psu","rated_w",100,"POWER"],["cooler","removal_cap_w",20,"COOLING"],["motherboard","form_factor","atx","FORM"],["cpu","igpu",false,"DISPLAY"],["case","storage_bays",0,"BAYS"]]:
		var broken := parts.duplicate(true)
		broken[pair[0]].stats[pair[1]] = pair[2]
		t.check(pair[3] in h.errors(broken,true),pair[3])
	return true
