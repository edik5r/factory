extends "res://tests/test_grid.gd"

func run(t: SceneTree) -> bool:
	reset()
	var legacy := w.to_dto()
	legacy.erase("shop")
	legacy.erase("catalog_version")
	legacy.schema_version = 1
	var loaded := WorldState.from_dto(legacy)
	t.check(loaded.ok and loaded.state.schema_version==2 and loaded.state.shop.cash==150000 and loaded.state.players==w.players,"migrate profiles")
	buy("rack_frame",1)
	buy("case_arc_s",1)
	buy("fasteners",2)
	take(0,1)
	take(1,1)
	take(2,1,"p2")
	place(0,"e1",10,10)
	place(1,"e2",11,10)
	send("connect_ports",{"a":"e1","b":"e2"})
	var d := w.to_dto()
	if not d.has("shop"):
		t.check(false,"missing persistent workshop")
		return false
	var parsed := WorldState.from_dto(JSON.parse_string(JSON.stringify(d)))
	t.check(parsed.ok and parsed.state.shop==w.shop and parsed.state.shop.cash is int and parsed.state.shop.placed.e1.x is int,"canonical workshop")
	for field: Dictionary in [{"cash":-1},{"cash":0.1},{"next":1},{"ledger":[]},{"store":[]},{"bags":{}},{"links":[["e1","e9"]]}]:
		var broken := d.duplicate(true)
		broken.shop.merge(field,true)
		t.check(not WorldState.from_dto(broken).ok,"invalid workshop")
	d.shop.store[2].qty += 1
	t.check(not WorldState.from_dto(d).ok,"material created without purchase")
	d = w.to_dto()
	d.shop.store[0] = {"def_id":"rack_frame","uid":"e1","qty":1}
	t.check(not WorldState.from_dto(d).ok,"duplicate instance")
	d = w.to_dto()
	d.shop.placed.e2.x = 10
	t.check(not WorldState.from_dto(d).ok,"collision on load")
	d = w.to_dto()
	d.catalog_version = "future"
	t.check(WorldState.from_dto(d).code=="VERSION_MISMATCH","future catalog")
	return true


