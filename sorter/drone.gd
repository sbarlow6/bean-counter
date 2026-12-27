extends Node3D

enum { IDLE, PICKUP, OUTBOUND, RETURN, LOWER }
var machine
var game
var air: bool
var receiver
var delivery_pile := 0
var idle_pickups := {}
var phase := IDLE
var slot := -1
var base := Vector3.ZERO
var grid := AStarGrid2D.new()
var path := PackedVector2Array()
var retry := 0.0

func setup(owner_machine, flying: bool):
	machine = owner_machine
	game = machine.game
	air = flying
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.3,0.42,1.3) if air else Vector3(1.2,0.65,1.2)
	game.part(self,mesh,Vector3.ZERO if air else Vector3.UP*0.33,Color("63dce1" if air else "ffae43"))
	if air:
		base = machine.to_global(machine.sockets[0])+Vector3.UP*0.95*machine.jar_scale
	else:
		grid.region = Rect2i(-29,-29,59,59)
		grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		grid.update()
		base = choose_dock()
	position = base

func choose_dock() -> Vector3:
	# Leave the space in front of the status board clear when possible.
	var best := machine.to_global(Vector3(0,0,3.6)) as Vector3
	var clearance := -INF
	var obstacles := traffic()
	for angle in [0.85,-0.85,0.0,1.5,-1.5]:
		var point: Vector3 = machine.to_global(Vector3.BACK.rotated(Vector3.UP,angle)*3.6)
		var space := 29.0-maxf(absf(point.x),absf(point.z))
		for i in 6:
			space = minf(space,point.distance_to(game.centers[i])-game.radii[i]-1.0)
		for obstacle in obstacles:
			space = minf(space,flat(point).distance_to(obstacle[0])-obstacle[1])
		if space > clearance:
			clearance = space
			best = point
		if space >= 0.5: break
	return best

func step(dt: float):
	# Remember all partial jars even if the input refills during the first trip.
	if not air:
		if not machine.deliver_when_idle:
			idle_pickups.clear()
		elif machine.contents[0].is_empty() or not idle_pickups.is_empty():
			for i in range(1,machine.contents.size()):
				if machine.away(i) or machine.contents[i].is_empty():
					idle_pickups.erase(i)
				elif machine.contents[0].is_empty():
					idle_pickups[i] = true
	if phase == IDLE:
		if air:
			if machine.incoming or game.source.is_empty() or machine.contents[0] or machine.away(0): return
			slot = 0
		else:
			for i in range(1,machine.contents.size()):
				if machine.away(i) or machine.contents[i].is_empty(): continue
				var rejects: bool = machine.destination(i) == 0
				var percent: int = machine.reject_percent if rejects else machine.output_percent
				if not idle_pickups.has(i) and machine.contents[i].size()*100 < machine.capacity*percent: continue
				if rejects and machine.reject_receiver:
					var target = machine.reject_receiver
					if target.away(0) or target.contents[0].size() >= target.capacity: continue
					receiver = target
					receiver.incoming += 1
				delivery_pile = machine.destination(i)
				if rejects and machine.reject_pile == machine.single_color_pile():
					delivery_pile = machine.reject_pile
				slot = i
				break
			if slot < 0: return
			retry = 0
		machine.jars[slot].reparent(self)
		phase = PICKUP
	var jar: Node3D = machine.jars[slot]
	var mount: Vector3 = Vector3.DOWN*0.95*machine.jar_scale if air else Vector3.UP*(0.65+0.69*machine.jar_scale)
	if phase == PICKUP:
		jar.position = jar.position.move_toward(mount,dt*6)
		if jar.position == mount: phase = OUTBOUND
	elif phase == LOWER:
		var socket: Vector3 = machine.to_global(machine.sockets[slot])
		jar.global_position = jar.global_position.move_toward(socket,dt*6)
		if jar.global_position.is_equal_approx(socket):
			jar.reparent(machine,false)
			jar.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*machine.jar_scale),machine.sockets[slot])
			slot = -1
			phase = IDLE
	elif air:
		fly(dt)
	else:
		drive(dt)

