extends PanelContainer

signal closed
signal build_requested(slot: int)
const Shop = preload("res://game/domain/workshop.gd")
const Catalog = Shop.Catalog
const Cell = preload("res://game/ui/slot.gd")
var menu: Control
var session: Node
var cells := {"store":[],"bag":[]}
var selected := {}
var product := "workbench_basic"
var category := 0
var wallet := Label.new()
var detail := Label.new()
var summary := Label.new()
var message := Label.new()
var purchase := Button.new()
var move_count := SpinBox.new()
var quantity := SpinBox.new()
var listings := VBoxContainer.new()
var build := Button.new()
var ledger := ItemList.new()
var bag_box := VBoxContainer.new()
var counts := {}
var filters := OptionButton.new()
var journal := Button.new()

func trk(key: String) -> String:
	return menu.tr_key(key)

static func money(cents: int) -> String:
	return "$%d.%02d" % [floori(cents/100.0),cents%100]

func button(parent: Control, key: String, fn: Callable, btn: Button = Button.new()) -> Button:
	btn.text = trk(key)
	btn.custom_minimum_size.y = 36
	btn.size_flags_horizontal = SIZE_EXPAND_FILL
	btn.add_theme_stylebox_override("normal",menu.style("2e475b",8))
	btn.add_theme_stylebox_override("hover",menu.style("3f6576",8))
	btn.pressed.connect(fn)
	parent.add_child(btn)
	return btn

func row(parent: Control) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation",10)
	parent.add_child(line)
	return line

