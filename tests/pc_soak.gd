extends SceneTree

var count := 0
var failed := false

func check(ok: bool, label: String) -> void:
	count += 1
	if not ok:
		print("FAIL ",label)
		failed = true

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var started := Time.get_ticks_msec()
	var cycles := 0
	while Time.get_ticks_msec()-started<600000:
		var suite: RefCounted = load("res://tests/test_pc_save.gd").new()
		check(await suite.run(self),"work cycle")
		if failed:
			quit(1)
			return
		cycles += 1
		await create_timer(1.0).timeout
	print("PASS PC soak ",cycles," cycles ",count," checks ",Time.get_ticks_msec()-started," ms")
	quit()
