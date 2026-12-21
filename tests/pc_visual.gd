extends "res://tests/workshop_visual.gd"

func shot(label: String) -> void:
	if DisplayServer.get_name()=="headless":
		return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://logs/m2_"+label+str(root.size.x)+".png")

func cycle() -> bool:
	main.menu.fields.slot = slot
	main.handle("solo")
	if not main.has_method("open_bench"):
		print("FAIL workbench missing")
		return false
	main.open_bench("main")
	var ui: Control = main.desk
	var s: Node = main.session
	ui.accept.pressed.emit()
	ui.kit.pressed.emit()
	if s.stock.cash!=104500:
		return false
	main.close_bench()
	main.open_panel()
	for i in 7:
		main.panel.cells.store[i].pressed.emit()
		main.panel.cells.bag[i].pressed.emit()
	main.close_panel()
	main.open_bench("main")
	await process_frame
	await shot("order")
	for i in 7:
		ui.pick("e%d"%(i+1))
		ui.fit.pressed.emit()
	if ui.table().parts.size()!=7:
		return false
	ui.test_pc.pressed.emit()
	for i in 9:
		s.step(.5)
	await shot("test")
	for i in 20:
		s.step(0.5)
	await shot("ready")
	if ui.deliver.disabled or ui.size.x>1270 or ui.size.y>710:
		print("FAIL size ",ui.size," ",ui.table())
		return false
	ui.deliver.pressed.emit()
	ui.orders.select(3)
	ui.accept.pressed.emit()
	await shot("fault")
	if s.stock.cash!=163000 or not ui.table().fault:
		return false
	ui.detach("ram1")
	ui.pick("advance")
	ui.fit.pressed.emit()
	ui.test_pc.pressed.emit()
	main.close_bench()
	main.handle("leave")
	main.handle("continue")
	main.open_bench("main")
	for i in 20:
		main.session.step(0.5)
	ui = main.desk
	ui.deliver.pressed.emit()
	var ok: bool = main.session.stock.cash==170500
	s = main.session
	for idx in [1,2]:
		ui.orders.select(idx)
		ui.accept.pressed.emit()
		ui.kit.pressed.emit()
		var items: Array = s.stock.store.filter(func(item: Variant) -> bool: return item!=null)
		if items.size()!=7+idx:
			return false
		for i in items.size():
			s.submit_command("move_item",{"src":"store","from":i,"dst":"bag","to":i,"qty":1,"item":items[i].uid})
		for item: Dictionary in items:
			ui.pick(item.uid)
			ui.fit.pressed.emit()
		ui.test_pc.pressed.emit()
		for i in 20:
			s.step(.5)
		ui.rig.turn(1)
		await shot("gaming" if idx==1 else "station")
		if ui.deliver.disabled:
			return false
		ui.deliver.pressed.emit()
	ok = ok and s.stock.biz.rp==5
	main.close_bench()
	main.handle("leave")
	return ok
