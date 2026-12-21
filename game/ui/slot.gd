extends Button

signal dropped(source: Dictionary, area: String, slot: int)
var area: String
var slot: int
var uid := ""

func _get_drag_data(_at: Vector2) -> Variant:
	if uid.is_empty():
		return null
	var preview := Label.new()
	preview.text = tooltip_text
	preview.add_theme_constant_override("outline_size",5)
	set_drag_preview(preview)
	return {"area":area,"slot":slot,"item":uid}

func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.has_all(["area","slot","item"])

func _drop_data(_at: Vector2, data: Variant) -> void:
	dropped.emit(data,area,slot)

