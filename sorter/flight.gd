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
var route: PackedVector3Array
# A staged drone owns only the approach. Its cut is planned again at handoff.
var approach_route: PackedVector3Array
var blocked_by: WeakRef
var blocked_leg: int
var blocked_position: Vector3
var hold_position: Vector3
var holding := false
var at_hold_height := false
var predecessor: WeakRef
var standby_slots := 2
var standby: Vector3
var over_standby := false
var blocked_stage: int
var retry_lane := 0.0
var hold_age := 0.0
var next_check := 0.0
var yielded_once := false
var recalled := false
var empty_speed := 0.0
var last_direction := Vector3.ZERO
var rng := RandomNumberGenerator.new()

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
	empty_speed = 0
	waypoints = [Vector3(drone.position.x,clearance,drone.position.z),
		Vector3(goal.x,clearance,goal.z),goal]

func advance_empty(dt: float) -> bool:
	var distance := drone.position.distance_to(waypoints[0])
	empty_speed = move_toward(empty_speed,minf(5*drone.speed_factor,sqrt(60*distance)),30*dt)
	drone.position = drone.position.move_toward(waypoints[0],dt*empty_speed)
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
	recalled = false
	hold_age = 0
	next_check = 0
	yielded_once = false
	retry_lane = 0
	route.clear()
	approach_route.clear()
	hold_position = drone.position
	holding = false
	at_hold_height = false
	predecessor = null
	over_standby = false
	blocked_by = null
	for cable in cables: cable.show()

func first_reserved_leg() -> int:
	if stage >= ALIGN: return 3
	if stage == HOME: return 2
	if stage >= APPROACH: return 1
	return 0

func waiting_for_clearance() -> bool:
	if retry_lane>0: return true
	if not blocked_by: return false
	var peer = blocked_by.get_ref()
	if not peer or peer.phase != peer.PICKUP or peer.flight.first_reserved_leg() != blocked_leg:
		return false
	if peer.flight.stage == CUT and blocked_stage != CUT: return false
	# Reconsider the lane as the loaded drone leaves, without polling the mound.
	return peer.flight.stage != HOME or peer.position.distance_squared_to(blocked_position)<2.25

func begin_hold(height: float, eligible: bool):
	holding = true
	hold_position.y = height
	# An unassigned predecessor needs room to reach standby. Wait above
	# the socket until it has a route rather than occupying its crossing.
	if not eligible: return
	var center: Vector3 = game.centers[0]
	center.y = height
	var radial := hold_position-center
	var radius := maxf(3.0,game.radii[0]+1.5)
	# Stop farther out on the same radial if another waiting lane is occupied.
	while radius < radial.length():
		var point := center+radial.normalized()*radius
		var clear := true
		for m in game.machines:
			var peer = m.flyer
			if not peer or peer==drone or peer.phase!=peer.PICKUP: continue
			var other = peer.flight
			var end: Vector3 = other.hold_position
			if other.predecessor:
				if other.over_standby and peer.position.y<height-3.2: continue
				end = other.standby
			elif not other.holding:
				continue
			var pair := Geometry3D.get_closest_points_between_segments(
				hold_position.slide(Vector3.UP),point.slide(Vector3.UP),
				peer.position.slide(Vector3.UP),end.slide(Vector3.UP))
			if pair[0].distance_to(pair[1]) < 3.2:
				clear = false
				break
		if clear:
			hold_position = point
			break
		radius += 1.0

