# godot --headless --fixed-fps 120 -s sorter/bake_sorter.gd
extends SceneTree

const Runs = preload("sorter_runs.gd")
const Bucket = preload("bucket_recordings.gd")
const SCALE := 8.0
const SIDES := 24
const LAST := 216
var data := Runs.new()
var shape := ConvexPolygonShape3D.new()
var bodies: Array[RigidBody3D] = []
var frame := 0
var level := 0
var step := 12
var highest := -1.0
var mesh_points: PackedVector3Array
var contacts := {}
var bucket := StaticBody3D.new()

func collider(body: PhysicsBody3D, geometry: Shape3D, pose: Transform3D):
	var collision := CollisionShape3D.new()
	collision.shape = geometry
	collision.transform = pose
	body.add_child(collision)

func _initialize():
	Engine.physics_ticks_per_second = Runs.FPS
	seed(8279)
	var table := preload("../table.gd")
	var vertices: PackedVector3Array = table.bean_mesh().surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	shape.margin = 0.0005
	for i in vertices.size(): vertices[i] *= SCALE*Bucket.BEAN_SCALE
	shape.points = vertices
	mesh_points = vertices.duplicate()
	for i in mesh_points.size(): mesh_points[i] /= SCALE*Runs.SIZE
	bucket.physics_material_override = PhysicsMaterial.new()
	bucket.physics_material_override.bounce = 0.52
	bucket.physics_material_override.friction = 0.28
	var base := CylinderShape3D.new()
	base.radius = 0.5*SCALE*Runs.SIZE
	base.height = 0.1*SCALE*Runs.SIZE
	collider(bucket,base,Transform3D(Basis.IDENTITY,Vector3.DOWN*0.6575*SCALE*Runs.SIZE))
	var wall := BoxShape3D.new()
	wall.size = Vector3(0.14,1.3025,0.05)*Runs.SIZE*SCALE
	for i in SIDES:
		var basis := Basis(Vector3.UP,TAU*(i+0.5)/SIDES)
		var center := basis.z*(0.48*cos(PI/SIDES)+0.025)+Vector3.UP*0.05875
		collider(bucket,wall,Transform3D(basis,center*Runs.SIZE*SCALE))
	root.add_child(bucket)
	data.tracks.append([])
	data.impacts.append([])

func contact(_rid, body, wall, _local, index):
	if body==bucket and wall>0:
		contacts[index] = wall-1

# CCD resolves impacts between samples. Snap only confirmed hits to the face
# using the actual mesh support, and remove solver penetration at rest.
func fitted(pose: Transform3D, i: int, age: int) -> Transform3D:
	var p := pose.origin
	var hit: bool = contacts.has(i)
	var face: int = contacts.get(i,floori(atan2(p.x,p.z)*SIDES/TAU))
	contacts.erase(i)
	if p.y < -0.54:
		var low := 0.0
		for v in mesh_points: low = minf(low,(pose.basis*v).y)
		pose.origin.y = maxf(p.y,-0.6075-low)
	if not hit and (p.y>0.77 or Vector2(p.x,p.z).length()<0.41): return pose
	for side in [0,-1,1]:
		var angle: float = TAU*(face+side+0.5)/SIDES
		var normal := Vector3(sin(angle),0,cos(angle))
		var local := pose.basis.transposed()*normal
		var support := 0.0
		for v in mesh_points: support = maxf(support,v.dot(local))
		var gap := 0.48*cos(PI/SIDES)-support-normal.dot(pose.origin)
		if hit and side==0 and age<=72 and absf(gap)<0.04:
			data.impacts.back().append(Vector3i(i,data.tracks.back()[i].size(),face))
			pose.origin += normal*gap
		elif gap<0: pose.origin += normal*gap
	return pose

func release():
	var b := RigidBody3D.new()
	b.continuous_cd = true
	b.max_contacts_reported = 8
	b.contact_monitor = true
	b.body_shape_entered.connect(contact.bind(bodies.size()))
	b.gravity_scale = 1.3*SCALE
	b.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	b.linear_damp = 0
	b.physics_material_override = PhysicsMaterial.new()
	b.physics_material_override.bounce = 0.12
	b.physics_material_override.friction = 0.58
	collider(b,shape,Transform3D.IDENTITY)
	var lane := (bodies.size()%3-1)*0.27
	var offset := Vector3.RIGHT*lane-Runs.SOCKET
	var basis := Basis(Vector3.UP,randf()*TAU)
	var track := []
	var frames: int = Runs.BELT_FRAMES[level]
	for i in frames:
		track.append(Transform3D(basis,(Runs.START.lerp(Runs.END,0.5+0.5*i/frames)+offset)/Runs.SIZE))
	b.transform = Transform3D(basis,(Runs.END+offset)*SCALE)
	# Sorting jet directs the bean sideways at the lip of the belt.
	var aim := Vector3(randf_range(-0.25,0.28),0,randf_range(-0.35,0.35))
	var v := (aim-Runs.END-offset)/Runs.ENTRY_TIME
	v.y = -2.15-level*0.32
	b.linear_velocity = v*SCALE
	b.angular_velocity = Vector3(randf_range(-7,7),randf_range(-12,12),randf_range(-9,9))
	root.add_child(b)
	bodies.append(b)
	data.tracks.back().append(track)

func _physics_process(_dt):
	if frame%step==0 and bodies.size()<Bucket.CAPACITY: release()
	for i in range(maxi(0,ceili(float(frame-LAST)/step)),bodies.size()):
		var age := frame-i*step
		if age>120 and age%8!=0: continue
		if age>72 and age%4!=0: continue
		var b := bodies[i]
		var pose := b.transform
		pose.origin /= SCALE*Runs.SIZE
		data.tracks.back()[i].append(fitted(pose,i,age))
		if age==LAST:
			if pose.origin.y < -0.6 or pose.origin.y>0.65:
				print("Escape ",level," ",i," ",pose.origin)
				quit(1)
				return true
			highest = maxf(highest,pose.origin.y)
			b.freeze = true
	frame += 1
	if frame>(Bucket.CAPACITY-1)*step+LAST:
		print("Speed ",Runs.RATES[level]," peak ",highest," wall hits ",data.impacts.back().size())
		for b in bodies: b.free()
		bodies.clear()
		level += 1
		if level==Runs.RATES.size():
			quit(ResourceSaver.save(data,"res://sorter/sorter_runs.res",ResourceSaver.FLAG_COMPRESS))
			return true
		frame = 0
		highest = -1
		step = Runs.FPS/Runs.RATES[level]
		data.tracks.append([])
		data.impacts.append([])
		contacts.clear()
	return false
