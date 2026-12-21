extends SceneTree

var main: Node
var started := 0
var duration := 0
var cycles := 0

func shot(key: String) -> void:
	if DisplayServer.get_name()=="headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://logs/"+key+str(root.size.x)+".png")

func _initialize() -> void:
	call_deferred("run")

func press(key: String) -> void:
	var btn: Button = main.menu.find_child(key,true,false)
	btn.grab_focus()
	var e := InputEventAction.new()
	e.action = "ui_accept"
	e.pressed = true
	root.push_input(e,true)
	e.pressed = false
	root.push_input(e,true)

func run() -> void:
	main = load("res://game/app/main.tscn").instantiate()
	root.add_child(main)
	main.menu.fields.slot = "test_"+WorldState.token()
	await process_frame
	await shot("menu")
	press("solo")
	if not main.session:
		print("FAIL button")
		quit(1)
		return
	started = Time.get_ticks_msec()
	if "soak" in OS.get_cmdline_user_args():
		duration = 600000
	while true:
		var s: Node = main.session
		if not s.controls:
			main.pause(false)
		Input.action_press("move_forward")
		for i in 12:
			await physics_frame
		Input.action_release("move_forward")
		s.local.look = -0.24
		for i in 4:
			await physics_frame
		if cycles==0:
			await shot("play")
			if main.hud.prompt.get_global_rect().position.x<0 or absf(main.hud.footer.get_global_rect().get_center().x-640)>2:
				print("FAIL HUD outside center")
				quit(1)
				return
		var rev: int = s.world.revision
		Input.action_press("interact")
		await physics_frame
		await physics_frame
		Input.action_release("interact")
		if s.world.revision!=rev+1:
			print("FAIL interaction ",s.local.position)
			quit(1)
			return
		main.pause(true)
		press("save")
		if cycles==0:
			await shot("pause")
		press("leave")
		press("continue")
		if not main.session or main.session.world.revision!=rev+1:
			print("FAIL continue")
			quit(1)
			return
		cycles += 1
		if Time.get_ticks_msec()-started>=duration:
			break
		Input.action_press("move_back")
		for i in 12:
			await physics_frame
		Input.action_release("move_back")
		for i in 480:
			await physics_frame
	main.handle("leave")
	var dir := ProjectSettings.globalize_path("user://saves/"+main.menu.fields.slot)
	for file: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir+"/"+file)
	DirAccess.remove_absolute(dir)
	print("PASS visual ",cycles," cycles ",Time.get_ticks_msec()-started," ms")
	quit()

