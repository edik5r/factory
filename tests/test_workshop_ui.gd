extends RefCounted

func key(main: Node, code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	main._input(event)

func run(t: SceneTree) -> bool:
	var main: Node = load("res://game/app/main.tscn").instantiate()
	t.root.add_child(main)
	main.menu.fields.slot = "test_"+WorldState.token()
	main.handle("solo")
	key(main,KEY_TAB)
	if not "panel" in main or not main.panel.visible:
		t.check(false,"Tab opens logistics")
		main.free()
		return false
	var panel: Control = main.panel
	t.check(not main.session.controls and panel.cells.store.size()==48 and panel.cells.bag.size()==24,"UI capacity")
	panel.select_product("workbench_basic")
	panel.purchase.pressed.emit()
	t.check(main.session.stock.cash==141000 and main.session.stock.store[0].uid=="e1","UI buy")
	panel.cells.store[0].pressed.emit()
	panel.cells.bag[0].pressed.emit()
	t.check(main.session.stock.bags.p1[0].uid=="e1","UI transfer")
	panel.select_product("fasteners")
	panel.quantity.value = 9
	panel.purchase.pressed.emit()
	panel.cells.store[0].pressed.emit()
	if not "move_count" in panel:
		t.check(false,"purchase and split need independent counts")
	else:
		panel.move_count.value = 3
		panel.cells.bag[1].pressed.emit()
		t.check(panel.quantity.value==9 and main.session.stock.store[0].qty==6 and main.session.stock.bags.p1[1].qty==3,"partial stack")
		panel.cells.bag[1]._drop_data(Vector2.ZERO,{"area":"store","slot":0,"item":"fasteners"})
		t.check(main.session.stock.bags.p1[1].qty==9,"drag remainder")
	key(main,KEY_Q)
	key(main,KEY_B)
	main.session.local.look = -0.5
	main.session.local.yaw = PI
	key(main,KEY_R)
	for i in 3:
		await t.physics_frame
	t.check(main.builder.ghost.visible and main.builder.angle==90 and main.builder.reason=="OK","rotated ghost")
	t.check(main.builder.ghost.get_child_count()>0,"preview includes actual equipment")
	main.builder.confirm()
	await t.physics_frame
	t.check(main.session.world.shop.placed.has("e1") and main.builder.models.has("e1"),"placed model")
	main.free()
	return true

