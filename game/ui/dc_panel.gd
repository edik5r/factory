extends PanelContainer

signal closed
const DC = preload("res://game/domain/datacenter.gd")
const Cat = DC.Cat
const Supply = preload("res://game/ui/supply_panel.gd")
const MINT := "54e4c6"
const GOLD := "ffbf67"
var session: Node
var menu: Control
var rack := OptionButton.new()
var chassis := OptionButton.new()
var source := OptionButton.new()
var dest := OptionButton.new()
var cables := OptionButton.new()
var units := {}
var tasks := {}
var choice := 1
var unlock: Button
var infra: Button
var kit: Button
var mount: Button
var eject: Button
var power: Button
var patch: Button
var disconnect_line: Button
var wallet: Label
var revenue: Label
var status: Label
var details: Label
var advice: Label
var rate_label: Label
var routes := ItemList.new()
var message: Label
var message_until := 0
var profile_info := {}
var last_second := -1

func trk(key: String) -> String:
	return menu.tr_key(key)

func col(parent: Control, width: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	parent.add_child(box)
	box.custom_minimum_size.x = width
	box.add_theme_constant_override("separation",6)
	return box

func row(parent: Control) -> HBoxContainer:
	var box := HBoxContainer.new()
	parent.add_child(box)
	box.add_theme_constant_override("separation",9)
	return box

func label(parent: Control, key: String, px: int=16, color: String="e1ebf5") -> Label:
	var l: Label = menu.label_for(parent,key,px,color)
	l.clip_text = true
	l.size_flags_horizontal = SIZE_EXPAND_FILL
	return l

func button(parent: Control, key: String, cb: Callable, strong: bool=false) -> Button:
	var btn := Button.new()
	btn.text = trk(key)
	btn.custom_minimum_size.y = 34
	btn.size_flags_horizontal = SIZE_EXPAND_FILL
	btn.add_theme_stylebox_override("normal",menu.style("146f64" if strong else "294459",8))
	btn.add_theme_stylebox_override("hover",menu.style("41708a",8))
	btn.pressed.connect(cb)
	parent.add_child(btn)
	return btn

func select_box(parent: Control, btn: OptionButton) -> void:
	parent.add_child(btn)
	btn.fit_to_longest_item = false
	btn.custom_minimum_size.y = 33
	btn.size_flags_horizontal = SIZE_EXPAND_FILL
	btn.item_selected.connect(func(_i: int) -> void: refresh())

func _ready() -> void:
	hide()
	position = Vector2(18,16)
	custom_minimum_size = Vector2(1244,688)
	add_theme_stylebox_override("panel",menu.style("0e1b28fc",20))
	var root := col(self,1200)
	var header := row(root)
	label(header,"dc_title",25,MINT).custom_minimum_size.x = 205
	wallet = label(header,"",19)
	wallet.custom_minimum_size.x = 212
	unlock = button(header,"dc_open",send.bind("unlock_dc",{}),true)
	infra = button(header,"dc_supply",send.bind("buy_infra",{}))
	kit = button(header,"dc_kit",send.bind("buy_server",{}))
	button(header,"pc_close",func() -> void: closed.emit())
	var money := row(root)
	revenue = label(money,"",16,GOLD)
	label(money,"dc_fixture",16,"9fb9cd")
	root.add_child(HSeparator.new())
	var body := row(root)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	var left := col(body,316)
	label(left,"dc_rack",19,MINT)
	select_box(left,rack)
	var slots := col(left,310)
	slots.add_theme_constant_override("separation",2)
	for u in range(12,0,-1):
		var btn := button(slots,"",select_unit.bind(u))
		btn.custom_minimum_size.y = 25
		btn.add_theme_font_size_override("font_size",15)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		units[u] = btn
	select_box(left,chassis)
	var action := row(left)
	mount = button(action,"dc_insert",insert,true)
	eject = button(action,"dc_extract",operate.bind("unmount"))
	eject.tooltip_text = trk("dc_remove_hint")
	var mid := col(body,414)
	label(mid,"dc_ports",19,MINT)
	select_box(mid,source)
	select_box(mid,dest)
	patch = button(mid,"dc_patch",connect_wire,true)
	label(mid,"dc_cables",17,"adc9d9")
	mid.add_child(routes)
	routes.size_flags_vertical = SIZE_EXPAND_FILL
	routes.add_theme_font_size_override("font_size",15)
	routes.item_selected.connect(pick_edge)
	select_box(mid,cables)
	disconnect_line = button(mid,"dc_cut",cut)
	advice = label(mid,"",16,GOLD)
	advice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	advice.custom_minimum_size.y = 100
	var right := col(body,449)
	right.add_theme_constant_override("separation",4)
	label(right,"dc_stats",19,MINT)
	var controls := row(right)
	status = label(controls,"",18,GOLD)
	status.custom_minimum_size.x = 258
	power = button(controls,"dc_start",toggle,true)
	details = label(right,"")
	details.custom_minimum_size.y = 132
	rate_label = label(right,"",17,MINT)
	right.add_child(HSeparator.new())
	label(right,"dc_work",17,"adc9d9")
	var work_scroll := ScrollContainer.new()
	work_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	work_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	right.add_child(work_scroll)
	var work_list := col(work_scroll,430)
	work_list.size_flags_horizontal = SIZE_EXPAND_FILL
	var defs := Cat.profiles()
	for id: String in defs:
		var w: Dictionary = defs[id]
		var r: Dictionary = w.required
		var btn := button(work_list,id,toggle_job.bind(id))
		tasks[id] = btn
		btn.tooltip_text = trk("dc_jobtip")%[r.cpu_score,r.gpu_score,r.ram_gb,r.vram_gb,r.storage_gb,r.iops,r.network_mbps,w.max_latency_ms,w.nominal_units_s]
		profile_info[id] = label(work_list,"",15,"abc6d9")
	root.add_child(HSeparator.new())
	message = label(root,"",16,GOLD)
	session.stock_changed.connect(refresh)

func send(kind: String, payload: Dictionary) -> void:
	session.submit_command(kind,payload)

func feedback(reply: Dictionary) -> void:
	message.text = trk(reply.code)
	message_until = Time.get_ticks_msec()+2200

func open(target: String) -> void:
	show()
	message_until = 0
	refresh()
	if session.stock.placed.get(target,{}).get("def_id") in DC.RACK_TYPES:
		select_value(rack,target)
		refresh()
	if not unlock.disabled:
		unlock.grab_focus()
	else:
		rack.grab_focus()

func value(box: OptionButton) -> String:
	return box.get_item_metadata(box.selected) if box.selected>=0 else ""

func select_value(box: OptionButton, id: String) -> void:
	for i in box.item_count:
		if box.get_item_metadata(i)==id:
			box.select(i)
			return

func fill(box: OptionButton, options: Dictionary, placeholder: String) -> void:
	var previous := value(box)
	if not options:
		options[""] = trk(placeholder)
	var same := box.item_count==options.size()
	if same:
		var keys := options.keys()
		for i in box.item_count:
			if box.get_item_metadata(i)!=keys[i] or box.get_item_text(i)!=options[keys[i]]:
				same = false
				break
	if not same:
		box.clear()
		for id: String in options:
			box.add_item(options[id])
			box.set_item_metadata(box.item_count-1,id)
		select_value(box,previous)
	box.disabled = options.has("")

func choose_port(box: OptionButton, id: String, port: int) -> void:
	select_value(box,id+":"+str(port))

func pick_edge(i: int) -> void:
	var id: Variant = routes.get_item_metadata(i)
	if id is String:
		select_value(cables,id)

func selected_server(u: int) -> String:
	var nodes: Dictionary = session.stock.dc.servers
	for id: String in nodes:
		var b: Dictionary = nodes[id]
		if b.rack==value(rack) and u in [b.u,b.u+1]:
			return id
	return ""

func select_unit(u: int) -> void:
	choice = u
	refresh()

func insert() -> void:
	send("mount",{"rack":value(rack),"item":value(chassis),"u":choice})

func operate(kind: String) -> void:
	send(kind,{"server":selected_server(choice)})

func toggle() -> void:
	var b: Dictionary = session.stock.dc.servers.get(selected_server(choice),{})
	if b:
		operate("stop_server" if b.on else "start_server")

func toggle_job(id: String) -> void:
	var uid := selected_server(choice)
	if uid:
		var jobs: Dictionary = session.stock.dc.servers[uid].jobs
		send("cancel_workload" if jobs.has(id) else "assign_workload",{"server":uid,"profile":id})

func connect_wire() -> void:
	if value(source) and value(dest):
		var a := value(source).split(":")
		var b := value(dest).split(":")
		send("patch",{"a":a[0],"ap":int(a[1]),"b":b[0],"bp":int(b[1])})

func cut() -> void:
	send("unpatch",{"edge":value(cables)})

func port_name(id: String, n: int) -> String:
	var device := "NIC"
	if session.stock.placed.has(id):
		var def_id: String = session.stock.placed[id].def_id
		device = trk("dc_switch" if def_id in DC.SWITCH_TYPES else "dc_gate")
	return "%s %s · %02d"%[device,id,n]

func network(s: Dictionary) -> void:
	var ports := {}
	for id: String in s.dc.servers.keys()+s.placed.keys():
		for n in range(1,DC.port_count(s,id)+1):
			if not DC.edge_at(s.dc,id,n):
				ports[id+":"+str(n)] = port_name(id,n)
	fill(source,ports.duplicate(),"dc_no_ports")
	fill(dest,ports.duplicate(),"dc_no_ports")
	if value(source)==value(dest) and ports.size()>1:
		dest.select((source.selected+1)%ports.size())
	patch.disabled = not value(source) or not value(dest) or value(source)==value(dest)
	var options := {}
	routes.clear()
	for id: String in s.dc.cables:
		var c: Array = s.dc.cables[id]
		options[id] = "%s  ↔  %s"%[port_name(c[0],c[1]),port_name(c[2],c[3])]
	for id: String in session.live.edges:
		var edge: Dictionary = session.live.edges[id]
		var title: String = ""
		if options.has(id):
			var wire: Array = s.dc.cables[id]
			title = "%s   %s:%d ↔ %s:%d"%[id,wire[0],wire[1],wire[2],wire[3]]
		if not title:
			title = Cat.title(s.placed[id].def_id,menu.lang)+" "+id
		var i := routes.add_item("%s   %.0f/%d %s"%[title,edge.used,edge.limit,trk("dc_mbps")])
		routes.set_item_metadata(i,id)
		routes.set_item_tooltip(i,options.get(id,title))
		routes.set_item_custom_fg_color(i,Color(GOLD if edge.used>=edge.limit else MINT))
	fill(cables,options,"dc_no_line")
	disconnect_line.disabled = not value(cables)

func refresh() -> void:
	if not visible or not is_instance_valid(session) or not session.stock:
		return
	var s: Dictionary = session.stock
	var dc: Dictionary = s.dc
	wallet.text = "%s    •    %d RP"%[Supply.money(s.cash),s.biz.rp]
	unlock.disabled = dc.open or s.biz.rp<5 or s.cash<Cat.setting("dc_unlock_cents")
	unlock.text = trk("dc_t2") if dc.open else trk("dc_open")+"  "+Supply.money(Cat.setting("dc_unlock_cents"))
	var far: bool = session.local.position.distance_to(WorldState.Shop.TERMINAL)>3
	for btn: Button in [kit,infra]:
		var items: Array = DC.kit() if btn==kit else DC.INFRA
		var cost := DC.price(items)
		btn.text = trk("dc_kit" if btn==kit else "dc_supply")+"  "+Supply.money(cost)
		btn.disabled = not dc.open or far or s.cash<cost
		btn.tooltip_text = trk("near") if far else "\n".join(items.map(func(id: String) -> String: return Cat.title(id,menu.lang)))
	var racks := {}
	var shells := {}
	for id: String in s.placed:
		if s.placed[id].def_id in DC.RACK_TYPES:
			racks[id] = Cat.title(s.placed[id].def_id,menu.lang)+"   ·   "+id
	for item: Variant in s.bags[session.my_id]:
		if item and item.def_id==DC.SHELL and s.biz.packed.has(item.uid):
			shells[item.uid] = Cat.title(DC.SHELL,menu.lang)+"   ·   "+item.uid
	fill(rack,racks,"dc_no_rack")
	fill(chassis,shells,"dc_no_shell")
	var uid := selected_server(choice)
	for u: int in units:
		var id := selected_server(u)
		var btn: Button = units[u]
		var selected: bool = (uid!="" and uid==id) or (not uid and u in [choice,choice+1])
		btn.text = "   %02d U     %s"%[u,id+"    •    "+trk(session.live.nodes[id].status) if id else trk("dc_free")]
		btn.add_theme_stylebox_override("normal",menu.style("226f69" if selected else "304961" if id else "172b3b",2))
		btn.disabled = not value(rack)
	mount.disabled = not value(chassis) or not DC.fits(s,value(rack),choice)
	eject.disabled = not uid
	network(s)
	monitor(uid)
	advice.text = trk("dc_guide" if not dc.open else "dc_build" if not value(rack) else "dc_assemble" if not uid else "dc_connect" if not session.live.nodes[uid].route.path else "dc_run_hint")
	last_second = -1
	_process(0)

func monitor(uid: String) -> void:
	var node: Dictionary = session.live.nodes.get(uid,{})
	var b: Dictionary = session.stock.dc.servers.get(uid,{})
	power.disabled = not uid
	power.text = trk("dc_stop" if b.get("on",false) else "dc_start")
	status.text = uid+"    •    "+trk(node.status) if uid else trk("dc_no_server")
	details.text = ""
	rate_label.text = trk("dc_idle")
	if node:
		var m: Dictionary = node.hardware
		var free: Dictionary = node.free
		details.text = trk("dc_load")%[m.cpu_score-free.cpu_score,m.cpu_score,m.gpu_score-free.gpu_score,m.gpu_score]
		details.text += "\n"+trk("dc_data")%[m.ram_gb-free.ram_gb,m.ram_gb,m.storage_gb-free.storage_gb,m.storage_gb]
		details.text += "\nIOPS %d/%d    •    VRAM %d/%d"%[m.iops-free.iops,m.iops,m.vram_gb-free.vram_gb,m.vram_gb]
		var cur_temp: float = float(node.get("temp_c", m.temp))
		var p_frac: float = float(node.get("power_fraction", 0.0))
		details.text += "\n"+trk("dc_temp")%[cur_temp,m.peak] + "  (PWR %d%%)" % roundi(p_frac * 100.0)
		details.text += "\n"+trk("dc_speed")%[node.mbps,node.route.ms]
		var path: String = "  →  ".join(node.route.path)
		details.text += "\n"+(path if path else trk("dc_isolated"))
		details.tooltip_text = details.text
		details.mouse_filter = MOUSE_FILTER_STOP
		rate_label.text = "%s   +%.2f %s"%[uid,node.cps,trk("dc_cent")]
	var profiles := Cat.profiles()
	for id: String in tasks:
		var w: Dictionary = profiles[id]
		var f: Dictionary = node.get("tasks",{}).get(id,{})
		var btn: Button = tasks[id]
		btn.disabled = not b or (not f and b.jobs.size()>=2)
		btn.text = "%s   %s    •    P%d    •    %d¢"%["−" if f else "+",trk(id),w.priority,w.rate_cents_unit]
		btn.modulate = Color(MINT) if f else Color.WHITE
		var detail: Label = profile_info[id]
		detail.text = trk("dc_idle")
		if f:
			detail.text = trk("dc_rate")%[f.work,f.mbps]+"    •    "+(trk(f.reason) if f.reason else trk("dc_run"))
			detail.text += "    +%.2f %s"%[f.cps,trk("dc_cent")]

func _process(_delta: float) -> void:
	if not visible or not is_instance_valid(session) or not session.stock:
		return
	var tick: int = session.world.tick if session.world else session.view.tick
	var sec := floori(tick/10.0)
	if sec!=last_second:
		last_second = sec
		var dc: Dictionary = session.stock.dc
		var sum := 0
		for entry: Array in dc.history:
			if entry[0]>sec-60:
				sum += entry[1]
		revenue.text = trk("dc_earned")%[Supply.money(dc.earned),Supply.money(sum)]
	if Time.get_ticks_msec()>message_until:
		message.text = trk("dc_remove_hint") if selected_server(choice) else trk("dc_hint")