func fly(dt: float):
	if game.fills.has(machine): return
	var goal: Vector3 = base if phase == RETURN else game.centers[0]+Vector3.UP*(2.0+game.radii[0]*0.54)
	var waypoint := goal
	if position.slide(Vector3.UP).distance_to(goal.slide(Vector3.UP)) > 0.001:
		waypoint = position if position.y < 10 else goal
		waypoint.y = 10
	position = position.move_toward(waypoint,dt*10)
	if position.is_equal_approx(goal):
		if phase == OUTBOUND:
			game.fill_jar(machine)
			phase = RETURN
		else:
			phase = LOWER

func flat(p: Vector3) -> Vector2:
	return Vector2(p.x,p.z)

func traffic() -> Array:
	var obstacles := [[flat(game.player),1.6]]
	for w in game.workers:
		var center := flat(w.cart.position)
		obstacles.append([center,2.35])
		if w.phase == 1 or w.phase == 3:
			var target := flat(game.dock(w,1 if w.phase == 1 else 0))
			obstacles.append([center.move_toward(target,1.8),2.35])
	for m in game.machines:
		if m.rover and m.rover != self:
			obstacles.append([flat(m.rover.position),1.9])
	return obstacles

func block_disk(center: Vector2, radius: float):
	var extent := ceili(radius)
	var cell := Vector2i(center.round())
	for x in range(-extent,extent+1):
		for y in range(-extent,extent+1):
			var p := cell+Vector2i(x,y)
			if grid.is_in_boundsv(p) and Vector2(p).distance_to(center) < radius:
				grid.set_point_solid(p)

func route(goal: Vector2, obstacles: Array):
	grid.fill_solid_region(grid.region,false)
	for m in game.machines:
		block_disk(flat(m.position),3.35)
		block_disk(flat(m.to_global(Vector3(0,0,-2))),3.35)
	for i in 6:
		block_disk(flat(game.centers[i]),game.radii[i]+0.55)
	for obstacle in obstacles:
		block_disk(obstacle[0],obstacle[1]+0.25)
	var start := Vector2i(flat(position).round())
	grid.set_point_solid(start,false)
	# Partial paths stop at the accessible edge of a pile or occupied dock.
	path = grid.get_point_path(start,Vector2i(goal.round()),true)
	if path.size(): path.remove_at(0)
	retry = 0.5

func drive(dt: float):
	var pile := delivery_pile
	var goal := flat(base)
	var reach := 0.0
	if phase == OUTBOUND:
		if receiver:
			goal = flat(receiver.position)
			reach = 4.6
		else:
			goal = flat(game.centers[pile])
			reach = game.radii[pile]+1.7
	var distance := flat(position).distance_to(goal)
	if phase == OUTBOUND and distance <= reach:
		if receiver:
			if not receiver.away(0):
				game.pour_rejects(receiver,machine)
			# Bring any excess back when the receiving jar is smaller or busy.
			receiver.incoming -= 1
			receiver = null
		elif pile == 0:
			game.return_rejects(machine)
		elif machine.destination(slot) != 0 or machine.single_color_pile() == pile:
			game.empty_jar(machine,slot)
		phase = RETURN
		retry = 0
		return
	if phase == RETURN and distance < 0.05:
		phase = LOWER
		return
	var obstacles := traffic()
	retry -= dt
	if retry <= 0:
		if phase == RETURN:
			for obstacle in obstacles:
				if goal.distance_to(obstacle[0]) < obstacle[1]:
					base = choose_dock()
					goal = flat(base)
					distance = flat(position).distance_to(goal)
					break
		route(goal,obstacles)
	var dest := goal
	if phase != RETURN or distance > 1.6:
		if path.is_empty(): return
		dest = path[0]
	var here := flat(position)
	var next := here.move_toward(dest,dt*6)
	for obstacle in obstacles:
		var center: Vector2 = obstacle[0]
		if next.distance_to(center) < minf(obstacle[1],here.distance_to(center)):
			return
	position = Vector3(next.x,0,next.y)
	if path.size() and next == path[0]: path.remove_at(0)
