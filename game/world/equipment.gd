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
		"rack_frame":
			height = 2.2
			for x: float in [-0.41,0.41]:
				for z: float in [-0.41,0.41]:
					add(root,Vector3(x,1.1,z),Vector3(0.08,2.2,0.08),DARK)
				for i in 13:
					add(root,Vector3(x,i*0.15+0.18,0),Vector3(0.096,0.045,0.87),BLUE)
			for y: float in [0.09,2.11]:
				add(root,Vector3(0,y,0),Vector3(0.94,0.17,0.94),BLUE)
			add(root,Vector3(0,2.13,0.48),Vector3(0.7,0.055,0.04),STRIPE)
		_:
			height = 0.88
			add(root,Vector3(0,0.43,0),Vector3(0.49,0.85,0.81),DARK)
			add(root,Vector3(0,0.43,0.407),Vector3(0.46,0.81,0.04),BLUE)
			for i in 7:
				add(root,Vector3(0,0.11+i*0.07,0.44),Vector3(0.34,0.027,0.04),DARK)
			add(root,Vector3(0.23,0.43,0),Vector3(0.05,0.71,0.69),"7394ac")
	if not preview:
		var collider := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(1.96 if p.def_id=="workbench_basic" else 0.96,height,0.96)
		collider.shape = shape
		collider.position.y = height*0.5
		root.add_child(collider)
	var port := Vector3(0,height-0.18,0.49)
	add(root,port,Vector3(0.18,0.12,0.04),TEAL if Grid.Catalog.get_def(p.def_id).port=="network" else STRIPE)
	root.set_meta("socket",root.position+root.basis*port)
	return root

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

