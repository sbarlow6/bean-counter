extends Node3D

const CAPACITY := 100
const INTERVALS := [3.0, 2.0, 1.5, 1.0]
var output_percent := 30
var deliver_when_idle := true
var incoming := 0
var speed_level := 0
var rover: Node3D
var flyer: Node3D

func away(i) -> bool:
	return taken == i or jars[i].get_parent() != self

func install(air: bool):
	var drone = preload("res://sorter/drone.gd").new()
	game.add_child(drone)
	drone.setup(self,air)
	if air:
		flyer = drone
	else:
		rover = drone
const SCALE_MM := 0.048
const PARTS := [
	preload("sorter_main_base.res"), preload("sorter_base.res"),
	preload("sorter_bottom.res"), preload("sorter_top.res"),
	preload("selector_servo_plate.res"), preload("selector_plate.res"),
	preload("sensor_plate.res"), preload("sorter_chute.res")
]
const SOCKETS := [
	Vector3(0,6.23,-1.24), Vector3(-2.26,1.38,0.11),
	Vector3(-1.53,1.38,1.48), Vector3(0,1.38,1.96),
	Vector3(1.53,1.38,1.48), Vector3(2.26,1.38,0.11)
]
var capacity := CAPACITY
var sockets := SOCKETS
var jar_scale := 1.0
var panel_bounds := AABB(Vector3(-0.91,3.43,1.0),Vector3(1.82,0.94,0.32))

func jar_name(i: int) -> String:
	return "Input" if i==0 else game.NAMES[i-1]

func destination(i: int) -> int:
	return i

var game
var jars := []
var stripes := []
var contents := [[],[],[],[],[],[]]
var labels := []
var displays := []
var taken := -1
var ghost := true
var valid := false
var elapsed := 0.0
var chute := Node3D.new()
var wheel: MeshInstance3D
var transit: MeshInstance3D
var status := Label3D.new()
var preview := StandardMaterial3D.new()
var saved := {}

func mesh_part(parent,mesh,pos,color):
	var model = game.part(parent,mesh,pos,Color(color))
	saved[model] = model.material_override
	return model

func printed(i,pos,color,parent=self):
	var m = mesh_part(parent,PARTS[i],pos,color)
	m.scale = Vector3.ONE*SCALE_MM
	return m

func block(parent,pos,size,color):
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh_part(parent,mesh,pos,color)

func tube(parent,pos,radius,height,color,top=-1.0):
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top<0 else top
	mesh.height = height
	mesh.radial_segments = 24
	return mesh_part(parent,mesh,pos,color)

func build(table):
	game = table
	printed(0,Vector3(0,0,-0.55),"1a343b")
	printed(1,Vector3(0,0.46,-1.04),"258e79")
	printed(2,Vector3(0,0.57,0),"178270")
	printed(3,Vector3(0,2.04,0),"8eaa9c")
	for x in [-1,1]:
		tube(self,Vector3(2.59*x,1.43,-0.26),0.085,1.68,"acbfbd")
		tube(self,Vector3(x*1.38,2.54,-1.63),0.095,4.26,"acbfbd")
	tube(self,Vector3(0,2.65,-2.82),0.19,4.9,"a2b2b4")
	printed(4,Vector3(0,3.99,-1.14),"1c514a")
	wheel = printed(5,Vector3(0,4.49,-1.14),"e6ae42")
	printed(6,Vector3(0,4.99,-1.14),"dce9da")
	tube(self,Vector3(0,5.48,-1.24),0.27,0.33,"26383e",0.64)
	add_child(chute)
	chute.position = Vector3(0,3.52,-0.19)
	var slide = printed(7,Vector3(0.69,0.86,1.04),"f4b637",chute)
	slide.rotation = Vector3(0,PI/2,PI)
	# Servo and controller board
	block(self,Vector3(0,2.72,-0.29),Vector3(0.69,0.84,0.62),"244896")
	block(self,Vector3(0,3.89,1.08),Vector3(1.62,0.75,0.12),"147a88")
	block(self,Vector3(0,3.91,1.18),Vector3(0.67,0.25,0.12),"172e36")
	for i in 9:
		block(self,Vector3(-0.6+i*0.15,4.16,1.11),Vector3(0.07,0.08,0.08),"ffcb5c")
	add_child(status)
	status.position = Vector3(0,3.66,1.26)
	status.pixel_size = 0.0047
	status.font_size = 43
	status.outline_size = 9
	for i in 6:
		make_jar(i)
	transit = mesh_part(self,game.batch.mesh,Vector3.ZERO,"ffffff")
	transit.hide()
	prepare_preview()

func prepare_preview():
	preview.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	preview.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for m in saved:
		m.material_override = preview
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_valid(false)

func set_valid(ok):
	valid = ok
	preview.albedo_color = Color("63ffd73d" if ok else "ff765344")

