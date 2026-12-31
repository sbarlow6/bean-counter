extends RefCounted

const Scoop = preload("../scoop.gd")
enum { CLIMB, CROSS, APPROACH, PAY_OUT, CUT, HOIST, HOME, ALIGN, DOCK }
var stage := CLIMB
var drone: Node3D
var body: Node3D
var jar: Node3D
var machine
var game
var cables: Array[MeshInstance3D] = []
var size: float
var length: float
var velocity := Vector3.ZERO
var swing := Vector3.ZERO
var site: Vector3
var heading: Basis
var job: Scoop
var hover: Vector3
var payload := 0.0
var pass_index := 0

func _init(owner_drone, model):
	drone = owner_drone
	body = model
	machine = owner_drone.machine
	game = owner_drone.game
	size = machine.input_scale
	var line := CylinderMesh.new()
	line.top_radius = 0.022
	line.bottom_radius = 0.022
	line.radial_segments = 6
	for i in 3:
		var cable = game.part(drone,line,Vector3.ZERO,Color("344552"))
		cable.hide()
		cables.append(cable)

var waypoints: Array[Vector3] = []

func mount_offset() -> Vector3:
	return Vector3.UP*(0.71*size+0.85)

func fly_empty(goal: Vector3):
	var clearance := maxf(goal.y,drone.position.y)+0.35
	waypoints = [Vector3(drone.position.x,clearance,drone.position.z),
		Vector3(goal.x,clearance,goal.z),goal]

func advance_empty(dt: float) -> bool:
	drone.position = drone.position.move_toward(waypoints[0],dt*5*drone.speed_factor)
	if drone.position==waypoints[0]: waypoints.pop_front()
	return waypoints.is_empty()

func attach(bucket: Node3D):
	jar = bucket
	if jar.get_parent()!=drone: jar.reparent(drone)
	jar.top_level = true
	length = drone.position.distance_to(jar.position)
	velocity = Vector3.ZERO
	swing = Vector3.ZERO
	payload = 0
	stage = CLIMB
	for cable in cables: cable.show()

func choose_site():
	# Sweep neighboring lanes on the machine-facing side of the mound.
	var outward: Vector3 = (drone.base-game.centers[0]).slide(Vector3.UP).normalized()
	var angles := [0.0,0.32,-0.32,0.16,-0.16]
	outward = outward.rotated(Vector3.UP,angles[pass_index%angles.size()])
	pass_index += 1
	heading = Basis(Vector3.UP,atan2(outward.x,outward.z))
	var best := -INF
	site = game.centers[0]
	for key in game.heights:
		if not game.heights[key]: continue
		var point: Vector3 = game.slots[game.top(key)]
		var score := point.dot(outward)-0.35*absf(point.dot(heading.x))+0.15*point.y
		if score > best:
			best = score
			site = point
	job = Scoop.new(game,site,machine)
	job.plan_drag(heading)
	hover = job.bucket_pose(0).origin
	hover.y = maxf(4.2+size,job.bucket_pose(1).origin.y+0.71*size+1.65)

func steer(goal: Vector3, dt: float):
	var delta := goal-drone.position
	var speed: float = (11.0-2.5*payload)*drone.speed_factor
	var desired := (delta*4.0).limit_length(speed)
	desired.y = clampf(desired.y,-7,7-2.5*payload)
	var accel := ((desired-velocity)*6.0).limit_length(23-7*payload)
	var resistance := Vector3.ZERO
	if stage == CUT:
		var progress := clampf((job.elapsed-job.REACH)/job.duration,0,1)
		var depth := clampf(job.drag_height(smoothstep(0,1,progress))-jar.position.y+0.65*size,0,size)
		resistance = (heading.z*2.8+Vector3.DOWN*2.0)*depth*sin(PI*progress)
		accel += resistance
	else:
		# Horizontal reaction from a taut, displaced load.
		accel += (jar.position-drone.position).slide(Vector3.UP)*(2+5*payload)/length
	velocity += accel*dt
	drone.position += velocity*dt
	var tilt := (accel-resistance*2+velocity*0.65)*(0.014+payload*0.007)
	body.rotation = body.rotation.lerp(Vector3(tilt.z,0,-tilt.x),1-exp(-7*dt))

