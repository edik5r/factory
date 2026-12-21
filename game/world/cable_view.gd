extends RefCounted

const Cabling = preload("res://game/sim/cabling.gd")

const COLORS := {
	"power": "f09a36",
	"network": "2dbca6",
	"liquid": "3898ff",
	"preview_ok": "20dfb3",
	"preview_bad": "ef5555",
	"hot": "ff3b30"
}

static func tube_mesh(points: Array, radius: float, color_hex: String, transparent: bool = false) -> MeshInstance3D:
	var smooth := Cabling.smooth_polyline(points, 3, 0.12)
	var mesh_node := MeshInstance3D.new()
	if smooth.size() < 2:
		return mesh_node
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 6
	var rings := []
	for i in smooth.size():
		var tangent := Vector3.FORWARD
		if i == 0:
			tangent = (smooth[1] - smooth[0]).normalized()
		elif i == smooth.size() - 1:
			tangent = (smooth[i] - smooth[i - 1]).normalized()
		else:
			tangent = (smooth[i + 1] - smooth[i - 1]).normalized()
		if tangent.length_squared() < 0.0001:
			tangent = Vector3.FORWARD
		var up := Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
		var right := tangent.cross(up).normalized()
		up = right.cross(tangent).normalized()
		var ring := PackedVector3Array()
		for s in sides:
			var ang := TAU * float(s) / float(sides)
			ring.append(smooth[i] + (right * cos(ang) + up * sin(ang)) * radius)
		rings.append(ring)
	for i in range(rings.size() - 1):
		var r0: PackedVector3Array = rings[i]
		var r1: PackedVector3Array = rings[i + 1]
		for s in sides:
			var ns := (s + 1) % sides
			st.add_vertex(r0[s])
			st.add_vertex(r1[s])
			st.add_vertex(r1[ns])
			st.add_vertex(r0[s])
			st.add_vertex(r1[ns])
			st.add_vertex(r0[ns])
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color_hex)
	if transparent:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color.a = 0.72
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh_node.mesh = st.commit()
	mesh_node.material_override = mat
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mesh_node

static func render_route(parent: Node3D, route: Dictionary, hot: bool = false) -> MeshInstance3D:
	var radius := 0.024 if route.kind == "network" else (0.036 if route.kind == "liquid" else 0.022 + 0.002 * float(route.get("gauge", 2.5)))
	var color: String = COLORS.hot if hot else COLORS.get(route.kind, COLORS.network)
	var node := tube_mesh(route.points, radius, color, false)
	parent.add_child(node)
	return node
