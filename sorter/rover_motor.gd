extends RefCounted

enum { DRIVE, YIELD, BUMP, BACK, TURN }
var state := DRIVE
var timer := 0.0
var speed := 0.0
var yaw := 0.0
var spin := 0.0
var turn := 0.0
var blocked := 0.0
var sensors := 0.0
var chassis: Node3D
var bumper: Node3D
var wheels := []
var traffic := []
var peers := []
var best := INF
var stale := 0.0

func _init(r, body):
	chassis = body
	yaw = -r.machine.rotation.y-PI/2
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.1,0.21,1.02)
	bumper = r.game.part(body,mesh,Vector3(0.62,0,0),Color("273844"))
	var lamp := BoxMesh.new()
	lamp.size = Vector3(0.04,0.06,0.46)
	r.game.part(bumper,lamp,Vector3(0.055,0,0),Color("92f4ec"))
	for side in [-1,1]:
		var tire := CylinderMesh.new()
		tire.top_radius = 0.24
		tire.bottom_radius = 0.24
		tire.height = 0.12
		tire.radial_segments = 16
		var wheel = r.game.part(body,tire,Vector3(0,-0.09,side*0.59),Color("253440"))
		wheel.rotation.x = PI/2
		wheels.append(wheel)
	chassis.rotation.y = -yaw

func stop():
	speed = 0
	spin = 0
	state = DRIVE
	best = INF
	stale = 0
	blocked = 0
	chassis.rotation.z = 0
	bumper.position.x = 0.62

func sense(r,here: Vector2):
	traffic.clear()
	peers.clear()
	var game = r.game
	var player: Vector3 = game.player
	traffic.append(Vector3(player.x,player.z,1.6))
	for w in game.workers:
		var p: Vector3 = w.cart.position
		traffic.append(Vector3(p.x,p.z,2.35))
		if w.phase == 1 or w.phase == 3:
			p = p.move_toward(game.dock(w,1 if w.phase == 1 else 0),1.8)
			traffic.append(Vector3(p.x,p.z,2.35))
	for m in game.machines:
		var other = m.rover
		if not other or other == r: continue
		var p: Vector3 = other.position
		if here.distance_squared_to(Vector2(p.x,p.z))<100:
			traffic.append(Vector3(p.x,p.z,1.82))
			peers.append(other)

func can_approach(r,target: Vector2) -> bool:
	var nav = r.game.rover_map
	if not nav.grid.is_in_boundsv(Vector2i(target.round())): return false
	nav.refresh(r.game)
	sense(r,target)
	for disks in [nav.solids,traffic]:
		for d in disks:
			if target.distance_to(Vector2(d.x,d.y))<d.z+0.16: return false
	return true

