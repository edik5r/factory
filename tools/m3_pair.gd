extends SceneTree

var main: Node
var s: Node
var role: String
var port: int
var deadline: int
var slot := "m3_acceptance"

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	role = OS.get_cmdline_user_args()[0]
	port = int(OS.get_cmdline_user_args()[1])
	deadline = Time.get_ticks_msec()+38000
	main = load("res://game/app/main.tscn").instantiate()
	root.add_child(main)
	main.menu.fields.slot = slot
	main.menu.fields.name = role
	main.menu.fields.port = str(port)
	if role=="legacy":
		main.handle("solo")
		s = main.session
		for i in 3:
			if not build(i):
				quit(1)
				return
		main.open_bench("main")
		main.desk.orders.select(0)
		main.desk.accept.pressed.emit()
		main.desk.kit.pressed.emit()
		var items := collect()
		for item: Dictionary in items.slice(0,3):
			main.desk.pick(item.uid)
			main.desk.fit.pressed.emit()
		main.close_bench()
		print("M2 staged ",s.stock.cash," RP ",s.stock.biz.rp)
		main.handle("leave")
		print("PASS legacy")
		quit()
		return
	if role=="host":
		var loaded: Dictionary = main.store_service.load_world(slot)
		if not loaded.ok or loaded.state.shop.biz.rp!=5 or loaded.state.shop.cash!=182500 or loaded.state.shop.biz.tables.main.parts.size()!=3:
			print("FAIL migrate v3")
			quit(1)
			return
		main.prepare()
		s = main.session
		s.slot = slot
		s.store_service = main.store_service
		if s.host(port,"Host",loaded.state,true)!=OK:
			quit(1)
			return
		main.entered()
		main.open_bench("main")
		for item: Variant in s.stock.bags.p1:
			if item:
				main.desk.pick(item.uid)
				main.desk.fit.pressed.emit()
		main.desk.test_pc.pressed.emit()
		for i in 20:
			s.step(.5)
		main.desk.deliver.pressed.emit()
		main.close_bench()
		if s.stock.cash!=241000 or s.stock.biz.rp!=5 or not s.save().ok:
			quit(1)
			return
		print("M3 restored and sold saved PC ",s.stock.cash)
		s.submit_command("unlock_dc",{})
		s.submit_command("buy_infra",{})
		var devices := collect()
		for i in 3:
			s.submit_command("place_entity",{"slot":i,"item":devices[i].uid,"x":7+i,"z":11,"rotation":180})
		s.submit_command("buy_server",{})
		if not build(-1):
			quit(1)
			return
		var id: String = s.stock.bags.p1[0].uid
		s.submit_command("mount",{"rack":devices[0].uid,"item":id,"u":1})
		s.submit_command("patch",{"a":id,"ap":1,"b":devices[1].uid,"bp":1})
		s.submit_command("patch",{"a":devices[1].uid,"ap":2,"b":devices[2].uid,"bp":1})
		print("HOST_READY")
	else:
		main.menu.choose("language")
		main.handle("join")
		s = main.session
	while main.session and not s.avatar and Time.get_ticks_msec()<deadline:
		await physics_frame
	if not main.session or not s.avatar:
		quit(1)
		return
	if not s.controls:
		main.pause(false)
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_N
	root.push_input(key,true)
	for i in 4:
		await process_frame
	var ui: Control = main.monitor
	if not ui.visible:
		print("FAIL open")
		quit(1)
		return
	if role=="client":
		click(ui.power)
		while s.live.nodes.values()[0].status!="dc_ready" and Time.get_ticks_msec()<deadline:
			await physics_frame
		click(ui.tasks.w_cloud_cpu)
		while s.live.cps==0 and Time.get_ticks_msec()<deadline:
			await physics_frame
		click(ui.tasks.w_storage)
	while (s.live.cps!=8 or s.stock.dc.earned<16) and Time.get_ticks_msec()<deadline:
		await physics_frame
	if s.live.cps!=8 or s.stock.dc.earned<16 or s.stock.cash!=45500+s.stock.dc.earned:
		print("FAIL telemetry ",role," ",s.live.cps," cash ",s.stock.cash)
		quit(1)
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://"+role+".png")
	print("LIVE ",role," ",s.live.cps," cash ",s.stock.cash," earned ",s.stock.dc.earned)
	main.close_dc()
	if role=="host":
		while s.avatar and Time.get_ticks_msec()<deadline:
			await physics_frame
	else:
		for i in 45:
			await physics_frame
	main.handle("leave")
	print("PASS ",role)
	quit()

func click(control: Control) -> void:
	var p := control.get_global_rect().get_center()
	var movement := InputEventMouseMotion.new()
	movement.position = p
	movement.global_position = p
	root.push_input(movement,true)
	for down: bool in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = p
		event.global_position = p
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		root.push_input(event,true)

# INSERT_BUILD
