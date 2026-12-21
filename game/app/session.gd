extends Node
signal result(reply: Dictionary)
const Player = preload("res://game/player/player.tscn")
const Commands = preload("res://game/domain/command_service.gd")
var room: Node
var world: WorldState
var service: RefCounted
var local: CharacterBody3D
var controls := false
var mode := "local"
var my_id := "p1"
var session_id := ""
var serial := 0
var view := {}
signal connected
signal failed(reason: String)
signal departed
const Rep = preload("res://game/net/replication.gd")
const Transport = preload("res://game/net/transport.gd")
const Avatar = preload("res://game/player/remote_avatar.tscn")
var net: Transport
var remote: CharacterBody3D
var avatar: Node3D
var friend := 0
var rejected := 0
var auth := ""
var protocol := 5
var stock := {}
var live := {}
signal stock_changed
signal revenue_changed
var nickname := ""
var endpoint := ""
var token_path := ""
var remote_input := {}
var last_input := 0
var seq := 0
var pending_jump := false
var frames := 0
var buckets := {}
var store_service: RefCounted
var slot := ""
var last_saved := 0

func save() -> Dictionary:
	if not world or mode=="client" or not store_service:
		return {"ok":false,"code":"UNAUTHORIZED"}
	var reply: Dictionary = store_service.save_world(world,slot)
	if reply.ok:
		last_saved = world.tick
	return reply

var elapsed := 0.0

func start(display_name: String, saved: WorldState = null) -> void:
	world = saved if saved else WorldState.create_new(WorldState.token())
	if not saved:
		world.add_player(display_name,WorldState.token())
	service = Commands.new(world)
	last_saved = world.tick
	session_id = WorldState.token()
	spawn(world.players.p1.position)
	refresh()

func spawn(pos: Array) -> void:
	local = Player.instantiate()
	add_child(local)
	local.position = Vector3(pos[0],pos[1],pos[2])
	local.get_node("Eye").current = true

func refresh() -> void:
	var bodies := {"p1":local}
	if remote:
		bodies.p2 = remote
	view = Rep.snapshot(world,bodies)
	live = service.live
	update_stock(Rep.projection(world,my_id))
	if remote:
		snapshot.rpc_id(friend,Rep.bundle(world,view,service.live))
	room.set_switch_visual(view.switch_on)

func submit_command(kind: String, payload: Dictionary) -> void:
	serial += 1
	var cmd := {"protocol":protocol,"command_id":serial,"kind":kind,"payload":payload}
	if mode == "client":
		command.rpc_id(1,session_id,cmd)
		return
	var reply: Dictionary = service.execute(cmd,context(my_id,session_id,local))
	refresh()
	result.emit(reply)

func context(id: String, sid: String, body: CharacterBody3D) -> Dictionary:
	return {"player_id":id,"session_id":sid,"authenticated":true,"position":body.position}

func step(dt: float) -> void:
	if world == null:
		return
	elapsed = minf(0.5,elapsed+dt)
	while elapsed >= 0.1-0.000001:
		elapsed -= 0.1
		world.tick += 1
		if service and service.advance():
			if service.payment_only and local:
				publish_income()
			else:
				refresh()
		if store_service and world.tick-last_saved>=600:
			var reply := save()
			if not reply.ok:
				last_saved = world.tick
				result.emit(reply)

func motion(body: CharacterBody3D, data: Dictionary, dt: float, id: String) -> void:
	body.set_input_intent(Vector2(data.move[0],data.move[1]),data.jump,data.sprint,data.yaw,data.pitch)
	body.simulate_motion(dt)
	var pos := body.position
	world.players[id].position = [pos.x,pos.y,pos.z]

func setup_network() -> void:
	net = Transport.new()
	net.name = "Transport"
	add_child(net)
	net.remote_connected.connect(challenge)
	net.remote_disconnected.connect(drop)
	net.join_failed.connect(fail)

func host(port: int, display_name: String, saved: WorldState = null, loopback: bool = false) -> Error:
	setup_network()
	mode = "server"
	var err := net.host(port,loopback)
	if err == OK:
		start(display_name,saved)
	return err

func join(address: String, port: int, display_name: String, folder: String = "user://") -> void:
	mode = "client"
	my_id = "p2"
	nickname = display_name
	endpoint = address.replace(":","_")+"_"+str(port)
	token_path = folder
	setup_network()
	if net.join(address,port) != OK:
		fail("INVALID")

func fail(reason: String) -> void:
	failed.emit(reason)

func challenge(id: int) -> void:
	invite.rpc_id(id,world.world_id)

@rpc("authority","call_remote","reliable")
func invite(id: String) -> void:
	if mode!="client" or local or not WorldState.valid_token(id):
		return
	token_path = token_path.path_join(endpoint+"_"+id+".key")
	var secret := ""
	if FileAccess.file_exists(token_path):
		secret = FileAccess.get_file_as_string(token_path)
	hello.rpc_id(1,protocol,"0.5.0-factory-1",nickname,secret)

