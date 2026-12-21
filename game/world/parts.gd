extends RefCounted

static func block(parent: Node3D, at: Vector3, size: Vector3, color: String, solid: bool = false, glow: bool = false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color)
	mat.roughness = 0.65
	mat.emission_enabled = glow
	mat.emission = Color(color)
	mesh.material = mat
	var item := MeshInstance3D.new()
	item.mesh = mesh
	if solid:
		var body := StaticBody3D.new()
		parent.add_child(body)
		body.position = at
		var collider := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		collider.shape = shape
		body.add_child(collider)
		body.add_child(item)
	else:
		parent.add_child(item)
		item.position = at
	return item

