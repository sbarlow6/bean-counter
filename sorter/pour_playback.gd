extends RefCounted

const DATA = preload("pour_tracks.res")
const Motion = preload("pour_data.gd")
enum { LIFT, EXTEND, TIP, RIGHT, RETRACT, LOWER }
var machine
var game
var size: float
var jar: Node3D
var receiver
var ground_slot := -1
var receiving_slot := 0
var receiving_scale: float
var to_source := false
var slot: int
var stage: int
var time: float
var mount: Transform3D
var heading: Basis
var target: Vector3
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
var full_delivery := false

func prepare(sender, index: int, pile: int, destination) -> bool:
	machine = sender
	game = machine.game
	size = machine.input_scale if index==0 else machine.jar_scale
	slot = index
	jar = machine.jars[slot]
	receiver = destination
	to_source = not receiver and pile==0
	load_count = machine.contents[slot].size()
	limit = load_count
	if receiver:
		if ground_slot >= 0:
			receiving_slot = ground_slot
			if not game.grounded.has(receiver.jars[ground_slot]): return false
		elif not receiver.can_receive_pour(): return false
		receiving_scale = receiver.input_scale if receiving_slot == 0 else receiver.jar_scale
		if not full_delivery: limit = mini(limit,receiver.limit(receiving_slot)-receiver.contents[receiving_slot].size())
		target = receiver.jars[receiving_slot].global_position+Vector3.UP*0.72*receiving_scale
	elif to_source:
		target = game.centers[0]+Vector3.UP*game.source_peak(game.source.size()+limit)
	else:
		if machine.destination(slot)==0 and machine.load_color(slot)!=pile: return false
		var shade: int = pile-1
		var mound = game.sorted_mounds[shade]
		# Set clearance once for the entire load before the lift starts.
		target = mound.origin+Vector3.UP*mound.projected_peak(game.piles[shade].size(),limit)
	if limit<=0: return false
	mount = jar.transform
	tracks = []
	var key := mini(load_count,1000)+(1000 if size>1 else 0)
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

func pour_pose(pitch: float, height: float) -> Transform3D:
	# Keep the low edge of the mouth above the target throughout rotation.
	var rotation := heading*Basis(Vector3.RIGHT,pitch)
	var rim := rotation*Vector3(0,0.71,0.46 if size>1 else 0.34)*size
	var center := target-rim
	center.y = height
	return Transform3D(rotation.scaled(Vector3.ONE*size),center)

func tip(_t: float, _pitch: float):
	pass

func animate_load(t: float, pitch: float):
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
		if receiver or to_source:
			var spread := (start.origin-target).slide(Vector3.UP)
			var mouth := target-Vector3.UP*0.05
			if to_source:
				var offset := spread.limit_length(0.42)
				mouth += offset
				var radius := (mouth-Vector3(game.centers[0])).slide(Vector3.UP).length()
				mouth.y = maxf(0.05,game.source_peak(game.source.size()+transit.size()+1)-0.58*radius)
			else:
				mouth += spread.limit_length(0.21*receiving_scale)
			# A player can aim at an elevated hopper. Leave enough time
			# to crest the rim and arrive moving downward.
			var duration := sqrt(maxf(0.1,absf(start.origin.y-mouth.y))/14.7)
			if mouth.y>=start.origin.y: duration += 0.12
			duration = maxf(duration,(start.origin-mouth).slide(Vector3.UP).length()/12.0)
			transit.append([bean,start,0.0,mouth,duration])
		else:
			group.append(bean)
		sent += 1
	if group:
		var before: int = game.coins
		game.deposit(group,true,landing_cue)
		earned += game.coins-before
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
		elif to_source:
			game.display(item[0],pose)
			game.restore_source_bean(item[0])
			arrivals.append(pose)
		else:
			game.conceal(item[0])
			receiver.contents[receiving_slot].append(item[0])
			arrivals.append(pose)
	transit = pending
	if not arrivals: return
	game.sounds.land(landing_cue, target)
	if to_source:
		game.layout()
		if game.pour_ui_delay<=0: game.pour_ui_delay = 0.1
		return
	if receiving_slot > 0:
		receiver.refresh_jar(receiving_slot)
		return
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
		receiver.hopper.start_fall(index,start,sqrt(depth*receiver.input_scale/14.7))
		index += 1

func advance_tip() -> bool:
	if receiver and not full_delivery:
		# The running belt frees slots after pickup. Reserve one per airborne
		# bean, since those aren't in the receiver's contents yet.
		var free: int = receiver.limit(receiving_slot)-receiver.contents[receiving_slot].size()-transit.size()
		limit = mini(load_count,sent+maxi(0,free))
	var angle := Motion.pitch(time)
	if limit<load_count: angle = minf(angle,2.28)
	tip(time,angle)
	release()
	if sent<limit or (limit==load_count and time<3.02): return false
	stop_time = time
	stop_angle = angle
	if not receiver and not to_source: game.reward(sent,earned)
	return true
