extends "res://sorter/machine.gd"

const RUNS = preload("sorter_runs.res")
const RATES = RUNS.RATES
const MAX_VOICES := 4
var voices: Array[AudioStreamPlayer3D] = []
var next_voice := 0
var fill_level := [-1,-1,-1]
const BUCKETS = preload("bucket_fills.res")
var falling := [{},{},{}]
var reject_percent := 30
var reject_receiver: Node3D
var reject_pile := 0
var matching_pile := 0

func single_color_pile() -> int:
	var rejects: Array = contents[reject_slot]
	if rejects.is_empty(): return 0
	var shade: int = rejects[0].get_meta("shade")
	for bean in rejects:
		if bean.get_meta("shade") != shade: return 0
	return shade+1

const START := RUNS.START
const END := RUNS.END
const BELT_SLOTS := 16
const BELT_START := 0.20
var reject_slot := 2
var target := 0
var rates := RATES
var belt_slots := BELT_SLOTS
var stream := MultiMesh.new()
var lamp: MeshInstance3D

func _init():
	capacity = BUCKETS.CAPACITY
	input_capacity = capacity
	contents = [[],[],[]]

func jar_name(i: int) -> String:
	return ["Input",game.NAMES[target],"Rejects"][i]

func destination(i: int) -> int:
	return target+1 if i==1 else 0

func build(table):
	bind_structure(table)
	lamp = get_node_or_null("Lamp")
	stream.transform_format = MultiMesh.TRANSFORM_3D
	stream.use_colors = true
	stream.mesh = game.batch.mesh
	stream.instance_count = belt_slots
	stream.visible_instance_count = 0
	var belt := MultiMeshInstance3D.new()
	belt.multimesh = stream
	add_child(belt)
	prepare_preview()

func new_display(i: int) -> MultiMesh:
	var batch := super.new_display(i)
	if i > 0: batch.instance_count += belt_slots
	return batch

func refresh_jar(i):
	if i == reject_slot:
		var previous := matching_pile
		matching_pile = single_color_pile()
		# Remember a color across empty trips, but reset on incompatible loads.
		if contents[reject_slot] and matching_pile != reject_pile:
			reject_pile = 0
		if previous != matching_pile and game.selected_machine == self:
			game.refresh_receivers(self)
	if i>0 and i!=reject_slot:
		stripes[i].material_override.albedo_color = Color(game.COLORS[destination(i)-1])
	var beans: Array = contents[i]
	var batch: MultiMesh = displays[i]
	refresh_labels(i)
	if i > 0:
		if beans.is_empty():
			fill_level[i] = -1
			falling[i].clear()
		elif beans.size() < batch.visible_instance_count:
			# Partial reject transfers remove the newest arrivals first.
			for index in falling[i].keys():
				if index >= beans.size():
					falling[i].erase(index)
		for index in range(batch.visible_instance_count,beans.size()):
			batch.set_instance_color(index,Color(game.COLORS[beans[index].get_meta("shade")]))
			animate_bucket_bean(i,index,0.0)
		batch.visible_instance_count = beans.size()
		return
	refresh_input(BUCKETS.fills)

func deposit_start(previous: int) -> int:
	# Bucket slots are independent. Only populate the new arrivals, even
	# when the belt removed beans between successive batches of a pour.
	return previous

func apply_input_deposit(index: int):
	set_input_pose(index,fill_variants[0][index].back(),BUCKETS.BEAN_SCALE)

func run_pose(k: int, index: int, level: int, frame: float) -> Transform3D:
	var track: Array = RUNS.tracks[level][index]
	var first := mini(floori(frame),track.size()-1)
	var pose: Transform3D = track[first]
	if first < track.size()-1:
		pose = pose.interpolate_with(track[first+1],frame-first)
	# Reflect the whole run, including the contact normals, for the left output.
	# Local Y is the bean mesh's symmetry plane, keeping a proper rotation.
	if k==1:
		pose.origin.x = -pose.origin.x
		pose.basis = Basis.FLIP_X*pose.basis*Basis.FLIP_Y
	return pose

func output_track(index: int) -> int:
	# Reuse the last layer of the recording for the small overflow.
	return index if index < capacity else index-belt_slots

func animate_bucket_bean(k: int, index: int, age: float):
	# Keep one packing per bucket through speed upgrades. Each later bean
	# was simulated against the earlier beans in that same recording.
	if fill_level[k]<0: fill_level[k] = speed_level
	var level: int = fill_level[k]
	var track := output_track(index)
	var frame := RUNS.playback_frame(level,track,age)
	var pose := run_pose(k,track,level,frame)
	if index >= capacity:
		pose.origin.y += 0.12*smoothstep(0.0,0.2,age)
	if frame < RUNS.tracks[level][track].size()-1:
		falling[k][index] = age
	else:
		falling[k].erase(index)
	pose.basis = pose.basis.scaled(Vector3.ONE*BUCKETS.BEAN_SCALE/jar_scale)
	displays[k].set_instance_transform(index,pose)