func advance(r,goal: Vector2,reach: float,dt: float):
	var here: Vector2 = r.flat(r.position)
	var nav = r.game.rover_map
	sense(r,here)
	sensors -= dt
	if sensors<=0 or r.retry<=0:
		nav.refresh(r.game)
		sensors = 0.25
	if r.retry<=0:
		r.path = nav.plan(here,goal,reach,traffic)
		r.retry = 10.0
		best = INF
		stale = 0
	r.retry -= dt
	if reach==0 and here.distance_to(goal)<1.6 and (r.path.is_empty() or r.path[0]!=goal) and nav.clear_segment(here,goal,nav.solids):
		r.path = PackedVector2Array([goal])
	var lookahead := maxf(0.35,speed*0.10)
	while r.path.size()>1 and here.distance_to(r.path[0])<lookahead and nav.clear_segment(here,r.path[1],nav.solids):
		r.path.remove_at(0)
		best = INF
	if r.path.is_empty():
		r.retry = minf(r.retry,0.4)
		speed = 0
		return
	var delta: Vector2 = r.path[0]-here
	var dist := delta.length()
	if dist<best-0.12:
		best = dist
		stale = 0
	else:
		stale += dt
	if stale>1.3 or dist<0.035:
		r.retry = 0
	var desired := delta.angle()
	# When a turn cut inside the planned corridor, steer tangentially
	# around the disk instead of repeatedly reversing into the same wall.
	for d in nav.solids:
		var radial := here-Vector2(d.x,d.y)
		var radius: float = d.z
		if radial.length_squared()>(radius+0.45)*(radius+0.45) or radial.dot(delta)>=0: continue
		if nav.clear_segment(here,r.path[0],[d]): continue
		var tangent := radial.orthogonal().normalized()
		if tangent.dot(delta)<0: tangent = -tangent
		desired = (tangent+radial.normalized()*0.28).angle()
		break
	var cruise: float = 6*r.speed_factor
	var forward := Vector2.from_angle(yaw)
	var target := cruise
	var offset := 0.0
	var urgent := false
	var priority := false
	var first_peer := traffic.size()-peers.size()
	for i in traffic.size():
		var d: Vector3 = traffic[i]
		var diff := Vector2(d.x,d.y)-here
		var along := diff.dot(forward)
		var side := forward.cross(diff)
		if along<=0 or along>d.z+0.65+speed*0.38 or absf(side)>d.z+0.25: continue
		if diff.length()>dist+float(d.z): continue
		var gap: float = diff.length()-d.z
		if gap<0.65:
			urgent = true
			if i>=first_peer:
				var peer = peers[i-first_peer]
				priority = (peer.phase==r.RETURN and r.phase==r.OUTBOUND) or (
					r.phase==peer.phase and r.get_instance_id()<peer.get_instance_id())
		offset += (-1 if side>0.35 else 1)*clampf(1.0-gap*0.25,0,1)
		target = minf(target,maxf(1.3,gap*3.5))
	desired += clampf(offset,-1.1,1.1)
	timer -= dt
	if state==BUMP and timer<=0:
		state = BACK
		timer = 0.26
	if state==BACK and timer<=0:
		state = TURN
		timer = 0.22
	if state==TURN:
		desired = turn
		if timer<=0:
			state = DRIVE
			r.retry = 0
	var error := angle_difference(yaw,desired)
	target *= clampf(1.25-absf(error)*0.9,0,1)
	target = minf(target,sqrt(36*dist))
	if state==BUMP or state==TURN: target = 0
	if state==BACK: target = -2.0
	if state in [BUMP,BACK]: error = 0
	spin = move_toward(spin,clampf(error*10,-5,5),dt*32)
	var angle := spin*dt
	if absf(angle)>absf(error) and angle*error>0: angle = error
	yaw = wrapf(yaw+angle,-PI,PI)
	var previous := speed
	speed = move_toward(speed,target,dt*(20 if speed>target else 13))
	var step := Vector2.from_angle(yaw)*minf(speed*dt,dist)
	if state==DRIVE and absf(error)>0.6 and dist<0.6:
		step = Vector2.ZERO
		speed = 0
	var next := here+step
	var safe: bool = maxf(absf(next.x),absf(next.y))<=r.game.WALK_LIMIT
	if not safe or not nav.clear_segment(here,next,nav.solids) or not nav.clear_segment(here,next,traffic):
		speed = 0
		step = Vector2.ZERO
		blocked += dt
		if state==DRIVE or state==YIELD:
			state = YIELD
			if blocked>(0.48 if priority else 0.12):
				state = BUMP
				timer = 0.14 if urgent else 0.08
				turn = yaw+(0.8 if offset>=0 else -0.8)
				blocked = 0
	else:
		r.position = Vector3(next.x,0,next.y)
		if step.length()>0.001:
			blocked = 0
			if state==YIELD: state = DRIVE
	chassis.rotation = Vector3(0,-yaw,lerpf(chassis.rotation.z,clampf((previous-speed)*0.06,-0.025,0.04),minf(1,dt*14)))
	bumper.position.x = 0.58 if state==BUMP else 0.62
	for i in 2:
		wheels[i].rotate_object_local(Vector3.UP,(-speed*dt+(2*i-1)*angle*0.59)/0.24)
