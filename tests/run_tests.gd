extends SceneTree

var count := 0
var failures := 0

func check(condition: bool, label: String) -> void:
	count += 1
	if not condition:
		failures += 1
		print("FAIL ", label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var selected := "" if args.is_empty() else args[-1]
	for group: String in ["audit_fixes","m75_corporation","m7_progression","m6_automation","m5_production","m4_engineering","cabling","islands","dc_save","dc","flow","clinic","bench_pointer","pc_save","pc","hardware","main", "pointer", "conservation", "workshop_ui", "migration", "grid", "economy", "catalog", "determinism", "continue", "save", "packets", "session", "world", "commands", "movement"]:
		if selected != "" and group != selected:
			continue
		print("CASE ", group)
		var before := count
		if group == "main":
			var path := "res://game/app/main.tscn"
			check(ResourceLoader.exists(path), "main scene exists")
			if ResourceLoader.exists(path):
				var scene: Node = load(path).instantiate()
				check(scene.name == &"Main", "main root")
				root.add_child(scene)
				scene.free()
		else:
			var suite: Script = load("res://tests/test_%s.gd" % group)
			if suite and suite.can_instantiate():
				check(await suite.new().run(self) == true, group + " finished")
		check(count > before, group + " produced assertions")
	if count == 0:
		check(false, "empty selection")
	print("FAIL " if failures else "PASS ", count, " checks, ", failures, " failures")
	quit(1 if failures else 0)
