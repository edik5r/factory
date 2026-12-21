extends RefCounted

const Parts = preload("res://game/world/parts.gd")
const Grid = preload("res://game/domain/grid.gd")
const DARK := "19252e"
const BLUE := "44637c"
const STRIPE := "f3b34d"
const TEAL := "2dbca6"

static func add(parent: Node3D, at: Vector3, size: Vector3, color: String) -> void:
	Parts.block(parent,at,size,color)

static func model(parent: Node3D, uid: String, p: Dictionary, preview: bool=false) -> Node3D:
	var root: Node3D = Node3D.new() if preview else StaticBody3D.new()
	parent.add_child(root)
	root.set_meta("equipment",uid)
	root.position = Grid.center(p)-Vector3.UP
	root.rotation_degrees.y = -p.rotation
	var height := 1.0
	match p.def_id:
		"workbench_basic":
			for x: float in [-0.8,0.8]:
				add(root,Vector3(x,0.42,0),Vector3(0.14,0.84,0.72),BLUE)
			add(root,Vector3(0,0.68,0),Vector3(1.8,0.27,0.78),DARK)
			add(root,Vector3(0,0.91,0),Vector3(1.96,0.14,0.94),"c18b51")
			add(root,Vector3(0,0.99,0),Vector3(1.1,0.02,0.6),TEAL)
		"storage_crate":
			add(root,Vector3(0,0.48,0),Vector3(0.91,0.93,0.91),BLUE)
			for i in 3:
				add(root,Vector3(0,0.2+i*0.29,0.46),Vector3(0.82,0.26,0.04),DARK)
				add(root,Vector3(0,0.24+i*0.29,0.49),Vector3(0.36,0.04,0.02),STRIPE)
			add(root,Vector3(0,0.95,0),Vector3(0.96,0.09,0.96),STRIPE)
		"switch_1g","gateway_100":
			var count: int = Grid.Catalog.get_def(p.def_id).stats.ports
			height = 1.16
			add(root,Vector3(0,.52,0),Vector3(.82,1,.69),DARK)
			for i in 8:
				add(root,Vector3(0,.17+.085*i,.353),Vector3(.68,.031,.015),BLUE)
			add(root,Vector3(0,1,0),Vector3(.97,.29,.88),BLUE if count==8 else "b86c32")
			add(root,Vector3(0,1.14,0),Vector3(.98,.036,.89),"a2bfcd")
			for i in count:
				var pos := jack(count,i+1)
				add(root,pos,Vector3(.085,.075,.05),DARK)
				Parts.block(root,pos+Vector3(0,.068,.025),Vector3(.04,.018,.02),TEAL,false,true)
			if count==4:
				for x: float in [-.3,.3]:
					add(root,Vector3(x,1.36,-.3),Vector3(.035,.46,.035),DARK)
		"rack_frame","rack_12u","rack_24u":
			height = 2.2
			for x: float in [-0.41,0.41]:
				for z: float in [-0.41,0.41]:
					add(root,Vector3(x,1.1,z),Vector3(0.08,2.2,0.08),DARK)
				for i in 13:
					add(root,Vector3(x,i*0.15+0.18,0),Vector3(0.096,0.045,0.87),BLUE)
			for y: float in [0.09,2.11]:
				add(root,Vector3(0,y,0),Vector3(0.94,0.17,0.94),BLUE)
			add(root,Vector3(0,2.13,0.48),Vector3(0.7,0.055,0.04),STRIPE)
			if p.def_id in ["rack_12u","rack_24u"]:
				for i in 12:
					add(root,Vector3(-.413,.265+i*.15,.461),Vector3(.048,.019,.016),STRIPE if i%2==0 else TEAL)
				add(root,Vector3(.41,1.08,-.42),Vector3(.13,1.87,.06),BLUE)
		"cable_tray","cable_clip":
			height = 0.25 if p.def_id=="cable_clip" else 2.4
			if p.def_id=="cable_tray":
				add(root,Vector3(0,2.32,0),Vector3(0.96,0.06,0.42),BLUE)
				add(root,Vector3(0,2.38,-0.19),Vector3(0.96,0.08,0.04),STRIPE)
				add(root,Vector3(0,2.38,0.19),Vector3(0.96,0.08,0.04),STRIPE)
				for x: float in [-0.4,0.4]:
					add(root,Vector3(x,1.16,0),Vector3(0.06,2.32,0.06),DARK)
			else:
				add(root,Vector3(0,0.08,0),Vector3(0.45,0.16,0.45),STRIPE)
		"junction_power","junction_net","pipe_manifold":
			height = 0.9
			var jcol := STRIPE if p.def_id=="junction_power" else (TEAL if p.def_id=="junction_net" else "3898ff")
			add(root,Vector3(0,0.45,0),Vector3(0.55,0.9,0.55),DARK)
			add(root,Vector3(0,0.65,0.29),Vector3(0.42,0.32,0.04),jcol)
		"grid_supply_v1","bus_v1","breaker_panel","fuse_box","relay_unit","contactor_unit","power_meter","ups_unit","battery_v1","solar_v1","generator_v2","transformer_v2_v1","converter_dc":
			height = 1.4
			var sz := Grid.footprint(p)
			add(root,Vector3(0,0.7,0),Vector3(sz.x*0.86,1.38,sz.y*0.86),DARK)
			add(root,Vector3(0,1.1,sz.y*0.44),Vector3(sz.x*0.72,0.28,0.04),STRIPE)
			Parts.block(root,Vector3(0,1.28,sz.y*0.44),Vector3(0.24,0.06,0.03),TEAL,false,true)
		"ac_basic","pump_loop","radiator_loop","reservoir_loop":
			height = 1.25
			var sz := Grid.footprint(p)
			add(root,Vector3(0,0.62,0),Vector3(sz.x*0.84,1.22,sz.y*0.84),BLUE)
			add(root,Vector3(0,0.78,sz.y*0.43),Vector3(sz.x*0.64,0.52,0.04),"3898ff")
		_:
			height = 0.88
			var sz := Grid.footprint(p)
			add(root,Vector3(0,0.43,0),Vector3(sz.x*0.82,0.85,sz.y*0.82),DARK)
			add(root,Vector3(0,0.43,sz.y*0.42),Vector3(sz.x*0.74,0.76,0.04),BLUE)
			add(root,Vector3(0,0.72,sz.y*0.44),Vector3(sz.x*0.52,0.12,0.04),STRIPE)
	if not preview:
		var collider := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		var sz := Grid.footprint(p)
		shape.size = Vector3(sz.x*0.96,height,sz.y*0.96)
		collider.shape = shape
		collider.position.y = height*0.5
		root.add_child(collider)
	var port := Vector3(0,height-0.18,0.49)
	if p.def_id not in ["switch_1g","gateway_100","rack_12u"]:
		add(root,port,Vector3(0.18,0.12,0.04),TEAL if Grid.Catalog.get_def(p.def_id).port=="network" else STRIPE)
	root.set_meta("socket",root.position+root.basis*port)
	return root

