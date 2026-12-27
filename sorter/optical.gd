extends "res://sorter/machine.gd"

const RATES := [10,20,30]
var reject_percent := 30
var reject_receiver: Node3D
var reject_pile := 0
var matching_pile := 0

func single_color_pile() -> int:
	var rejects: Array = contents[2]
	if rejects.is_empty(): return 0
	var shade: int = rejects[0].get_meta("shade")
	for bean in rejects:
		if bean.get_meta("shade") != shade: return 0
	return shade+1

const START := Vector3(0,5.78,-1.25)
const END := Vector3(0,3.96,0.96)
const BELT_SLOTS := 16
var target := 0
var stream := []
var lamp: MeshInstance3D

func _init():
	capacity = 1000
	jar_scale = 2.25
	sockets = [Vector3(0,7.68,-1.25),Vector3(-1.23,1.66,1.18),Vector3(1.23,1.66,1.18)]
	contents = [[],[],[]]
	panel_bounds = AABB(Vector3(0.8,4.14,0.6),Vector3(1.8,1.22,0.4))
	chute.free()

func jar_name(i: int) -> String:
	return ["Input",game.NAMES[target],"Rejects"][i]

func destination(i: int) -> int:
	return target+1 if i==1 else 0

func build(table):
	game = table
	block(self,Vector3(0,0.09,0),Vector3(5.2,0.18,4.7),"163642")
	block(self,Vector3(0,2.92,-1.47),Vector3(4.85,5.55,1.32),"dae6e4")
	for side in [-1,1]:
		var x = side*2.38
		block(self,Vector3(x,2.94,-0.48),Vector3(0.28,5.64,2.55),"197c90")
		block(self,Vector3(x,5.82,-0.48),Vector3(0.33,0.14,2.65),"ffc059")
		for j in 6:
			block(self,Vector3(side*1.76,5.42-j*0.14,-0.79),Vector3(0.71,0.065,0.08),"234552")
	tube(self,Vector3(0,6.01,-1.25),0.45,0.44,"7799a2",1.12)
	var belt := Node3D.new()
	add_child(belt)
	belt.position = (START+END)/2
	belt.rotation.x = atan2(START.y-END.y,END.z-START.z)
	block(belt,Vector3(0,-0.16,0),Vector3(1.25,0.16,START.distance_to(END)),"182e39")
	for side in [-1,1]:
		block(belt,Vector3(side*0.66,0,0),Vector3(0.11,0.27,3.02),"aec5cd")
		block(belt,Vector3(side*0.66,0.2,0.74),Vector3(0.14,0.44,0.24),"17586a")
	block(belt,Vector3(0,0.43,0.74),Vector3(1.49,0.15,0.24),"213f49")
	var scan = block(belt,Vector3(0,0.36,0.88),Vector3(1.23,0.066,0.05),"68fff2")
	scan.material_override.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	block(self,panel_bounds.get_center(),panel_bounds.size,"11303b")
	lamp = block(self,Vector3(1.7,5.17,1.02),Vector3(1.47,0.12,0.06),"ffffff")
	add_child(status)
	status.position = Vector3(1.7,4.66,1.04)
	status.pixel_size = 0.0056
	status.font_size = 38
	for i in 3:
		make_jar(i)
		for side in [-1,1]:
			block(jars[i],Vector3(side*0.49,0.43,0),Vector3(0.08,0.096,0.29),"254351")
	for j in BELT_SLOTS:
		var bean = mesh_part(self,game.batch.mesh,Vector3.ZERO,"ffffff")
		bean.hide()
		stream.append(bean)
	prepare_preview()

func refresh_jar(i):
	if i == 2:
		var previous := matching_pile
		matching_pile = single_color_pile()
		# Remember a color across empty trips, but reset on incompatible loads.
		if contents[2] and matching_pile != reject_pile:
			reject_pile = 0
		if previous != matching_pile and game.selected_machine == self:
			game.refresh_receivers(self)
	if i==1:
		stripes[i].material_override.albedo_color = Color(game.COLORS[target])
	var beans: Array = contents[i]
	var batch: MultiMesh = displays[i]
	labels[i].text = "%s %d" % [jar_name(i),beans.size()]
	labels[i].font_size = 27
	# Only populate newly exposed layers. Transfers always pop from the top.
	for j in range(batch.visible_instance_count,beans.size()):
		var a := j*2.39996
		var r := 0.414*sqrt((j%50+0.5)/50.0)
		var pos := Vector3(sin(a)*r,-0.57+floorf(j/50.0)*0.051,cos(a)*r)
		batch.set_instance_transform(j,Transform3D(Basis(Vector3.UP,a).scaled(Vector3.ONE/jar_scale),pos))
		batch.set_instance_color(j,Color(game.COLORS[beans[j].get_meta("shade")]))
	batch.visible_instance_count = beans.size()

func route(bean) -> int:
	return 1 if bean.get_meta("shade")==target else 2

func blocked(k: int) -> bool:
	return away(k) or contents[k].size()>=capacity

func place():
	super.place()
	tick(0.0)

func tick(dt):
	if ghost: return
	if flyer: flyer.step(dt)
	if rover: rover.step(dt)
	var interval := 1.0 / float(RATES[speed_level])
	var feed: Array = contents[0]
	if away(0) or feed.is_empty():
		elapsed = 0
	else:
		elapsed += dt
		while elapsed+0.000001>=interval and feed:
			var k := route(feed.back())
			if blocked(k):
				elapsed = minf(elapsed,interval)
				break
			elapsed = maxf(0,elapsed-interval)
			contents[k].append(feed.pop_back())
			refresh_jar(k)
		refresh_jar(0)
	var state := "REFILL" if away(0) else "READY"
	if feed and not away(0):
		var next := route(feed.back())
		state = "WAIT "+jar_name(next) if blocked(next) else "%d IN" % feed.size()
	status.text = game.NAMES[target].to_upper()+"\n"+state
	lamp.material_override.albedo_color = Color(game.COLORS[target])
	# The moving belt previews the next beans still owned by the input.
	for j in BELT_SLOTS:
		var model: MeshInstance3D = stream[j]
		model.visible = not away(0) and j<feed.size()
		if not model.visible: continue
		var bean = feed[-1-j]
		var t := (BELT_SLOTS-1-j+elapsed/interval)/BELT_SLOTS
		var x := (int(bean.get_meta("id"))%3-1)*0.29
		var edge := END+Vector3.RIGHT*x
		model.material_override.albedo_color = Color(game.COLORS[bean.get_meta("shade")])
		if t<0.71:
			model.position = START.lerp(END,t/0.71)+Vector3.RIGHT*x
		else:
			var u := (t-0.71)/0.29
			model.position = edge.lerp(sockets[route(bean)]+Vector3.UP*1.45,u)+Vector3.UP*0.78*u*(1-u)
