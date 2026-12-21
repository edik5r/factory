extends SceneTree

var s: Node
var role := ""
var scenario := ""
var base := ""
var stage := 0
var deadline := 0
var done := false
var previous := -1

func event(key: String, data: Dictionary = {}) -> void:
	data.event = key
	print("SF_EVENT ",JSON.stringify(data))

func finish(code: int = 0) -> void:
	done = true
	quit(code)

func _initialize() -> void:
	call_deferred("begin")

func begin() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[args.find("--role")+1]
	scenario = args[args.find("--scenario")+1]
	base = args[args.find("--run-id")+1]
	var port := int(args[args.find("--port")+1])
	deadline = Time.get_ticks_msec()+44000
	var room: Node = load("res://game/world/workshop.tscn").instantiate()
	root.add_child(room)
	if not ResourceLoader.exists("res://game/net/transport.gd"):
		event("failed",{"reason":"missing transport"})
		finish(1)
		return
	s = load("res://game/app/session.gd").new()
	s.room = room
	s.name = "Session"
	root.add_child(s)
	s.failed.connect(func(reason: String) -> void:
		if scenario=="silent":
			event("expired")
			finish()
			return
		event("failed",{"reason":reason})
		finish())
	s.connected.connect(connected)
	s.result.connect(reply)
	s.departed.connect(func() -> void: event("disconnected",{"lease":s.world.lease_owner,"rev":s.world.revision}))
	if role == "host":
		var saved: WorldState
		if scenario in ["restore","warehouse","clinic"]:
			saved = load("res://game/persistence/save_service.gd").new(base).load_world("smoke").state
		if scenario=="dc":
			var demo: RefCounted = load("res://tests/test_dc.gd").new()
			if not demo.setup() or not demo.mount(1) or not demo.link(demo.server,1,demo.hub,1) or not demo.link(demo.hub,2,demo.gate,1):
				finish(1)
				return
			saved = demo.w
			saved.players.erase("p2")
			saved.shop.bags.erase("p2")
			saved.next_id = 2
			saved.world_id = WorldState.token()
			demo.service.release_disconnected("p1")
		var err: Error = s.host(port,"Host",saved,true)
		if err != OK:
			event("failed",{"reason":"BIND"})
			finish()
			return
		event("ready",{"tick":s.world.tick})
	else:
		if scenario == "wrong":
			s.protocol = 1
		if scenario=="silent":
			s.setup_network()
			s.net.joined.connect(func() -> void:
				s.net.peer.get_peer(1).set_timeout(8,1500,3000)
				s.command.rpc_id(1,"fake",{}))
			s.net.join("127.0.0.1",port)
			return
		s.join("127.0.0.1",port,"Friend",base+"/absent" if scenario=="absent" else base)

func connected() -> void:
	event("connected",{"id":s.my_id,"rev":s.view.revision,"value":s.view.switch_on})
	if scenario=="dc":
		s.submit_command("start_server",{"server":s.stock.dc.servers.keys()[0]})
		return
	if scenario=="clinic":
		s.submit_command("claim_bench",{"bench":"main"})
		return
	if scenario=="warehouse":
		event("warehouse",{"cash":s.stock.cash,"private":s.stock.bags.keys()==["p2"],"rack":s.stock.placed.has("e1")})
		s.submit_command("buy",{"def_id":"workbench_basic","qty":1})
		return
	if scenario=="restore":
		stage = 20
		s.submit_command("buy",{"def_id":"rack_frame","qty":1})
		return
	if scenario == "reconnect":
		var old := FileAccess.get_file_as_string(base+"/prior")
		if old == s.session_id or s.view.lease_owner != "":
			finish(1)
			return
		stage = 6
		s.command.rpc_id(1,old,{"protocol":4,"command_id":9,"kind":"toggle_switch","payload":{}})
		return
	if scenario != "basic":
		finish(1)
		return
	FileAccess.open(base+"/prior",FileAccess.WRITE).store_string(s.session_id)
	s.movement.rpc_id(1,{"position":[0,1,-2]})
	s.controls = true
	s.submit_command("toggle_switch",{})

