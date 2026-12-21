extends Node

@onready var room := $Workshop
@onready var menu := $Menu
@onready var hud := $HUD

func _ready() -> void:
	hud.hide()
	menu.action.connect(handle)

func handle(key: String) -> void:
	if key == "exit":
		get_tree().quit()

