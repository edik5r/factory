extends Node3D

const Grid = preload("res://game/domain/grid.gd")
const Equipment = preload("res://game/world/equipment.gd")
const CableView = preload("res://game/world/cable_view.gd")
const Cabling = preload("res://game/sim/cabling.gd")
const Parts = preload("res://game/world/parts.gd")
var session: Node
var menu: Control
var hud: Control
var models := {}
var wires := {}
var cables3d := {}
var last_cables3d := []
var servers := {}
var lines := {}
var last_layout := []
var routing := false
var route_kind := "power"
var route_gauge := 2.5
var route_start := ""
var route_start_port := 1
var route_points := []
var route_preview: MeshInstance3D
var ghost: Node3D
var shade := StandardMaterial3D.new()
var tile: MeshInstance3D
var silhouette: Node3D
var slot := 0
var angle := 0
var reason := ""
var request := {}
var active := false
var target := ""
var pending := ""
var first := ""
var uid := ""
var bar := HBoxContainer.new()

func _ready() -> void:
	ghost = Node3D.new()
	add_child(ghost)
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tile = Parts.block(ghost,Vector3(0,0.02,0),Vector3.ONE,"36d3b6")
	tile.material_override = shade
	tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.hide()
	hud.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -103
	bar.offset_bottom = -60
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in 6:
		var label: Label = menu.label_for(bar,"",16)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.custom_minimum_size.x = 178
		label.clip_text = true
	session.stock_changed.connect(sync)

func _exit_tree() -> void:
	if is_instance_valid(bar):
		bar.queue_free()

func sync() -> void:
	var stock: Dictionary = session.stock
	for id: String in models.keys():
		if not stock.placed.has(id):
			models[id].free()
			models.erase(id)
	for id: String in stock.placed:
		if not models.has(id):
			models[id] = Equipment.model(self,id,stock.placed[id])
	for key: String in wires.keys():
		if not stock.links.has(Array(key.split("/"))):
			wires[key].free()
			wires.erase(key)
	for pair: Array in stock.links:
		var key := "/".join(pair)
		if not wires.has(key):
			wires[key] = Equipment.cable(self,models[pair[0]].get_meta("socket"),models[pair[1]].get_meta("socket"))
	if active and (not bag()[slot] or bag()[slot].uid!=uid):
		cancel()
		hud.flash(menu.tr_key("placed"))
	sync_racks(stock)
	sync_cables3d(stock)
	update_bar()

func sync_cables3d(stock: Dictionary) -> void:
	var routes: Dictionary = stock.get("cables3d",{}).get("routes",{})
	var hot_edges: Dictionary = session.live.get("hot_cables",{})
	var snap := [routes, hot_edges]
	if snap==last_cables3d:
		return
	last_cables3d = snap.duplicate(true)
	for m: Variant in cables3d.values():
		if is_instance_valid(m):
			m.free()
	cables3d.clear()
	for key: String in routes:
		cables3d[key] = CableView.render_route(self,routes[key],hot_edges.has(key))

func endpoint(id: String, n: int) -> Vector3:
	if servers.has(id):
		return servers[id].to_global(Vector3(.24,-.03,.53))
	var count := WorldState.Shop.DC.port_count(session.stock,id)
	return models[id].to_global(Equipment.jack(count,n)+Vector3(0,0,.05))

func sync_racks(stock: Dictionary) -> void:
	var layout := [stock.dc.cables]
	for id: String in stock.dc.servers:
		var b: Dictionary = stock.dc.servers[id]
		layout.append([id,b.rack,b.u,session.live.nodes[id].status])
	if layout==last_layout:
		return
	last_layout = layout.duplicate(true)
	for mesh: Variant in lines.values()+servers.values():
		if is_instance_valid(mesh):
			mesh.free()
	servers.clear()
	lines.clear()
	for id: String in stock.dc.servers:
		var b: Dictionary = stock.dc.servers[id]
		servers[id] = Equipment.server(models[b.rack],b.u,session.live.nodes[id].status)
	for key: String in stock.dc.cables:
		var c: Array = stock.dc.cables[key]
		lines[key] = Equipment.cable(self,endpoint(c[0],c[1]),endpoint(c[2],c[3]))

func bag() -> Array:
	return session.stock.bags[session.my_id]