func route_clear(candidate: PackedVector3Array, traffic: Array) -> bool:
	for other in traffic:
		# Release completed legs. Keep the cut reserved until the bucket is up.
		var first: int = other.first_reserved_leg()
		var clearance: float = 2.8+0.6*(size+other.size-2.0)
		var tail: Vector3 = other.route[first]
		if other.stage == HOME:
			# Reserve only the remaining return path, including the trailing load.
			var end: Vector3 = other.route[3]
			var body_pos: Vector3 = other.drone.position.slide(Vector3.UP)
			var load_pos: Vector3 = other.jar.position.slide(Vector3.UP)
			tail = body_pos if body_pos.distance_squared_to(end)>load_pos.distance_squared_to(end) else load_pos
		# A returning load can block the inbound leg, but leaves before a future cut.
		for i in (1 if other.stage==HOME else 3):
			for j in range(first,3):
				var points := Geometry3D.get_closest_points_between_segments(
					candidate[i],candidate[i+1],tail if j==first else other.route[j],other.route[j+1])
				if points[0].distance_squared_to(points[1]) < clearance*clearance:
					blocked_by = weakref(other.drone)
					blocked_leg = first
					blocked_stage = other.stage
					blocked_position = other.drone.position
					return false
	return true

func wake_holding_drones():
	for m in game.machines:
		if m.flyer and m.flyer.flight.holding:
			var waiting = m.flyer.flight
			if predecessor or (waiting.blocked_by and waiting.blocked_by.get_ref()==drone):
				waiting.blocked_by = null

func stage_opposite(leader, ahead, returning: Array) -> bool:
	var center: Vector3 = game.centers[0]
	var gap: float = 2.8+0.6*(size+leader.size-2.0)
	var direction: Vector3 = -leader.heading.z
	var angles := [30,-30,0,45,-45,60,-60]
	var radius := maxf(game.radii[0]+1.0,gap+0.6)
	if ahead:
		direction = ahead.last_direction
		angles = [60,-60,70,-70,55,-55,80,-80]
		radius = maxf(radius,4.8+0.6*(size+ahead.size-2.0))
	# Stay outside both the finishing cut and the loaded departure corridor.
	var turn := 1.0 if direction.cross(drone.position-center).y>=0 else -1.0
	for angle in angles:
		var outward := direction.rotated(Vector3.UP,turn*deg_to_rad(angle))
		var point := center+outward*radius
		if not standby_clear(point,leader,ahead,returning,gap): continue
		# Sample the mound only for the chosen angle, then verify the actual start.
		plan_lane(outward,[],true)
		var actual := hover.slide(Vector3.UP)
		if standby_clear(actual,leader,ahead,returning,gap): point = actual
		standby = point
		standby.y = hover.y
		predecessor = weakref(ahead.drone if ahead else leader.drone)
		last_direction = outward
		blocked_by = null
		approach_route = PackedVector3Array([route[0],point])
		route.clear()
		if not ahead: wake_holding_drones()
		return true
	return false

func standby_clear(point: Vector3, leader, ahead, returning: Array, gap: float) -> bool:
	if ahead:
		var separation: float = 2.8+0.6*(size+ahead.size-2.0)
		var finish: Vector3 = ahead.job.contact.origin.slide(Vector3.UP)-ahead.heading.z*ahead.job.drag_distance
		var cut := Geometry3D.get_closest_point_to_segment(point,ahead.approach_route[1],finish)
		var departure := Geometry3D.get_closest_point_to_segment(point,finish,ahead.drone.base.slide(Vector3.UP))
		if minf(point.distance_to(cut),point.distance_to(departure))<separation: return false
		# Reaching the waypoint does not clear the crossing altitude.
		if not ahead.over_standby or ahead.drone.position.y>ahead.standby.y+2.0:
			var crossing := Geometry3D.get_closest_points_between_segments(
				drone.position.slide(Vector3.UP),point,ahead.approach_route[0],ahead.approach_route[1])
			if crossing[0].distance_to(crossing[1])<separation: return false
	for leg in range(leader.first_reserved_leg(),3):
		var nearest := Geometry3D.get_closest_point_to_segment(point,leader.route[leg],leader.route[leg+1])
		if nearest.distance_to(point)<gap:
			return false
	for other in returning:
		var tail: Vector3 = other.jar.position.slide(Vector3.UP)
		var nearest := Geometry3D.get_closest_point_to_segment(point,tail,other.route[3])
		if nearest.distance_to(point)<2.8+0.6*(size+other.size-2.0):
			return false
	# A staged bucket may lower here before the handoff.
	for m in game.machines:
		var rover = m.rover
		if rover and rover.phase==rover.POUR and rover.delivery.to_source:
			if rover.delivery.overlaps_cut(game.centers[0]+rover.delivery.source_offset,point,point,size):
				return false
		var peer = m.flyer
		if not peer or peer == drone or not peer.flight.holding: continue
		var pair := Geometry3D.get_closest_points_between_segments(
			drone.position.slide(Vector3.UP),point,peer.position.slide(Vector3.UP),
			peer.flight.hold_position.slide(Vector3.UP))
		if pair[0].distance_to(pair[1])<3.2:
			return false
	return true

