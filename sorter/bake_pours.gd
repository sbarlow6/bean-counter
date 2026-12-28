# Run headless with --fixed-fps 120. Rotate gravity in the jar frame.
extends SceneTree

const Data = preload("pour_data.gd")
const Jars = preload("jar_fills.res")
const Buckets = preload("bucket_fills.res")
var data := Data.new()
var counts := [1,5,15,30,50,75,100,1001,1010,1050,1100,1200,1300,1500,1750,2000]
var bodies := {}
var tracks := []
var jar: StaticBody3D
var frame := 0
var key: int

func collider(parent,shape,pos,basis := Basis.IDENTITY):
	var c := CollisionShape3D.new()
	c.shape = shape
	c.transform = Transform3D(basis,pos)
	parent.add_child(c)

func _initialize():
	Engine.physics_ticks_per_second = 120
	seed(8743)

func start():
	key = counts.pop_front()
	var big := key>1000
	var n := key-1000 if big else key
	jar = StaticBody3D.new()
	var floor_shape := CylinderShape3D.new()
	floor_shape.radius = 5
	floor_shape.height = 1
	collider(jar,floor_shape,Vector3.DOWN*6.5)
	for i in 32:
		var rot := Basis(Vector3.UP,TAU*i/32)
		var wall := BoxShape3D.new()
		wall.size = Vector3(1.04,13.4,0.5)
		collider(jar,wall,rot.z*4.95,rot)
		if not big:
			var neck := BoxShape3D.new()
			neck.size = Vector3(1,2.4,0.45)
			collider(jar,neck,rot.z*4.2+Vector3.UP*5.65,rot*Basis(Vector3.RIGHT,-0.59))
	root.add_child(jar)
	var shape := CapsuleShape3D.new()
	var size := Buckets.BEAN_SCALE/Buckets.BUCKET_SCALE if big else Jars.BEAN_SCALE
	shape.radius = 0.54*size
	shape.height = 2.09*size
	var poses := []
	poses.resize(n)
	for i in n:
		if big: poses[i] = Buckets.fills[0][i].back()
		else:
			for j in Jars.fills[0][i]: poses[j] = Jars.fills[0][i][j].back()
	tracks = []
	for pose in poses:
		var b := RigidBody3D.new()
		b.gravity_scale = 0
		b.can_sleep = false
		b.physics_material_override = PhysicsMaterial.new()
		b.physics_material_override.friction = 0.32
		b.transform = Transform3D(pose.basis,pose.origin*10)
		collider(b,shape,Vector3.ZERO,Basis(Vector3.FORWARD,PI/2))
		root.add_child(b)
		var track := []
		tracks.append(track)
		bodies[b] = track

func _physics_process(_dt):
	if frame==0: start()
	var gravity := Vector3.DOWN.rotated(Vector3.RIGHT,-Data.pitch(frame/120.0))*(88 if key>1000 else 165)
	for b in bodies.keys():
		b.apply_central_force(gravity)
		if frame%4: continue
		var pose: Transform3D = b.transform
		pose.origin /= 10
		bodies[b].append(pose)
		if frame>=600 and pose.origin.y<0.71:
			push_error("Incomplete pour for %d" % key)
			quit(1)
			return true
		if pose.origin.y>=0.71:
			bodies.erase(b)
			b.free()
	frame += 1
	if bodies.is_empty():
		jar.free()
		frame = 0
		tracks.sort_custom(func(a,b): return a.size()<b.size())
		print(key," discharge ",tracks.front().size()," to ",tracks.back().size())
		data.runs[key] = tracks
		if counts.is_empty():
			quit(ResourceSaver.save(data,"res://sorter/pour_tracks.res",ResourceSaver.FLAG_COMPRESS))
			return true
	return false
