# Run from the project root with Godot --headless --fixed-fps 120 --script sorter/bake_jars.gd
extends SceneTree

const Recordings = preload("jar_recordings.gd")
const HZ := 120
const SCALE := 10.0
const SIDES := 32
var recordings := Recordings.new()
var beans: Array[RigidBody3D] = []
var tracks := {}
var resting: Array[Transform3D] = []
var frame := 0
var shape := CapsuleShape3D.new()

func collider(body: PhysicsBody3D, geometry: Shape3D, pose: Transform3D):
	var collision := CollisionShape3D.new()
	collision.shape = geometry
	collision.transform = pose
	body.add_child(collision)

func _initialize():
	Engine.physics_ticks_per_second = HZ
	seed(31729)
	shape.radius = 0.058*SCALE*Recordings.BEAN_SCALE
	shape.height = 0.216*SCALE*Recordings.BEAN_SCALE
	var jar := StaticBody3D.new()
	var floor_shape := CylinderShape3D.new()
	floor_shape.radius = 0.5*SCALE
	floor_shape.height = 0.1*SCALE
	collider(jar,floor_shape,Transform3D(Basis.IDENTITY,Vector3.DOWN*0.65*SCALE))
	var wall := BoxShape3D.new()
	wall.size = Vector3(0.11,1.5,0.05)*SCALE
	var shoulder := BoxShape3D.new()
	shoulder.size = Vector3(0.11,0.2,0.05)*SCALE
	var neck := BoxShape3D.new()
	neck.size = Vector3(0.11,0.4,0.05)*SCALE
	for i in SIDES:
		var basis := Basis(Vector3.UP,TAU*i/SIDES)
		collider(jar,wall,Transform3D(basis,basis.z*0.488*SCALE))
		var slope := basis*Basis(Vector3.RIGHT,-atan(0.75))
		collider(jar,shoulder,Transform3D(slope,(basis.z*0.424+Vector3.UP*0.5)*SCALE))
		collider(jar,neck,Transform3D(basis,basis.z*0.372*SCALE+Vector3.UP*0.78*SCALE))
	root.add_child(jar)
	recordings.fills.append([])

func release():
	var b := RigidBody3D.new()
	b.continuous_cd = true
	b.gravity_scale = 1.3*SCALE
	b.physics_material_override = PhysicsMaterial.new()
	b.physics_material_override.bounce = 0.19
	b.physics_material_override.friction = 0.57
	collider(b,shape,Transform3D(Basis(Vector3.FORWARD,PI/2),Vector3.ZERO))
	b.position = Vector3.UP*0.68*SCALE
	b.linear_velocity = Vector3(randf_range(-0.74,0.74),-1.1,randf_range(-0.74,0.74))*SCALE
	b.angular_velocity = Vector3(randf_range(-6,6),randf_range(-9,9),randf_range(-8,8))
	root.add_child(b)
	beans.append(b)
	tracks.clear()
	for i in beans.size():
		tracks[i] = []

func sample():
	for i in beans.size():
		var pose := beans[i].transform
		pose.origin /= SCALE
		# Limit impact penetration using the projected capsule half-height.
		var extent := (shape.radius+(shape.height*0.5-shape.radius)*absf(pose.basis.x.y))/SCALE
		pose.origin.y = maxf(pose.origin.y,-0.596+extent)
		tracks[i].append(pose)

func save_drop():
	for i in beans.size()-1:
		var first := resting[i]
		tracks[i][0] = first
		var moved := false
		for pose: Transform3D in tracks[i]:
			if pose.origin.distance_to(first.origin)>0.005 or pose.basis.x.distance_to(first.basis.x)>0.06 or pose.basis.y.distance_to(first.basis.y)>0.06:
				moved = true
				break
		if not moved:
			tracks.erase(i)
	resting.append(Transform3D.IDENTITY)
	for i in tracks:
		resting[i] = tracks[i].back()
	recordings.fills.back().append(tracks.duplicate())

func _physics_process(_dt):
	if frame > 0 and frame % (HZ / Recordings.FPS) == 0:
		sample()
	if frame == HZ:
		save_drop()
		frame = 0
		if beans.size() == 100:
			var top := -1.0
			for b in beans:
				top = maxf(top,b.position.y/SCALE)
				b.free()
			print("Fill ",recordings.fills.size()," top ",top)
			beans.clear()
			resting.clear()
			if recordings.fills.size() == 5:
				var result := ResourceSaver.save(recordings,"res://sorter/jar_fills.res",ResourceSaver.FLAG_COMPRESS)
				quit(result)
				return true
			recordings.fills.append([])
	if frame == 0:
		release()
		sample()
	frame += 1
	return false
