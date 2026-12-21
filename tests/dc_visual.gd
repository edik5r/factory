extends SceneTree

var main: Node
var slot := "test_"+WorldState.token()
var s: Node
var panel: Control
var start: int
var first_tick: int
var active := false
var cuts := 0
var restored := 0
var prior := 0
var seen := -1

func _initialize() -> void:
	call_deferred("run")

func capture(label: String) -> void:
	if DisplayServer.get_name()=="headless" or "soak" in OS.get_cmdline_user_args():
		return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://logs/m3_"+label+str(root.size.x)+".png")

func collect() -> Array:
	var items: Array = s.stock.store.filter(func(item: Variant) -> bool: return item!=null)
	for i in items.size():
		s.submit_command("move_item",{"src":"store","from":i,"dst":"bag","to":i,"qty":1,"item":items[i].uid})
	return items

func build(index: int) -> bool:
	main.open_bench("main")
	var ui: Control = main.desk
	if index>=0:
		ui.orders.select(index)
		ui.accept.pressed.emit()
		ui.kit.pressed.emit()
	for item: Dictionary in collect():
		ui.pick(item.uid)
		ui.fit.pressed.emit()
	ui.test_pc.pressed.emit()
	for i in 20:
		s.step(.5)
	if ui.table().due!=-1:
		return false
	if index>=0:
		ui.deliver.pressed.emit()
	else:
		ui.pack.pressed.emit()
	main.close_bench()
	return true

func open() -> void:
	main.open_dc()
	panel = main.monitor

func setup() -> bool:
	main.menu.fields.slot = slot
	main.handle("solo")
	s = main.session
	if not main.has_method("open_dc"):
		print("FAIL missing monitor")
		return false
	for i in 3:
		if not build(i):
			return false
	open()
	panel.unlock.pressed.emit()
	panel.infra.pressed.emit()
	s.submit_command("buy",{"def_id":"grid_supply_v1","qty":1})
	main.close_dc()
	var devices := collect()
	if devices.size()!=4:
		return false
	for i in 4:
		s.submit_command("place_entity",{"slot":i,"item":devices[i].uid,"x":7+i,"z":11,"rotation":180})
	var p_grid: Vector3 = WorldState.Shop.Cabling.endpoint_pos(s.stock,devices[3].uid)
	var p_rack: Vector3 = WorldState.Shop.Cabling.endpoint_pos(s.stock,devices[0].uid)
	s.submit_command("route_cable",{"kind":"power","a":devices[3].uid,"ap":1,"b":devices[0].uid,"bp":1,"gauge":2.5,"points":WorldState.Shop.Cabling.default_points(p_grid,p_rack)})
	open()
	panel.kit.pressed.emit()
	main.close_dc()
	if not build(-1):
		return false
	open()
	panel.units[3].pressed.emit()
	panel.mount.pressed.emit()
	if not s.stock.dc.servers:
		return false
	var id: String = s.stock.dc.servers.keys()[0]
	var hub: String = devices[1].uid
	var gate: String = devices[2].uid
	panel.choose_port(panel.source,id,1)
	panel.choose_port(panel.dest,hub,1)
	panel.patch.pressed.emit()
	panel.choose_port(panel.source,hub,2)
	panel.choose_port(panel.dest,gate,1)
	panel.patch.pressed.emit()
	panel.power.pressed.emit()
	panel.tasks.w_cloud_cpu.pressed.emit()
	panel.tasks.w_storage.pressed.emit()
	for i in 6:
		s.step(.5)
	await capture("monitor")
	if panel.size.x>1270 or panel.size.y>700 or s.stock.dc.earned<=0 or s.live.nodes[id].mbps!=100 or main.builder.servers.size()!=1 or main.builder.lines.size()!=2:
		print("FAIL monitor ",panel.size," ",s.live)
		return false
	main.close_dc()
	main.hud.until = 0
	s.local.yaw = PI
	s.local.look = -.11
	for i in 5:
		await physics_frame
	await capture("room")
	open()
	panel.disconnect_line.pressed.emit()
	await capture("cut")
	if s.live.cps!=0:
		return false
	panel.choose_port(panel.source,id,1)
	panel.choose_port(panel.dest,hub,1)
	panel.patch.pressed.emit()
	if s.live.cps<=0:
		return false
	main.close_dc()
	main.handle("leave")
	main.handle("continue")
	s = main.session
	open()
	return s.live.cps>0 and s.stock.dc.earned>0

func finish(ok: bool) -> void:
	active = false
	if main.session:
		main.close_game()
	var dir := ProjectSettings.globalize_path("user://saves/"+slot)
	if DirAccess.dir_exists_absolute(dir):
		for file: String in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir+"/"+file)
		DirAccess.remove_absolute(dir)
	print("PASS datacenter" if ok else "FAIL datacenter")
	quit(0 if ok else 1)

func run() -> void:
	main = load("res://game/app/main.tscn").instantiate()
	root.add_child(main)
	if "en" in OS.get_cmdline_user_args():
		main.menu.choose("language")
	if not await setup():
		finish(false)
		return
	print("M3 cash ",s.stock.cash," earned ",s.stock.dc.earned," cents/s ",s.live.cps)
	if "soak" not in OS.get_cmdline_user_args():
		finish(true)
		return
	start = Time.get_ticks_msec()
	first_tick = s.world.tick
	active = true

func _process(_dt: float) -> bool:
	if not active:
		return false
	var ms := Time.get_ticks_msec()-start
	var sec := floori(ms/1000.0)
	if seen==sec:
		return false
	seen = sec
	var id: String = s.stock.dc.servers.keys()[0]
	if sec%60==20:
		s.submit_command("unpatch",{"edge":"l2" if cuts==0 else "l%d"%(3+cuts)})
		cuts += 1
	elif sec%60==22:
		# Let the last pre-cut fraction clear the one-second payment window.
		prior = s.stock.dc.earned
	elif sec%60==25:
		if s.live.cps!=0 or prior!=s.stock.dc.earned:
			finish(false)
			return false
		var hub: String = s.stock.dc.cables.l3[2]
		var gateway := ""
		for key: String in s.stock.placed:
			if s.stock.placed[key].def_id=="gateway_100":
				gateway = key
		s.submit_command("patch",{"a":hub,"ap":2,"b":gateway,"bp":1})
		if s.live.cps<=0:
			finish(false)
			return false
	elif sec%60==40:
		main.close_dc()
		main.handle("leave")
		main.handle("continue")
		s = main.session
		open()
		restored += 1
		if s.live.cps<=0 or s.stock.dc.earned<=prior:
			finish(false)
			return false
	if sec%60==0:
		print("M3 elapsed ",ms," tick ",s.world.tick," earned ",s.stock.dc.earned," cuts ",cuts," restored ",restored)
	if ms>=600000:
		finish(cuts>=10 and restored>=10 and s.world.tick-first_tick>=5900)
	return false
