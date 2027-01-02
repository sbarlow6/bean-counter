extends RefCounted

# Positions and velocities are in the moving tool's frame. The mouth is
# y = rim, with +Y pointing out of the container.
class Grain:
	var bean
	var key: Vector2i
	var p: Vector3
	var v: Vector3
	var spin: Vector3
	var rotation: Basis
	var age := 0.0
	var entered := false
	var missed := false

var game
var machine
var slot := 0
var container_limit: int
var targets := {}
var tool: Node3D
var rest: Transform3D
var slope := PackedFloat32Array()
var drag_distance := 0.0
var raised: Transform3D
var contact: Transform3D
var elapsed := 0.0
var duration: float
var scale_factor: float
var rim: float
var radius: float
var capacity: int
var grains: Array[Grain] = []
var caught := []
var settled := {}
var candidates := []
var emitted := 0
var limit: int
var peak := 0
var spilled := 0
const REACH := 0.32
const LIFT := 0.46

func _init(table, point: Vector3, jar_machine = null, jar_slot := 0):
	game = table
	machine = jar_machine
	slot = jar_slot
	tool = machine.jars[slot] if machine else game.pan
	rest = tool.transform
	contact = Transform3D(Basis(Vector3.UP,game.yaw),point)
	scale_factor = (machine.input_scale if slot==0 else machine.jar_scale) if machine else 1.0
	container_limit = machine.limit(slot) if machine else game.pan.capacity
	capacity = container_limit-machine.contents[slot].size() if machine else container_limit
	duration = (0.88 if scale_factor>1 else 0.62) if machine else 0.48
	rim = 0.71 if machine else 0.082
	radius = (0.48 if scale_factor>1 else 0.36) if machine else game.pan.WIDTH/2
	limit = ceili(capacity*1.20)+3

func plan_drag(heading: Basis):
	contact.basis = heading
	var reach := 0.82*scale_factor
	drag_distance = reach+clampf(contact.origin.slide(Vector3.UP).length(),0.6,2.5+0.55*scale_factor)
	duration = 0.65+drag_distance/(3.5 if game.source.size()<=30 else 4.2)
	contact.origin += heading.z*reach

func sample_drag(surface: PackedVector3Array):
	# Only sample the leading rim once a candidate route has been accepted.
	var origin := contact.origin-contact.basis.z*(0.82*scale_factor)
	var inverse := contact.basis.transposed()
	slope.resize(13)
	slope.fill(0.0)
	for point in surface:
		if point.y<0: continue
		var local := inverse*(point-origin)
		if absf(local.x)>radius*scale_factor or local.z>0.2 or local.z < -drag_distance: continue
		var index := clampi(roundi(-local.z*12/drag_distance),0,12)
		slope[index] = maxf(slope[index],point.y)
	# Bridge gaps in the cut without dropping the load back into a hollow.
	for i in range(1,slope.size()):
		slope[i] = maxf(slope[i-1],slope[i])

func drag_height(t: float) -> float:
	var sample := t*(slope.size()-1)
	var i := mini(floori(sample),slope.size()-2)
	return lerpf(slope[i],slope[i+1],sample-i)

func bucket_pose(t: float) -> Transform3D:
	if not slope.is_empty():
		var travel := smoothstep(0,1,t)
		var pitch := -1.48+0.25*travel+1.23*smoothstep(0.68,1,t)
		var rotation := contact.basis*Basis(Vector3.RIGHT,pitch)
		var position := contact.origin-contact.basis.z*drag_distance*travel
		var clearance := scale_factor*(0.68*cos(pitch)+0.5*absf(sin(pitch)))
		position.y = maxf(clearance,drag_height(travel)+scale_factor*(0.19+0.32*travel))
		return Transform3D(rotation.scaled(Vector3.ONE*scale_factor),position)
	var tilt := -1.24+0.44*t+0.85*smoothstep(0.72,1,t)
	var basis := contact.basis*Basis(Vector3.RIGHT,tilt)
	var lip := contact*Vector3(0,-0.16-0.18*sin(PI*t),0.48-t*1.08)
	# Rotate around the leading edge so the opening follows the cut.
	var center := lip-basis*Vector3(0,rim,-radius)*scale_factor
	center.y = maxf(center.y,scale_factor*(0.68*absf(cos(tilt))+0.5*absf(sin(tilt))))
	return Transform3D(basis.scaled(Vector3.ONE*scale_factor),center)

