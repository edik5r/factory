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
var elapsed := 0.0

func start(display_name: String, saved: WorldState = null) -> void:
	world = saved if saved else WorldState.create_new(WorldState.token())
	if not saved:
		world.add_player(display_name,WorldState.token())
	service = Commands.new(world)
	session_id = WorldState.token()
	spawn(world.players.p1.position)
	refresh()

func spawn(pos: Array) -> void:
	local = Player.instantiate()
	add_child(local)
	local.position = Vector3(pos[0],pos[1],pos[2])
	local.get_node("Eye").current = true

func refresh() -> void:
	view = {"switch_on":world.switch_on,"lease_owner":world.lease_owner,"players":world.players}
	room.set_switch_visual(view.switch_on)

func submit_command(kind: String, payload: Dictionary) -> void:
	serial += 1
	var cmd := {"protocol":1,"command_id":serial,"kind":kind,"payload":payload}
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

func motion(body: CharacterBody3D, data: Dictionary, dt: float, id: String) -> void:
	body.set_input_intent(Vector2(data.move[0],data.move[1]),data.jump,data.sprint,data.yaw,data.pitch)
	body.simulate_motion(dt)
	var pos := body.position
	world.players[id].position = [pos.x,pos.y,pos.z]

func _physics_process(dt: float) -> void:
	if not local:
		return
	motion(local,local.read_input(controls),dt,my_id)
	step(dt)