func pile_vacated() -> bool:
	var peer = predecessor.get_ref()
	if not peer or peer.phase != peer.PICKUP or peer.flight.stage >= ALIGN: return true
	if peer.flight.stage != HOME: return false
	var center: Vector3 = game.centers[0]
	var radius: float = game.radii[0]+0.7*peer.flight.size
	return (peer.position-center).slide(Vector3.UP).length()>radius and (peer.flight.jar.position-center).slide(Vector3.UP).length()>radius

func traffic_snapshot() -> Array:
	var traffic := []
	for m in game.machines:
		var peer = m.flyer
		if peer and peer != drone and peer.phase == peer.PICKUP:
			var other = peer.flight
			if other.stage <= HOME and (other.predecessor or not other.route.is_empty()):
				traffic.append(other)
	return traffic

# Keep departure order until each flight owns a route or a standby slot.
# A blocked head may let one follower try a different route around a pour.
func has_turn() -> bool:
	for earlier in game.collection_queue:
		if earlier==drone: break
		var f = earlier.flight
		if earlier.phase==earlier.TAKEOFF: return false
		if f.predecessor or not f.route.is_empty(): continue
		if f.retry_lane<=0 or f.hold_age<1.0 or f.yielded_once: return false
	return true

func choose_site() -> bool:
	var traffic := traffic_snapshot()
	var leader = null
	var ahead = null
	var returning := []
	for other in traffic:
		if other.stage==HOME: returning.append(other)
		elif other.predecessor: ahead = other
		elif other.stage>=CROSS: leader = other
	var occupied := traffic.size()-returning.size()
	# Reserve a starting position during approach. Departures only block their corridor.
	var can_stage: bool = leader != null and occupied<=standby_slots and (occupied==1 or ahead!=null)
	if can_stage and stage_opposite(leader,ahead,returning): return true
	for other in traffic:
		if other.stage!=HOME:
			blocked_by = weakref(other.drone)
			blocked_leg = other.first_reserved_leg()
			blocked_stage = other.stage
			return false
	var outward: Vector3 = (drone.base-game.centers[0]).slide(Vector3.UP).normalized()
	# Bias toward short flights while allowing a pass over the whole mound.
	var angle := rng.randf_range(-PI,PI)
	if rng.randf() < 0.4: angle *= 0.35
	outward = outward.rotated(Vector3.UP,angle)
	if outward.dot(last_direction)>0.94:
		outward = outward.rotated(Vector3.UP,PI/3)
	var sites := pickup_sites(outward,not traffic.is_empty())
	for attempt in sites.size():
		if accept_lane(outward,sites[attempt],traffic):
			blocked_by = null
			last_direction = outward
			for earlier in game.collection_queue:
				if earlier==drone: break
				if earlier.flight.holding: earlier.flight.yielded_once = true
			return true
		outward = Vector3(outward.z,0,-outward.x)
	return false

