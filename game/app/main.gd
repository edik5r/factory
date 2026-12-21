extends Node

@onready var room := $Workshop
@onready var menu := $Menu
@onready var hud := $HUD
const Supply = preload("res://game/ui/supply_panel.gd")
const Builder = preload("res://game/world/build_view.gd")
const Desk = preload("res://game/ui/pc_panel.gd")
const Monitor = preload("res://game/ui/dc_panel.gd")
const CorpPanel = preload("res://game/ui/corp_panel.gd")
var corp_ui: CorpPanel
var monitor: Monitor
var desk: Desk
var panel: Supply
var builder: Builder
var session: Node
var store_service := preload("res://game/persistence/save_service.gd").new()
var recovering := ""

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if session and session.world and not session.save().ok:
			pause(true)
			menu.show_page("pause","IO")
			return
		if session:
			session.shutdown()
		get_tree().quit()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT and session and session.controls:
		pause(true)

func _ready() -> void:
	get_tree().auto_accept_quit = false
	hud.hide()
	menu.enabled.append_array(["solo","resume","leave","host","join","cancel_join","save","continue","online","recover","lost"])
	menu.show_page("main")
	menu.action.connect(handle)

func prepare() -> void:
	session = preload("res://game/app/session.gd").new()
	session.name = "Session"
	session.room = room
	add_child(session)
	builder = Builder.new()
	builder.session = session
	builder.menu = menu
	builder.hud = hud
	session.add_child(builder)
	monitor = Monitor.new()
	monitor.menu = menu
	monitor.session = session
	add_child(monitor)
	monitor.closed.connect(close_dc)
	corp_ui = CorpPanel.new()
	corp_ui.menu = menu
	corp_ui.session = session
	add_child(corp_ui)
	corp_ui.closed.connect(close_corp)
	desk = Desk.new()
	desk.menu = menu
	desk.session = session
	add_child(desk)
	desk.closed.connect(close_bench)
	panel = Supply.new()
	panel.menu = menu
	panel.session = session
	add_child(panel)
	panel.closed.connect(close_panel)
	panel.build_requested.connect(build_selected)
	session.stock_changed.connect(panel.refresh)
	session.revenue_changed.connect(panel.refresh)
	session.revenue_changed.connect(monitor.refresh)
	session.revenue_changed.connect(desk.refresh_wallet)
	session.result.connect(feedback)
	session.connected.connect(entered)
	session.failed.connect(failure.bind(session), CONNECT_DEFERRED)

func failure(reason: String, source: Node) -> void:
	if is_instance_valid(source) and session == source:
		close_game(reason)

func entered() -> void:
	menu.writable = session.mode != "client"
	pause(false)
	hud.flash(menu.tr_key("hint"))

func open_dc() -> void:
	var target: String = builder.target
	builder.cancel()
	session.controls = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.hide()
	monitor.open(target)

func close_dc() -> void:
	monitor.hide()
	pause(false)

func open_corp() -> void:
	builder.cancel()
	session.controls = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.hide()
	corp_ui.open()

func close_corp() -> void:
	corp_ui.hide()
	pause(false)

func open_bench(id: String) -> void:
	builder.cancel()
	session.controls = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.hide()
	desk.open(id)

func close_bench() -> void:
	desk.hide()
	if desk.table().owner==session.my_id:
		desk.act("release_bench")
	pause(false)

func open_panel() -> void:
	builder.cancel()
	session.controls = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.hide()
	panel.open()

func close_panel() -> void:
	panel.hide()
	pause(false)

func build_selected(slot: int) -> void:
	close_panel()
	builder.begin(slot)

func feedback(reply: Dictionary) -> void:
	if corp_ui and corp_ui.visible:
		corp_ui.feedback(reply)
	elif monitor.visible:
		monitor.feedback(reply)
	elif desk.visible:
		desk.feedback(reply)
	elif panel.visible:
		panel.message.text = menu.tr_key(reply.code)
	elif not reply.ok:
		hud.flash(menu.tr_key(reply.code))

