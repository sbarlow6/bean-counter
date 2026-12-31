extends "pour_playback.gd"

var drone: Node3D
var links := []
var height: float

func _init(owner_drone):
	drone = owner_drone
	machine = drone.machine
	game = drone.game
	size = machine.jar_scale
	for _side in 2:
		for i in 6:
			var mesh := CylinderMesh.new()
			mesh.radial_segments = 8
			mesh.height = 1
			mesh.top_radius = [0.094,0.067,0.092,0.063,0.125,0.105][i]
			mesh.bottom_radius = mesh.top_radius
			var link = game.part(drone,mesh,Vector3.ZERO,Color(["344552","bdd0d2","e88d23","b5cacc","253947","dc862a"][i]))
			link.hide()
			links.append(link)

func rod(i: int, a: Vector3, b: Vector3):
	var delta := b-a
	var link: Node3D = links[i]
	link.visible = delta.length_squared()>0.00001
	if link.visible:
		var basis := Basis(Quaternion(Vector3.UP,delta.normalized()))
		basis.y *= delta.length()
		link.transform = Transform3D(basis,(a+b)*0.5)

func arms(bucket: Node3D):
	if not bucket:
		for link in links: link.hide()
		return
	var axis := bucket.basis.x.normalized()
	for j in 2:
		var i := j*6
		var side := axis*(2*j-1)
		var foot := side*0.56*size+Vector3.UP*0.45
		rod(i+5,side*0.43+Vector3.UP*0.45,foot)
		var joint := bucket.position+side*0.56*size
		var elbow := side*0.56*size+Vector3.UP*joint.y
		rod(i,foot,foot.lerp(elbow,0.57))
		rod(i+1,foot.lerp(elbow,0.54),elbow)
		rod(i+2,elbow,elbow.lerp(joint,0.56))
		rod(i+3,elbow.lerp(joint,0.53),joint)
		rod(i+4,joint-side*0.09*size,joint+side*0.1)

# Retract to equal radii, then mirror the approach after the half-turn.
func advance_swap(dt: float, full: Node3D, spare: Node3D) -> bool:
	time += dt
	var t := minf(time / 0.8,1.0)
	# The previous pour can leave playback's machine pointing at detached cargo.
	var sorter: Node3D = drone.machine
	var socket := drone.to_local(sorter.to_global(sorter.sockets[drone.slot]))
	var mount_pos := Vector3.UP*(0.65+0.69*size)
	var reach := socket.slide(Vector3.UP)
	var axis := reach.normalized()
	var direction := axis.rotated(Vector3.UP,PI*smoothstep(0.3,0.7,t))
	var progress := minf(t,1.0-t)
	var pull := smoothstep(0.06,0.3,progress)
	var lift := smoothstep(0,0.12,progress)
	var radius := 0.75*size
	var pivot := mount_pos+Vector3.UP*0.42*size
	var near_pos := mount_pos.lerp(pivot-axis*radius,lift)
	var far_pos := socket.lerp(reach+pivot,lift).lerp(pivot+axis*radius,pull)
	if t<0.3:
		full.position = far_pos
		spare.position = near_pos
	elif t>0.7:
		full.position = near_pos
		spare.position = far_pos
	else:
		full.position = pivot+direction*radius
		spare.position = pivot-direction*radius

	var hub := pivot-Vector3.UP*0.82*size
	rod(0,Vector3.UP*0.4,hub)
	rod(1,hub-Vector3.UP*0.12,hub+Vector3.UP*0.12)
	for j in 2:
		var i := 2+5*j
		var center := full.position if j==0 else spare.position
		var tip_pos := center-Vector3.UP*0.68*size
		var side := direction.cross(Vector3.UP)*0.52*size
		rod(i,hub,hub.lerp(tip_pos,0.56))
		rod(i+1,hub.lerp(tip_pos,0.53),tip_pos)
		rod(i+2,tip_pos-side,tip_pos+side)
		rod(i+3,tip_pos-side,center-side)
		rod(i+4,tip_pos+side,center+side)
	return t>=1.0

func begin() -> bool:
	if drone.cargo:
		if not prepare(drone.cargo,1,drone.delivery_pile,drone.receiver): return false
	elif not prepare(drone.machine,drone.slot,drone.delivery_pile,drone.receiver): return false
	var direction := (target-drone.position).slide(Vector3.UP).normalized()
	heading = Basis(Vector3.UP,atan2(direction.x,direction.z))
	height = maxf(mount.origin.y+0.32,target.y+0.87*size+0.72)
	return true

func tip(t: float, pitch: float):
	jar.global_transform = pour_pose(pitch,height)
	animate_load(t,pitch)

func advance(dt: float) -> bool:
	time += dt
	if transit: catch_stream(dt)
	var high := Transform3D(heading.scaled(Vector3.ONE*size),Vector3.UP*height)
	var extended := high
	extended.origin += (target-drone.position).slide(Vector3.UP)-heading.z*(0.46 if size>1 else 0.34)*size
	var duration := 0.0
	match stage:
		LIFT, LOWER:
			duration = maxf(0.46,(height-mount.origin.y)/(6.5 if stage==LOWER else 5.0))
			var t := smoothstep(0,duration,time)
			jar.transform = mount.interpolate_with(high,t if stage==LIFT else 1-t)
		EXTEND, RETRACT:
			duration = maxf(0.5,high.origin.distance_to(extended.origin)/6)
			var t := smoothstep(0,duration,time)
			jar.transform = high.interpolate_with(extended,t if stage==EXTEND else 1-t)
		TIP:
			if not advance_tip(): return false
		RIGHT:
			duration = 0.85
			var remaining := 1-smoothstep(0,duration,time)
			tip(stop_time*remaining,stop_angle*remaining)
	if time<duration: return false
	time = 0
	stage += 1
	return stage>LOWER
