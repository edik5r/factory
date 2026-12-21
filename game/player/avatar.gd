extends Node3D
const Parts = preload("res://game/world/parts.gd")
var tag := Label3D.new()

func _ready() -> void:
	for side: int in [-1,1]:
		Parts.block(self,Vector3(side*0.13,-0.57,0),Vector3(0.21,0.8,0.27),"334351")
		Parts.block(self,Vector3(side*0.13,-0.91,-0.04),Vector3(0.22,0.17,0.35),"19252e")
		Parts.block(self,Vector3(side*0.32,0.06,0),Vector3(0.14,0.65,0.22),"e4a54b")
	Parts.block(self,Vector3(0,0.13,0),Vector3(0.5,0.7,0.32),"2dbca6")
	Parts.block(self,Vector3(0,0,0),Vector3(0.51,0.08,0.33),"fff1ba")
	Parts.block(self,Vector3(0,0.68,0),Vector3(0.39,0.39,0.37),"f5b444")
	Parts.block(self,Vector3(0,0.68,-0.13),Vector3(0.4,0.17,0.15),"19252e")
	Parts.block(self,Vector3(0,0.82,-0.04),Vector3(0.45,0.06,0.49),"ffbb45")
	add_child(tag)
	tag.position.y = 1.12
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.visibility_range_end = 12
	tag.font_size = 34

