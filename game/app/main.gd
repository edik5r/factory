extends Node

@onready var room := $Workshop
@onready var menu := $Menu
@onready var hud := $HUD
var session: Node

func _ready() -> void:
	hud.hide()
	menu.enabled.append_array(["solo","resume","leave"])
	menu.show_page("main")
	menu.action.connect(handle)

func prepare() -> void:
	session = preload("res://game/app/session.gd").new()
	session.name = "Session"
	session.room = room
	add_child(session)
	session.result.connect(feedback)

func feedback(reply: Dictionary) -> void:
	if not reply.ok:
		hud.flash(menu.tr_key(reply.code))

func handle(key: String) -> void:
	if key == "exit":
		get_tree().quit()
	elif key == "solo":
		if not WorldState.valid_name(menu.fields.name):
			menu.status.text = menu.tr_key("INVALID")
			return
		prepare()
		session.start(menu.fields.name)
		pause(false)
		hud.flash(menu.tr_key("hint"))
	elif key == "resume":
		pause(false)
	elif key == "leave":
		close_game()

func close_game(reason: String = "") -> void:
	session.free()
	session = null
	room.preview.current = true
	room.set_switch_visual(false)
	hud.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.show_page("main",reason)

func pause(open: bool) -> void:
	session.controls = not open
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
	hud.visible = not open
	menu.visible = open
	if open:
		menu.show_page("pause")
	else:
		session.local.get_node("Eye").fov = menu.fov
		hud.footer.text = menu.tr_key("controls")

func _input(event: InputEvent) -> void:
	if not session or not session.local:
		return
	if event.is_action_pressed("pause"):
		pause(not menu.visible)
		get_viewport().set_input_as_handled()
	elif session.controls and event is InputEventMouseMotion:
		var p: Node = session.local
		p.yaw = wrapf(p.yaw-event.relative.x*menu.sensitivity,-PI,PI)
		p.look = clampf(p.look-event.relative.y*menu.sensitivity,-deg_to_rad(85),deg_to_rad(85))

func _physics_process(_dt: float) -> void:
	if not session or not session.controls:
		return
	var state: Dictionary = session.view
	var lease: String = state.lease_owner
	var action := "release" if lease == session.my_id else "claim"
	hud.info.text = menu.tr_key(session.mode)+"    /    "+menu.tr_key("switch")+"    "+menu.tr_key("on" if state.switch_on else "off")
	if lease != "":
		hud.info.text += "    /    "+state.players[lease].display_name
	hud.prompt.text = ""
	if session.local.interaction_target():
		hud.prompt.text = menu.tr_key("use")+"       "+menu.tr_key(action)
		if Input.is_action_just_pressed("interact"):
			session.submit_command(action+"_lease" if Input.is_action_pressed("sprint") else "toggle_switch",{})

