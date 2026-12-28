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
var stream := []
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
	for j in belt_slots:
		var bean = mesh_part(self,game.batch.mesh,Vector3.ZERO,"ffffff")
		bean.scale = Vector3.ONE*BUCKETS.BEAN_SCALE
		bean.hide()
		stream.append(bean)
	prepare_preview()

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
	labels[i].text = "%s %d" % [jar_name(i),beans.size()]
	labels[i].font_size = 27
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

func animate_bucket_bean(k: int, index: int, age: float):
	# Keep one packing per bucket through speed upgrades. Each later bean
	# was simulated against the earlier beans in that same recording.
	if fill_level[k]<0: fill_level[k] = speed_level
	var level: int = fill_level[k]
	var frame := RUNS.playback_frame(level,index,age)
	var pose := run_pose(k,index,level,frame)
	if frame < RUNS.tracks[level][index].size()-1:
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

func tick(dt):
	if ghost: return
	hopper.advance(self,dt)
	for k in range(1,contents.size()):
		for index in falling[k].keys():
			animate_bucket_bean(k,index,falling[k][index]+dt)
	if flyer: flyer.step(dt)
	if rover: rover.step(dt)
	var interval := 1.0 / float(rates[speed_level])
	var feed: Array = contents[0]
	if displays[0].visible_instance_count+hopper.exits.size()!=feed.size(): refresh_jar(0)
	if away(0) or feed.is_empty():
		elapsed = 0
	else:
		elapsed += dt
		while feed:
			var k := route(hopper.next(feed))
			if blocked(k):
				elapsed = minf(elapsed,interval)
				break
			# Ramp up belt occupancy without delaying the first delivery.
			while hopper.exits.size()<mini(hopper.pipeline,feed.size()):
				hopper.release(self,hopper.exits.size()+1)
			if elapsed>=interval*0.5 and hopper.pipeline<belt_slots and hopper.exits.size()==hopper.pipeline and hopper.exits.size()<feed.size():
				hopper.release(self,hopper.pipeline+0.5)
			if elapsed+0.000001<interval: break
			elapsed = maxf(0,elapsed-interval)
			contents[k].append(hopper.deliver(feed))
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
	for j in belt_slots:
		var model: MeshInstance3D = stream[j]
		model.visible = not away(0) and j<hopper.exits.size()
		if not model.visible: continue
		var bean = feed[-1-j]
		var t := clampf(1.0-(j+1-elapsed/interval)/hopper.spans[j],0,1)
		var k := route(bean)
		var index := mini(upcoming[k],capacity-1)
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
		model.material_override.albedo_color = Color(game.COLORS[bean.get_meta("shade")])
		model.transform = pose
