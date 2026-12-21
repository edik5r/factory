extends RefCounted

const TARGET := Vector3(0,1.1,-3)
var world: WorldState
var last := {}
var live := {}
var payment_only := false

func _init(state: WorldState) -> void:
	world = state
	recompute()

func recompute(commit: bool = false) -> void:
	var pw_live: Dictionary = WorldState.Shop.Power.solve(world.shop, world.tick, 0.1, commit)
	var th_live: Dictionary = WorldState.Shop.Thermal.advance(world.shop, pw_live, 0.1, commit)
	live = WorldState.Shop.DC.Flow.solve(world.shop, pw_live, th_live)
	live["power"] = pw_live
	live["thermal"] = th_live
	live["hot_cables"] = pw_live.get("hot_cables", {})

func result(code: String) -> Dictionary:
	return {"ok":code=="OK","code":code,"revision":world.revision,"switch_on":world.switch_on,"lease_owner":world.lease_owner}

func execute(c: Dictionary, ctx: Dictionary) -> Dictionary:
	if not ctx.get("authenticated") is bool or not ctx.authenticated or not ctx.get("player_id") is String or not world.players.has(ctx.player_id):
		return result("UNAUTHORIZED")
	if not ctx.get("session_id") is String or ctx.session_id.is_empty() or not ctx.get("position") is Vector3 or not ctx.position.is_finite():
		return result("INVALID")
	if c.size()!=4 or not c.get("protocol") is int or c.protocol!=5 or not c.get("command_id") is int or c.command_id<=0:
		return result("INVALID")
	if not c.get("kind") is String or c.kind.length()>80 or not c.get("payload") is Dictionary:
		return result("INVALID")
	var prior: Dictionary = last.get(ctx.player_id, {})
	var normalized: Dictionary = c.payload.duplicate()
	for key: Variant in normalized:
		if not key is String:
			return result("INVALID")
	normalized.sort()
	var fingerprint := var_to_bytes(normalized)
	if prior.get("session") == ctx.session_id and c.command_id <= prior.id:
		if fingerprint==prior.payload and c.command_id == prior.id and c.kind == prior.kind:
			return prior.reply.duplicate()
		return result("REPLAY")
	var reply := execute_checked(c,ctx)
	last[ctx.player_id] = {"session":ctx.session_id,"id":c.command_id,"kind":c.kind,"payload":fingerprint,"reply":reply.duplicate()}
	return reply

func execute_checked(c: Dictionary, ctx: Dictionary) -> Dictionary:
	if c.kind in ["toggle_switch","claim_lease","release_lease"]:
		return apply_action(c.kind,ctx.player_id,ctx.position) if c.payload.is_empty() else result("INVALID")
	var draft := world.shop.duplicate(true)
	var code := WorldState.Shop.apply(draft,c.kind,c.payload,ctx.player_id,ctx.position,world.tick,world.players)
	if code=="OK":
		world.shop = draft
		recompute(false)
		world.revision += 1
	return result(code)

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

func advance(disconnected: String="") -> bool:
	var routed: bool = world.shop.dc.routed
	var prev_billed: int = int(world.shop.power.get("billed_cents", 0))
	if disconnected == "":
		recompute(true)
	var paid := disconnected=="" and WorldState.Shop.DC.advance(world.shop,live,world.tick)
	var prod := disconnected=="" and WorldState.Shop.Production.advance(world.shop,live.get("power",{}),0.1)
	var logi := disconnected=="" and WorldState.Shop.Logistics.advance(world.shop,live.get("power",{}),0.1)
	var auto := disconnected=="" and WorldState.Shop.Automation.advance(world.shop,live.get("power",{}),world.tick,0.1)
	var extr := disconnected=="" and WorldState.Shop.Extraction.advance(world.shop,live.get("power",{}),0.1)
	var prog := disconnected=="" and WorldState.Shop.Research.advance(world.shop,live,0.1)
	var corp := disconnected=="" and WorldState.Shop.Corp.advance(world.shop,live,world.tick,0.1)
	var billed := int(world.shop.power.get("billed_cents", 0)) != prev_billed
	var bench := WorldState.Shop.Bench.advance(world.shop.biz,world.tick,disconnected)
	payment_only = paid and routed and not billed and not bench and not prod and not logi and not auto and not extr and not prog and not corp
	if bench or paid or billed or prod or logi or auto or extr or prog or corp:
		world.revision += 1
		return true
	return false

func release_disconnected(id: String) -> void:
	advance(id)
	last.erase(id)
	if id != "" and world.lease_owner == id:
		world.lease_owner = ""
		world.revision += 1
