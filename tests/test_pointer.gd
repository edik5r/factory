extends RefCounted

func mouse(t: SceneTree, pos: Vector2, down: bool) -> void:
	var click := InputEventMouseButton.new()
	click.position = pos
	click.global_position = pos
	click.button_index = MOUSE_BUTTON_LEFT
	click.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	click.pressed = down
	t.root.push_input(click,true)

func move(t: SceneTree, pos: Vector2, delta: Vector2, pressed: bool) -> void:
	var event := InputEventMouseMotion.new()
	event.position = pos
	event.global_position = pos
	event.relative = delta
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	t.root.push_input(event,true)

func click(t: SceneTree, control: Control) -> void:
	var pos := control.get_global_rect().get_center()
	move(t,pos,Vector2.ZERO,false)
	mouse(t,pos,true)
	mouse(t,pos,false)

func run(t: SceneTree) -> bool:
	var main: Node = load("res://game/app/main.tscn").instantiate()
	t.root.add_child(main)
	main.menu.fields.slot = "test_"+WorldState.token()
	main.handle("solo")
	main.open_panel()
	var panel: Control = main.panel
	for i in 3:
		await t.process_frame
	click(t,panel.listings.get_node("fasteners"))
	panel.quantity.value = 6
	click(t,panel.purchase)
	t.check(main.session.stock.cash==149400,"mouse purchase")
	var source: Vector2 = panel.cells.store[0].get_global_rect().get_center()
	var dest: Vector2 = panel.cells.bag[0].get_global_rect().get_center()
	move(t,source,Vector2.ZERO,false)
	mouse(t,source,true)
	move(t,source+Vector2.RIGHT*18,Vector2.RIGHT*18,true)
	move(t,dest,dest-source-Vector2.RIGHT*18,true)
	mouse(t,dest,false)
	await t.process_frame
	var stack: Variant = main.session.stock.bags.p1[0]
	t.check(stack!=null and stack.qty==6 and not main.session.stock.store[0],"real pointer drag")
	click(t,panel.journal)
	t.check(panel.ledger.visible and panel.ledger.item_count==1,"receipt list")
	main.free()
	return true

