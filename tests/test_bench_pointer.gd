extends "res://tests/test_pointer.gd"

func run(t: SceneTree) -> bool:
	var main: Node = load("res://game/app/main.tscn").instantiate()
	t.root.add_child(main)
	main.menu.fields.slot = "test_"+WorldState.token()
	main.handle("solo")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F
	key.pressed = true
	t.root.push_input(key,true)
	var ui: Control = main.desk
	for i in 3:
		await t.process_frame
	t.check(ui.visible and not main.session.controls,"F open")
	click(t,ui.accept)
	click(t,ui.kit)
	var s: Node = main.session
	t.check(s.stock.cash==104500,"purchase kit mouse")
	for i in 7:
		s.submit_command("move_item",{"src":"store","from":i,"dst":"bag","to":i,"qty":1,"item":"e%d"%(i+1)})
	for i in 3:
		await t.process_frame
	var source: Vector2 = ui.buttons.e1.get_global_rect().get_center()
	var dest: Vector2 = ui.rig.global_position+ui.rig.center("case")
	var miss: Vector2 = ui.rig.global_position+Vector2(12,12)
	move(t,source,Vector2.ZERO,false)
	mouse(t,source,true)
	move(t,source+Vector2.RIGHT*18,Vector2.RIGHT*18,true)
	move(t,miss,miss-source-Vector2.RIGHT*18,true)
	mouse(t,miss,false)
	await t.process_frame
	t.check(ui.table().parts.is_empty() and s.stock.bags.p1[0]!=null,"miss keeps item")
	move(t,source,Vector2.ZERO,false)
	mouse(t,source,true)
	move(t,source+Vector2.RIGHT*18,Vector2.RIGHT*18,true)
	move(t,dest,dest-source-Vector2.RIGHT*18,true)
	mouse(t,dest,false)
	await t.process_frame
	t.check(ui.table().parts.has("case"),"drop onto 3D case")
	dest = ui.rig.global_position+ui.rig.center("motherboard")
	move(t,dest,Vector2.ZERO,false)
	mouse(t,dest,true)
	mouse(t,dest,false)
	t.check(ui.table().parts.has("motherboard"),"click projected marker")
	main.free()
	return true
