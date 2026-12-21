extends Control

var info := Label.new()
var prompt := Label.new()
var notice := Label.new()
var footer := Label.new()
var until := 0

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	for item: Label in [info,prompt,notice,footer]:
		add_child(item)
		item.add_theme_font_size_override("font_size",18)
		item.add_theme_constant_override("outline_size",6)
		item.add_theme_color_override("font_outline_color",Color("10202bf0"))
		item.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		item.set_anchors_and_offsets_preset(PRESET_HCENTER_WIDE)
		item.grow_horizontal = GROW_DIRECTION_BOTH
	info.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	info.grow_horizontal = GROW_DIRECTION_END
	info.position = Vector2(26,22)
	prompt.offset_top = 50
	notice.offset_top = 100
	notice.modulate = Color("ffcd73")
	footer.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	footer.offset_top = -48

func flash(message: String) -> void:
	notice.text = message
	until = Time.get_ticks_msec()+3000

func _process(_delta: float) -> void:
	if Time.get_ticks_msec() > until:
		notice.text = ""

func _draw() -> void:
	draw_circle(size/2,5,Color("19252e"))
	draw_circle(size/2,3,Color.WHITE)