func handle(key: String) -> void:
	if key == "exit":
		get_tree().quit()
	elif key=="save":
		var reply: Dictionary = session.save()
		menu.show_page("pause","SAVED" if reply.ok else "IO")
	elif key=="leave":
		if session.world and not session.save().ok:
			menu.show_page("pause","IO")
			return
		close_game()
	elif key in ["solo","host","join","continue","online","recover"]:
		if not WorldState.Shop.Catalog.ready():
			menu.status.text = menu.tr_key("catalog_error")
			return
		var backup := key=="recover"
		if backup:
			key = recovering
		if not WorldState.valid_name(menu.fields.name):
			menu.status.text = menu.tr_key("INVALID")
			return
		var port := int(menu.fields.port)
		if key in ["join","host","online"] and (not menu.fields.port.is_valid_int() or port<1024 or port>65535):
			menu.status.text = menu.tr_key("INVALID")
			return
		var saved: WorldState
		var slot: String = menu.fields.slot
		if key!="join":
			var check := store_service.load_world(slot,backup)
			if key in ["continue","online"]:
				if not check.ok:
					recovering = key
					menu.show_page("recover" if check.backup_available else "main",check.code)
					return
				saved = check.state
			elif check.code!="NO_SAVE":
				menu.status.text = menu.tr_key("EXISTS" if check.ok else check.code)
				return
		prepare()
		if key == "join":
			menu.show_page("connecting")
			session.join(menu.fields.address.strip_edges(),port,menu.fields.name)
			return
		session.store_service = store_service
		session.slot = slot
		if key in ["host","online"]:
			if session.host(port,menu.fields.name,saved)!=OK:
				close_game("BIND")
				return
		else:
			session.start(menu.fields.name,saved)
		entered()
	elif key == "resume":
		pause(false)
	elif key in ["lost","cancel_join"]:
		close_game()

func close_game(reason: String = "") -> void:
	session.shutdown()
	if corp_ui:
		corp_ui.queue_free()
		corp_ui = null
	monitor.queue_free()
	monitor = null
	desk.queue_free()
	desk = null
	panel.queue_free()
	panel = null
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
		builder.cancel()
		panel.hide()
		if monitor:
			monitor.hide()
		if corp_ui:
			corp_ui.hide()
		if desk and desk.visible:
			desk.hide()
			if desk.table().owner==session.my_id:
				desk.act("release_bench")
		menu.show_page("pause")
	else:
		session.local.get_node("Eye").fov = menu.fov
		hud.footer.text = menu.tr_key("controls")

func _input(event: InputEvent) -> void:
	if not session or not session.local:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.physical_keycode
		if corp_ui and corp_ui.visible:
			if key in [KEY_Q,KEY_ESCAPE,KEY_M]:
				close_corp()
				get_viewport().set_input_as_handled()
			return
		if monitor.visible:
			if key in [KEY_Q,KEY_ESCAPE,KEY_N]:
				close_dc()
				get_viewport().set_input_as_handled()
			return
		if desk.visible:
			if key in [KEY_Q,KEY_ESCAPE,KEY_F]:
				close_bench()
				get_viewport().set_input_as_handled()
			return
		if panel.visible:
			if key in [KEY_Q,KEY_ESCAPE,KEY_TAB]:
				close_panel()
				get_viewport().set_input_as_handled()
			return
		if session.controls:
			if key==KEY_M:
				open_corp()
				get_viewport().set_input_as_handled()
				return
			if key==KEY_N or (key in [KEY_C,KEY_V] and session.stock.placed.get(builder.target,{}).get("def_id") in WorldState.Shop.DC.INFRA):
				open_dc()
				get_viewport().set_input_as_handled()
				return
			if key==KEY_F:
				var target: String = builder.target
				if session.stock.placed.get(target,{}).get("def_id")!="workbench_basic":
					target = "main"
				open_bench(target)
				get_viewport().set_input_as_handled()
				return
			if key==KEY_TAB:
				open_panel()
				get_viewport().set_input_as_handled()
				return
			if key>=KEY_1 and key<=KEY_6:
				builder.select(key-KEY_1)
			elif key==KEY_B:
				if not builder.begin(builder.slot):
					open_panel()
					panel.message.text = menu.tr_key("open_build")
			else:
				builder.use_key(key)
	if session.controls and event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		builder.confirm()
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
	hud.info.text += "     •     "+Supply.money(session.stock.cash)
	if session.avatar:
		var peer: ENetPacketPeer = session.net.peer.get_peer(1 if session.mode=="client" else session.friend)
		if peer:
			hud.info.text += "    /    %d %s" % [peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME),menu.tr_key("ms")]
	if lease != "":
		hud.info.text += "    /    "+state.players[lease].display_name
	hud.prompt.text = ""
	builder.inspect()
	if builder.active or builder.first!="":
		return
	if session.stock.placed.get(builder.target,{}).get("def_id")=="workbench_basic":
		hud.prompt.text = menu.tr_key("pc_open")
		return
	if builder.target=="terminal" or (builder.models.has(builder.target) and session.stock.placed[builder.target].def_id=="storage_crate"):
		if Input.is_action_just_pressed("interact"):
			open_panel()
		return
	if session.local.interaction_target():
		hud.prompt.text = menu.tr_key("use")+"       "+menu.tr_key(action)
		if Input.is_action_just_pressed("interact"):
			session.submit_command(action+"_lease" if Input.is_action_pressed("sprint") else "toggle_switch",{})