func pickup_sites(outward: Vector3, alternatives: bool) -> PackedVector3Array:
	var result := PackedVector3Array()
	result.resize(4 if alternatives else 1)
	result.fill(game.centers[0])
	var front := -INF
	var right := -INF
	var back := -INF
	var left := -INF
	var side := Vector3(outward.z,0,-outward.x)
	var surface: PackedVector3Array = game.surface_points
	# Quarter turns share both projections. Keep the first column on ties.
	for point in surface:
		if point.y<0: continue
		var z := point.dot(outward)
		var x := point.dot(side)
		var bias := 0.15*point.y-0.35*absf(x)
		if z+bias>front:
			front = z+bias
			result[0] = point
		if not alternatives: continue
		if bias-z>back:
			back = bias-z
			result[2] = point
		bias = 0.15*point.y-0.35*absf(z)
		if x+bias>right:
			right = x+bias
			result[1] = point
		if bias-x>left:
			left = bias-x
			result[3] = point
	return result

func plan_lane(outward: Vector3, traffic: Array, preview := false) -> bool:
	return accept_lane(outward,pickup_sites(outward,false)[0],traffic,preview)

func accept_lane(outward: Vector3, point: Vector3, traffic: Array, preview := false) -> bool:
	heading = Basis(Vector3.UP,atan2(outward.x,outward.z))
	site = point
	var proposed := Scoop.new(game,site,machine)
	proposed.plan_drag(heading)
	var start := proposed.contact.origin
	var finish := start-heading.z*proposed.drag_distance
	var base: Vector3 = drone.base.slide(Vector3.UP)
	var candidate := PackedVector3Array([drone.position.slide(Vector3.UP),start.slide(Vector3.UP),
		finish.slide(Vector3.UP),base])
	if not preview:
		if not route_clear(candidate,traffic): return false
		for m in game.machines:
			var rover = m.rover
			if rover and rover.phase==rover.POUR and rover.delivery.to_source:
				if rover.delivery.overlaps_cut(game.centers[0]+rover.delivery.source_offset,candidate[1],candidate[2],size):
					retry_lane = 0.25
					return false
		if drone.cargo:
			# Inputs can stop consuming mid-trip. Reserve physical headroom before cutting.
			var target = drone.machine
			var room: int = target.input_capacity+target.refill_threshold()-target.contents[0].size()
			proposed.capacity = mini(proposed.capacity,room)
			proposed.limit = ceili(proposed.capacity*1.20)+3
	retry_lane = 0
	blocked_by = null
	route = candidate
	job = proposed
	# Only tall piles can raise the standby hover above its minimum.
	var sample: bool = not preview or game.source_peak(game.source.size())+0.71*size+2.16>4.2+size
	if sample: job.sample_drag(game.surface_points)
	hover = start
	hover.y = 4.2+size
	if sample: hover.y = maxf(hover.y,job.bucket_pose(1).origin.y+0.71*size+1.65)
	return true

func steer(goal: Vector3, dt: float):
	var delta := goal-drone.position
	var speed: float = (11.0-2.5*payload)*drone.speed_factor
	# Brake before the standby column. At top speed the bucket can swing
	# through a neighboring hoist if braking starts only at the waypoint.
	if predecessor and not over_standby and at_hold_height:
		speed = minf(speed,sqrt(2.0*14.0*delta.length()))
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
	var staging := predecessor != null and over_standby
	var damping := 5.5 if staging or stage in [ALIGN,DOCK,PAY_OUT,APPROACH] else 1.2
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
	if staging or stage in [CROSS,APPROACH,PAY_OUT]: upright = heading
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

# Keep a faster follower outside its predecessor's approach until that
# drone is over its assigned spot. Move along the already cleared segment.
func follow_approach(goal: Vector3) -> Vector3:
	var peer = predecessor.get_ref()
	if not peer or peer.phase!=peer.PICKUP: return goal
	if peer.flight.over_standby or peer.flight.stage>=APPROACH: return goal
	var center: Vector3 = game.centers[0]
	var ahead := (Vector3(peer.position)-center).slide(Vector3.UP).length()
	var here := (Vector3(drone.position)-center).slide(Vector3.UP).length()
	var start := Vector3(drone.position.x,goal.y,drone.position.z)
	return start.move_toward(goal,maxf(0,here-ahead-2.0))

