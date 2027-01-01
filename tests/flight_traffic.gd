extends SceneTree

func _initialize():
	call_deferred("run")

func run():
	var game = load("res://table.tscn").instantiate()
	seed(42)
	game.minimum_beans = 5000
	game.maximum_beans = 5000
	root.add_child(game)
	await physics_frame
	await physics_frame
	game.coins = 10000
	var drones := []
	for location in [Vector3(-12,0,0),Vector3(12,0,0),Vector3(0,0,12)]:
		game.buy_sorter(false,false)
		var m = game.preview_machine
		game.preview_machine = null
		m.position = location
		m.place()
		m.install(true)
		game.machines.append(m)
		m.flyer.flight.rng.seed = 42
		drones.append(m.flyer)
	var early_approach := false
	var paired := false
	var ready_during_cut := false
	var leaders := {}
	var handoffs := 0
	var returned := {}
	for frame in 2400:
		await physics_frame
		for i in drones.size():
			var a = drones[i]
			for j in i:
				var b = drones[j]
				assert(a.position.distance_to(b.position)>1.85)
				assert(a.machine.jars[0].global_position.distance_to(b.machine.jars[0].global_position)>1.5)
		var staged := 0
		var cutting := 0
		for d in drones:
			if d.flight.stage==d.flight.CUT: cutting += 1
			if d.flight.predecessor:
				assert(d.flight.route.is_empty() and d.flight.approach_route.size()==2)
				staged += 1
				leaders[d] = d.flight.predecessor.get_ref()
				if leaders[d].flight.stage==d.flight.CROSS: early_approach = true
				if leaders[d].flight.stage==d.flight.CUT and d.position.distance_to(d.flight.hover)<0.5:
					ready_during_cut = true
			elif leaders.has(d):
				var leader = leaders[d]
				assert(d.flight.stage in [d.flight.APPROACH,d.flight.PAY_OUT])
				assert(leader.flight.stage>=leader.flight.HOME)
				for node in [leader,leader.flight.jar]:
					var delta: Vector3 = node.position-game.centers[0]
					assert(delta.slide(Vector3.UP).length()>game.radii[0])
				leaders.erase(d)
				handoffs += 1
			if d.flight.predecessor and handoffs==0 and leaders[d].flight.stage==d.flight.CUT:
				assert(d.flight.last_direction.dot(leaders[d].flight.heading.z)<-0.45)
			if d.flight.waiting_for_clearance():
				assert(d.flight.route.is_empty())
			if d.phase == d.IDLE and d.machine.contents[0].size()>0:
				returned[d] = true
		if staged==2 and cutting==1 and not paired:
			var pair = leaders.keys()
			if pair[0].flight.over_standby and pair[1].flight.over_standby:
				var first: Vector3 = pair[0].position-game.centers[0]
				var second: Vector3 = pair[1].position-game.centers[0]
				var separation := rad_to_deg(first.slide(Vector3.UP).angle_to(second.slide(Vector3.UP)))
				print("Standby separation ",separation)
				assert(absf(separation-60)<21)
				paired = true
		assert(staged<=2 and cutting<=1)
		if returned.size()==drones.size():
			print("All returned at frame ",frame)
			break
	assert(ready_during_cut)
	assert(paired and early_approach and handoffs==2 and returned.size()==drones.size())
	for key in game.heights:
		var top: Vector3 = game.slots[game.top(key)] if game.heights[key] else Vector3.DOWN
		assert(game.surface_points[game.surface_index[key]]==top)
	var direction := Vector3(0.6,0,0.8)
	var sites = drones[0].flight.pickup_sites(direction,true)
	for i in 4:
		assert(sites[i]==drones[0].flight.pickup_sites(direction,false)[0])
		direction = Vector3(direction.z,0,-direction.x)
	game.queue_free()
	await process_frame
	print("PASS")
	quit()