func pose():
	var t := clampf((elapsed-REACH)/duration,0,1)
	var lift := smoothstep(REACH+duration+0.13,REACH+duration+LIFT,elapsed)
	var weight := smoothstep(0,REACH,elapsed)*(1-lift)
	var stroke: Transform3D
	if machine:
		stroke = bucket_pose(t)
	else:
		tool.follow_pitch(game.pitch,game.camera.fov)
		rest = tool.transform
		var lip := contact*Vector3(0,-0.13-0.055*sin(PI*t),0.39-t*0.94)
		lip.y = maxf(0.07,lip.y)
		var basis := contact.basis*Basis(Vector3.RIGHT,-0.22+0.34*t)
		stroke = Transform3D(basis,lip-basis*Vector3(0,0.06,-game.pan.LIP))
	if not slope.is_empty():
		tool.global_transform = rest.interpolate_with(stroke,smoothstep(0,REACH,elapsed)).interpolate_with(raised,lift)
		# The widest diagonal sweeps downward as the bucket tips onto its side.
		var up := tool.global_basis.y.normalized()
		tool.position.y = maxf(tool.position.y,scale_factor*(0.68*up.y+0.5*up.slide(Vector3.UP).length()))
		return
	tool.transform = rest.interpolate_with(game.camera.global_transform.affine_inverse()*stroke,weight)
	tool.position.y -= 0.22*sin(PI*weight)

func patch():
	var point := tool.global_transform*Vector3(0,rim,-radius if machine else -game.pan.LIP)
	# Widen the lip's reach for the last handful scattered on the table.
	var reach := 1.25 if game.source.size()<=30 else 0.79
	var size := Vector3.ONE*(reach*scale_factor) if machine else Vector3(1.4,0.38,1.4)
	for hit in game.nearby(point,size):
		var b = hit.collider.get_meta("bean")
		if b.index < 0: continue
		if machine:
			if b.position.distance_squared_to(point)>reach*reach*scale_factor*scale_factor: continue
		else:
			var offset: Vector3 = contact.basis.inverse()*(b.position-point)
			if absf(offset.x)>radius or absf(offset.z)>0.31: continue
		candidates.append(b)
	if machine:
		candidates.sort_custom(func(a,b): return a.position.distance_squared_to(point)>b.position.distance_squared_to(point))
	else:
		candidates.shuffle()

func launch(b):
	var g := Grain.new()
	g.bean = b
	g.key = game.column_at[b.site]
	var local: Transform3D = tool.global_transform.affine_inverse()*b.transform
	g.p = local.origin
	g.rotation = local.basis.orthonormalized()
	g.spin = Vector3(randf_range(-10,10),randf_range(-5,5),randf_range(-7,7))
	game.take(b)
	# Impulse from the lip. Aim for a patch of the opening, then let
	# gravity carry the bean back through the rim plane.
	var target := Vector3(g.p.x*0.93,rim,randf_range(-0.54,-0.15))
	if machine:
		var radial := Vector2(g.p.x,g.p.z).limit_length(radius*0.78)
		target = Vector3(radial.x,rim,radial.y)
	target.x += randf_range(-0.055,0.055)
	var gravity := 65.0
	var flight := sqrt(2*absf(rim-g.p.y)/gravity)+randf_range(0.045,0.065)
	g.v = (target-g.p)/flight
	g.v.y += gravity*flight*0.5
	grains.append(g)
	emitted += 1

func spill(g: Grain):
	# Rejoin an exposed stack near the original cut, even if a drone
	# changed the stack during the flight.
	var key = g.key
	if game.heights[key] >= game.columns[key].size():
		key = game.column_at[game.holes.find_key(true)]
	var b = g.bean
	b.index = game.source.size()
	game.source.append(b)
	game.classify(b.index)
	game.add_top(b,game.columns[key][game.heights[key]],true)
	if not b.proxy: game.expose(b,2)
	spilled += 1

func store_bean(g: Grain):
	var b = g.bean
	var local: Transform3D = tool.global_transform.affine_inverse()*b.transform
	caught.append(b)
	game.conceal(b)
	if machine:
		var index: int = machine.contents[slot].size()
		machine.contents[slot].append(b)
		settled[index] = [local,elapsed]
	else:
		game.attach_visual(b,tool).transform = local
		settled[b] = [local,elapsed]