func suspend_load(dt: float, target: float):
	# Project onto the cable limit only when taut. Reconstruct velocity
	# from the constrained displacement so winching transfers momentum.
	var previous := jar.position
	length = move_toward(length,target,(5-1.5*payload)*dt)
	var damping := 5.5 if stage in [ALIGN,DOCK,PAY_OUT,APPROACH] else 1.2
	swing += (velocity-swing).slide(Vector3.UP)*(1-exp(-damping*dt))
	# Brake the reel at the travel stop so the rim can't hit the aircraft.
	swing.y = minf(swing.y-36*dt,velocity.y+maxf(0,length-target)*12)
	var offset := (previous+swing*dt-drone.position).limit_length(length)
	jar.position = drone.position+offset
	jar.position.y = maxf(jar.position.y,0.69*size)
	swing = (jar.position-previous)/dt
	if stage == DOCK:
		jar.position.y = maxf(jar.position.y,drone.base.y-0.71*size-0.85)
		swing.y = (jar.position.y-previous.y)/dt
	var upright: Basis = machine.global_basis.orthonormalized()
	if stage in [CROSS,APPROACH,PAY_OUT]: upright = heading
	var rotation := Basis(Quaternion(Vector3.DOWN,offset.normalized()))*upright
	jar.basis = jar.basis.orthonormalized().slerp(rotation,1-exp(-9*dt)).scaled(Vector3.ONE*size)

func segment(cable: MeshInstance3D, start: Vector3, end: Vector3):
	var axis := start-end
	cable.position = (start+end)*0.5-drone.position
	cable.basis = Basis(Quaternion(Vector3.UP,axis.normalized())).scaled_local(Vector3(1,axis.length()*0.5,1))

func draw_line():
	# A short two-point bridle leaves the mouth open during the cut.
	var rim := jar.position+jar.basis.y*0.65
	var side := jar.basis.x*(0.48 if size>1 else 0.36)
	var joint := rim.move_toward(drone.position,minf(0.48*size,rim.distance_to(drone.position)*0.65))
	segment(cables[0],drone.position,joint)
	segment(cables[1],joint,rim+side)
	segment(cables[2],joint,rim-side)

func advance(dt: float) -> bool:
	var base: Vector3 = drone.base
	var cruise := maxf(11.5,base.y+2.8)-0.45*payload
	var short := 0.71*size+0.85
	var travel := short+0.65
	var goal := base
	var target := travel
	var settled := velocity.length()<0.35 and swing.length()<0.55
	match stage:
		CLIMB:
			goal.y = cruise
			target = short
			if drone.position.y > cruise-0.35:
				choose_site()
				stage = CROSS
		CROSS:
			goal = Vector3(hover.x,cruise,hover.z)
			if drone.position.distance_to(goal)<0.8: stage = APPROACH
		APPROACH, PAY_OUT:
			goal = hover
			if stage == APPROACH:
				if drone.position.distance_to(goal)<0.2: stage = PAY_OUT
			else:
				target = hover.y-0.94*size
				var aligned := (jar.position-hover).slide(Vector3.UP).length()<0.05
				if aligned and settled and drone.position.distance_to(hover)<0.05 and is_equal_approx(length,target):
					job.rest = jar.global_transform
					job.raised = jar.global_transform
					job.raised.origin = job.bucket_pose(1).origin
					job.raised.origin.y += 0.85
					game.fills[machine] = job
					stage = CUT
					game.sounds.spatial_effect(jar, "scoop")
		CUT:
			if game.fills.has(machine):
				# Start pulling as the bucket tips, then brake ahead of the rim.
				var pull := smoothstep(0,job.duration,job.elapsed)
				var lead := smoothstep(0,0.48,job.elapsed)*size
				lead *= 1.1-0.82*smoothstep(0.55,1.0,job.elapsed/job.duration)
				goal = hover-heading.z*(job.drag_distance*pull+lead)
				goal.y += 0.65*smoothstep(0.7,1,pull)
				payload = float(machine.contents[0].size())/machine.input_capacity
			else:
				job = null
				payload = float(machine.contents[0].size())/machine.input_capacity
				velocity.y -= 3.6*payload
				swing = -heading.z*0.55+Vector3.UP*0.4
				stage = HOIST
				goal = drone.position
		HOIST:
			goal = Vector3(drone.position.x,cruise,drone.position.z)
			if drone.position.y > cruise-0.35: stage = HOME
		HOME:
			goal.y = cruise
			if drone.position.distance_to(goal)<0.7: stage = ALIGN
		ALIGN:
			goal.y += 1.25
			target = short
			if settled and drone.position.distance_to(goal)<0.06 and jar.position.slide(Vector3.UP).distance_to(base.slide(Vector3.UP))<0.06:
				stage = DOCK
		DOCK:
			target = short
			if settled and drone.position.distance_to(base)<0.025 and jar.position.distance_to(base-Vector3.UP*short)<0.025:
				drone.position = base
				body.rotation = Vector3.ZERO
				for cable in cables: cable.visible = drone.cargo!=null
				return true
	steer(goal,dt)
	if stage == CUT:
		length = drone.position.distance_to(jar.position)
	else:
		suspend_load(dt,target)
	draw_line()
	return false
