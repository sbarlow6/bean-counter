extends Node3D

enum { IDLE, PICKUP, OUTBOUND, RETURN, LOWER, POUR, SWAP, TAKEOFF, STOW, LAND }
var machine
var game
var air: bool
var receiver
var delivery_pile := 0
const IDLE_DELAY := 1.0
var idle_time := 0.0
var phase := IDLE
var slot := -1
var base := Vector3.ZERO
var grid := AStarGrid2D.new()
var path := PackedVector2Array()
var retry := 0.0
var delivery
var flight
var pickup_reservation := 0
var speed_level := 0
var equipped := false
var cargo
var wait_after_swap := false
const REDELIVERY_DELAY := 3.0
var retry_receiver
var redelivery_time := 0.0
var pour
var speed_factor: float:
	get: return [0.8,1.0,1.25][speed_level]

class DeliveryLoad:
	var game
	var jar_scale: float
	var jars := [null,null]
	var contents := [[],[]]
	var displays := [null,null]
	var pile: int

	func destination(_slot: int) -> int:
		return pile

	func refresh_jar(i: int):
		displays[i].visible_instance_count = contents[i].size()
		jars[i].get_node("Count").text = str(contents[i].size())

# A separate packing context lets a detached load keep its own visuals
# while the same socket is already accepting new beans.
func create_cargo():
	if air:
		# Reuse this sorter's input packing and scoop geometry.
		cargo = machine.get_script().new()
		add_child(cargo)
		cargo.input_scale = machine.input_scale
		cargo.jars = [null]
		cargo.displays = [null]
	else:
		cargo = DeliveryLoad.new()
	cargo.game = game
	cargo.jar_scale = machine.input_scale if air else machine.jar_scale
	var i := 0 if air else 1
	var jar: Node3D = machine.jars[i].duplicate()
	jar.get_node("Count").text = "0"
	add_child(jar)
	var visual := jar.get_node("Beans") as MultiMeshInstance3D
	visual.multimesh = machine.new_display(i)
	jar.basis = Basis.IDENTITY
	cargo.jars[i] = jar
	cargo.displays[i] = visual.multimesh
	if air:
		jar.reparent(machine,false)
		jar.position = machine.scoop_socket
		jar.scale = Vector3.ONE*machine.input_scale
		flight.machine = cargo
		pour = preload("scoop_pour.gd").new()
	else:
		jar.position = Vector3.UP*(0.65+0.69*machine.jar_scale)
		jar.scale = Vector3.ONE*machine.jar_scale
		delivery.arms(jar)

func swap_output():
	# Slot 1 holds the rover's spare, irrespective of pickup destination.
	var spare: Node3D = cargo.jars[1]
	cargo.pile = delivery_pile
	spare.reparent(machine,false)
	spare.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*machine.jar_scale),machine.sockets[slot])
	for key in ["jars","displays","contents"]:
		var temp = machine[key][slot]
		machine[key][slot] = cargo[key][1]
		cargo[key][1] = temp
	machine.refresh_jar(slot)

func setup(owner_machine, flying: bool):
	machine = owner_machine
	game = machine.game
	air = flying
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.3,0.42,1.3) if air else Vector3(1.2,0.65,1.2)
	var body = game.part(self,mesh,Vector3.ZERO if air else Vector3.UP*0.33,Color("63dce1" if air else "ffae43"))
	if air:
		base = machine.to_global(machine.landing_pad)
		flight = preload("flight.gd").new(self,body)
	else:
		delivery = preload("delivery.gd").new(self)
		var limit: int = game.WALK_LIMIT
		grid.region = Rect2i(-limit,-limit,2*limit+1,2*limit+1)
		grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		grid.update()
		base = machine.to_global(machine.dock_position())
	position = base

func delay_redelivery(target):
	retry_receiver = target
	redelivery_time = REDELIVERY_DELAY

