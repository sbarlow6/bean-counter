extends Node3D

const CAPACITY := 100
const JAR_FILLS = preload("jar_fills.res")
var fill_variants := {}
var input_rotation: Basis
var input_rng := RandomNumberGenerator.new()
var input_poses: Array[Transform3D] = []
var hopper := preload("hopper.gd").new()
var drop_times := {}
const INTERVALS := [3.0, 2.0, 1.0]
var output_percent := 30
var deliver_when_idle := true
var incoming := 0
var speed_level := 0
func dock_position() -> Vector3:
	return Vector3(3.85,0,spine_end+1.6)

var rover: Node3D
var flyer: Node3D

func away(i) -> bool:
	return taken == i or jars[i].get_parent() != self

func can_receive_pour() -> bool:
	return not away(0)

func install(air: bool):
	var drone = preload("res://sorter/drone.gd").new()
	game.add_child(drone)
	if air: build_landing_pad()
	drone.setup(self,air)
	if air:
		flyer = drone
	else:
		rover = drone
var capacity := CAPACITY
var sockets: Array[Vector3] = []
var input_scale := 1.0
var input_capacity := CAPACITY

func load_color(slot: int) -> int:
	var beans: Array = contents[slot]
	if beans.is_empty(): return 0
	var shade: int = beans[0].get_meta("shade")
	for bean in beans:
		if bean.get_meta("shade") != shade: return 0
	return shade+1

func limit(i: int) -> int:
	return input_capacity if i==0 else capacity

var jar_scale := 1.0
var panel_bounds: AABB
var spine_start := -2.0
var spine_end := 0.0
var rack_bounds := AABB(Vector3(-2.8,0,-2.7),Vector3(5.6,9.4,5.3))

func footprint() -> PackedVector3Array:
	var points := PackedVector3Array()
	var steps := ceili((spine_end-spine_start)/2.0)
	for i in steps+1:
		points.append(to_global(Vector3(0,0,lerpf(spine_start,spine_end,float(i)/steps))))
	return points

func jar_name(i: int) -> String:
	return "Input" if i==0 else game.NAMES[i-1]

func destination(i: int) -> int:
	return i

var game
var jars := []
var stripes := []
var contents := [[],[],[],[],[],[]]
var labels := []
var displays := []
var taken := -1
var ghost := true
var valid := false
var elapsed := 0.0
var chute: Node3D
const CHUTE_FRACTION := 0.33
var servo: AudioStreamPlayer3D
var chute_from := 0.0
var chute_delta := 0.0
var wheel: MeshInstance3D
var transit: MeshInstance3D
var status: Label3D
var preview := StandardMaterial3D.new()
var saved := {}

func mesh_part(parent,mesh,pos,color):
	var model = game.part(parent,mesh,pos,Color(color))
	saved[model] = model.material_override
	return model

var landing_pad: Vector3
var scoop_socket: Vector3

func build_landing_pad():
	var pad := Node3D.new()
	pad.name = "LandingPad"
	add_child(pad)
	pad.position = dock_position()
	pad.position.y = $Input.position.y-0.69*input_scale-0.07
	landing_pad = pad.position+Vector3.UP*0.28

	# Run the shared deck along the side, with the scoop behind the aircraft.
	var width := 1.2*input_scale+0.25
	var berth := Vector3.FORWARD*(1.05+width/2)
	scoop_socket = pad.position+berth+Vector3.UP*(0.07+0.69*input_scale)
	var deck := BoxMesh.new()
	var inner := 1.85
	deck.size = Vector3(pad.position.x-inner+maxf(1.125,width/2),0.14,2.1+width)
	var center := Vector3(inner+deck.size.x/2-pad.position.x,0,-width/2)
	game.part(pad,deck,center,Color("31444a"))
	var brace := BoxMesh.new()
	brace.size = Vector3(pad.position.x-1.0,0.2,0.24)
	for z in [berth.z, -0.65]:
		game.part(pad,brace,Vector3(-brace.size.x/2,-0.16,z),Color("31444a"))
	var ring := TorusMesh.new()
	ring.outer_radius = width*0.48
	ring.inner_radius = ring.outer_radius-0.1
	game.part(pad,ring,berth+Vector3.UP*0.07,Color("63dce1"))
	var stripe := BoxMesh.new()
	stripe.size = Vector3(0.15,0.02,1.25)
	for side in [-1,1]:
		game.part(pad,stripe,Vector3(side*0.4,0.08,0),Color("63dce1"))
	var bar := BoxMesh.new()
	bar.size = Vector3(0.8,0.02,0.15)
	game.part(pad,bar,Vector3.UP*0.08,Color("63dce1"))
	batch_trim(pad)

