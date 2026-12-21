extends Node3D

const Parts = preload("res://game/world/parts.gd")
const DARK := "19252e"
const BLUE := "526b80"
const GOLD := "efa737"
const WHITE := "fff3d4"
var light_strip: MeshInstance3D
var rocker: MeshInstance3D
var sign := Label3D.new()
var preview := Camera3D.new()

func box(at: Vector3, size: Vector3, color: String, solid: bool = false, glow: bool = false) -> MeshInstance3D:
	return Parts.block(self,at,size,color,solid,glow)

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("99c8dc")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d6ecff")
	env.ambient_light_energy = 0.55
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.rotation_degrees = Vector3(-55,-35,0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 26
	sun.light_energy = 0.42
	box(Vector3(0,-0.1,0),Vector3(16,0.2,16),"9b9e99",true)
	box(Vector3(0,5.1,0),Vector3(16,0.2,16),BLUE,true).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for n in range(-7,8,2):
		box(Vector3(n,0.002,0),Vector3(0.018,0.002,16),BLUE)
		box(Vector3(0,0.002,n),Vector3(16,0.002,0.018),BLUE)
		box(Vector3(n,2.5,-8),Vector3(1.98,5,0.2),"d2c9bc",true)
		box(Vector3(n,0.8,-7.87),Vector3(2,1.6,0.1),BLUE)
		box(Vector3(n,1.65,-7.85),Vector3(2,0.08,0.1),GOLD)
		box(Vector3(n,4.7,0),Vector3(0.15,0.36,16),DARK)
	for side: int in [-1,1]:
		box(Vector3(8*side,2.5,0),Vector3(0.2,5,16),"c4c6bf",true)
		box(Vector3(5*side,2.5,8),Vector3(6,5,0.2),"d2c9bc",true)
		box(Vector3(3*side,0.01,-3.5),Vector3(0.09,0.01,4),GOLD)
		for z in [-6,-2,2,6]:
			box(Vector3(7.7*side,2.4,z),Vector3(0.32,4.8,0.28),BLUE,true)
			box(Vector3(3*side,4.43,z),Vector3(2.4,0.1,0.26),WHITE,false,true)
			box(Vector3(7.86*side,3,z+1.5),Vector3(0.1,1.25,2.5),"a5d6e7",false,true)
		shelf(5.5*side)
		for i in 3:
			box(Vector3(side*(4+i),3.35,-7.82),Vector3(0.92,1.4,0.1),"a5d6e7",false,true)
	box(Vector3(0,2.5,8),Vector3(4,5,0.2),DARK,true)
	for i in 12:
		box(Vector3(0,i*0.34+0.18,7.85),Vector3(4,0.31,0.08),BLUE)
	bench()
	supply_station()
	add_child(preview)
	preview.position = Vector3(3.9,2.35,0.25)
	preview.look_at(Vector3(-1.25,1.28,-3.3))
	preview.fov = 49
	preview.current = true

func shelf(x: float) -> void:
	box(Vector3(x,1.49,-6.9),Vector3(3,3,1),DARK,true).visible = false
	for side: int in [-1,1]:
		box(Vector3(x+side*1.45,1.5,-6.5),Vector3(0.1,3,0.15),GOLD)
	for level in 4:
		var y := 0.18+level*0.8
		box(Vector3(x,y,-6.9),Vector3(3,0.1,1),DARK)
		for j in 3:
			if (level+j)%4 == 2:
				continue
			var pos := Vector3(x+j*0.92-0.92,y+0.32,-6.9)
			box(pos,Vector3(0.8,0.55,0.75),"c39260" if level%2 else BLUE)
			box(pos+Vector3(0.16,0.07,0.38),Vector3(0.27,0.13,0.01),WHITE)

func bench() -> void:
	box(Vector3(0,0.39,-3.62),Vector3(4,0.78,1.22),DARK,true)
	box(Vector3(0,0.8,-3.62),Vector3(4.2,0.12,1.28),"b17c4d",true)
	box(Vector3(0,1.75,-4.18),Vector3(4,1.9,0.12),BLUE,true)
	for i in 14:
		box(Vector3(0,1.04+0.11*i,-4.1),Vector3(3.9,0.019,0.04),DARK)
	for side: int in [-1,1]:
		box(Vector3(1.95*side,1.76,-4.05),Vector3(0.11,1.86,0.16),GOLD)
		for j in 3:
			box(Vector3(side*1.26,0.19+j*0.22,-3),Vector3(1.26,0.19,0.04),BLUE)
			box(Vector3(side*1.26,0.23+j*0.22,-2.97),Vector3(0.48,0.035,0.05),WHITE)
		for j in 5:
			var p := Vector3(side*(0.95+j*0.18),1.68,-4.02)
			box(p,Vector3(0.035,0.6-j*0.06,0.05),"b4c9d5")
			box(p-Vector3(0,0.17,0),Vector3(0.09,0.22,0.09),GOLD if j%2 else DARK)
	box(Vector3(0,2.68,-3.97),Vector3(4.18,0.14,0.48),DARK)
	box(Vector3(0,2.59,-3.85),Vector3(3.75,0.05,0.21),WHITE,false,true)
	var lamp := OmniLight3D.new()
	add_child(lamp)
	lamp.position = Vector3(0,2.25,-3.3)
	lamp.light_color = Color("ffd699")
	lamp.omni_range = 4
	lamp.light_energy = 0.85
	box(Vector3(0,1.76,-4),Vector3(1.47,0.75,0.15),DARK)
	add_child(sign)
	sign.position = Vector3(0,1.8,-3.91)
	sign.font_size = 70
	sign.pixel_size = 0.003
	light_strip = box(Vector3(0,1.51,-3.9),Vector3(1.25,0.065,0.05),GOLD,false,true)
	var housing := box(Vector3(0,1.1,-3),Vector3(0.88,0.5,0.36),GOLD,true)
	housing.get_parent().add_to_group("switch")
	box(Vector3(0,1.1,-2.81),Vector3(0.52,0.43,0.06),DARK)
	rocker = box(Vector3(0,1.1,-2.75),Vector3(0.37,0.34,0.12),WHITE)
	set_switch_visual(false)

func set_switch_visual(value: bool) -> void:
	rocker.rotation.x = 0.34 if value else -0.34
	var mat: StandardMaterial3D = light_strip.mesh.material
	mat.emission = Color("21ebbd" if value else "efa737")
	mat.albedo_color = mat.emission
	sign.text = "I" if value else "O"


func supply_station() -> void:
	var screen := box(Vector3(1.2,1.22,-2.97),Vector3(1.02,0.72,0.32),DARK,true)
	screen.get_parent().add_to_group("supply")
	box(Vector3(1.2,1.24,-2.8),Vector3(0.9,0.56,0.02),"174754")
	for i in 3:
		box(Vector3(1.02+i*0.095,1.39-i*0.15,-2.78),Vector3(0.32+i*0.19,0.05,0.02),"3abca7",false,true)
	var crate := box(Vector3(-1.2,1.16,-3.08),Vector3(1.12,0.6,0.66),BLUE,true)
	crate.get_parent().add_to_group("supply")
	box(Vector3(-1.2,1.47,-3.08),Vector3(1.16,0.08,0.72),GOLD)
	for x: float in [-1.6,-0.8]:
		box(Vector3(x,1.16,-2.74),Vector3(0.09,0.55,0.04),DARK)
	box(Vector3(-1.2,1.19,-2.73),Vector3(0.4,0.17,0.04),WHITE)

