extends SceneTree

var main: Node
var slot := "test_"+WorldState.token()
var started: int
var count := 0

func _initialize() -> void:
	call_deferred("run")

func capture(label: String) -> void:
	if DisplayServer.get_name()=="headless" or count>0:
		return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://logs/m1_"+label+str(root.size.x)+".png")

func cycle() -> bool:
	main.menu.fields.slot = slot
	main.handle("solo")
	main.open_panel()
	var panel: Control = main.panel
	for id: String in ["rack_frame","case_arc_s","fasteners","workbench_basic","storage_crate"]:
		panel.select_product(id)
		panel.quantity.value = 12 if id=="fasteners" else 1
		panel.purchase.pressed.emit()
	for i in 4:
		panel.cells.store[i].pressed.emit()
		if i==2:
			panel.move_count.value = 5
		panel.cells.bag[i].pressed.emit()
	panel.cells.bag[0].pressed.emit()
	await process_frame
	await capture("store")
	if panel.size.x>1248 or panel.size.y>688 or panel.build.disabled:
		print("FAIL panel ",panel.size)
		return false
	panel.build.pressed.emit()
	var s: Node = main.session
	s.local.yaw = PI
	s.local.look = -0.5
	for i in 4:
		await physics_frame
	await capture("ghost")
	main.builder.confirm()
	if not s.stock.placed.has("e1"):
		return false
	s.submit_command("place_entity",{"slot":1,"item":"e2","x":10,"z":11,"rotation":90})
	s.submit_command("connect_ports",{"a":"e1","b":"e2"})
	if s.stock.links.size()!=1 or main.builder.wires.size()!=1:
		return false
	s.local.yaw = -2.8
	s.local.look = -0.16
	for i in 4:
		await physics_frame
	await capture("placed")
	main.handle("leave")
	main.handle("continue")
	if main.builder.wires.size()!=1 or main.session.stock.bags.p1[2].qty!=5 or main.session.stock.store[2].qty!=7:
		return false
	main.session.submit_command("disconnect_ports",{"a":"e1","b":"e2"})
	main.session.submit_command("remove_entity",{"item":"e1"})
	if main.builder.wires.size()!=0 or main.session.stock.bags.p1[0].uid!="e1":
		return false
	main.handle("leave")
	return true

func cleanup() -> void:
	var dir := ProjectSettings.globalize_path("user://saves/"+slot)
	if DirAccess.dir_exists_absolute(dir):
		for file: String in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir+"/"+file)
		DirAccess.remove_absolute(dir)

func run() -> void:
	main = load("res://game/app/main.tscn").instantiate()
	root.add_child(main)
	if "en" in OS.get_cmdline_user_args():
		main.menu.choose("language")
	started = Time.get_ticks_msec()
	while true:
		var ok := await cycle()
		cleanup()
		if not ok:
			print("FAIL workshop cycle")
			quit(1)
			return
		count += 1
		if not "soak" in OS.get_cmdline_user_args() or Time.get_ticks_msec()-started>=600000:
			break
		for i in 240:
			await physics_frame
	print("PASS workshop ",count," cycles ",Time.get_ticks_msec()-started," ms")
	quit()

