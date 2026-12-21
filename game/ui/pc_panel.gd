extends PanelContainer

signal closed
const Shop = preload("res://game/domain/workshop.gd")
const Bench = Shop.Bench
const H = Bench.H
const Cat = Shop.Catalog
const Supply = preload("res://game/ui/supply_panel.gd")
const Cell = preload("res://game/ui/slot.gd")
const View = preload("res://game/world/pc_view.gd")
const MINT := "54e4c6"
const GOLD := "ffc26a"
var session: Node
var menu: Control
var key := "main"
var ids := Cat.orders().keys()+["repair"]
var orders := OptionButton.new()
var accept: Button
var kit: Button
var fit: Button
var take: Button
var pack: Button
var remove: Button
var test_pc: Button
var deliver: Button
var wallet: Label
var terms: Label
var message: Label
var metrics: Label
var issue: Label
var progress: Label
var operator_label: Label
var chart := ProgressBar.new()
var installed := ItemList.new()
var rig := View.new()
var entries := VBoxContainer.new()
var buttons := {}
var picked := ""
var last := ""

func trk(id: String) -> String:
	return menu.tr_key(id)

func col(parent: Control, width: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	parent.add_child(v)
	v.custom_minimum_size.x = width
	v.add_theme_constant_override("separation",7)
	return v

func line(parent: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation",10)
	parent.add_child(h)
	return h

func label(parent: Control, id: String, px: int, color: String, height: int=0) -> Label:
	var l: Label = menu.label_for(parent,id,px,color)
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	l.clip_text = true
	if height:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.y = height
		l.max_lines_visible = 2 if height<60 else 7
	return l

func button(parent: Control, id: String, fn: Callable, accent: bool=false) -> Button:
	var btn := Button.new()
	btn.text = trk(id)
	btn.size_flags_horizontal = SIZE_EXPAND_FILL
	btn.custom_minimum_size.y = 36
	btn.add_theme_stylebox_override("normal",menu.style("17705f" if accent else "2c475e",12))
	btn.add_theme_stylebox_override("hover",menu.style("376982",12))
	btn.pressed.connect(fn)
	parent.add_child(btn)
	return btn

func _ready() -> void:
	hide()
	position = Vector2(18,16)
	custom_minimum_size = Vector2(1244,688)
	add_theme_stylebox_override("panel",menu.style("0c1722fd",20))
	var root := col(self,1200)
	var header := line(root)
	label(header,"pc_title",26,MINT).custom_minimum_size.x = 225
	wallet = label(header,"",19,"e3edf6")
	wallet.custom_minimum_size.x = 206
	operator_label = label(header,"",16,GOLD)
	operator_label.custom_minimum_size.x = 212
	take = button(header,"pc_take",act.bind("claim_bench"))
	button(header,"pc_close",func() -> void: closed.emit())
	root.add_child(HSeparator.new())
	var body := line(root)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	var left := col(body,300)
	label(left,"pc_orders",19,MINT)
	left.add_child(orders)
	orders.custom_minimum_size.y = 36
	for id: String in ids:
		var order := Bench.order(id)
		orders.add_item(trk("repair") if id=="repair" else order.title_ru if menu.lang==0 else order.title_en)
	orders.item_selected.connect(func(_i: int) -> void: refresh())
	terms = label(left,"",16,"d9e7f2",105)
	var actions := line(left)
	accept = button(actions,"pc_accept",contract,true)
	kit = button(actions,"pc_kit",purchase)
	left.add_child(HSeparator.new())
	label(left,"pc_inventory",18,MINT)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(scroll)
	scroll.add_child(entries)
	entries.size_flags_horizontal = SIZE_EXPAND_FILL
	fit = button(left,"pc_fit",fit_selected,true)
	var middle := col(body,530)
	middle.add_child(rig)
	rig.fitted.connect(fitted)
	rig.inspected.connect(inspect)
	var angles := line(middle)
	button(angles,"↶",rig.turn.bind(-1))
	progress = label(angles,"",17,MINT)
	progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	progress.custom_minimum_size.x = 245
	button(angles,"↷",rig.turn.bind(1))
	middle.add_child(chart)
	chart.show_percentage = false
	chart.custom_minimum_size.y = 7
	chart.add_theme_stylebox_override("fill",menu.style("3ee4bc",0))
	var right := col(body,348)
	label(right,"pc_checks",19,MINT)
	metrics = label(right,"",16,"deebf6",124)
	issue = label(right,"",15,GOLD,75)
	issue.max_lines_visible = 3
	right.add_child(HSeparator.new())
	label(right,"pc_parts",17,MINT)
	right.add_child(installed)
	installed.size_flags_vertical = SIZE_EXPAND_FILL
	installed.item_selected.connect(func(i: int) -> void: inspect(installed.get_item_metadata(i)))
	actions = line(right)
	remove = button(actions,"pc_unfit",remove_selected)
	pack = button(actions,"pc_pack",act.bind("pack_pc"))
	actions = line(right)
	test_pc = button(actions,"pc_test",act.bind("start_test"))
	deliver = button(actions,"pc_send",act.bind("deliver_pc"),true)
	root.add_child(HSeparator.new())
	message = label(root,"pc_hint",16,GOLD)
	session.stock_changed.connect(refresh)

func table() -> Dictionary:
	return session.stock.biz.tables.get(key,Bench.empty())

func open(id: String) -> void:
	key = id
	picked = ""
	message.text = trk("pc_hint")
	show()
	refresh()
	act("claim_bench")
	orders.grab_focus()

func act(kind: String, payload: Dictionary={}) -> void:
	last = kind
	payload["bench"] = key
	session.submit_command(kind,payload)

func contract() -> void:
	if table().order:
		act("cancel_contract")
	else:
		act("accept_contract",{"order":ids[orders.selected]})

func purchase() -> void:
	last = "buy_kit"
	session.submit_command(last,{"order":ids[orders.selected]})

func feedback(reply: Dictionary) -> void:
	if not reply.ok:
		message.text = trk(reply.code)
	elif last=="buy_kit":
		message.text = trk("pc_bought")
	elif last=="deliver_pc":
		message.text = trk("pc_paid")
	else:
		var b := table()
		message.text = trk("pc_diagnose" if b.fault and b.parts.has("ram1") else "pc_replace" if b.fault else "pc_done" if b.due==-1 else "pc_hint")

func fit_selected() -> void:
	fitted(picked,rig.target)

func fitted(uid: String, slot: String) -> void:
	act("install_part",{"item":picked if uid=="" else uid,"slot":slot})

func detach(slot: String) -> void:
	act("remove_part",{"slot":slot})

func remove_selected() -> void:
	var indices := installed.get_selected_items()
	if indices:
		detach(installed.get_item_metadata(indices[0]))

func inspect(slot: String) -> void:
	var b := table()
	if not b.parts.has(slot):
		return
	for i in installed.item_count:
		if installed.get_item_metadata(i)==slot:
			installed.select(i)
			installed.ensure_current_is_visible()
	var item: Dictionary = b.parts[slot]
	message.text = "%s   •   %s   •   %s %d%%   •   %s"%[title(slot),Cat.title(item.def_id,menu.lang),trk("pc_health"),100*item.get("health",1),Supply.money(Cat.get_def(item.def_id).buy_cents)]
	remove.disabled = b.owner!=session.my_id or b.due>0 or (b.order=="repair" and (slot!="ram1" or not b.fault))

func title(slot: String) -> String:
	var kind := slot.rstrip("1234")
	return trk(kind+"_slot")+" "+slot.substr(kind.length())

func pick(uid: String) -> void:
	picked = uid
	for id: String in buttons:
		buttons[id].modulate = Color(MINT) if id==uid else Color.WHITE
	var b := table()
	var kind: String = buttons[uid].get_meta("kind") if buttons.has(uid) else ""
	rig.target = H.slot_for(b.parts,kind)
	rig.caption = "▼  "+title(rig.target) if rig.target else ""
	rig.sync_marker()
	fit.disabled = b.owner!=session.my_id or b.due>0 or not rig.target
	if buttons.has(uid):
		message.text = trk("pc_next")+"  •  "+buttons[uid].text+"    →    "+(title(rig.target) if rig.target else trk("OCCUPIED"))

func inventory(b: Dictionary) -> void:
	for child: Node in entries.get_children():
		entries.remove_child(child)
		child.queue_free()
	buttons.clear()
	var items: Array = session.stock.bags[session.my_id]
	if b.order=="repair":
		items = [] if b.parts.has("ram1") else [Bench.client_parts().ram1]
	for item: Variant in items:
		if not item:
			continue
		var kind: String = Cat.get_def(item.def_id).kind
		if not H.slot_for({},kind):
			continue
		var btn := Cell.new()
		btn.uid = "advance" if b.order=="repair" else item.uid
		btn.area = "parts"
		btn.text = trk("pc_advance") if btn.uid=="advance" else Cat.title(item.def_id,menu.lang)+"   ·   "+item.uid
		btn.tooltip_text = btn.text
		btn.set_meta("kind",kind)
		btn.custom_minimum_size.y = 31
		btn.pressed.connect(pick.bind(btn.uid))
		btn.dragging.connect(pick)
		entries.add_child(btn)
		buttons[btn.uid] = btn
	if not buttons and b.order!="repair" and b.due==0:
		label(entries,"pc_empty",15,"afc2d5",46)
	pick(picked if buttons.has(picked) else buttons.keys()[0] if buttons else "")

func refresh_wallet() -> void:
	if visible:
		wallet.text = "%s     •     %d RP"%[Supply.money(session.stock.cash),session.stock.biz.rp]

func refresh() -> void:
	if not visible or not session.stock:
		return
	var b := table()
	var own: bool = b.owner==session.my_id
	var locked: bool = not own or b.due>0
	var biz: Dictionary = session.stock.biz
	wallet.text = "%s     •     %d RP"%[Supply.money(session.stock.cash),biz.rp]
	operator_label.text = trk("pc_claimed") if own else trk("pc_busy")%b.owner if b.owner else trk("pc_owner")
	take.disabled = b.owner!=""
	if b.order:
		orders.select(ids.find(b.order))
	orders.disabled = b.order!=""
	var id: String = ids[orders.selected]
	var order := Bench.order(id)
	var server: bool = b.parts.get("case",{}).get("def_id")==Shop.DC.SHELL
	var r: Dictionary = order.requirements
	var cost := 0
	var list := PackedStringArray()
	for ref: String in order.reference_build:
		cost += Cat.get_def(ref).buy_cents
		list.append(Cat.title(ref,menu.lang))
	terms.text = trk("pc_bonus")%[Supply.money(order.reward_cents),0 if biz.jobs.has(id) else order.first_rp]+"\n"
	if id=="repair":
		terms.text += trk("pc_rescue")
	else:
		terms.text += trk("pc_margin")%[Supply.money(cost),Supply.money(order.reward_cents-cost)]+"\n"
		terms.text += trk("pc_need")%[r.cpu_score_min,r.gpu_score_min,r.ram_gb_min,r.storage_gb_min]
	terms.mouse_filter = MOUSE_FILTER_STOP
	terms.tooltip_text = trk("pc_list")+"\n"+"\n".join(list)
	kit.tooltip_text = terms.tooltip_text
	kit.disabled = id=="repair" or session.local.position.distance_to(Shop.TERMINAL)>3 or session.stock.cash<cost
	accept.text = trk("pc_cancel" if b.order else "pc_accept")
	if server:
		terms.text = trk("dc_bench")
		kit.disabled = true
	accept.disabled = (server and not b.order) or locked or (not b.order and id=="repair" and not b.parts.is_empty())
	pack.disabled = locked or b.order!="" or b.parts.is_empty() or (server and b.due!=-1)
	installed.clear()
	for slot: String in H.SLOTS:
		if b.parts.has(slot):
			var i := installed.add_item(title(slot)+"   ·   "+Cat.title(b.parts[slot].def_id,menu.lang))
			installed.set_item_metadata(i,slot)
			if slot=="ram1" and b.fault:
				installed.set_item_custom_fg_color(i,Color("ff8978"))
	remove.disabled = true
	if rig.installed!=b.parts or rig.slots.is_empty():
		rig.rebuild(b.parts,b.fault)
	inventory(b)
	if b.fault and b.parts.has("ram1"):
		inspect("ram1")
	diagnose(b,order,locked)
	_process(0)

func diagnose(b: Dictionary, order: Dictionary, locked: bool) -> void:
	var p := H.definitions(b.parts)
	var m := H.measure(p)
	var server: bool = b.parts.get("case",{}).get("def_id")==Shop.DC.SHELL
	var cost: int = 0 if b.order=="repair" else m.cost
	var margin: int = order.reward_cents-cost
	metrics.text = "CPU %.2f    •    GPU %d    •    %s °C\n"%[m.cpu_score,m.gpu_score,"%.1f"%m.temp if p.has("cooler") else "—"]
	metrics.text += trk("pc_ram")%[m.ram_gb,m.bandwidth,m.latency]+"\n"+trk("pc_drive")%[m.storage_gb,m.mb_s]+"\n"
	metrics.text += trk("pc_peak")%[m.peak,m.rated,m.input]+"\n"
	metrics.text += trk("dc_cost")%Supply.money(cost) if server else trk("pc_cost")%[Supply.money(cost),("−" if margin<0 else "")+Supply.money(absi(margin))]
	var errors := H.errors(p,true)
	var missing := H.unmet(p,{} if server else order)
	var reasons := PackedStringArray()
	for code: String in (errors if errors else missing):
		reasons.append(trk(code))
	if b.fault:
		issue.text = trk("pc_diagnose" if b.parts.has("ram1") else "pc_replace")
	elif missing:
		issue.text = trk("pc_miss" if errors else "pc_limited")+"  •  "+", ".join(reasons)
	else:
		issue.text = trk("pc_done" if b.due==-1 else "pc_running" if b.due>0 else "pc_good")
	issue.tooltip_text = issue.text
	issue.mouse_filter = MOUSE_FILTER_STOP
	test_pc.disabled = locked or b.due==-1
	deliver.disabled = server or locked or b.order=="" or b.due!=-1 or not missing.is_empty()

func _process(_delta: float) -> void:
	if not visible or not session.stock:
		return
	var b := table()
	var tick: int = session.world.tick if session.world else session.view.tick
	chart.value = clampi(100+tick-b.due,0,100) if b.due>0 else 100 if b.due==-1 else 0
	progress.text = trk("pc_done" if b.due==-1 else "pc_ready")
	if b.due>0:
		progress.text = "%s    %d%%"%[trk("pc_post" if chart.value<10 else "pc_running"),chart.value]
