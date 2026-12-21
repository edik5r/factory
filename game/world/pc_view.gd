extends Control

signal fitted(uid: String, slot: String)
signal inspected(slot: String)
const Parts = preload("res://game/world/parts.gd")
const H = preload("res://game/domain/hardware.gd")
const GOLD := "ffbd56"
const MINT := "3de1bc"
const INK := "182536"
var port := SubViewport.new()
var lens := Camera3D.new()
var rig := Node3D.new()
var points := {"case":Vector3(0,0,0),"motherboard":Vector3(-.48,.5,.12),"cpu":Vector3(-.79,1,.23),
	"cooler":Vector3(-.79,1,.55),"gpu":Vector3(-.42,-.49,.48),"psu":Vector3(-.76,-1.58,.5)}
class Marker extends Control:
	signal dropped(uid: String)
	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		return data is Dictionary and data.get("area")=="parts"
	func _drop_data(_at: Vector2, data: Variant) -> void:
		dropped.emit(data.item)

var marker := Marker.new()
var installed := {}
var target := ""
var rotation_step := 0
var caption := ""
var slots := []

func _ready() -> void:
	var holder := SubViewportContainer.new()
	add_child(holder)
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.stretch = true
	holder.mouse_filter = MOUSE_FILTER_IGNORE
	holder.show_behind_parent = true
	custom_minimum_size = Vector2(510,450)
	size_flags_vertical = SIZE_EXPAND_FILL
	port.own_world_3d = true
	holder.add_child(port)
	port.add_child(rig)
	port.add_child(lens)
	lens.projection = Camera3D.PROJECTION_ORTHOGONAL
	lens.size = 5.55
	lens.position = Vector3(0,0,8)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("101e2b")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("dce5fc")
	env.ambient_light_energy = .84
	lens.environment = env
	var light := DirectionalLight3D.new()
	port.add_child(light)
	light.rotation_degrees = Vector3(-35,-22,0)
	light.light_energy = 1.15
	for i in 4:
		points["ram%d"%(i+1)] = Vector3(.16+i*.185,.97,.26)
		points["storage%d"%(i+1)] = Vector3(1.48,1.52-i*.95,.25)
	add_child(marker)
	marker.size = Vector2(90,90)
	marker.mouse_filter = MOUSE_FILTER_PASS
	marker.dropped.connect(func(uid: String) -> void: fitted.emit(uid,target))
	resized.connect(sync_marker)
	turn(0)

func sync_marker() -> void:
	marker.visible = target!=""
	if target:
		marker.position = center(target)-marker.size/2
	queue_redraw()

func turn(step: int) -> void:
	rotation_step = clampi(rotation_step+step,-3,3)
	rig.rotation_degrees = Vector3(11,-12+rotation_step*18,0)
	sync_marker()

func box(at: Vector3, extent: Vector3, color: String, glow: bool=false) -> MeshInstance3D:
	return Parts.block(rig,at,extent,color,false,glow)

func disc(at: Vector3, radius: float, color: String) -> void:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = .055
	cylinder.radial_segments = 24
	var node := MeshInstance3D.new()
	node.mesh = cylinder
	node.rotation.x = PI/2
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color)
	node.material_override = mat
	rig.add_child(node)
	node.position = at

func fan(at: Vector3, r: float) -> void:
	disc(at,r,"09131e")
	for i in 9:
		var a := i*TAU/9
		box(at+Vector3(cos(a)*r*.58,sin(a)*r*.58,.05),Vector3(r*.61,r*.22,.05),"657d91").rotation.z = a+.48
	disc(at+Vector3(0,0,.097),r*.27,MINT)