func route(bean) -> int:
	return 1 if bean.get_meta("shade")==target else 2

func blocked(k: int) -> bool:
	return away(k) or contents[k].size()>=capacity


func place():
	super.place()
	tick(0.0)

func play_handoff():
	# Reuse the oldest voice instead of queuing sounds behind the belt.
	if next_voice == voices.size():
		voices.append(game.sounds.create_optical_voice(self))
	game.sounds.play_optical_voice(voices[next_voice])
	next_voice = (next_voice + 1) % MAX_VOICES

func sort_interval() -> float:
	return 1.0 / float(rates[speed_level])

func admit(span: float) -> bool:
	if draining or pending_take >= 0: return false
	var count: int = displays[0].visible_instance_count
	var bean = contents[0][hopper.paths[count-1][0]]
	if blocked(route(bean)):
		draining = not hopper.exits.is_empty()
		return false
	hopper.release(self,span)
	return true

func advance_sort(dt):
	if ghost: return
	hopper.advance(self,dt)
	for k in range(1,contents.size()):
		for index in falling[k].keys():
			animate_bucket_bean(k,index,falling[k][index]+dt)
	if flyer: flyer.step(dt)
	if advance_rover(dt): return
	var interval := sort_interval()
	var feed: Array = contents[0]
	if displays[0].visible_instance_count+hopper.exits.size()!=feed.size(): refresh_jar(0)
	if away(0) or feed.is_empty():
		elapsed = 0
	else:
		elapsed += dt
		while feed:
			# Only check availability at admission. Every released bean must land.
			while hopper.exits.size()<mini(hopper.pipeline,feed.size()):
				if not admit(hopper.exits.size()+1): break
			if not hopper.exits:
				elapsed = minf(elapsed,interval)
				break
			if elapsed>=interval*0.5 and hopper.pipeline<belt_slots and hopper.exits.size()==hopper.pipeline and hopper.exits.size()<feed.size():
				admit(hopper.pipeline+0.5)
			var k := route(feed.back())
			if elapsed+0.000001<interval: break
			elapsed = maxf(0,elapsed-interval)
			contents[k].append(hopper.deliver(feed))
			if contents[k].size() >= capacity: draining = true
			play_handoff()
			if feed: hopper.pipeline = mini(belt_slots,hopper.pipeline+1)
			refresh_jar(k)
			if elapsed > 0.0:
				animate_bucket_bean(k,contents[k].size()-1,elapsed)
		refresh_jar(0)
	var state := "REFILL" if away(0) else "READY"
	if feed and not away(0):
		var next := route(hopper.next(feed))
		state = "WAIT "+jar_name(next) if blocked(next) else "%d IN" % feed.size()
	update_stream(state,interval,feed)

func update_stream(state: String, interval: float, feed: Array):
	status.text = game.NAMES[target].to_upper()+"\n"+state
	lamp.material_override.albedo_color = Color(game.COLORS[target])
	# Every belt model corresponds to one bean already out of the stack.
	var upcoming := [0,contents[1].size(),contents[reject_slot].size()]
	stream.visible_instance_count = 0 if away(0) else hopper.exits.size()
	for j in stream.visible_instance_count:
		var bean = feed[-1-j]
		var t := clampf(1.0-(j+1-elapsed/interval)/hopper.spans[j],0,1)
		var k := route(bean)
		var index := output_track(upcoming[k])
		upcoming[k] += 1
		var level: int = speed_level if fill_level[k]<0 else fill_level[k]
		var belt_frames: int = RUNS.BELT_FRAMES[level]
		# Preserve the launch-to-entry time across upgrades. Only compress
		# flight during startup if the whole trip is shorter than the arc.
		var trip := hopper.spans[j]*interval
		var launch := 1.0-minf(RUNS.ENTRY_TIME/trip,0.52)
		var join := (BELT_START+launch)*0.5
		var frame := belt_frames*clampf((t-join)/(launch-join),0,1)
		if t>launch:
			frame += RUNS.ENTRY_TIME*RUNS.FPS*(t-launch)/(1.0-launch)
		var pose := run_pose(k,index,level,frame)
		pose.origin = sockets[k]+pose.origin*jar_scale
		pose.basis = pose.basis.scaled(Vector3.ONE*BUCKETS.BEAN_SCALE)
		if t<join:
			var outlet := hopper.outlet(j,minf(1,t/0.13),sockets[0],jar_scale)
			var start := pose.origin+(START-END)*0.5
			if t<BELT_START:
				outlet.origin = outlet.origin.lerp(start,smoothstep(0.13,BELT_START,t))
				pose = outlet
			else:
				outlet.origin = start
				pose = outlet.interpolate_with(pose,(t-BELT_START)/(join-BELT_START))
		stream.set_instance_color(j,Color(game.COLORS[bean.get_meta("shade")]))
		stream.set_instance_transform(j,pose)
