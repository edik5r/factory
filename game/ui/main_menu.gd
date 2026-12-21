extends PanelContainer
signal action(key: String)
var words: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://game/data/strings.json"))
var lang := 0
var fields := {"name":"","slot":"garage","address":"127.0.0.1","port":"24567"}
var inputs := {}
var page := "main"
var column: VBoxContainer
var status: Label
var fov := 75.0
var sensitivity := 0.0025
var writable := true
var enabled := ["exit","settings","cancel","language"]

func tr_key(key: String) -> String:
	return words.get(key,[key,key])[lang]

func style(color: String, pad: int) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(color)
	st.set_corner_radius_all(5)
	st.content_margin_left = pad
	st.content_margin_right = pad
	st.content_margin_top = pad/2.0
	st.content_margin_bottom = pad/2.0
	return st

func _ready() -> void:
	fields.name = tr_key("guest")
	position = Vector2(48,38)
	custom_minimum_size.x = 462
	var bg := style("101e29f5",26)
	bg.border_width_top = 4
	bg.border_color = Color("38d6bd")
	add_theme_stylebox_override("panel",bg)
	show_page("main")

func label_for(parent: Control, key: String, px: int = 17, color: String = "dde8ef") -> Label:
	var item := Label.new()
	item.text = tr_key(key)
	item.add_theme_font_size_override("font_size",px)
	item.modulate = Color(color)
	parent.add_child(item)
	return item

func row() -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation",10)
	column.add_child(line)
	return line

func button(parent: Control, key: String, primary: bool = false) -> Button:
	var btn := Button.new()
	btn.name = key
	btn.text = ("EN" if lang == 0 else "RU") if key == "language" else tr_key(key)
	btn.custom_minimum_size.y = 42
	btn.size_flags_horizontal = SIZE_EXPAND_FILL
	btn.add_theme_stylebox_override("normal",style("36d3b6" if primary else "293e50",10))
	btn.add_theme_stylebox_override("hover",style("407082",10))
	btn.add_theme_color_override("font_color",Color("10232a" if primary else "f4f7fc"))
	btn.add_theme_font_size_override("font_size",17)
	parent.add_child(btn)
	btn.disabled = not key in enabled
	btn.pressed.connect(choose.bind(key))
	return btn

func choose(key: String) -> void:
	match key:
		"language":
			lang = 1-lang
			show_page(page)
		"settings":
			show_page("settings")
		"cancel":
			show_page("main")
		_:
			action.emit(key)

func field(key: String, limit: int) -> void:
	var line := row()
	label_for(line,key).custom_minimum_size.x = 106
	var edit := LineEdit.new()
	edit.max_length = limit
	edit.text = fields[key]
	edit.size_flags_horizontal = SIZE_EXPAND_FILL
	edit.custom_minimum_size.y = 36
	edit.text_changed.connect(func(value: String) -> void: fields[key] = value)
	line.add_child(edit)
	inputs[key] = edit

func slider(key: String, initial: float, low: float, high: float, delta: float) -> void:
	var line := row()
	label_for(line,key).custom_minimum_size.x = 190
	var bar := HSlider.new()
	bar.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.min_value = low
	bar.max_value = high
	bar.step = delta
	bar.value = initial
	line.add_child(bar)
	var value := label_for(line,str(initial))
	value.custom_minimum_size.x = 70
	bar.value_changed.connect(func(n: float) -> void:
		value.text = str(n)
		if key == "fov":
			fov = n
		else:
			sensitivity = n)

func show_page(key: String, message: String = "") -> void:
	page = key
	visible = true
	inputs.clear()
	if column:
		remove_child(column)
		column.queue_free()
	column = VBoxContainer.new()
	column.add_theme_constant_override("separation",10)
	add_child(column)
	var head := row()
	label_for(head,"subtitle",15,"46dec4").size_flags_horizontal = SIZE_EXPAND_FILL
	button(head,"language").size_flags_horizontal = SIZE_SHRINK_END
	label_for(column,"brand" if page == "main" else page,32)
	match page:
		"main":
			field("name",24)
			field("slot",40)
			label_for(column,"new",16,"edb969")
			var start := row()
			button(start,"solo",true)
			button(start,"host")
			label_for(column,"load",16,"edb969")
			var saved := row()
			button(saved,"continue")
			button(saved,"online")
			label_for(column,"network",16,"edb969")
			field("address",48)
			field("port",5)
			button(column,"join")
			var foot := row()
			button(foot,"settings")
			button(foot,"exit")
		"settings":
			slider("fov",fov,60,100,1)
			slider("sense",sensitivity,0.0005,0.008,0.0005)
			button(column,"cancel")
		"pause":
			button(column,"resume",true)
			if writable:
				button(column,"save")
			button(column,"leave")
			if message == "IO":
				button(column,"lost")
		"recover":
			button(column,"recover",true)
			button(column,"cancel")
		"connecting":
			button(column,"cancel_join")
	status = label_for(column,message,16,"ffc777")
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(390,25)
	reset_size()