func reply(r: Dictionary) -> void:
	event("command_result",{"code":r.code,"rev":r.revision,"value":r.switch_on})
	if scenario=="dc":
		if not r.ok:
			finish(1)
		elif stage==0:
			stage = 1
			s.submit_command("assign_workload",{"server":s.stock.dc.servers.keys()[0],"profile":"w_cloud_cpu"})
		return
	if scenario=="clinic":
		if role=="host":
			return
		if not r.ok:
			finish(1)
			return
		stage += 1
		match stage:
			1: s.submit_command("accept_contract",{"bench":"main","order":"repair"})
			2: s.submit_command("remove_part",{"bench":"main","slot":"ram1"})
			3: s.submit_command("install_part",{"bench":"main","slot":"ram1","item":"advance"})
			4: s.submit_command("start_test",{"bench":"main"})
		return
	if scenario=="warehouse":
		if stage==0 and r.ok:
			stage = 1
			s.submit_command("move_item",{"src":"store","from":0,"dst":"bag","to":0,"qty":1,"item":"e2"})
		elif stage==1 and r.ok:
			stage = 2
			s.submit_command("place_entity",{"slot":0,"item":"e2","x":11,"z":9,"rotation":90})
		elif stage==2 and r.code=="OCCUPIED":
			stage = 3
			event("retained",{"uid":s.stock.bags.p2[0].uid})
		return
	if scenario=="restore":
		if not r.ok:
			finish(1)
			return
		stage += 1
		match stage:
			21:
				s.command.rpc_id(1,s.session_id,{"protocol":4,"command_id":1,"kind":"buy","payload":{"def_id":"rack_frame","qty":1}})
			22:
				s.submit_command("move_item",{"src":"store","from":0,"dst":"bag","to":0,"qty":1,"item":"e1"})
			23:
				s.submit_command("place_entity",{"slot":0,"item":"e1","x":11,"z":9,"rotation":90})
		return
	if r.code == "OUT_OF_RANGE" and stage == 0:
		stage = 1
		Input.action_press("move_forward")
	elif stage == 2 and r.ok:
		stage = 3
		s.command.rpc_id(1,s.session_id,{"protocol":4,"command_id":2,"kind":"toggle_switch","payload":{}})
	elif stage == 3 and r.ok:
		stage = 4
		s.submit_command("claim_lease",{})
	elif stage == 4 and r.ok:
		stage = 5
		s.submit_command("toggle_switch",{"player_id":"p1"})
	elif stage == 6 and r.code=="UNAUTHORIZED":
		stage = 7
		s.hello.rpc_id(1,4,"0.1.0-datacenter-1","Friend","")

func _process(_dt: float) -> bool:
	if not s or done:
		return false
	if Time.get_ticks_msec()>deadline:
		event("failed",{"reason":"probe deadline"})
		finish(1)
	if scenario=="silent" and s.net and s.net.peer.get_connection_status()==MultiplayerPeer.CONNECTION_DISCONNECTED:
		event("expired")
		finish()
	if s.view and s.view.revision != previous:
		previous = s.view.revision
		event("snapshot",{"rev":previous,"value":s.view.switch_on})
	if scenario=="dc" and s.stock and s.stock.dc.earned>0:
		var node: Dictionary = s.live.nodes.values()[0]
		if stage<2:
			event("rent",{"cash":s.stock.cash,"mbps":node.mbps,"rate":node.cps,"earned":s.stock.dc.earned})
			stage = 2
			if role=="client":
				s.submit_command("unpatch",{"edge":"l2"})
		elif node.status=="dc_isolated" and stage==2:
			stage = 3
			event("cut",{"rate":node.cps,"earned":s.stock.dc.earned})
	if scenario=="clinic" and s.stock:
		var b: Dictionary = s.stock.biz.tables.get("main",{})
		if role=="host" and stage==0 and b.get("due",0)>0:
			stage = 1
			event("testing",{"parts":b.parts.size(),"owner":b.owner})
			s.submit_command("claim_bench",{"bench":"main"})
		if role=="client" and stage==5 and b.get("due")==-1:
			stage = 6
			s.submit_command("deliver_pc",{"bench":"main"})
		if s.stock.biz.jobs.has("repair"):
			event("paid",{"cash":s.stock.cash,"rp":s.stock.biz.rp})
			scenario = "verified"
	if scenario=="restore" and previous==6 and "stock" in s and s.stock.placed.has("e1"):
		event("built",{"cash":s.stock.cash,"private":s.stock.bags.size()==1,"yaw":s.stock.placed.e1.rotation})
		scenario = "verified"
	if scenario=="basic" and role == "client" and stage == 1 and s.local.position.z < -1.32:
		Input.action_release("move_forward")
		stage = 2
		s.submit_command("toggle_switch",{})
	if FileAccess.file_exists(base+"/"+role+".stop"):
		if role=="host":
			if not load("res://game/persistence/save_service.gd").new(base).save_world(s.world,"datacenter" if scenario=="dc" else "smoke").ok:
				finish(1)
				return false
			event("saved",{"tick":s.world.tick})
		s.shutdown()
		finish()
	return false
