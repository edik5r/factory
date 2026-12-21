extends SceneTree

var s: Node
var role := ""
var scenario := ""
var base := ""
var stage := 0
var deadline := 0
var done := false
var previous := -1

func event(key: String, data: Dictionary = {}) -> void:
	data.event = key
	print("SF_EVENT ",JSON.stringify(data))

func finish(code: int = 0) -> void:
	done = true
	quit(code)

func _initialize() -> void:
	call_deferred("begin")

func begin() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[args.find("--role")+1]
	scenario = args[args.find("--scenario")+1]
	base = args[args.find("--run-id")+1]
	var port := int(args[args.find("--port")+1])
	deadline = Time.get_ticks_msec()+44000
	var room: Node = load("res://game/world/workshop.tscn").instantiate()
	root.add_child(room)
	if not ResourceLoader.exists("res://game/net/transport.gd"):
		event("failed",{"reason":"missing transport"})
		finish(1)
		return
	s = load("res://game/app/session.gd").new()
	s.room = room
	s.name = "Session"
	root.add_child(s)
	s.failed.connect(func(reason: String) -> void:
		event("failed",{"reason":reason})
		finish())
	s.connected.connect(connected)
	s.result.connect(reply)
	s.departed.connect(func() -> void: event("disconnected",{"lease":s.world.lease_owner,"rev":s.world.revision}))
	if role == "host":
		var err: Error = s.host(port,"Host",null,true)
		if err != OK:
			event("failed",{"reason":"BIND"})
			finish()
			return
		event("ready")
	else:
		if scenario == "wrong":
			s.protocol = 2
		s.join("127.0.0.1",port,"Friend",base)

func connected() -> void:
	event("connected",{"id":s.my_id,"rev":s.view.revision,"value":s.view.switch_on})
	s.controls = true
	s.submit_command("toggle_switch",{})

func reply(r: Dictionary) -> void:
	event("command_result",{"code":r.code,"rev":r.revision,"value":r.switch_on})
	if r.code == "OUT_OF_RANGE" and stage == 0:
		stage = 1
		Input.action_press("move_forward")
	elif stage == 2 and r.ok:
		stage = 3

func _process(_dt: float) -> bool:
	if not s or done:
		return false
	if Time.get_ticks_msec()>deadline:
		event("failed",{"reason":"probe deadline"})
		finish(1)
	if s.view and s.view.revision != previous:
		previous = s.view.revision
		event("snapshot",{"rev":previous,"value":s.view.switch_on})
	if role == "client" and stage == 1 and s.local.position.z < -1.32:
		Input.action_release("move_forward")
		stage = 2
		s.submit_command("toggle_switch",{})
	if FileAccess.file_exists(base+"/"+role+".stop"):
		s.shutdown()
		finish()
	return false

