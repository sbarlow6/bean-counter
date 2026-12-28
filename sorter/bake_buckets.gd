# Godot --headless --fixed-fps 120 --script sorter/bake_buckets.gd
extends SceneTree

const Recording = preload("bucket_recordings.gd")
const HZ := 120
const SAMPLE_STEP := HZ / Recording.FPS
const RELEASE_STEP := 6
const DURATION := 180
const SCALE := 10.0
const SIDES := 48
var data := Recording.new()
var shape := CapsuleShape3D.new()
var beans: Array[RigidBody3D] = []
var frame := 0

func collider(body: PhysicsBody3D, geometry: Shape3D, pose: Transform3D):
	var collision := CollisionShape3D.new()
	collision.shape = geometry
	collision.transform = pose
	body.add_child(collision)

func _initialize():
	Engine.physics_ticks_per_second = HZ
	seed(82457)
	var size := SCALE*Recording.BEAN_SCALE/Recording.BUCKET_SCALE
	shape.radius = 0.058*size
	shape.height = 0.216*size
	var bucket := StaticBody3D.new()
	var base := CylinderShape3D.new()
	base.radius = 0.5*SCALE
	base.height = 0.1*SCALE
	collider(bucket,base,Transform3D(Basis.IDENTITY,Vector3.DOWN*0.65*SCALE))
	var wall := BoxShape3D.new()
	wall.size = Vector3(0.075,1.5,0.05)*SCALE
	for i in SIDES:
		var basis := Basis(Vector3.UP,TAU*i/SIDES)
		collider(bucket,wall,Transform3D(basis,basis.z*0.495*SCALE))
	root.add_child(bucket)
	data.fills.append([])

func release():
	var b := RigidBody3D.new()
	b.continuous_cd = true
	b.gravity_scale = 1.3*SCALE/Recording.BUCKET_SCALE
	b.physics_material_override = PhysicsMaterial.new()
	b.physics_material_override.bounce = 0.17
	b.physics_material_override.friction = 0.58
	collider(b,shape,Transform3D(Basis(Vector3.FORWARD,PI/2),Vector3.ZERO))
	var offset := Vector3.RIGHT.rotated(Vector3.UP,randf()*TAU)*sqrt(randf())*0.24
	b.position = (Vector3.UP*Recording.ENTRY+offset)*SCALE
	b.linear_velocity = Vector3(randf_range(-0.55,0.55),-1.15,randf_range(-0.55,0.55))*SCALE
	b.angular_velocity = Vector3(randf_range(-8,8),randf_range(-11,11),randf_range(-9,9))
	root.add_child(b)
	beans.append(b)
	data.fills.back().append([])

func _physics_process(_dt):
	if frame%RELEASE_STEP == 0 and beans.size() < Recording.CAPACITY:
		release()
	for i in range(maxi(0,ceili(float(frame-DURATION)/RELEASE_STEP)),beans.size()):
		var age := frame-i*RELEASE_STEP
		if age%SAMPLE_STEP != 0:
			continue
		var b := beans[i]
		var pose := b.transform
		pose.origin /= SCALE
		var extent := (shape.radius+(shape.height*0.5-shape.radius)*absf(pose.basis.x.y))/SCALE
		pose.origin.y = maxf(pose.origin.y,-0.599+extent)
		# Keep the rendered bean inside the wall even on impact frames.
		var radial := Vector3(pose.origin.x,0,pose.origin.z)
		var outward := radial.normalized()
		var reach := (shape.radius+(shape.height*0.5-shape.radius)*absf(outward.dot(pose.basis.x)))/SCALE
		pose.origin -= outward*maxf(0.0,radial.length()+reach-0.47)
		data.fills.back()[i].append(pose)
		# Keep settled beans as colliders for future drops without long-term drift.
		if age == DURATION:
			b.freeze = true
	frame += 1
	if frame > (Recording.CAPACITY-1)*RELEASE_STEP+DURATION:
		var top := -1.0
		for b in beans:
			top = maxf(top,b.position.y/SCALE)
			b.free()
		print("Bucket ",data.fills.size()," top ",top)
		beans.clear()
		if data.fills.size() == 5:
			var result := ResourceSaver.save(data,"res://sorter/bucket_fills.res",ResourceSaver.FLAG_COMPRESS)
			quit(result)
			return true
		data.fills.append([])
		frame = 0
	return false