func bind_structure(table):
	game = table
	var pad := BoxMesh.new()
	pad.size = Vector3(3,0.08,3)
	mesh_part(self,pad,dock_position(),"31444a")
	var rail := BoxMesh.new()
	rail.size = Vector3(0.13,0.12,2.9)
	for side in [-1,1]:
		mesh_part(self,rail,dock_position()+Vector3.RIGHT*side*1.39,"ffae43")
	status = $Status
	panel_bounds = $Panel.transform * $Panel.get_aabb()
	for model in find_children("*","MeshInstance3D",true,false):
		saved[model] = model.material_override
	input_scale = $Input.scale.x
	jar_scale = $Output1.scale.x
	for i in contents.size():
		var slot := "Input" if i==0 else "Output%d" % i
		if i>0 and destination(i)==0: slot = "Rejects"
		make_jar(i,get_node(slot))

func build(table):
	bind_structure(table)
	wheel = $Wheel
	chute = $Chute
	transit = mesh_part(self,game.batch.mesh,Vector3.ZERO,"ffffff")
	transit.scale = Vector3.ONE*JAR_FILLS.BEAN_SCALE
	transit.hide()
	prepare_preview()

func prepare_preview():
	preview.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	preview.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for m in saved:
		m.material_override = preview
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_valid(false)

func set_valid(ok):
	valid = ok
	preview.albedo_color = Color("63ffd73d" if ok else "ff765344")

func place():
	ghost = false
	for m in saved:
		m.material_override = saved[m]
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	saved.clear()
	batch_trim(self)
	for jar in jars: batch_trim(jar)
	for caption in labels: caption.show()
	for jar in jars: jar.get_node("Count").show()
	status.text = "READY"

# Merge fixed, flat-colored parts once, after the preview material is gone.
# Each jar keeps its own local geometry for pickup, swaps and drone delivery.
func batch_trim(parent: Node3D):
	var groups := {}
	for child in parent.get_children():
		var part := child as MeshInstance3D
		if not part or not part.visible or not part.mesh is PrimitiveMesh: continue
		if part == wheel or part in stripes or part.name.begins_with("Lamp"): continue
		var mat := part.material_override as StandardMaterial3D
		if not mat or mat.albedo_texture or mat.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL: continue
		var key := [mat.albedo_color,mat.transparency,mat.roughness,mat.metallic,mat.cull_mode]
		if not groups.has(key): groups[key] = []
		groups[key].append(part)
	for group in groups.values():
		if group.size() < 2: continue
		var surface := SurfaceTool.new()
		for part in group:
			surface.append_from(part.mesh,0,part.transform)
			part.hide()
		var merged := MeshInstance3D.new()
		# Drone cargo duplicates the jar and resolves children by name.
		merged.name = "Trim_" + str(group[0].name).replace("@","_")
		merged.mesh = surface.commit()
		merged.material_override = group[0].material_override
		parent.add_child(merged)

