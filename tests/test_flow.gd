extends RefCounted

func run(t: SceneTree) -> bool:
	var api: Script = load("res://game/domain/flow.gd")
	if not api:
		return false
	var a := {"path":["a","g"],"priority":1,"demand":80.0}
	var b := {"path":["b","g"],"priority":1,"demand":80.0}
	var island := {"path":["h"],"priority":1,"demand":80.0}
	var capacity := {"a":1000,"b":1000,"g":100,"h":60}
	api.share([a,b,island],capacity)
	t.check(a.mbps==50 and b.mbps==50 and a.mbps/a.demand==.625 and island.mbps==60,"N01 equal + independent")
	capacity.a = 30
	api.share([a,b],capacity)
	t.check(a.mbps==30 and b.mbps==70,"return unused share")
	b.priority = 2
	api.share([a,b],capacity)
	t.check(a.mbps==20 and b.mbps==80,"priority")
	t.check(api.rate(10,1,.6,1)*5*10==300 and api.rate(10,1,1,0)==0 and api.rate(10,1,0,1)==0,"N02")
	var nodes := {"s":0.0,"x":.3,"y":.3,"z":.3,"g":3.0}
	var cables := {"l1":["s",1,"x",1],"l2":["x",2,"y",1],"l3":["x",3,"z",1],"l4":["z",2,"g",1],"l5":["y",2,"g",2],"l6":["z",3,"y",3]}
	var path: Dictionary = api.route("s",nodes,cables,["g"])
	t.check(path.path==["l1","l2","l5","g"] and is_equal_approx(path.ms,3.9),"minimum and stable ties despite loop")
	cables.erase("l1")
	t.check(not api.route("s",nodes,cables,["g"]).path,"cut")
	return true
