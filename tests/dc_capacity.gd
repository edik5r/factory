extends "res://tests/dc_visual.gd"

func run() -> void:
	main = load("res://game/app/main.tscn").instantiate()
	root.add_child(main)
	if not await setup():
		finish(false)
		return
	main.close_dc()
	var id: String = s.stock.dc.servers.keys()[0]
	var rack: String = s.stock.dc.servers[id].rack
	var hub: String = s.stock.dc.cables.l3[2]
	for job: String in ["w_cloud_cpu","w_storage"]:
		s.submit_command("cancel_workload",{"server":id,"profile":job})
	s.submit_command("assign_workload",{"server":id,"profile":"w_hosting"})
	var port := 3
	for u: int in [1,5,7,9,11]:
		# Finance each subsequent purchase exclusively with real host settlements.
		var limit: int = s.world.tick+65000
		while s.world.shop.cash<95000 and s.world.tick<limit:
			s.step(.5)
		if s.world.shop.cash<95000:
			finish(false)
			return
		s.submit_command("buy_server",{})
		if not build(-1):
			finish(false)
			return
		var uid: String = s.stock.bags.p1[0].uid
		s.submit_command("mount",{"item":uid,"u":3,"rack":rack})
		if s.stock.bags.p1[0]==null:
			finish(false)
			return
		s.submit_command("mount",{"item":uid,"u":u,"rack":rack})
		s.submit_command("patch",{"a":uid,"ap":1,"b":hub,"bp":port})
		s.submit_command("start_server",{"server":uid})
		s.submit_command("assign_workload",{"server":uid,"profile":"w_hosting"})
		port += 1
		print("U ",u," active ",s.live.nodes.size()," cps ",s.live.cps," tick ",s.world.tick)
	if s.live.nodes.size()!=6 or not is_equal_approx(s.live.cps,20.0) or not s.save().ok:
		finish(false)
		return
	main.handle("leave")
	main.handle("continue")
	s = main.session
	if s.live.nodes.size()!=6 or s.stock.dc.cables.size()!=7 or s.stock.biz.rp!=15:
		finish(false)
		return
	var total := 0.0
	for node: Dictionary in s.live.nodes.values():
		if not is_equal_approx(node.mbps,100.0/6):
			finish(false)
			return
		total += node.mbps
	s.local.yaw = PI
	s.local.look = -.11
	main.hud.until = 0
	for i in 6:
		await physics_frame
	await capture("full")
	open()
	await capture("busy")
	var income: int = s.world.shop.dc.earned
	var pending := balance_pending()
	for i in 120:
		s.step(.5)
	var delta: int = s.world.shop.dc.earned-income
	print("CAPACITY 6 x 80 Mbps = ",total," allocated, 60s paid ",delta," cents")
	var settled := delta+balance_pending()-pending
	print("CAPACITY incl. pending cents ",settled)
	# Each tick rounds each contract to the nearest millionth of a cent.
	var error_bound := 6*600*0.5/1000000.0
	finish(is_equal_approx(total,100.0) and absf(settled-1200)<=error_bound)

func balance_pending() -> float:
	var micros := 0
	for node: Dictionary in s.world.shop.dc.servers.values():
		micros += node.jobs.w_hosting.carry
	return micros/1000000.0
