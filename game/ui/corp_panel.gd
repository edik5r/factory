extends PanelContainer

signal closed
const Supply = preload("res://game/ui/supply_panel.gd")
const Repair = preload("res://game/domain/repair.gd")
const Corp = preload("res://game/sim/corporation.gd")
const Research = preload("res://game/domain/research.gd")
const Cat = preload("res://game/domain/catalog.gd")

var session: Node
var menu: Control
var tabs := TabContainer.new()
var summary_lbl := Label.new()
var power_lbl := Label.new()
var repair_list := ItemList.new()
var prod_lbl := Label.new()
var res_lbl := Label.new()
var corp_lbl := Label.new()
var msg_lbl: Label

func trk(key: String) -> String:
	return menu.tr_key(key)

func _ready() -> void:
	hide()
	position = Vector2(28, 22)
	custom_minimum_size = Vector2(1224, 676)
	add_theme_stylebox_override("panel", menu.style("0e1b28fc", 18))
	var root := VBoxContainer.new()
	add_child(root)
	root.add_theme_constant_override("separation", 8)

	var hdr := HBoxContainer.new()
	root.add_child(hdr)
	var title: Label = menu.label_for(hdr, "corp_title", 24, "54e4c6")
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	var close_btn := Button.new()
	close_btn.text = trk("pc_close")
	close_btn.pressed.connect(func() -> void: closed.emit())
	hdr.add_child(close_btn)

	tabs.size_flags_vertical = SIZE_EXPAND_FILL
	root.add_child(tabs)

	_add_tab("tab_overview", summary_lbl, [
		{"key": "claim_rescue", "text": "Rescue $200", "cb": func() -> void: session.submit_command("claim_rescue", {})}
	])
	_add_tab("tab_power", power_lbl, [])
	_add_repair_tab()
	_add_tab("tab_prod", prod_lbl, [])
	_add_research_tab()
	_add_corp_tab()

	msg_lbl = menu.label_for(root, "", 15, "ffbf67")
	session.stock_changed.connect(refresh)
	session.revenue_changed.connect(refresh)

func _add_tab(title_key: String, lbl: Label, actions: Array) -> void:
	var box := VBoxContainer.new()
	box.name = trk(title_key)
	tabs.add_child(box)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(lbl)
	if not actions.is_empty():
		var row := HBoxContainer.new()
		box.add_child(row)
		for act: Dictionary in actions:
			var b := Button.new()
			b.text = act.text
			b.pressed.connect(act.cb)
			row.add_child(b)

func _add_repair_tab() -> void:
	var box := VBoxContainer.new()
	box.name = trk("tab_repair")
	tabs.add_child(box)
	repair_list.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(repair_list)
	var row := HBoxContainer.new()
	box.add_child(row)
	for part: String in ["fuse", "fan", "board", "pump"]:
		var b := Button.new()
		b.text = "Repair " + part
		b.pressed.connect(func() -> void:
			var sel := repair_list.get_selected_items()
			if sel.size() > 0:
				var uid: String = str(repair_list.get_item_metadata(sel[0]))
				session.submit_command("repair_device", {"target": uid, "part": part}))
		row.add_child(b)

func _add_research_tab() -> void:
	var box := VBoxContainer.new()
	box.name = trk("tab_research")
	tabs.add_child(box)
	res_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	res_lbl.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(res_lbl)
	var row := HBoxContainer.new()
	box.add_child(row)
	for tier in range(2, 6):
		var b := Button.new()
		b.text = "Unlock T%d" % tier
		b.pressed.connect(func() -> void: session.submit_command("unlock_tier", {"tier": tier}))
		row.add_child(b)
	var fc := Button.new()
	fc.text = "Start T5 Final Contract"
	fc.pressed.connect(func() -> void: session.submit_command("start_final_contract", {}))
	row.add_child(fc)

func _add_corp_tab() -> void:
	var box := VBoxContainer.new()
	box.name = trk("tab_mining") + " / AI / Products"
	tabs.add_child(box)
	corp_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	corp_lbl.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(corp_lbl)
	var row := HBoxContainer.new()
	box.add_child(row)
	for cid: String in Corp.COINS:
		var b := Button.new()
		b.text = "Sell " + Corp.COINS[cid].name
		b.pressed.connect(func() -> void:
			var amt: float = float(session.stock.corp.coins.get(cid, 0.0))
			if amt > 0.001:
				session.submit_command("sell_coin", {"coin": cid, "amount": amt}))
		row.add_child(b)

func open() -> void:
	show()
	refresh()

func feedback(reply: Dictionary) -> void:
	msg_lbl.text = trk(reply.code)

