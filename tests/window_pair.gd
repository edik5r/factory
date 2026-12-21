extends SceneTree

var main: Node
var role: String
var port: int
var deadline: int

func _initialize() -> void:
	call_deferred("begin")

func begin() -> void:
	role = OS.get_cmdline_user_args()[0]
	port = int(OS.get_cmdline_user_args()[1])
	deadline = Time.get_ticks_msec()+25000
	main = load("res://game/app/main.tscn").instantiate()
	root.add_child(main)
	main.menu.fields.name = role
	main.menu.fields.port = str(port)
	main.menu.fields.slot = "visual"
	if role == "host":
		main.prepare()
		main.session.slot = "visual"
		main.session.store_service = main.store_service
		if main.session.host(port,"Host",null,true)!=OK:
			quit(1)
			return
		main.entered()
		print("HOST_READY")
	else:
		main.handle("join")
	while main.session and not main.session.avatar and Time.get_ticks_msec()<deadline:
		await physics_frame
	if not main.session or not main.session.avatar:
		quit(1)
		return
	var s: Node = main.session
	if role == "client":
		s.local.yaw = PI/2
		for i in 12:
			await physics_frame
		await shot("friend")
		s.local.yaw = 0
		Input.action_press("move_forward")
		while s.local.position.z > -1.3 and Time.get_ticks_msec()<deadline:
			await physics_frame
		Input.action_release("move_forward")
		s.local.yaw = 0.96
		s.local.look = -0.23
		for i in 20:
			await physics_frame
		s.submit_command("toggle_switch",{})
	else:
		s.local.yaw = -0.53
	while not s.view.switch_on and Time.get_ticks_msec()<deadline:
		await physics_frame
	if not s.view.switch_on:
		quit(1)
		return
	await shot(role)
	if role == "host":
		while s.avatar and Time.get_ticks_msec()<deadline:
			await physics_frame
		if s.avatar:
			quit(1)
			return
	else:
		for i in 30:
			await physics_frame
	main.handle("leave")
	print("PASS window ",role)
	quit()

func shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://logs/"+label+".png")