func draw_item(slot: String, bad: bool) -> void:
	var a: Vector3 = points[slot]
	match slot:
		"case":
			box(Vector3(0,0,-.12),Vector3(4.24,4.52,.15),"2c4154")
			for side: int in [-1,1]:
				box(Vector3(side*2.08,0,.43),Vector3(.1,4.6,1.15),"91adbd")
				box(Vector3(0,side*2.25,.43),Vector3(4.23,.09,1.15),"678196")
				box(Vector3(side*1.6,-2.36,.3),Vector3(.46,.19,.78),INK)
				for i in 14:
					box(Vector3(side*1.99,1.91-i*.29,.01),Vector3(.05,.13,.06),INK)
			box(Vector3(1.49,2.24,1.02),Vector3(.56,.055,.05),MINT,true)
		"motherboard":
			box(a,Vector3(2.77,2.92,.17),"17575d")
			box(Vector3(-.8,1,.22),Vector3(.95,.95,.09),"617480")
			for i in 9:
				box(Vector3(-1.65,1.78-i*.19,.28),Vector3(.29,.13,.19),INK)
				box(Vector3(-1.38,1.78-i*.19,.23),Vector3(.07,.1,.09),GOLD)
			for i in 10:
				box(Vector3(-1.36+i*.189,-.02,.22),Vector3(.12,.12,.08),INK)
			for i in 2:
				box(Vector3(-.64,-.36-i*.36,.24),Vector3(1.94,.09,.13),GOLD)
			for key: String in slots:
				if key.begins_with("ram"):
					box(points[key],Vector3(.14,1.51,.19),INK)
		"cpu":
			box(a,Vector3(.79,.79,.19),"cad8dd")
			box(a+Vector3(0,0,.106),Vector3(.54,.54,.04),"8196a6")
		"cooler":
			for i in 12:
				box(a+Vector3(-.49+i*.09,0,0),Vector3(.053,1,.39),"9fb1c5")
			fan(a+Vector3(0,0,.24),.53)
		"gpu":
			box(a,Vector3(2.8,.76,.67),INK)
			for i in 3:
				fan(a+Vector3(-.9+i*.9,0,.36),.358)
			box(a+Vector3(0,.37,.36),Vector3(2.67,.04,.05),MINT,true)
		"psu":
			box(a,Vector3(2.14,.97,.96),"17202b")
			fan(a+Vector3(-.48,0,.51),.402)
			for i in 7:
				box(a+Vector3(.5,.3-i*.1,.49),Vector3(.76,.032,.03),"60788d")
		_:
			if slot.begins_with("ram"):
				box(a,Vector3(.135,1.36,.49),"40516a")
				box(a+Vector3(0,0,.27),Vector3(.108,1.19,.04),"ff5e52" if bad else MINT,true)
			else:
				box(a,Vector3(.75,.77,.3),"192533")
				box(a+Vector3(0,0,.17),Vector3(.6,.52,.06),"b1c8cc")
				box(a+Vector3(0,.14,.21),Vector3(.57,.1,.04),"d58f39")

func rebuild(parts: Dictionary, bad: bool) -> void:
	installed = parts
	for node: Node in rig.get_children():
		node.free()
	var defs := H.definitions(parts)
	var board := H.stats(defs,"motherboard")
	slots = []
	for key: String in H.SLOTS:
		if key.begins_with("ram") and int(key.right(1))>board.get("ram_slots",0):
			continue
		if key.begins_with("storage") and int(key.right(1))>minf(board.get("storage_ports",0),H.stats(defs,"case").get("storage_bays",0)):
			continue
		slots.append(key)
	for key: String in slots:
		if parts.has(key):
			draw_item(key,bad and key=="ram1")
		elif key=="case" or (parts.has("case") and (key=="motherboard" or board)):
			var at: Vector3 = points[key]
			if key=="case":
				for side: int in [-1,1]:
					box(Vector3(side*2.04,0,0),Vector3(.035,4.4,.04),"426477")
					box(Vector3(0,side*2.2,0),Vector3(4.1,.035,.04),"426477")
			elif key!="cooler":
				box(at,Vector3(.11,.11,.08),"e4aa59")
	queue_redraw()

func center(key: String) -> Vector2:
	return lens.unproject_position(rig.to_global(points[key]))

func _draw() -> void:
	if not target or not is_inside_tree():
		return
	var pt := center(target)
	var end := Vector2(90 if pt.x>size.x*.5 else size.x-90,clampf(pt.y-54,24,size.y-28))
	draw_circle(pt,16,Color(GOLD),false,3,true)
	draw_line(pt,end,Color(GOLD),2,true)
	draw_rect(Rect2(end-Vector2(82,16),Vector2(164,32)),Color(GOLD))
	draw_string(get_theme_default_font(),end+Vector2(-82,6),caption,HORIZONTAL_ALIGNMENT_CENTER,164,16,Color(INK))

func nearest(at: Vector2, options: Array) -> String:
	var best := 62.0
	var key := ""
	for k: String in options:
		var dist := center(k).distance_to(at)
		if dist<best:
			key = k
			best = dist
	return key

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			turn(1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -1)
		elif event.button_index==MOUSE_BUTTON_LEFT:
			if target and center(target).distance_to(event.position)<60:
				fitted.emit("",target)
			else:
				var key := nearest(event.position,installed.keys())
				if key:
					inspected.emit(key)