func refresh() -> void:
	if not visible or not is_instance_valid(session) or not session.stock:
		return
	var s: Dictionary = session.stock
	var live: Dictionary = session.live
	var pw: Dictionary = live.get("power", {})
	var th: Dictionary = live.get("thermal", {})
	var corp: Dictionary = s.get("corp", Corp.initial())
	var prog: Dictionary = s.get("prog", Research.initial())

	summary_lbl.text = "Cash: %s   |   RP: %d   |   Tier: T%d\nDC Earned: %s   |   Power Billed: %s\nMining Earned: %s   |   AI Earned: %s   |   Products Earned: %s\nServers: %d   |   Placed Equipment: %d   |   3D Cables: %d" % [
		Supply.money(s.cash), int(s.biz.rp), int(prog.tier),
		Supply.money(int(s.dc.earned)), Supply.money(int(s.power.billed_cents)),
		Supply.money(int(corp.earned_mining)), Supply.money(int(corp.earned_ai)), Supply.money(int(corp.earned_products)),
		s.dc.servers.size(), s.placed.size(), s.cables3d.routes.size()
	]
	power_lbl.text = "Supply Cap: %.1f W   |   Demand: %.1f W   |   Delivered: %.1f W   |   Line Loss: %.1f W\nGrid Draw: %.1f W   |   Total Energy: %.3f kWh   |   Hot Cables: %d\nRoom Ambient: %.1f °C   |   AC Cooling: %.0f W   |   Liquid Loops: %d" % [
		float(pw.get("total_supply_w", 0.0)), float(pw.get("total_demand_w", 0.0)), float(pw.get("total_delivered_w", 0.0)), float(pw.get("total_loss_w", 0.0)),
		float(pw.get("grid_draw_w", 0.0)), float(s.power.energy_j) / 3600000.0, pw.get("hot_cables", {}).size(),
		float(th.get("ambient_c", 22.0)), float(th.get("ac_cap_w", 0.0)), th.get("loops", []).size()
	]
	repair_list.clear()
	for uid: String in s.dc.servers.keys() + s.placed.keys():
		var diag := Repair.inspect(s, pw, th, uid)
		if diag.ok:
			var idx := repair_list.add_item("%s (%s) | %.1fV %.2fA %.1fW | %.1f°C | HP %.0f%% | Faults: %s" % [
				uid, diag.def_id, diag.voltage_v, diag.current_a, diag.power_w, diag.temp_c, diag.health * 100.0, ",".join(diag.faults)
			])
			repair_list.set_item_metadata(idx, uid)
	prod_lbl.text = "Machines Active: %d   |   Unique Products Made: %d   |   Saved Circuits: %d\nLogistics Links: %d   |   Total Automated Transfers: %d   |   Maintenance Robots: %d" % [
		s.prod.machines.size(), s.prod.produced_types.size(), s.prod.circuits.size(),
		s.auto.edges.size(), int(s.auto.moved_total), s.auto.robot_jobs.size()
	]
	res_lbl.text = "Current Tier: T%d   |   RP: %d\nUnlocked Plots: %s\n4-Server SLA Streak: %.1f / 1800 s   |   Final Contract: %s (%.1f / %.0f s)\nOwned Deposits: %d" % [
		int(prog.tier), int(s.biz.rp), ", ".join(prog.plots),
		float(prog.sla_streak_s), "DONE" if prog.final_contract.completed else ("ACTIVE" if prog.final_contract.active else "IDLE"),
		float(prog.final_contract.streak_s), float(prog.final_contract.target_s), prog.deposits.size()
	]
	var tick: int = session.world.tick if session.world else session.view.tick
	var rates := Corp.market_rates(tick)
	var lines := ["=== Virtual Coins (In-Game Fictional) ==="]
	for cid: String in Corp.COINS:
		lines.append("%s: %.4f coins @ %s (Diff %.1f)" % [Corp.COINS[cid].name, float(corp.coins.get(cid, 0.0)), Supply.money(int(rates[cid].price_cents)), float(rates[cid].difficulty)])
	lines.append("=== AI Models (%d) ===" % corp.ai_models.size())
	for mid: String in corp.ai_models:
		var m: Dictionary = corp.ai_models[mid]
		lines.append("%s [%s] %s | Prog %.0f%% | Qual %.2f | %.1f tok/s | Users %d" % [m.name, m.arch, m.phase, float(m.progress) * 100.0, float(m.quality), float(m.tokens_s), int(m.users)])
	lines.append("=== Digital Products (%d) ===" % corp.products.size())
	for pid: String in corp.products:
		var pr: Dictionary = corp.products[pid]
		lines.append("%s [%s] %s | Dev %.0f%% QA %.0f%% | Interest %.2f" % [pr.name, pr.category, pr.phase, float(pr.progress) * 100.0, float(pr.qa) * 100.0, float(pr.interest)])
	corp_lbl.text = "\n".join(lines)