func update_bar() -> void:
	for i in 6:
		var label: Label = bar.get_child(i)
		label.add_theme_font_size_override("font_size",15)
		var stack: Variant = bag()[i]
		var text := "—"
		if stack:
			text = Grid.Catalog.title(stack.def_id,menu.lang).left(16)
			if stack.qty>1:
				text += " ×%d"%stack.qty
		label.text = "%d   %s"%[i+1,text]
		label.add_theme_stylebox_override("normal",menu.style("137767fa" if i==slot else "152634ec",6))

func cancel() -> void:
	active = false
	routing = false
	route_start = ""
	route_points.clear()
	if is_instance_valid(route_preview):
		route_preview.free()
		route_preview = null
	first = ""
	pending = ""
	ghost.hide()
	request.clear()

func select(index: int) -> void:
	cancel()
	slot = index
	update_bar()

func begin(index: int) -> bool:
	select(index)
	var stack: Variant = bag()[slot]
	if not stack or not Grid.Catalog.get_def(stack.def_id).has("port"):
		return false
	uid = stack.uid
	if silhouette:
		silhouette.free()
	silhouette = Equipment.model(ghost,"",{"def_id":stack.def_id,"x":8,"z":8,"rotation":0},true)
	for child: MeshInstance3D in silhouette.get_children():
		child.material_override = shade
		child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	silhouette.position = Vector3.ZERO
	hud.notice.text = ""
	active = true
	angle = 0
	return true

func preview(eye: Camera3D) -> void:
	var point: Variant = Plane(Vector3.UP,0).intersects_ray(eye.global_position,-eye.global_basis.z)
	reason = "floor"
	ghost.hide()
	request.clear()
	if point is Vector3 and point.distance_to(session.local.position)<12:
		var p := {"def_id":bag()[slot].def_id,"x":floori(point.x)+8,"z":floori(point.z)+8,"rotation":angle}
		var bounds: Rect2i = preload("res://game/domain/research.gd").max_bounds(session.stock)
		reason = Grid.check(session.stock.placed,p,session.local.position,session.view.players,bounds)
		request = {"slot":slot,"item":uid,"x":p.x,"z":p.z,"rotation":angle}
		if p.x>=0 and p.x<bounds.position.x+bounds.size.x+1 and p.z>=0 and p.z<bounds.position.y+bounds.size.y+1:
			var size := Grid.footprint(p)
			ghost.position = Grid.center(p)-Vector3.UP
			silhouette.rotation_degrees.y = -angle
			tile.scale = Vector3(size.x-0.04,0.02,size.y-0.04)
			shade.albedo_color = Color("20dfb3a5" if reason=="OK" else "ef5555a0")
			ghost.show()
	hud.prompt.text = menu.tr_key("ready" if reason=="OK" else reason)+"   •   %d°\n"%angle+menu.tr_key("mode_build")

