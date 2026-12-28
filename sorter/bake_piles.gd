# Run headless at --fixed-fps 120. Freeze older contacts to bound solver work.
extends SceneTree

const COUNT := 11000
const LIFE := 240
const SCALE := 10.0
var frame := 0
var radius := 0.0
var peak := 0.0
var bodies := []
var shape := CapsuleShape3D.new()
var tracks := []
var material := PhysicsMaterial.new()

func _initialize():
	Engine.physics_ticks_per_second = 120
	seed(31875)
	shape.radius = 0.51
	shape.height = 2.06
	material.friction = 0.63
	material.bounce = 0.09
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(floor_shape)
	root.add_child(floor_body)

func spawn():
	var b := RigidBody3D.new()
	var c := CollisionShape3D.new()
	c.shape = shape
	c.rotation.z = PI/2
	b.add_child(c)
	b.gravity_scale = 14
	b.angular_damp = 3
	b.physics_material_override = material
	var angle := randf()*TAU
	b.position = Vector3.UP*(peak+6)+Vector3.RIGHT.rotated(Vector3.UP,angle)*randf_range(0,2)
	b.basis = Basis.from_euler(Vector3(randf(),angle,randf()-0.5))
	b.linear_velocity = Vector3.DOWN*20
	b.angular_velocity = Vector3(randf(),randf(),randf())*6
	root.add_child(b)
	bodies.append(b)
	tracks.append([])

func _physics_process(_dt):
	if frame%7==0 and bodies.size()<COUNT: spawn()
	for i in range(maxi(0,ceili((frame-LIFE)/7.0)),bodies.size()):
		var age := frame-i*7
		if age%8: continue
		var b: RigidBody3D = bodies[i]
		var pose := b.transform
		pose.origin /= SCALE
		tracks[i].append(pose)
		if age==LIFE:
			b.freeze = true
			radius = maxf(radius,Vector2(pose.origin.x,pose.origin.z).length())
			peak = maxf(peak,b.position.y)
			if i%1000==999: print(i+1," peak ",peak," radius ",radius)
			if i==COUNT-1:
				var data := preload("pile_data.gd").new()
				data.tracks = tracks
				quit(ResourceSaver.save(data,"res://sorter/pile_tracks.res",ResourceSaver.FLAG_COMPRESS))
				return true
	frame += 1
	return false