func can_receive_rejects(target) -> bool:
	if redelivery_time > 0.000001 and target == retry_receiver: return false
	var free_slots: int = target.input_capacity - target.contents[0].size()
	if not target.incoming and not target.away(0) and free_slots * 10 >= target.input_capacity:
		if target.flyer: target.flyer.reject_grace = 0
		return true
	if target.flyer and target.incoming and ((cargo and cargo.contents[1]) or machine.contents[machine.reject_slot].size()>=machine.capacity):
		target.flyer.reject_grace = REDELIVERY_DELAY+0.1
	delay_redelivery(target)
	return false

func select_output(dt: float) -> int:
	# Only count time at the dock. Returning the missing jar can unblock
	# the next bean, even if the machine was stopped for the entire trip.
	var blocked: int = machine.waiting_for_output()
	if blocked == 0 or not machine.deliver_when_idle:
		idle_time = 0.0
	else:
		idle_time += dt
	var best := -1
	var priority := 0
	for i in range(1,machine.contents.size()):
		var count: int = machine.contents[i].size()
		if not count or machine.away(i): continue
		var rejects: bool = machine.destination(i)==0
		if idle_time<IDLE_DELAY:
			var percent: int = machine.reject_percent if rejects else machine.output_percent
			if count*100<machine.capacity*percent: continue
		if rejects and machine.reject_receiver and not can_receive_rejects(machine.reject_receiver):
			# Only tie up the spare if no other output can ship.
			if cargo and count >= machine.capacity and best < 0: best = i
			continue
		var rank := 3 if i==blocked else (2 if count>=machine.capacity else 1)
		if rank>priority:
			best = i
			priority = rank
	return best

var queued := false
var trip_seconds := 0.0
var delivery_estimate := 18.0
var reject_grace := 0.0

func dequeue():
	if queued:
		game.departure_queue.erase(self)
		queued = false

func dispatch_threshold() -> int:
	if not equipped: return 0
	var demand := ceili((delivery_estimate+2.0)/machine.sort_interval())
	return mini(demand,machine.input_capacity/2)

func wants_pickup() -> bool:
	if game.source.is_empty() or machine.away(0) or machine.incoming: return false
	var count: int = machine.contents[0].size()
	if count:
		if not cargo or count > dispatch_threshold(): return false
		if machine.hopper.exits.is_empty() and machine.waiting_for_output()>0: return false
	# Give a loaded reject rover one retry window, never an indefinite veto.
	return reject_grace<=0

func replacement_due() -> bool:
	var line: Array = game.collection_queue
	var leader = line[0]
	var active = leader.flight
	if leader.phase!=PICKUP or active.stage!=active.CUT or not active.job: return false
	# Only overlap a committed cut with a complete, ordered standby chain.
	for i in range(1,line.size()):
		var peer = line[i]
		var link = peer.flight.predecessor
		if peer.phase!=PICKUP or not link or link.get_ref()!=line[i-1]: return false
	var cut = active.job
	var remaining: float = cut.REACH+cut.duration+cut.LIFT-cut.elapsed
	# The hoist still occupies the lane until HOME. Allow for braking and
	# acceleration, then aim to reach the rim as the next collector takes over.
	var hoist := 0.5+maxf(0,11.05-active.hover.y)/4.5
	var socket: Vector3 = machine.to_global(machine.scoop_socket if cargo else machine.sockets[0])+flight.mount_offset()
	var climb := maxf(0,11.5+flight.mount_offset().y+2.0-socket.y)/7.0
	var distance: float = (socket-game.centers[0]).slide(Vector3.UP).length()
	var travel := maxf(0,distance-game.radii[0]-5.0)/(11.0*speed_factor)
	# Allow the loaded bucket to clear the mound and the first standby
	# to descend. Short approaches can wait for the actual release.
	var handoff := 1.0
	return remaining+hoist+handoff <= climb+travel+0.5

