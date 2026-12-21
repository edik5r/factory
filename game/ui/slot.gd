extends Button

signal dropped(source: Dictionary, area: String, slot: int)
signal dragging(item: String)
var area: String
var slot: int
var uid := ""
var item_kind := ""
var badge := ""

func _get_drag_data(_at: Vector2) -> Variant:
	if uid.is_empty():
		return null
	dragging.emit(uid)
	var preview := Label.new()
	preview.text = tooltip_text
	preview.add_theme_constant_override("outline_size",5)
	set_drag_preview(preview)
	return {"area":area,"slot":slot,"item":uid}

func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.has_all(["area","slot","item"])

func _drop_data(_at: Vector2, data: Variant) -> void:
	dropped.emit(data,area,slot)

func _draw() -> void:
	if item_kind=="":
		return
	var ink := Color("dceaf2")
	var accent := Color("f6bc61")
	var x := size.x*0.5
	match item_kind:
		"rack","case","fixture":
			var height := 24 if item_kind=="rack" else 19
			var width := 28 if item_kind=="fixture" else 18
			draw_rect(Rect2(x-width/2.0,28-height,width,height),ink,false,2)
			for i in (4 if item_kind=="rack" else 2):
				draw_line(Vector2(x-width/2.0+3,24-i*5),Vector2(x+width/2.0-3,24-i*5),accent,2)
		"material":
			for i in 3:
				var y := 7+i*8
				draw_line(Vector2(x-12,y),Vector2(x+12,y),ink,2)
				draw_line(Vector2(x-10,y-3),Vector2(x-10,y+3),accent,3)
		"cooler":
			draw_circle(Vector2(x,17),11,ink,false,2)
			for i in 4:
				draw_line(Vector2(x,17),Vector2(x,17)+Vector2(7,3).rotated(i*PI/2),accent,3)
		_:
			var width := 30 if item_kind in ["ram","storage","gpu"] else 20
			draw_rect(Rect2(x-width/2.0,9,width,15),ink,false,2)
			for i in 4:
				draw_line(Vector2(x-7+i*5,24),Vector2(x-7+i*5,28),accent,2)
			draw_rect(Rect2(x-5,13,10,7),accent)
	draw_string(get_theme_default_font(),Vector2(0,45),badge,HORIZONTAL_ALIGNMENT_CENTER,size.x,14,ink)