static func jack(count: int, n: int) -> Vector3:
	return Vector3((n-(count+1)*.5)*.11,.98,.454)

static func server(parent: Node3D, u: int, status: String) -> Node3D:
	var tray := Node3D.new()
	parent.add_child(tray)
	tray.position.y = .19+(u-1)*.15+.15
	add(tray,Vector3.ZERO,Vector3(.82,.273,.9),"132433")
	add(tray,Vector3(0,0,.458),Vector3(.83,.27,.043),"647e91")
	for x: float in [-.365,.365]:
		add(tray,Vector3(x,0,.49),Vector3(.048,.205,.05),"cfdae0")
	for i in 9:
		add(tray,Vector3(-.29+i*.038,0,.488),Vector3(.021,.162,.022),DARK)
	add(tray,Vector3(.24,-.03,.49),Vector3(.145,.097,.03),DARK)
	var color := "667482" if status=="dc_off" else "ff824d" if status in ["dc_fault","dc_isolated","dc_block"] else "44e8ae" if status=="dc_run" else "54cafa"
	Parts.block(tray,Vector3(.216,.069,.495),Vector3(.195,.034,.02),color,false,status!="dc_off")
	return tray

static func cable(parent: Node3D, start: Vector3, end: Vector3) -> Node3D:
	var root := Node3D.new()
	parent.add_child(root)
	var a := Vector3(start.x,0.06,start.z)
	var b := Vector3(end.x,0.06,end.z)
	var points := [start,a,b,end]
	for i in 3:
		var delta: Vector3 = points[i+1]-points[i]
		var piece := Parts.block(root,points[i]+delta/2,Vector3(0.048,0.048,delta.length()),TEAL)
		piece.look_at(points[i+1],Vector3.RIGHT if i!=1 else Vector3.UP)
	return root
