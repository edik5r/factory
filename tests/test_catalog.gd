extends RefCounted

func run(t: SceneTree) -> bool:
	var path := "res://game/domain/catalog.gd"
	if not ResourceLoader.exists(path):
		t.check(false,"missing catalog")
		return false
	var api: Script = load(path)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://game/data/catalog.json"))
	t.check(api.valid(data) and data.items.size()==75,"seed plus two T1 definitions")
	for bad: Dictionary in [{"id":"Bad Name"},{"tier":6},{"buy_cents":-1},{"buy_cents":1.1},{"stack_limit":2},{"kind":"bad"},{"stats":null}]:
		var broken := data.duplicate(true)
		broken.items[0].merge(bad,true)
		t.check(not api.valid(broken),"definition rejected")
	for group: String in ["deposits","workloads","pc_contracts","research_tiers"]:
		var broken := data.duplicate(true)
		broken[group][0].tier = 6
		t.check(not api.valid(broken),"invalid tier "+group)
	var missing := data.duplicate(true)
	missing.items[0].erase("port")
	t.check(not api.valid(missing),"unusable rack")
	var copy: Dictionary = api.get_def("case_arc_s")
	copy.buy_cents = 1
	t.check(api.get_def("case_arc_s").buy_cents==5000 and not api.available("rack_12u"),"immutable and gated")
	data.items.append(data.items[0])
	t.check(not api.valid(data),"duplicate")
	data.items.pop_back()
	data.recipes[0].inputs.unknown = 2
	t.check(not api.valid(data),"recipe reference")
	return true