func handoff_clear() -> bool:
	# Queued followers own no cut yet. Never wait on a successor.
	var peers := []
	for other in traffic_snapshot():
		if not other.predecessor: peers.append(other)
	if plan_lane(last_direction,peers): return true
	retry_lane = 0.2
	return false

func recall_empty():
	recalled = true
	retry_lane = 0
	# Drop the stale approach and use the normal hoist, return and dock.
	predecessor = null
	blocked_by = null
	holding = false
	job = null
	approach_route.clear()
	var here := drone.position.slide(Vector3.UP)
	route = PackedVector3Array([here,here,here,drone.base.slide(Vector3.UP)])
	stage = HOIST
	wake_holding_drones()

func recall_clear() -> bool:
	for peer in traffic_snapshot():
		if peer.stage==HOME and not route_clear(PackedVector3Array([route[2],route[3]]),[peer]):
			return false
	return true

func advance(dt: float) -> bool:
	retry_lane = maxf(0,retry_lane-dt)
	var base: Vector3 = drone.base
	var cruise := maxf(11.5,base.y+2.8)-0.45*payload
	var short := 0.71*size+0.85
	var travel := short+0.65
	var goal := base
	var target := travel
	var settled := velocity.length()<0.35 and swing.length()<0.55
	match stage:
		CLIMB:
			target = short
			if not predecessor and route.is_empty() and not holding:
				var eligible := has_turn()
				if not eligible or not choose_site():
					begin_hold(cruise+short+2.0,eligible)
			if holding:
				goal = hold_position
				if not at_hold_height:
					goal.x = drone.position.x
					goal.z = drone.position.z
					at_hold_height = drone.position.y >= hold_position.y-0.25
				else:
					hold_age += dt
					if (hold_age>=next_check or not waiting_for_clearance()) and has_turn():
						next_check = hold_age+1.0
						holding = not choose_site()
			if predecessor:
				# Cross above the operating drone, then descend with the cable short.
				goal = standby
				if not over_standby:
					goal.y = cruise+short+2.0
					if not at_hold_height:
						goal.x = drone.position.x
						goal.z = drone.position.z
						at_hold_height = drone.position.y >= goal.y-0.25
					elif drone.position.distance_to(goal)<0.6:
						over_standby = true
						wake_holding_drones()
					else:
						goal = follow_approach(goal)
				else:
					# Settle the next empty bucket at the rim during the handoff.
					# Keep the second queued load high until its turn.
					var peer = predecessor.get_ref()
					if peer and not peer.flight.predecessor and standby==hover and drone.position.distance_to(goal)<0.2:
						target = hover.y-0.94*size
					if retry_lane<=0 and pile_vacated() and handoff_clear():
						approach_route.clear()
						predecessor = null
						wake_holding_drones()
						stage = PAY_OUT if drone.position.distance_to(hover)<0.2 else APPROACH
			elif not holding:
				# Blend departure from the hold into the descent to cruise.
				goal = hover if at_hold_height else base
				goal.y = cruise
				if absf(drone.position.y-cruise)<0.35:
					stage = CROSS
					wake_holding_drones()
		CROSS:
			goal = Vector3(hover.x,cruise,hover.z)
			if drone.position.distance_to(goal)<0.8:
				stage = APPROACH
				wake_holding_drones()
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
					wake_holding_drones()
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
				drone.release_pickup()
				payload = float(machine.contents[0].size())/machine.input_capacity
				velocity.y -= clampf(velocity.length()+2.8,2.8,4.0)*payload
				swing = -heading.z*0.55+Vector3.UP*0.4
				stage = HOIST
				goal = drone.position
		HOIST:
			goal = Vector3(drone.position.x,cruise,drone.position.z)
			if drone.position.y > cruise-0.35 and (not recalled or recall_clear()):
				stage = HOME
				wake_holding_drones()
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
