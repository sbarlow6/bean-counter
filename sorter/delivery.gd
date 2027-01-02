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

var source_offset := Vector3.ZERO
var pour_lane: PackedVector3Array
var lane_retry := 0.0
var lane_wait := 0.0
var requested_lane: PackedVector3Array

func make_lane(start: Vector3, aim: Vector3) -> PackedVector3Array:
	var forward := (aim-start).normalized()
	var rim := (0.46 if size>1 else 0.34)*size
	# Upright extension, then the horizontal sweep around the lip up to 2.68 rad.
	return PackedVector3Array([start,aim-forward*rim,
		aim-forward*Vector2(rim,0.71*size).length(),
		aim-forward*(rim*cos(2.68)+0.71*size*sin(2.68))])

func lane_clear(lane: PackedVector3Array, others: Array) -> bool:
	for other in others:
		var occupied: PackedVector3Array = other.requested_lane if other.lane_wait>0 else other.pour_lane
		for i in [0,2]:
			for j in [0,2]:
				var points := Geometry3D.get_closest_points_between_segments(
					lane[i],lane[i+1],occupied[j],occupied[j+1])
				var gap: float = size*(0.49 if i==0 else 0.87) + other.size*(0.49 if j==0 else 0.87)
				if points[0].distance_to(points[1]) < gap+0.08: return false
	return true

# Include the stream from the lip to the aim point, not just the jar.
func overlaps_cut(aim: Vector3, start: Vector3, finish: Vector3, bucket_size: float) -> bool:
	var pair := Geometry3D.get_closest_points_between_segments(
		drone.position.slide(Vector3.UP),aim,start,finish)
	var gap := 0.87*size+0.65*bucket_size+0.15
	return pair[0].distance_squared_to(pair[1])<gap*gap

func source_lane_available(dt: float) -> bool:
	lane_wait += dt
	lane_retry -= dt
	if lane_retry > 0: return false
	var center: Vector3 = game.centers[0]
	var start := drone.position.slide(Vector3.UP)
	var radial := (start-center).slide(Vector3.UP)
	var preferred := radial.normalized()*minf(game.radii[0]*0.80,radial.length()*0.80)
	# Space wide industrial jars around the rim so four can tip concurrently.
	var spacing_radius: float = game.radii[0]*0.95
	var wide := size>2 and spacing_radius*sqrt(2.0)>1.74*size+0.1
	if wide:
		var angle := snappedf(atan2(radial.z,radial.x),PI/2)
		preferred = Vector3(cos(angle),0,sin(angle))*spacing_radius
	requested_lane = make_lane(start,center+preferred)
	var others := []
	var cuts := []
	for m in game.machines:
		var flyer = m.flyer
		if flyer and flyer.phase==flyer.PICKUP:
			var f = flyer.flight
			if f.stage<=f.HOIST and f.route.size()==4:
				cuts.append([f.route[1],f.route[2],f.size])
			elif f.predecessor and f.standby==f.hover:
				# The next bucket can lower at the rim before its cut is replanned.
				var rim: Vector3 = f.standby.slide(Vector3.UP)
				cuts.append([rim,rim,f.size])
		var peer = m.rover
		if not peer or peer == drone: continue
		if peer.phase==peer.POUR and peer.delivery.to_source:
			others.append(peer.delivery)
		# Reserve the preferred lane for an older request after a long wait.
		elif peer.phase==peer.OUTBOUND and peer.delivery.lane_wait>maxf(8,lane_wait):
			others.append(peer.delivery)
	# Search both ways around the near half of the pile before yielding.
	var steps := [0,1,-1,2,-2,3,-3,4,-4,5,-5,6,-6]
	if wide: steps = [0,1,-1,2,-2,3,-3,4,-4]
	for step in steps:
		source_offset = preferred.rotated(Vector3.UP,step*PI/12)
		pour_lane = make_lane(start,center+source_offset)
		if not lane_clear(pour_lane,others): continue
		var clear := true
		for cut in cuts:
			if overlaps_cut(center+source_offset,cut[0],cut[1],cut[2]):
				clear = false
				break
		if clear:
			lane_wait = 0
			return true
	lane_retry = 0.25
	return false

func begin() -> bool:
	if drone.cargo:
		if not prepare(drone.cargo,1,drone.delivery_pile,drone.receiver): return false
	elif not prepare(drone.machine,drone.slot,drone.delivery_pile,drone.receiver): return false
	if to_source: target += source_offset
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