func make_jar(i: int, jar: Node3D):
	sockets.append(jar.position)
	jars.append(jar)
	var stripe := jar.get_node("Stripe") as MeshInstance3D
	stripe.reparent(self)
	stripe.position.y = jar.position.y-0.56*jar.scale.x
	stripe.scale *= Vector3(1.05,1,1.05)
	stripes.append(stripe)
	var caption = jar.get_node("Caption")
	var counter := caption.duplicate() as Label3D
	counter.name = "Count"
	counter.hide()
	jar.add_child(counter)
	caption.reparent(self)
	caption.position.y = stripe.position.y
	caption.position.z = jar.position.z+0.57*jar.scale.x
	var plate := BoxMesh.new()
	plate.size = Vector3(0.94,0.21,0.055)*jar.scale.x
	mesh_part(self,plate,caption.position+Vector3.FORWARD*0.04*jar.scale.x,"192e35")
	caption.hide()
	labels.append(caption)
	var visual := MultiMeshInstance3D.new()
	visual.multimesh = new_display(i)
	visual.name = "Beans"
	jar.add_child(visual)
	displays.append(visual.multimesh)
	refresh_jar(i)

func refill_threshold() -> int:
	return floori(input_capacity*0.1)

func new_display(i: int) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = game.batch.mesh
	batch.instance_count = limit(i)+(refill_threshold() if i==0 else 0)
	batch.visible_instance_count = 0
	return batch

func refresh_labels(i: int):
	if labels: labels[i].text = jar_name(i)
	jars[i].get_node("Count").text = str(contents[i].size())

func refresh_jar(i):
	var count: int = contents[i].size()
	refresh_labels(i)
	var batch: MultiMesh = displays[i]
	if i > 0:
		if count == 0:
			drop_times.erase(i)
			fill_variants.erase(i)
		elif count > batch.visible_instance_count:
			if batch.visible_instance_count==0:
				fill_variants[i] = JAR_FILLS.fills.pick_random()
			for j in range(batch.visible_instance_count,count):
				batch.set_instance_color(j,Color(game.COLORS[contents[i][j].get_meta("shade")]))
				if j<count-1:
					var tracks: Dictionary = fill_variants[i][j]
					for index in tracks:
						var pose: Transform3D = tracks[index].back()
						pose.basis = pose.basis.scaled(Vector3.ONE*JAR_FILLS.BEAN_SCALE)
						batch.set_instance_transform(index,pose)
			drop_times[i] = 0.0
			animate_drop(i,1.0 if away(i) else 0.0)
		batch.visible_instance_count = count
		return
	refresh_input(JAR_FILLS.fills)

func refresh_input(recordings: Array):
	var batch: MultiMesh = displays[0]
	var previous := batch.visible_instance_count
	var count: int = contents[0].size()
	if count == 0:
		hopper.reset()
		fill_variants.erase(0)
		input_poses.clear()
	else:
		var owned := previous+hopper.exits.size()
		if count == owned: return
		if count > owned and hopper.exits:
			# A reject transfer appends behind the belt. Keep those already
			# in transit at the delivery end of the array.
			var arrivals: Array = contents[0].slice(owned)
			contents[0].resize(owned)
			for bean in arrivals:
				contents[0].insert(previous,bean)
				previous += 1
			previous = batch.visible_instance_count
		count -= hopper.exits.size()
	if count > previous:
		if previous == 0:
			var variant := input_rng.randi_range(0,recordings.size()-1)
			fill_variants[0] = recordings[variant]
			# Extend the last layer's discharge paths for a stalled refill.
			hopper.paths = input_paths(variant).duplicate()
			for j in refill_threshold():
				var path: PackedInt32Array = hopper.paths[input_capacity-refill_threshold()+j].duplicate()
				path.append(input_capacity+j)
				hopper.paths.append(path)
			input_rotation = Basis(Vector3.UP,input_rng.randf()*TAU)
		var start := deposit_start(previous)
		input_poses.resize(count)
		for index in range(start,count):
			if index<input_capacity:
				apply_input_deposit(index)
			else:
				var pose := input_poses[index-refill_threshold()]
				pose.origin.y += 0.12
				input_poses[index] = pose
				if not hopper.moving.has(index): batch.set_instance_transform(index,pose)
		for j in range(previous,count):
			batch.set_instance_color(j,Color(game.COLORS[contents[0][j].get_meta("shade")]))
	batch.visible_instance_count = count