func reserve_pickup() -> bool:
	var busy: bool = game.pickups_out>=game.PICKUP_LIMIT or game.source.size()<=game.reserved_pickup_capacity
	if not busy and game.pickups_out==game.PICKUP_POSITIONS and (not game.departure_queue or game.departure_queue.front()==self):
		busy = not replacement_due()
	if not queued and (busy or game.departure_queue):
		game.departure_queue.append(self)
		queued = true
	if busy or (queued and game.departure_queue.front()!=self): return false
	# Reserve the whole bucket even for a partial final load. Beans stay
	# available to the player and are only removed by the physical scoop.
	dequeue()
	game.collection_queue.append(self)
	pickup_reservation = machine.input_capacity
	game.reserved_pickup_capacity += pickup_reservation
	return true

func release_pickup():
	if pickup_reservation == 0: return
	game.collection_queue.erase(self)
	game.reserved_pickup_capacity -= pickup_reservation
	pickup_reservation = 0

func _exit_tree():
	if is_instance_valid(game):
		dequeue()
		release_pickup()

func step(dt: float):
	# Count from docking, including time spent swapping containers.
	if redelivery_time > 0.0 and phase != RETURN and phase != LOWER:
		redelivery_time = maxf(0.0,redelivery_time - dt)
	if phase == IDLE:
		if reject_grace>0: reject_grace = maxf(0,reject_grace-dt)
		if machine.pending_take >= 0:
			dequeue()
			return
		if equipped and not cargo: create_cargo()
		if air:
			if not wants_pickup():
				dequeue()
				return
			if not reserve_pickup(): return
			trip_seconds = 0
			machine.incoming += 1
			slot = 0
		else:
			if cargo and cargo.contents[1]:
				# A partial transfer keeps its remainder on the rover.
				if not receiver or can_receive_rejects(receiver):
					if receiver: receiver.incoming += 1
					retry = 0
					phase = OUTBOUND
					return
				# Re-dock a partial reject load only in its original socket.
				if receiver != machine.reject_receiver or cargo.contents[1].size() >= machine.capacity: return
				if machine.away(slot) or machine.contents[slot].size() < machine.capacity: return
			else:
				slot = select_output(dt)
			if slot<0: return
			if machine.hopper.exits:
				machine.draining = true
				return
			idle_time = 0.0
			delivery_pile = machine.destination(slot)
			if delivery_pile==0:
				if machine.reject_receiver:
					receiver = machine.reject_receiver
					wait_after_swap = not can_receive_rejects(receiver)
					if not wait_after_swap: receiver.incoming += 1
				elif machine.reject_pile == machine.single_color_pile():
					delivery_pile = machine.reject_pile
			retry = 0
		if air:
			phase = TAKEOFF
			base = machine.to_global(machine.scoop_socket if cargo else machine.sockets[0])+flight.mount_offset()
			flight.fly_empty(base)
		elif cargo:
			machine.jars[slot].reparent(self)
			delivery.time = 0
			phase = SWAP
		else:
			machine.jars[slot].reparent(self)
		if not air and phase != SWAP: phase = PICKUP
	var jar: Node3D = cargo.jars[0 if air else 1] if cargo else machine.jars[slot]
	if air:
		advance_air(dt,jar)
		return
	if phase == SWAP:
		if delivery.advance_swap(dt,machine.jars[slot],jar):
			swap_output()
			phase = IDLE if wait_after_swap else OUTBOUND
			wait_after_swap = false
			delivery.arms(cargo.jars[1])
		return
	if phase == POUR:
		if delivery.advance(dt):
			if receiver:
				receiver.incoming -= 1
				delay_redelivery(receiver)
				if not cargo or not cargo.contents[1]: receiver = null
			phase = RETURN
			retry = 0
	elif phase == PICKUP:
		var mount: Vector3 = Vector3.UP*(0.65+0.69*machine.jar_scale)
		jar.position = jar.position.move_toward(mount,dt*6)
		if jar.position == mount: phase = OUTBOUND
	elif phase == LOWER:
		if cargo:
			phase = IDLE
			if not cargo.contents[1]: slot = -1
			return
		var socket: Vector3 = machine.to_global(machine.sockets[slot])
		jar.global_position = jar.global_position.move_toward(socket,dt*6)
		if jar.global_position.is_equal_approx(socket):
			dock_jar(jar)
	else:
		drive(dt)
	delivery.arms(jar if slot>=0 else null)