func integrate(g: Grain, dt: float) -> bool:
	var r := 0.048/scale_factor
	var prev := g.p
	g.age += dt
	g.v.y -= 65.0*dt
	g.p += g.v*dt+Vector3.UP*32.5*dt*dt
	g.rotation = g.rotation.rotated(g.spin.normalized(),g.spin.length()*dt)
	if not g.entered and not g.missed and g.v.y < 0 and g.p.y <= rim and prev.y >= rim:
		# Test the swept crossing instead of the end of the physics tick.
		var crossing := prev.lerp(g.p,(prev.y-rim)/(prev.y-g.p.y))
		var inside: bool = Vector2(crossing.x,crossing.z).length() < radius-r if machine else absf(crossing.x)<radius-r and absf(crossing.z)<game.pan.LIP-r
		if inside and caught.size()<capacity:
			g.entered = true
			g.v *= 0.48
		else:
			g.missed = true
			g.v.y = absf(g.v.y)*0.35
			g.v.z -= 1.4
	if g.entered:
		if machine:
			var side := Vector3(g.p.x,0,g.p.z)
			if side.length()>0.46-r:
				g.p = side.limit_length(0.46-r)+Vector3.UP*g.p.y
				g.v = g.v.bounce(side.normalized())*0.52
		else:
			if absf(g.p.x)>radius-r:
				g.p.x = signf(g.p.x)*(radius-r)
				g.v.x *= -0.35
			if absf(g.p.z)>game.pan.LIP-r:
				g.p.z = signf(g.p.z)*(game.pan.LIP-r)
				g.v.z *= -0.35
		var floor_y: float = -0.56+1.08*float(machine.contents[slot].size())/container_limit if machine else 0.061
		if g.p.y <= floor_y:
			g.p.y = floor_y
			g.v.y *= -0.17
			g.v.x *= 0.55
			g.v.z *= 0.55
	var world := tool.global_transform*Transform3D(g.rotation,g.p)
	world.basis = world.basis.orthonormalized()
	game.display(g.bean,world)
	if g.entered and caught.size()<capacity and (g.p.y <= rim-0.14 or (not machine and g.p.y <= 0.067)):
		store_bean(g)
		return true
	if g.age > 0.26 or elapsed > REACH+duration+0.15:
		spill(g)
		return true
	return false

func settle_load():
	if machine:
		var batch: MultiMesh = machine.displays[slot]
		var previous := batch.visible_instance_count
		machine.refresh_jar(slot)
		# Detached outputs use the final pose of each recorded drop.
		if slot > 0:
			for index in range(previous,batch.visible_instance_count):
				targets[index] = batch.get_instance_transform(index)
		for i in settled.keys():
			var f = settled[i]
			var t := smoothstep(0,0.19,elapsed-f[1])
			var settled_pose: Transform3D = f[0].interpolate_with(machine.input_poses[i] if slot == 0 else targets[i],t)
			settled_pose.origin.y += absf(sin(t*TAU))*(1-t)*0.07/scale_factor
			batch.set_instance_transform(i,settled_pose)
			if t>=1: settled.erase(i)
	elif caught:
		var pan = game.pan
		if not grains and elapsed>=REACH+duration and not pan.cargo:
			pan.fill(caught.duplicate())
		for i in caught.size():
			var b = caught[i]
			var f = settled[b]
			var pos: Vector3 = pan.center_slot(i)
			var angle := 0.0
			if pan.cargo:
				var lift := smoothstep(REACH+duration+0.15,REACH+duration+LIFT,elapsed)
				angle = pan.paths[b].angle*lift
			var dest := Transform3D(Basis(Vector3.UP,angle),pos)
			game.carried[b].transform = f[0].interpolate_with(dest,smoothstep(0,0.16,elapsed-f[1]))

func advance(dt: float) -> bool:
	elapsed += dt
	pose()
	if elapsed >= REACH and elapsed <= REACH+duration and caught.size()<capacity:
		var quota := ceili(limit*(elapsed-REACH)/duration)
		if not machine: candidates.clear()
		if not candidates: patch()
		while candidates and grains.size()<250 and emitted<quota:
			var b = candidates.pop_back()
			if b.index>=0 and b.draw>=0: launch(b)
	peak = maxi(peak,grains.size())
	for i in range(grains.size()-1,-1,-1):
		if integrate(grains[i],dt): grains.remove_at(i)
	settle_load()
	game.layout()
	if elapsed<REACH+duration+LIFT: return false
	if slope.is_empty(): tool.transform = rest
	return true
