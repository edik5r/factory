extends SceneTree
func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var main: Node = load("res://game/app/main.tscn").instantiate()
	root.add_child(main)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://logs/menu.png")
	quit()