func confirm() -> void:
	if routing:
		var eye: Camera3D = session.local.get_node("Eye")
		var from := eye.global_position
		var ray := PhysicsRayQueryParameters3D.create(from,from-eye.global_basis.z*10,1,[session.local.get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if hit:
			var body: Node = hit.collider
			if body.has_meta("equipment") and body.get_meta("equipment")!=route_start:
				var end_id: String = body.get_meta("equipment")
				var bp := first_free_port(end_id,route_kind)
				if bp>0:
					var pts := route_points.duplicate(true)
					var ep := Cabling.endpoint_pos(session.stock,end_id)
					pts.append([Cabling.quantize(ep.x),Cabling.quantize(ep.y),Cabling.quantize(ep.z)])
					session.submit_command("route_cable",{"kind":route_kind,"a":route_start,"ap":route_start_port,"b":end_id,"bp":bp,"gauge":route_gauge,"points":pts})
					cancel()
					return
			var p: Vector3 = hit.position + hit.normal * 0.04
			if route_points.size() < Cabling.MAX_POINTS - 1:
				route_points.append([Cabling.quantize(p.x),Cabling.quantize(clampf(p.y,0.04,4.9)),Cabling.quantize(p.z)])
		return
	if active and reason=="OK" and not request.is_empty():
		session.submit_command("place_entity",request.duplicate())

func first_free_port(id: String, kind: String) -> int:
	var count := Cabling.port_count(session.stock,id,kind)
	for p in range(1,count+1):
		if Cabling.route_at(session.stock.cables3d,id,p,kind)=="":
			return p
	return 0

func preview_route(eye: Camera3D) -> void:
	if is_instance_valid(route_preview):
		route_preview.free()
		route_preview = null
	var from := eye.global_position
	var ray := PhysicsRayQueryParameters3D.create(from,from-eye.global_basis.z*10,1,[session.local.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var pts := route_points.duplicate(true)
	if hit:
		var p: Vector3 = hit.position + hit.normal * 0.04
		pts.append([Cabling.quantize(p.x),Cabling.quantize(clampf(p.y,0.04,4.9)),Cabling.quantize(p.z)])
	var chk := Cabling.valid_points(pts,Cabling.MAX_LENGTH[route_kind])
	if pts.size()>=2:
		route_preview = CableView.tube_mesh(pts,0.028,CableView.COLORS.preview_ok if chk.ok else CableView.COLORS.preview_bad,true)
		add_child(route_preview)
	var len_txt := "%.1fm" % chk.get("length_m",0.0)
	hud.prompt.text = "%s (%s %.1fmm²)  •  %s  •  LMB/K/T/G/Backspace/Q" % [menu.tr_key("route_mode"),route_kind.to_upper(),route_gauge,len_txt]

func linked(id: String) -> Array:
	for pair: Array in session.stock.links:
		if id in pair:
			return pair
	return []

func inspect() -> void:
	target = ""
	var eye: Camera3D = session.local.get_node("Eye")
	if active:
		preview(eye)
		return
	if routing:
		preview_route(eye)
		return
	var from := eye.global_position
	var ray := PhysicsRayQueryParameters3D.create(from,from-eye.global_basis.z*8,1,[session.local.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit:
		var body: Node = hit.collider
		if body.has_meta("equipment"):
			target = body.get_meta("equipment")
		if body.is_in_group("supply") and session.local.position.distance_to(body.global_position)<=3:
			target = "terminal"
	if pending!=target:
		pending = ""
	if first!="":
		hud.prompt.text = menu.tr_key("start_link")
	elif target=="terminal":
		hud.prompt.text = menu.tr_key("terminal")
	elif models.has(target):
		var p: Dictionary = session.stock.placed[target]
		var port: String = Grid.Catalog.get_def(p.def_id).port
		var hint: String = menu.tr_key("confirm_remove" if pending!="" else "target")
		if linked(target):
			hint = menu.tr_key("unlink")
		if p.def_id in WorldState.Shop.DC.INFRA:
			hint = menu.tr_key("dc_hint")
		if p.def_id=="storage_crate":
			hint = menu.tr_key("store_hint")+"    "+hint
		hud.prompt.text = Grid.Catalog.title(p.def_id,menu.lang)+"    /    "+menu.tr_key(port+"_port")+"\n"+hint

func use_key(key: Key) -> void:
	match key:
		KEY_Q:
			cancel()
		KEY_R:
			if active:
				angle = (angle+90)%360
				preview(session.local.get_node("Eye"))
		KEY_X:
			if models.has(target):
				if pending==target:
					session.submit_command("remove_entity",{"item":target})
					cancel()
				else:
					pending = target
		KEY_C:
			if models.has(target):
				if first=="":
					first = target
				else:
					session.submit_command("connect_ports",{"a":first,"b":target})
					first = ""
		KEY_K:
			if not routing and models.has(target):
				var ap := first_free_port(target,route_kind)
				if ap==0:
					for k: String in Cabling.KINDS:
						ap = first_free_port(target,k)
						if ap>0:
							route_kind = k
							break
				if ap>0:
					cancel()
					routing = true
					route_start = target
					route_start_port = ap
					var sp := Cabling.endpoint_pos(session.stock,target)
					route_points = [[Cabling.quantize(sp.x),Cabling.quantize(sp.y),Cabling.quantize(sp.z)]]
		KEY_T:
			if routing:
				var idx := (Cabling.KINDS.find(route_kind)+1)%Cabling.KINDS.size()
				route_kind = Cabling.KINDS[idx]
		KEY_G:
			if routing and route_kind=="power":
				var idx := (Cabling.GAUGES.find(route_gauge)+1)%Cabling.GAUGES.size()
				route_gauge = Cabling.GAUGES[idx]
		KEY_BACKSPACE:
			if routing and route_points.size()>1:
				route_points.pop_back()
		KEY_V:
			if models.has(target):
				var edge := Cabling.route_at(session.stock.cables3d,target,0,"power")
				if edge=="":
					edge = Cabling.route_at(session.stock.cables3d,target,0,"network")
				if edge=="":
					edge = Cabling.route_at(session.stock.cables3d,target,0,"liquid")
				if edge!="":
					session.submit_command("unroute_cable",{"edge":edge})
					return
			var pair := linked(target)
			if pair:
				session.submit_command("disconnect_ports",{"a":pair[0],"b":pair[1]})
