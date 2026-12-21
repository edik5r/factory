extends RefCounted

const TARGET := Vector3(0,1.1,-3)
var world: WorldState
var last := {}

func _init(state: WorldState) -> void:
	world = state

func result(code: String) -> Dictionary:
	return {"ok":code=="OK","code":code,"revision":world.revision,"switch_on":world.switch_on,"lease_owner":world.lease_owner}

func execute(c: Dictionary, ctx: Dictionary) -> Dictionary:
	if not ctx.get("authenticated") is bool or not ctx.authenticated or not ctx.get("player_id") is String or not world.players.has(ctx.player_id):
		return result("UNAUTHORIZED")
	if not ctx.get("session_id") is String or ctx.session_id.is_empty() or not ctx.get("position") is Vector3 or not ctx.position.is_finite():
		return result("INVALID")
	if c.size()!=4 or not c.get("protocol") is int or c.protocol!=1 or not c.get("command_id") is int or c.command_id<=0:
		return result("INVALID")
	if not c.get("kind") is String or c.kind.length()>80 or not c.get("payload") is Dictionary:
		return result("INVALID")
	var prior: Dictionary = last.get(ctx.player_id, {})
	var clean: bool = c.payload.is_empty()
	if prior.get("session") == ctx.session_id and c.command_id <= prior.id:
		if clean and prior.clean and c.command_id == prior.id and c.kind == prior.kind:
			return prior.reply.duplicate()
		return result("REPLAY")
	var reply := apply_action(c.kind,ctx.player_id,ctx.position) if clean else result("INVALID")
	last[ctx.player_id] = {"session":ctx.session_id,"id":c.command_id,"kind":c.kind,"clean":clean,"reply":reply.duplicate()}
	return reply

func apply_action(kind: String, id: String, pos: Vector3) -> Dictionary:
	if pos.distance_to(TARGET) > 3:
		return result("OUT_OF_RANGE")
	if kind not in ["toggle_switch","claim_lease","release_lease"]:
		return result("INVALID")
	if world.lease_owner != "" and world.lease_owner != id:
		return result("BUSY")
	match kind:
		"toggle_switch":
			world.switch_on = not world.switch_on
		"claim_lease":
			if world.lease_owner == id:
				return result("OK")
			world.lease_owner = id
		"release_lease":
			if world.lease_owner != id:
				return result("UNAUTHORIZED")
			world.lease_owner = ""
	world.revision += 1
	return result("OK")

func release_disconnected(id: String) -> void:
	last.erase(id)
	if id != "" and world.lease_owner == id:
		world.lease_owner = ""
		world.revision += 1