@rpc("any_peer","call_remote","reliable")
func hello(version: Variant, build: Variant, display_name: Variant, secret: Variant) -> void:
	var id := multiplayer.get_remote_sender_id()
	if mode!="server" or id==rejected:
		return
	if id==friend:
		reject(id,"INVALID")
		return
	if id!=net.pending or friend:
		return
	if not version is int or version!=5 or not build is String or build!="0.5.0-factory-1":
		reject(id,"VERSION_MISMATCH")
		return
	if not WorldState.valid_name(display_name) or not secret is String or secret.length()>32:
		reject(id,"INVALID")
		return
	if world.players.has("p2"):
		if world.players.p2.token != secret:
			reject(id,"UNAUTHORIZED")
			return
	else:
		world.add_player(display_name,WorldState.token())
	friend = id
	net.deadline = 0
	net.pending = 0
	auth = WorldState.token()
	var p: Dictionary = world.players.p2
	remote = Player.instantiate()
	add_child(remote)
	remote.position = Vector3(p.position[0],p.position[1],p.position[2])
	show_avatar(p.display_name,remote.position)
	view = Rep.snapshot(world,{"p1":local,"p2":remote})
	welcome.rpc_id(id,auth,p.token,Rep.bundle(world,view,service.live))

func reject(id: int, reason: String) -> void:
	rejected = id
	denied.rpc_id(id,reason)
	net.deadline = Time.get_ticks_msec()+400
	net.pending = id

@rpc("authority","call_remote","reliable")
func denied(reason: String) -> void:
	if reason in ["VERSION_MISMATCH","INVALID","UNAUTHORIZED","DISCONNECTED"]:
		fail(reason)

@rpc("authority","call_remote","reliable")
func welcome(sid: String, secret: String, data: Dictionary) -> void:
	if mode!="client" or local or not receive_bundle(data) or not WorldState.valid_token(sid) or not WorldState.valid_token(secret):
		return
	net.deadline = 0
	session_id = sid
	var pos: Vector3 = view.players.p2.position
	spawn([pos.x,pos.y,pos.z])
	local.collision_layer = 0
	show_avatar(view.players.p1.display_name,view.players.p1.position)
	room.set_switch_visual(view.switch_on)
	var stored := store_key(token_path,secret)
	connected.emit()
	if not stored:
		result.emit({"ok":false,"code":"TOKEN"})

func store_key(path: String, secret: String) -> bool:
	if FileAccess.file_exists(path):
		return FileAccess.get_file_as_string(path)==secret
	var tmp := path+".tmp"
	var file := FileAccess.open(tmp,FileAccess.WRITE)
	if not file:
		return false
	file.store_string(secret)
	file.flush()
	file.close()
	if FileAccess.get_file_as_string(tmp)!=secret or DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp),ProjectSettings.globalize_path(path))!=OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
		return false
	return true

func show_avatar(label: String, pos: Vector3) -> void:
	avatar = Avatar.instantiate()
	add_child(avatar)
	avatar.position = pos
	avatar.tag.text = label

func drop(id: int) -> void:
	if id == rejected:
		rejected = 0
	if friend == id and friend:
		service.release_disconnected("p2")
		friend = 0
		auth = ""
		remote.queue_free()
		remote = null
		avatar.queue_free()
		avatar = null
		remote_input.clear()
		buckets.clear()
		seq = 0
		refresh()
		departed.emit()

func shutdown() -> void:
	if net and net.peer and net.peer.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTED:
		if friend:
			denied.rpc_id(friend,"DISCONNECTED")
		net.peer.host.flush()
	if net:
		net.close()

func allow(key: String, limit: int) -> bool:
	var now := Time.get_ticks_msec()
	var times: Array = buckets.get(key,[])
	while times and now-times.front()>=1000:
		times.pop_front()
	if times.size()>=limit:
		return false
	times.append(now)
	buckets[key] = times
	return true

@rpc("any_peer","call_remote","reliable")
func command(sid: Variant, cmd: Variant) -> void:
	if rejected or not friend or multiplayer.get_remote_sender_id()!=friend or not allow("cmd",20):
		return
	if not sid is String or sid!=auth or not cmd is Dictionary or var_to_bytes(cmd).size()>16384:
		answer.rpc_id(friend,service.result("UNAUTHORIZED"))
		return
	var reply: Dictionary = service.execute(cmd,context("p2",auth,remote))
	answer.rpc_id(friend,reply)
	refresh()

@rpc("authority","call_remote","reliable")
func answer(reply: Dictionary) -> void:
	if local and reply.get("code") is String and reply.code.length()<=32 and reply.get("ok") is bool and var_to_bytes(reply).size()<1024:
		result.emit(reply)

