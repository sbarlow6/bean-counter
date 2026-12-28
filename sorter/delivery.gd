extends RefCounted

const DATA = preload("pour_tracks.res")
const Motion = preload("pour_data.gd")
enum { LIFT, EXTEND, TIP, RIGHT, RETRACT, LOWER }
var drone: Node3D
var machine
var game
var size: float
var links := []
var jar: Node3D
var receiver
var slot: int
var stage: int
var time: float
var mount: Transform3D
var heading: Basis
var target: Vector3
var height: float
var initial := []
var tracks := []
var load_count: int
var limit: int
var sent: int
var transit := []
var pour_paths := []
var stop_angle: float
var stop_time: float
var earned: int
var landing_cue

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

func begin() -> bool:
	slot = drone.slot
	jar = machine.jars[slot]
	receiver = drone.receiver
	load_count = machine.contents[slot].size()
	limit = load_count
	if receiver:
		if receiver.away(0): return false
		limit = mini(limit,receiver.capacity-receiver.contents[0].size())
		target = receiver.to_global(receiver.sockets[0])+Vector3.UP*0.72*receiver.jar_scale
	else:
		if machine.destination(slot)==0 and machine.single_color_pile()!=drone.delivery_pile: return false
		var shade: int = drone.delivery_pile-1
		var mound = game.sorted_mounds[shade]
		# Set clearance once for the entire load before the lift starts.
		target = mound.origin+Vector3.UP*mound.projected_peak(game.piles[shade].size(),limit)
	if limit<=0: return false
	var direction := (target-drone.position).slide(Vector3.UP).normalized()
	heading = Basis(Vector3.UP,atan2(direction.x,direction.z))
	mount = jar.transform
	height = maxf(mount.origin.y+0.32,target.y+0.87*size+0.72)
	tracks = []
	var key := load_count+(1000 if size>1 else 0)
	for k in DATA.runs:
		if (k>1000)!=(size>1): continue
		if k>=key and (tracks.is_empty() or DATA.runs[k].size()<tracks.size()):
			tracks = DATA.runs[k]
	initial.clear()
	pour_paths.clear()
	# Preserve the original stack on recovery. Sample quantiles of the next
	# larger recording so intermediate loads retain its entire exit window.
	for i in load_count:
		initial.append(machine.displays[slot].get_instance_transform(i))
		pour_paths.append(tracks[roundi(i*(tracks.size()-1.0)/maxi(1,load_count-1))])
	# Match spatially within each colour so blending into the recording
	# does not drag the stack through its centre. Preserve the original
	# index order for partial pours, which return to the existing fill.
	if limit==load_count:
		match_stack()
	sent = 0
	stop_time = 0
	earned = 0
	landing_cue = game.sounds.landing_cue(limit, true)
	stage = LIFT
	time = 0
	return true

func match_stack():
	var groups := {}
	var starts := PackedInt32Array()
	var goals := PackedInt32Array()
	for i in load_count:
		var shade = machine.contents[slot][i].get_meta("shade")
		groups.get_or_add(shade,[]).append(i)
		starts.append(spatial_key(initial[i].origin))
		goals.append(spatial_key(pour_paths[load_count-1-i][0].origin))
	var original := initial.duplicate()
	for indices in groups.values():
		var order: Array = indices.duplicate()
		order.sort_custom(func(a,b): return starts[a]<starts[b])
		indices.sort_custom(func(a,b): return goals[a]<goals[b])
		for j in indices.size():
			initial[indices[j]] = original[order[j]]

func spatial_key(p: Vector3) -> int:
	var layer := floori((p.y+0.6)*7)
	var row := floori((p.z+0.5)*7)
	return layer*100000+row*10000+roundi(p.x*1000)

