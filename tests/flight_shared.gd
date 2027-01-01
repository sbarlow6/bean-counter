extends SceneTree

const DT := 1.0/60

func _initialize():
	run.call_deferred()

func load_beans(game, m, slot: int, count: int):
	for i in count:
		var bean = game.source.back()
		game.take(bean)
		game.conceal(bean)
		m.contents[slot].append(bean)
	m.refresh_jar(slot)

func run():
	seed(137)
	var game = preload("res://table.tscn").instantiate()
	game.minimum_beans = 8000
	game.maximum_beans = 8000
	root.add_child(game)
	await physics_frame
	await physics_frame
	game.set_physics_process(false)
	game.coins = 100000
	for i in 3:
		game.buy_sorter(i==1,i==2)
		var m = game.preview_machine
		game.preview_machine = null
		m.position = Vector3.RIGHT.rotated(Vector3.UP,i*TAU/3)*16
		m.input_rng.seed = 13700+i
		m.place()
		m.install(true)
		m.speed_level = 2
		m.flyer.equipped = true
		m.flyer.speed_level = i
		m.flyer.flight.rng.seed = 1370+i
		game.machines.append(m)
	var target = game.machines[0]
	load_beans(game,target,0,20)
	target.taken = target.route(target.hopper.next(target.contents[0]))
	target.flyer.step(DT)
	assert(target.flyer.phase==target.flyer.IDLE)
	target.taken = -1
	var sender = game.machines[2]
	sender.install(false)
	var rover = sender.rover
	rover.slot = sender.reject_slot
	# Model an occupied receiver and a full reject load, then a canceled
	# rover request. The receiver must regain dispatch after one retry.
	target.incoming = 1
	var original_capacity: int = sender.capacity
	sender.capacity = 45
	load_beans(game,sender,rover.slot,45)
	assert(not rover.can_receive_rejects(target))
	sender.capacity = original_capacity
	target.incoming = 0
	assert(not target.flyer.wants_pickup())
	for tick in 185: target.flyer.step(DT)
	assert(target.flyer.phase==target.flyer.IDLE)
	for tick in 3: target.flyer.step(DT)
	assert(target.flyer.phase==target.flyer.TAKEOFF)
	var jar = sender.jars[rover.slot]
	jar.reparent(rover)
	jar.position = Vector3.UP*(0.65+0.69*sender.jar_scale)
	rover.position = Vector3.RIGHT*(game.radii[0]+1.5)
	var waves := 0
	var concurrent := 0
	var docked := {}
	for tick in 7200:
		await physics_frame
		game.advance_fills()
		game.update_mound(DT)
		if waves<4 and (tick==0 or rover.phase==rover.RETURN):
			if waves>0: load_beans(game,sender,rover.slot,45)
			rover.phase = rover.OUTBOUND
			waves += 1
		if rover.phase in [rover.OUTBOUND,rover.POUR]: rover.step(DT)
		for m in game.machines:
			var d = m.flyer
			if not docked.has(d): d.step(DT)
			if d.phase==d.LAND:
				assert(m.contents[0].size()>0 and m.contents[0].size()<=m.input_capacity+m.refill_threshold())
				assert(not d.cargo.contents[0] and not m.incoming)
			if d.phase==d.IDLE and m.contents[0]: docked[d] = true
			var f = d.flight
			if rover.phase==rover.POUR and d.phase==d.PICKUP and f.route and f.stage<=f.HOIST:
				concurrent += 1
				assert(not rover.delivery.overlaps_cut(game.centers[0]+rover.delivery.source_offset,f.route[1],f.route[2],f.size))
		if docked.size()==3 and waves==4 and rover.phase==rover.RETURN: break
	print("Docks ",docked.size()," pours ",waves," concurrent ticks ",concurrent)
	assert(docked.size()==3 and waves==4 and rover.phase==rover.RETURN and concurrent>0)
	var total: int = game.source.size()
	for m in game.machines: total += m.contents[0].size()
	assert(total==8000 and not game.reserved_pickup_capacity and not game.pickups_out)
	game.queue_free()
	await process_frame
	print("PASS")
	quit()