func place():
	ghost = false
	for m in saved:
		m.material_override = saved[m]
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	saved.clear()
	for caption in labels: caption.show()
	status.text = "READY"

func make_jar(i):
	var jar := Node3D.new()
	add_child(jar)
	jar.position = sockets[i]
	jar.scale = Vector3.ONE*jar_scale
	jars.append(jar)
	var color = "e6b14c" if i==0 else game.COLORS[i-1]
	if jar_scale>1: color = "7799a2"
	var mouth := 0.36 if jar_scale==1.0 else 0.48
	var glass = [
		tube(jar,Vector3(0,-0.11,0),0.48,1.06,"c9faf8"),
		tube(jar,Vector3(0,0.50,0),0.48,0.16,"c9faf8",mouth),
		tube(jar,Vector3(0,0.63,0),mouth,0.12,"c9faf8")]
	for m in glass:
		m.mesh.cap_top = false
		m.mesh.cap_bottom = false
		m.material_override.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.material_override.albedo_color.a = 0.23
		m.material_override.roughness = 0.18
	tube(jar,Vector3(0,-0.64,0),0.48,0.065,color)
	for y in [0.59,0.65,0.71]:
		var thread := TorusMesh.new()
		thread.inner_radius = mouth-0.021
		thread.outer_radius = mouth+0.03
		thread.rings = 28
		thread.ring_segments = 6
		mesh_part(jar,thread,Vector3(0,y,0),"bdcfcc")
	var band = tube(jar,Vector3(0,-0.25,0),0.49,0.29,"163336")
	band.mesh.cap_top = false
	band.mesh.cap_bottom = false
	var stripe = tube(jar,Vector3(0,-0.045,0),0.49,0.088,color)
	stripes.append(stripe)
	stripe.mesh.cap_top = false
	stripe.mesh.cap_bottom = false
	var text := Label3D.new()
	jar.add_child(text)
	text.position = Vector3(0,-0.235,0.505)
	text.pixel_size = 0.0044
	text.font_size = 34
	text.hide()
	labels.append(text)
	var visual := MultiMeshInstance3D.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = game.batch.mesh
	batch.instance_count = capacity
	batch.visible_instance_count = 0
	visual.multimesh = batch
	jar.add_child(visual)
	displays.append(batch)
	refresh_jar(i)

func refresh_jar(i):
	var count: int = contents[i].size()
	labels[i].text = "%s %d" % ["IN" if i==0 else game.NAMES[i-1],count]
	var batch: MultiMesh = displays[i]
	batch.visible_instance_count = count
	for j in count:
		var ring: int = j%12
		var a := TAU*(ring%9)/9.0 + floorf(j/12.0)
		var r := 0.324 if ring<9 else 0.118
		if ring>=9: a = TAU*(ring-9)/3.0
		var pos := Vector3(sin(a)*r,-0.54+floorf(j/12.0)*0.116,cos(a)*r)
		batch.set_instance_transform(j,Transform3D(Basis(Vector3.UP,a),pos))
		batch.set_instance_color(j,Color(game.COLORS[contents[i][j].get_meta("shade")]))

func detach(i):
	if taken!=-1 or (i==0 and contents[0]): return
	taken = i
	var jar = jars[i]
	jar.reparent(game.camera,false)
	jar.transform = Transform3D(Basis(Vector3.RIGHT,0.28).scaled(Vector3.ONE*0.61),Vector3(0.94,-0.43,-1.86))

func dock():
	var jar = jars[taken]
	jar.reparent(self,false)
	jar.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*jar_scale),sockets[taken])
	taken = -1

func tick(dt):
	if ghost: return
	if flyer: flyer.step(dt)
	if rover: rover.step(dt)
	var interval: float = INTERVALS[speed_level]
	if away(0) or contents[0].is_empty():
		elapsed = 0.0
		status.text = "REFILL" if away(0) else "READY"
		return
	var b = contents[0].back()
	var k: int = b.get_meta("shade")+1
	if away(k) or contents[k].size()>=CAPACITY:
		status.text = "WAIT: "+game.NAMES[k-1]
		return
	elapsed += dt
	var t := minf(1,elapsed/interval)
	var target: Vector3 = SOCKETS[k]+Vector3.UP*0.68
	var angle := atan2(target.x,target.z-chute.position.z)
	chute.rotation.y = lerp_angle(chute.rotation.y,angle,minf(1,dt*6))
	wheel.rotation.y += dt*1.4
	status.text = "SORTING  %d" % contents[0].size()
	transit.visible = t>0.33
	transit.material_override.albedo_color = Color(game.COLORS[k-1])
	transit.position = Vector3(0,3.7,-0.18).lerp(target,smoothstep(0.33,1,t))
	if elapsed>=interval-0.000001:
		elapsed = maxf(0.0,elapsed-interval)
		contents[k].append(contents[0].pop_back())
		refresh_jar(0)
		refresh_jar(k)
		transit.hide()