@rpc("any_peer","call_remote","unreliable_ordered",1)
func movement(data: Variant) -> void:
	if rejected or not friend or multiplayer.get_remote_sender_id()!=friend or not allow("move",30) or not data is Dictionary:
		return
	var packet := Rep.intent(data,seq)
	if packet:
		seq = packet.seq
		packet.jump = packet.jump or remote_input.get("jump",false)
		remote_input = packet
		last_input = Time.get_ticks_msec()

func publish_income() -> void:
	var bodies := {"p1":local}
	if remote:
		bodies.p2 = remote
	view = Rep.snapshot(world,bodies)
	var data := Rep.payment(world)
	apply_income(data)
	if remote:
		income.rpc_id(friend,view,data)

func apply_income(data: Dictionary) -> void:
	stock.cash = data.cash
	stock.dc.earned = data.earned
	stock.dc.history = data.history
	for id: String in data.jobs:
		stock.dc.servers[id].jobs = data.jobs[id]
	revenue_changed.emit()

@rpc("authority","call_remote","reliable")
func income(frame: Dictionary, data: Dictionary) -> void:
	if mode!="client" or not local or not Rep.valid(frame,view) or var_to_bytes(data).size()>262144:
		return
	if frame.revision!=view.revision+1 or not data.get("jobs") is Dictionary or not data.get("history") is Array:
		request_sync.rpc_id(1)
		return
	var candidate := stock.duplicate(true)
	if data.jobs.size()!=candidate.dc.servers.size():
		return
	candidate.cash = data.get("cash")
	candidate.dc.earned = data.get("earned")
	candidate.dc.history = data.history
	for uid: Variant in data.jobs:
		if not candidate.dc.servers.has(uid) or not data.jobs[uid] is Dictionary:
			return
		var jobs: Dictionary = candidate.dc.servers[uid].jobs
		if jobs.size()!=data.jobs[uid].size() or not jobs.has_all(data.jobs[uid].keys()):
			return
		candidate.dc.servers[uid].jobs = data.jobs[uid]
	var decoded := WorldState.Codec.decode(candidate,[my_id],frame.tick,true)
	if decoded.is_empty() or decoded.cash-stock.cash!=decoded.dc.earned-stock.dc.earned:
		return
	view = frame
	stock = decoded
	revenue_changed.emit()

@rpc("any_peer","call_remote","reliable")
func request_sync() -> void:
	if friend and multiplayer.get_remote_sender_id()==friend and allow("sync",2):
		snapshot.rpc_id(friend,Rep.bundle(world,view,service.live))

func update_stock(value: Dictionary) -> void:
	stock = value
	stock_changed.emit()

func receive_bundle(data: Dictionary) -> bool:
	if data.size()!=3 or not data.get("live") is Dictionary or var_to_bytes(data).size()>1048576 or not data.get("frame") is Dictionary or not Rep.valid(data.frame,view):
		return false
	var decoded := WorldState.Codec.decode(data.get("stock"),[my_id],data.frame.tick,true)
	if decoded.is_empty():
		return false
	if not data.live.has("nodes") or not data.live.has("edges") or not data.live.has("cps"):
		return false
	live = data.live
	view = data.frame
	update_stock(decoded)
	room.set_switch_visual(view.switch_on)
	return true

@rpc("authority","call_remote","reliable")
func snapshot(data: Dictionary) -> void:
	if local and mode=="client":
		receive_bundle(data)

@rpc("authority","call_remote","unreliable_ordered",2)
func poses(data: Dictionary) -> void:
	if local and mode=="client" and Rep.valid(data,view) and data.revision==view.revision:
		view = data

func _physics_process(dt: float) -> void:
	if not local:
		return
	var data: Dictionary = local.read_input(controls)
	frames += 1
	if mode=="client":
		pending_jump = pending_jump or data.jump
		if frames%2==0:
			seq += 1
			data.seq = seq
			data.jump = pending_jump
			pending_jump = false
			movement.rpc_id(1,data)
		local.set_input_intent(Vector2.ZERO,false,false,data.yaw,data.pitch)
		local.position = local.position.lerp(view.players.p2.position,0.36)
		avatar.position = avatar.position.lerp(view.players.p1.position,0.3)
		avatar.rotation.y = lerp_angle(avatar.rotation.y,view.players.p1.yaw,0.35)
		return
	motion(local,data,dt,my_id)
	if remote:
		if not remote_input or Time.get_ticks_msec()-last_input>500:
			remote_input = remote.read_input(false)
			remote_input.yaw = remote.rotation.y
		motion(remote,remote_input,dt,"p2")
		remote_input.jump = false
		avatar.position = remote.position
		avatar.rotation.y = remote.rotation.y
	var tick := world.tick
	step(dt)
	if friend and world.tick!=tick:
		view = Rep.snapshot(world,{"p1":local,"p2":remote})
		poses.rpc_id(friend,view)