func tip(t: float, pitch: float):
	var rot := heading*Basis(Vector3.RIGHT,pitch)
	# Keep the low edge of the mouth over the same spot throughout rotation.
	var rim := rot*Vector3(0,0.71,0.46 if size>1 else 0.34)*size
	jar.basis = rot.scaled(Vector3.ONE*size)
	jar.position = target-drone.position-rim.slide(Vector3.UP)
	jar.position.y = height
	# Keep the actual packing untouched until gravity can shift the load.
	# On recovery the remaining beans must return to their original poses.
	const SLIDE := 0.61 # ~35 degrees
	if stage==TIP and pitch<=SLIDE: return
	var batch: MultiMesh = machine.displays[slot]
	var tilt := smoothstep(SLIDE,1.48,pitch)
	for i in load_count-sent:
		if tilt==0:
			batch.set_instance_transform(i,initial[i])
			continue
		var frames: Array = pour_paths[load_count-1-i]
		var last := frames.size()-1
		if i<load_count-limit: last = maxi(0,last-3)
		var f := minf(t*30,last)
		var j := int(f)
		var pose: Transform3D = frames[j]
		if j+1<frames.size(): pose = pose.interpolate_with(frames[j+1],f-j)
		pose.basis = pose.basis.scaled(initial[i].basis.get_scale())
		# The bake starts from a different fill. Only join a track once that
		# bean actually travels, reaching the recorded pose by the lip.
		var travel := pose.origin.distance_to(frames[0].origin)
		var moving := smoothstep(0.025,0.32,travel)
		var exiting := smoothstep(last-10.0,last,f)
		var blend := tilt*maxf(moving,exiting)
		if blend<1: pose = initial[i].interpolate_with(pose,blend)
		batch.set_instance_transform(i,pose)

func release():
	var group := []
	while sent<limit and time*30>=pour_paths[sent].size()-1:
		var bean = machine.contents[slot].pop_back()
		var start: Transform3D = jar.global_transform*machine.displays[slot].get_instance_transform(load_count-sent-1)
		game.display(bean,start)
		if receiver:
			var mouth: Vector3 = target-Vector3.UP*0.05
			var spread := (start.origin-target).slide(Vector3.UP)
			mouth += spread.limit_length(0.21*receiver.jar_scale)
			var duration := sqrt(maxf(0.1,start.origin.y-mouth.y)/14.7)
			transit.append([bean,start,0.0,mouth,duration])
		else:
			group.append(bean)
		sent += 1
	if group:
		var before: int = game.coins
		game.deposit(group,true,landing_cue)
		earned += game.coins-before
		# Batch the bell across frames, before a final deposit stops the simulation.
		if sent == limit:
			game.sounds.payout(earned)
	if machine.displays[slot].visible_instance_count!=load_count-sent:
		machine.refresh_jar(slot)

func catch_stream(dt: float):
	var arrivals := []
	var pending := []
	for item in transit:
		item[2] += dt
		var t := minf(1,item[2]/item[4])
		var pose: Transform3D = item[1]
		pose.origin = pose.origin.lerp(item[3],t)
		pose.origin.y += 14.7*item[4]*item[4]*t*(1-t)
		pose.basis = pose.basis.rotated(heading.x,t*2.6)
		if t<1:
			game.display(item[0],pose)
			pending.append(item)
		else:
			game.conceal(item[0])
			receiver.contents[0].append(item[0])
			arrivals.append(pose)
	transit = pending
	if not arrivals: return
	game.sounds.land(landing_cue, target)
	var batch: MultiMesh = receiver.displays[0]
	var index := batch.visible_instance_count
	receiver.refresh_jar(0)
	# Use the hopper's interruptible falls so a running belt can take a bean
	# mid-drop without popping its neighbours back to their settled poses.
	var local: Transform3D = receiver.jars[0].global_transform.affine_inverse()
	for arrival in arrivals:
		var start: Transform3D = local*arrival
		batch.set_instance_transform(index,start)
		var depth: float = maxf(0.05,start.origin.y-receiver.input_poses[index].origin.y)
		receiver.hopper.moving[index] = {"start":start,"current":start,"age":0.0,
			"duration":sqrt(depth*receiver.jar_scale/14.7)}
		index += 1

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
			var angle := Motion.pitch(time)
			if limit<load_count: angle = minf(angle,2.28)
			tip(time,angle)
			release()
			if sent<limit or (limit==load_count and time<3.02): return false
			stop_time = time
			stop_angle = angle
			if not receiver: game.reward(sent,earned)
		RIGHT:
			duration = 0.85
			var remaining := 1-smoothstep(0,duration,time)
			tip(stop_time*remaining,stop_angle*remaining)
	if time<duration: return false
	time = 0
	stage += 1
	return stage>LOWER
