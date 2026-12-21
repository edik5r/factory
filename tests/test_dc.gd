extends "res://tests/test_economy.gd"

var server := ""
var rack := ""
var hub := ""
var gate := ""
var grid_src := ""

func ticks(n: int) -> void:
	for i in n:
		w.tick += 1
		service.advance()

func assemble(id: String) -> bool:
	var pc := id!=""
	if not send("claim_bench",{"bench":"main"}).ok:
		return false
	if pc:
		if not send("accept_contract",{"bench":"main","order":id}).ok or not send("buy_kit",{"order":id}).ok:
			return false
	else:
		if not send("buy_server",{}).ok:
			return false
	for i in 12:
		if not w.shop.store[i]:
			break
		var uid: String = w.shop.store[i].uid
		if not take(i,1).ok or not send("install_part",{"bench":"main","item":uid,"slot":""}).ok:
			return false
	if not send("start_test",{"bench":"main"}).ok:
		return false
	ticks(100)
	return send("deliver_pc" if pc else "pack_pc",{"bench":"main"}).ok

func setup() -> bool:
	reset()
	for id: String in ["c_office_basic","c_gaming_basic","c_workstation_basic"]:
		if not assemble(id):
			return false
	if not send("unlock_dc",{}).ok or not send("buy_infra",{}).ok or not buy("grid_supply_v1",1).ok:
		return false
	for i in 4:
		var uid: String = w.shop.store[i].uid
		if not take(i,1).ok or not send("place_entity",{"slot":i,"item":uid,"x":7+i,"z":11,"rotation":180}).ok:
			return false
		match i:
			0: rack = uid
			1: hub = uid
			2: gate = uid
			3: grid_src = uid
	var p_grid: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, grid_src)
	var p_rack: Vector3 = WorldState.Shop.Cabling.endpoint_pos(w.shop, rack)
	if not send("route_cable",{"kind":"power","a":grid_src,"ap":1,"b":rack,"bp":1,"gauge":2.5,"points":WorldState.Shop.Cabling.default_points(p_grid,p_rack)}).ok:
		return false
	if not assemble(""):
		return false
	server = w.shop.bags.p1[0].uid
	return true

func link(a: String, ap: int, b: String, bp: int) -> bool:
	return send("patch",{"a":a,"ap":ap,"b":b,"bp":bp}).ok

func mount(u: int) -> bool:
	return send("mount",{"rack":rack,"item":server,"u":u}).ok

func run(t: SceneTree) -> bool:
	reset()
	t.check(not send("unlock_dc",{}).ok and not buy("rack_12u",1).ok,"T2 gated")
	if not setup():
		t.check(false,"garage to server")
		return false
	t.check(w.shop.cash==20500 and not send("unlock_dc",{}).ok,"economic loop")
	t.check(not mount(12) and mount(1) and not mount(2),"U boundary and no reuse")
	t.check(not send("remove_entity",{"item":rack}).ok,"occupied rack")
	t.check(not send("start_server",{"server":server}).ok,"no uplink")
	t.check(link(server,1,hub,1) and not link(hub,1,gate,1) and link(hub,2,gate,1),"port ownership")
	t.check(send("start_server",{"server":server}).ok,"start")
	t.check(send("assign_workload",{"server":server,"profile":"w_cloud_cpu"}).ok,"assign")
	ticks(100)
	t.check(w.shop.dc.earned==100 and w.shop.cash==20600,"10s settlement")
	t.check(send("assign_workload",{"server":server,"profile":"w_storage"}).ok,"second")
	t.check(service.live.nodes[server].tasks.w_storage.mbps==50 and service.live.nodes[server].tasks.w_cloud_cpu.mbps==50,"starter handles both jobs")
	t.check(not send("assign_workload",{"server":server,"profile":"w_hosting"}).ok,"limit")
	t.check(send("unpatch",{"edge":"l2"}).ok,"cut")
	ticks(100)
	t.check(w.shop.dc.earned==100 and service.live.nodes[server].status=="dc_isolated","cut stops payment")
	t.check(link(hub,2,gate,1),"reconnect")
	ticks(50)
	t.check(w.shop.dc.earned>100 and w.shop.biz.rp==15,"income resumes and milestones once")
	return true
