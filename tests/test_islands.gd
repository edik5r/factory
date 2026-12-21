extends "res://tests/test_dc.gd"

func run(t: SceneTree) -> bool:
	if not setup() or not mount(1) or not link(server,1,hub,1) or not link(hub,2,gate,1):
		return false
	var api: Script = load("res://game/domain/flow.gd")
	send("start_server",{"server":server})
	send("assign_workload",{"server":server,"profile":"w_hosting"})
	var s: Dictionary = w.shop.duplicate(true)
	var second := "e202"
	s.dc.servers[second] = s.dc.servers[server].duplicate(true)
	s.dc.servers[second].u = 3
	s.biz.packed[second] = s.biz.packed[server].duplicate(true)
	s.dc.cables.l3 = [second,1,hub,3]
	var view: Dictionary = api.solve(s)
	t.check(view.nodes[server].mbps==50 and view.nodes[second].mbps==50 and view.cps==20,"N01 two physical NICs")
	s.placed.e203 = s.placed[hub].duplicate()
	s.placed.e204 = s.placed[gate].duplicate()
	s.dc.cables.l3[2] = "e203"
	s.dc.cables.l4 = ["e203",2,"e204",1]
	view = api.solve(s)
	t.check(view.nodes[server].mbps==80 and view.nodes[second].mbps==80,"N02 disjoint")
	s.placed.e205 = s.placed[hub].duplicate()
	s.placed.e206 = s.placed[hub].duplicate()
	s.dc.cables.l2 = [hub,2,"e205",1]
	s.dc.cables.l5 = ["e205",2,"e206",1]
	s.dc.cables.l6 = ["e206",2,gate,1]
	view = api.solve(s)
	t.check(view.nodes[server].status=="dc_fault" and view.nodes[server].cps==0 and view.nodes[second].cps==16,"SLA 4.3 > 4ms")
	var b: Dictionary = s.dc.servers[second]
	b.jobs = {"w_ai_gpu":{}}
	view = api.solve(s)
	t.check(view.nodes[second].tasks.w_ai_gpu.reason=="vram_gb","VRAM gate")
	s.biz.packed[second].gpu.def_id = "gpu_flux_12"
	view = api.solve(s)
	t.check(view.nodes[second].cps==25,"AI 200Mbps limited to 100")
	var dc: Script = load("res://game/domain/datacenter.gd")
	var simulated := {"nodes":{server:{"tasks":{"w_hosting":{"cps":api.rate(10,1,.6,1)*5}}}}}
	for i in 100:
		dc.advance(w.shop,simulated,i+1)
	t.check(w.shop.dc.earned==300,"N02 settlement")
	var rep: Script = load("res://game/net/replication.gd")
	if not rep.has_method("payment"):
		t.check(false,"missing recurring revenue delta")
		return false
	var packet: Dictionary = rep.payment(w)
	t.check(packet.cash==w.shop.cash and packet.earned==300 and not packet.has("bags") and var_to_bytes(packet).size()<2048,"bounded settlement")
	return true