func advance_air(dt: float, jar: Node3D):
	trip_seconds += dt
	match phase:
		TAKEOFF:
			if game.source.is_empty():
				release_pickup()
				machine.incoming -= 1
				slot = -1
				base = machine.to_global(machine.landing_pad)
				flight.fly_empty(base)
				phase = LAND
				return
			if flight.advance_empty(dt):
				flight.attach(jar)
				base = machine.to_global(machine.sockets[0])+flight.mount_offset()
				if cargo: base.y += 1.68*machine.input_scale
				phase = PICKUP
		PICKUP:
			if flight.stage < flight.CUT and game.source.is_empty():
				release_pickup()
				flight.recall_empty()
			if not flight.advance(dt): return
			if not cargo:
				park_container(jar,machine.sockets[0])
			elif pour.begin(cargo,machine):
				delivery_estimate = lerpf(delivery_estimate,trip_seconds+1.0,0.25)
				phase = POUR
			else:
				stow_scoop()
		POUR:
			if pour.advance(dt): stow_scoop()
			else: flight.draw_line()
		STOW:
			if flight.advance(dt): park_container(jar,machine.scoop_socket)
		LAND:
			if flight.advance_empty(dt): phase = IDLE

func stow_scoop():
	base = machine.to_global(machine.scoop_socket)+flight.mount_offset()
	flight.payload = 0
	flight.stage = flight.HOME
	phase = STOW

func park_container(jar: Node3D, socket: Vector3):
	for cable in flight.cables: cable.hide()
	jar.top_level = false
	jar.reparent(machine,false)
	jar.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*machine.input_scale),socket)
	machine.incoming -= 1
	slot = -1
	base = machine.to_global(machine.landing_pad)
	flight.fly_empty(base)
	phase = LAND

func dock_jar(jar: Node3D):
	jar.reparent(machine,false)
	jar.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*(machine.input_scale if air else machine.jar_scale)),machine.sockets[slot])
	slot = -1
	phase = IDLE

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
		for point in m.footprint():
			block_disk(flat(point),3.35)
	for jar in game.grounded:
		block_disk(flat(jar.position),1.1+0.56*jar.scale.x)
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
			goal = flat(receiver.to_global(receiver.sockets[0]))
			reach = 4.6
		else:
			goal = flat(game.centers[pile])
			reach = game.radii[pile]+1.7
	var distance := flat(position).distance_to(goal)
	if phase == OUTBOUND and distance <= reach:
		if not receiver and pile == 0 and not delivery.source_lane_available(dt):
			return
		if delivery.begin():
			phase = POUR
			return
		elif receiver:
			receiver.incoming -= 1
			delay_redelivery(receiver)
			if not cargo: receiver = null
		phase = RETURN
		retry = 0
		return
	if phase == RETURN and distance < 0.05:
		position = base
		phase = LOWER
		return
	var obstacles := traffic()
	retry -= dt
	if retry <= 0:
		route(goal,obstacles)
	var dest := goal
	if phase != RETURN or distance > 1.6:
		if path.is_empty(): return
		dest = path[0]
	var here := flat(position)
	var next := here.move_toward(dest,dt*6*speed_factor)
	for obstacle in obstacles:
		var center: Vector2 = obstacle[0]
		if next.distance_to(center) < minf(obstacle[1],here.distance_to(center)):
			return
	position = Vector3(next.x,0,next.y)
	if path.size() and next == path[0]: path.remove_at(0)