func deposit_start(previous: int) -> int:
	# Arduino recordings can displace earlier beans. Reconstruct their
	# destinations after a withdrawal, without interrupting active falls.
	return 0 if previous < input_poses.size() else previous

func input_paths(variant: int) -> Array:
	return hopper.DATA.paths[input_capacity][variant]

func apply_input_deposit(index: int):
	var tracks: Dictionary = fill_variants[0][index]
	for moved in tracks:
		set_input_pose(moved,tracks[moved].back(),JAR_FILLS.BEAN_SCALE)

func set_input_pose(index: int, pose: Transform3D, bean_scale: float):
	# Rotate the packing as a whole to preserve contacts.
	pose.origin = input_rotation*pose.origin
	pose.basis = input_rotation*pose.basis.scaled(Vector3.ONE*bean_scale/input_scale)
	input_poses[index] = pose
	if not hopper.moving.has(index):
		displays[0].set_instance_transform(index,pose)

func animate_drop(i: int, dt: float):
	var time := minf(1.0,drop_times[i]+dt)
	var frame := time*JAR_FILLS.FPS
	var first := floori(frame)
	var next := mini(first+1,JAR_FILLS.FPS)
	var tracks: Dictionary = fill_variants[i][contents[i].size()-1]
	var batch: MultiMesh = displays[i]
	for index in tracks:
		var poses: Array = tracks[index]
		var pose: Transform3D = poses[first].interpolate_with(poses[next],frame-first)
		pose.basis = pose.basis.scaled(Vector3.ONE*JAR_FILLS.BEAN_SCALE)
		batch.set_instance_transform(index,pose)
	if time >= 1.0:
		drop_times.erase(i)
	else:
		drop_times[i] = time

func detach(i):
	if taken!=-1: return
	if hopper.exits and not away(i):
		pending_take = i
		return
	taken = i
	var jar = jars[i]
	jar.reparent(game.camera,false)
	jar.transform = Transform3D(Basis(Vector3.RIGHT,0.28).scaled(Vector3.ONE*0.61),Vector3(0.94,-0.43,-1.86))

func dock():
	var jar = jars[taken]
	jar.reparent(self,false)
	jar.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*(input_scale if taken==0 else jar_scale)),sockets[taken])
	taken = -1

func move_chute(angle: float, interval: float, new_bean: bool):
	if new_bean:
		chute_from = chute.rotation.y
		chute_delta = angle_difference(chute_from, angle)
		if absf(chute_delta) < 0.001:
			chute_delta = 0.0
			return
		if not servo:
			servo = game.sounds.create_servo(chute)
	if chute_delta == 0.0: return
	# Finish aiming as the bean reaches the chute, at every upgrade level.
	var duration := interval * CHUTE_FRACTION
	var lead := 0.060 if speed_level == 0 else 0.0
	var progress := clampf((elapsed - lead) / (duration - lead), 0.0, 1.0)
	chute.rotation.y = chute_from + chute_delta * (1.0 - pow(1.0 - progress, 3))
	servo.pitch_scale = servo.stream.get_length() / duration
	servo.stream_paused = false
	if new_bean: servo.play()
	if progress >= 1.0:
		chute_delta = 0.0
		servo.stop()

func route(bean) -> int:
	return bean.get_meta("shade")+1

# -1 means no input, 0 means runnable, otherwise the blocking output slot.
func waiting_for_output() -> int:
	if away(0) or contents[0].is_empty(): return -1
	if displays[0].visible_instance_count+hopper.exits.size()!=contents[0].size(): refresh_jar(0)
	var k := route(hopper.next(contents[0]))
	return k if away(k) or contents[k].size()>=capacity else 0

func advance_rover(dt: float) -> bool:
	if not rover: return false
	rover.step(dt)
	if rover.phase != rover.SWAP: return false
	if servo: servo.stream_paused = true
	status.text = "SWAPPING"
	return true