func column(parent: Control, width: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	parent.add_child(box)
	box.custom_minimum_size.x = width
	box.add_theme_constant_override("separation",10)
	return box

func _ready() -> void:
	hide()
	position = Vector2(32,32)
	custom_minimum_size = Vector2(1216,656)
	add_theme_stylebox_override("panel",menu.style("101d28fa",22))
	var root := column(self,1170)
	var header := row(root)
	menu.label_for(header,"supply",28).custom_minimum_size.x = 381
	header.add_child(wallet)
	wallet.add_theme_font_size_override("font_size",22)
	wallet.modulate = Color("4aebca")
	wallet.custom_minimum_size.x = 380
	button(header,"ledger",toggle_history,journal)
	button(header,"close",func() -> void: closed.emit())
	root.add_child(HSeparator.new())
	var body := row(root)
	body.add_theme_constant_override("separation",22)
	var left := column(body,365)
	left.add_child(filters)
	filters.custom_minimum_size.y = 36
	for key: String in ["all","furniture","components","materials"]:
		filters.add_item(trk(key))
	filters.item_selected.connect(list_products)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 316
	left.add_child(scroll)
	scroll.add_child(listings)
	listings.size_flags_horizontal = SIZE_EXPAND_FILL
	left.add_child(detail)
	wrap_label(detail,365,48)
	var line := row(left)
	menu.label_for(line,"qty")
	quantity.min_value = 1
	quantity.max_value = 99
	quantity.custom_minimum_size.x = 94
	quantity.value_changed.connect(func(_value: float) -> void: refresh())
	line.add_child(quantity)
	button(line,"buy",buy,purchase)
	purchase.add_theme_stylebox_override("normal",menu.style("21816f",8))
	var middle := column(body,380)
	grid(middle,"store",48)
	menu.label_for(middle,"transfer",16,"9fb9c9")
	var right := column(body,374)
	right.add_child(bag_box)
	bag_box.add_theme_constant_override("separation",10)
	grid(bag_box,"bag",24)
	menu.label_for(bag_box,"quick",16,"edb969")
	bag_box.add_child(summary)
	wrap_label(summary,370,54)
	var transfer_line := row(bag_box)
	menu.label_for(transfer_line,"move_count",16).size_flags_horizontal = SIZE_EXPAND_FILL
	move_count.min_value = 1
	move_count.custom_minimum_size.x = 100
	transfer_line.add_child(move_count)
	button(bag_box,"build",start_build,build)
	right.add_child(ledger)
	ledger.custom_minimum_size = Vector2(372,490)
	ledger.hide()
	root.add_child(message)
	message.modulate = Color("ffcd75")
	message.custom_minimum_size.y = 26
	list_products(0)

func wrap_label(label: Label, width: int, height: int) -> void:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(width,height)

func grid(parent: Control, area: String, count: int) -> void:
	counts[area] = menu.label_for(parent,area,21,"dcebf4")
	var layout := GridContainer.new()
	layout.columns = 6
	parent.add_child(layout)
	for i in count:
		var btn := Cell.new()
		btn.area = area
		btn.slot = i
		btn.custom_minimum_size = Vector2(58,51)
		btn.add_theme_font_size_override("font_size",15)
		btn.pressed.connect(pick.bind(area,i))
		btn.dropped.connect(transfer)
		layout.add_child(btn)
		cells[area].append(btn)

func open() -> void:
	list_products(category)
	selected.clear()
	show()
	message.text = trk("transfer")
	refresh()
	filters.grab_focus()

func list_products(index: int) -> void:
	category = index
	for child: Node in listings.get_children():
		listings.remove_child(child)
		child.queue_free()
	var ids := []
	var tier := Shop.max_tier(session.stock) if session.stock else 1
	var products := Catalog.sale_ids_tier(tier)
	for id: String in products:
		var def := Catalog.get_def(id)
		var group := 1 if def.has("port") else (3 if def.kind=="material" else 2)
		if category!=0 and category!=group:
			continue
		ids.append(id)
		var btn := button(listings,id,select_product.bind(id))
		btn.name = id
		btn.text = Catalog.title(id,menu.lang)
		var cost := Label.new()
		btn.add_child(cost)
		cost.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cost.offset_right = -12
		cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cost.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cost.text = money(def.buy_cents)
		cost.mouse_filter = MOUSE_FILTER_IGNORE
		btn.tooltip_text = btn.text
		btn.clip_text = true
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size.y = 36
	if product not in ids and ids:
		product = ids[0]
	refresh()

func select_product(id: String) -> void:
	product = id
	quantity.value = 1
	refresh()

func container(area: String) -> Array:
	return session.stock.store if area=="store" else session.stock.bags[session.my_id]

func describe(id: String) -> String:
	var definition := Catalog.get_def(id)
	var label := Catalog.title(id,menu.lang)
	if definition.has("port"):
		var size: Array = definition.stats.footprint
		label += "   •   %d×%d %s   •   %s"%[size[0],size[1],trk("grid"),trk(definition.port+"_port")]
	return label

func refresh() -> void:
	if not visible or not session or not session.local:
		return
	var stock: Dictionary = session.stock
	wallet.text = trk("company")+"    "+money(stock.cash)
	var price: int = Catalog.get_def(product).buy_cents*int(quantity.value)
	var near: bool = session.local.position.distance_to(Shop.TERMINAL)<=3
	detail.text = describe(product)+"\n"+trk(("INSUFFICIENT_FUNDS" if price>stock.cash else "to_store") if near else "near")
	purchase.text = trk("buy")+"   "+money(price)
	purchase.disabled = price>stock.cash or not near
	for btn: Button in listings.get_children():
		btn.modulate = Color("62fbd0") if btn.name==product else Color.WHITE
	for area: String in cells:
		var entries := container(area)
		counts[area].text = "%s     %d / %d"%[trk(area),entries.size()-entries.count(null),entries.size()]
		for i in entries.size():
			var item: Variant = entries[i]
			var btn: Cell = cells[area][i]
			var active: bool = selected.get("area")==area and selected.get("slot")==i
			var base := "304759" if area=="bag" and i<6 else "203343"
			btn.add_theme_stylebox_override("normal",menu.style("227a70" if active else ("38566c" if item else base),2))
			btn.uid = item.uid if item else ""
			btn.item_kind = Catalog.get_def(item.def_id).kind if item else ""
			btn.queue_redraw()
			btn.tooltip_text = describe(item.def_id)+"   •   "+item.uid if item else ""
			btn.text = str(i+1) if not item else ""
			btn.badge = ("×"+str(item.qty) if Catalog.get_def(item.def_id).stack_limit>1 else item.uid) if item else ""
			btn.add_theme_color_override("font_color",Color("ffffff" if item else "94adbb"))
	build.disabled = true
	summary.text = trk("pick")
	move_count.editable = false
	if selected:
		var entry: Variant = container(selected.area)[selected.slot]
		if entry and entry.uid==selected.item:
			move_count.editable = entry.qty>1
			move_count.max_value = entry.qty
			summary.text = describe(entry.def_id)+"\n%d %s"%[entry.qty,trk("unit")]
			build.disabled = selected.area!="bag" or not Catalog.get_def(entry.def_id).has("port")
		else:
			selected.clear()
	if ledger.visible:
		ledger.clear()
		if stock.ledger.is_empty():
			ledger.add_item(trk("empty"))
		for i in range(stock.ledger.size()-1,-1,-1):
			var record: Array = stock.ledger[i]
			if record[4]<0:
				var name_key: String = "title_ru" if menu.lang==0 else "title_en"
				var title: String = trk("repair") if record[2]=="repair" else Catalog.orders()[record[2]][name_key]
				ledger.add_item("%s   +%s   %s"%[record[1],money(-record[4]),title])
				continue
			ledger.add_item("%s   −%s   %d× %s"%[record[1],money(record[4]),record[3],Catalog.title(record[2],menu.lang)])

func toggle_history() -> void:
	ledger.visible = not ledger.visible
	bag_box.visible = not ledger.visible
	journal.text = trk("journal_close" if ledger.visible else "ledger")
	refresh()

func pick(area: String, index: int) -> void:
	var item: Variant = container(area)[index]
	if selected and (selected.area!=area or selected.slot!=index):
		transfer(selected,area,index)
	elif item and not selected:
		selected = {"area":area,"slot":index,"item":item.uid}
		move_count.max_value = item.qty
		move_count.value = item.qty
		refresh()
	else:
		selected.clear()
		refresh()

func transfer(source: Dictionary, area: String, index: int) -> void:
	var stack: Variant = container(source.area)[source.slot]
	if not stack or stack.uid!=source.item:
		message.text = trk("STALE")
		return
	var amount: int = int(move_count.value) if selected==source else stack.qty
	var request := {"src":source.area,"from":source.slot,"item":source.item,"dst":area,"to":index,"qty":amount}
	selected = {}
	session.submit_command("move_item",request)
	refresh()

func buy() -> void:
	session.submit_command("buy",{"def_id":product,"qty":int(quantity.value)})

func start_build() -> void:
	if selected and not build.disabled:
		build_requested.emit(selected.slot)