var pending_take := -1
var draining := false

func sort_interval() -> float:
	return INTERVALS[speed_level]

func remaining_time() -> float:
	return maxf(0.0,hopper.exits.size()*sort_interval()-elapsed)

func tick(dt):
	advance_sort(dt)
	if hopper.exits.is_empty():
		if draining or pending_take >= 0:
			hopper.pipeline = 1
			elapsed = 0.0
		draining = false
		if pending_take >= 0:
			var slot := pending_take
			pending_take = -1
			detach(slot)

func advance_sort(dt):
	if ghost: return
	hopper.advance(self,dt)
	for i in drop_times.keys():
		animate_drop(i,dt)
	if flyer: flyer.step(dt)
	if advance_rover(dt): return
	var interval := sort_interval()
	if away(0) or contents[0].is_empty():
		if servo: servo.stop()
		chute_delta = 0.0
		elapsed = 0.0
		status.text = "REFILL" if away(0) else "READY"
		return
	if displays[0].visible_instance_count+hopper.exits.size()!=contents[0].size(): refresh_jar(0)
	var b = hopper.next(contents[0])
	var k := route(b)
	if not hopper.exits and (away(k) or contents[k].size()>=capacity):
		if servo: servo.stream_paused = true
		status.text = "WAIT: "+game.NAMES[k-1]
		return
	var start_turn := hopper.exits.is_empty() or elapsed == 0.0
	if not hopper.exits: hopper.release(self,1.0)
	elapsed += dt
	var t := minf(1,elapsed/interval)
	var target: Vector3 = sockets[k]+Vector3.UP*0.68
	var angle := atan2(target.x,target.z-chute.position.z)
	move_chute(angle, interval, start_turn)
	wheel.rotation.y += dt*1.4
	status.text = "SORTING  %d" % contents[0].size()
	transit.visible = true
	transit.material_override.albedo_color = Color(game.COLORS[k-1])
	transit.transform = hopper.outlet(0,minf(1,t/0.17),sockets[0],input_scale)
	var chute_start := chute.position+Vector3(0,0.18,0.01)
	transit.position = transit.position.lerp(chute_start,smoothstep(0.17,CHUTE_FRACTION,t))
	transit.position = transit.position.lerp(target,clampf((t-CHUTE_FRACTION)/(1.0-CHUTE_FRACTION),0.0,1.0))
	transit.basis = transit.basis.orthonormalized().slerp(Basis.IDENTITY,smoothstep(0.33,1,t)).scaled(Vector3.ONE*JAR_FILLS.BEAN_SCALE)
	if elapsed>=interval-0.000001:
		elapsed = maxf(0.0,elapsed-interval)
		if drop_times.has(k):
			animate_drop(k,1.0)
		contents[k].append(hopper.deliver(contents[0]))
		refresh_jar(0)
		refresh_jar(k)
		transit.hide()

# Keep the role and packing data at the socket. The displaced shell
# remains on the ground until the player picks it up.
func exchange_shell(other: int, receiver = self):
	var i := taken
	var displaced: Node3D = receiver.jars[other]
	var held: Node3D = jars[i]
	var held_batch := held.get_node("Beans") as MultiMeshInstance3D
	var ground_batch := displaced.get_node("Beans") as MultiMeshInstance3D
	held_batch.multimesh = receiver.displays[other]
	ground_batch.multimesh = displays[i]
	jars[i] = displaced
	receiver.jars[other] = held
	# Reset both recordings before changing roles, even for equal loads.
	var load_beans: Array = contents[i]
	var ground_beans: Array = receiver.contents[other]
	contents[i] = []
	receiver.contents[other] = []
	refresh_jar(i)
	receiver.refresh_jar(other)
	contents[i] = ground_beans
	receiver.contents[other] = load_beans
	refresh_jar(i)
	receiver.refresh_jar(other)
	taken = -1
	receiver.taken = other
	receiver.dock()
