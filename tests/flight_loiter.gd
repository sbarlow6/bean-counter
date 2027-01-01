extends SceneTree

const DT := 1.0/60
var failed := false

func _initialize():
	run.call_deferred()

func run():
	print("seed,fleet,beans,cuts,bpm,mean_us,p99_us,max_us,min_trips,max_trips,min_body,min_bucket")
	for trial in [42,137,911]:
		for fleet in [8,16]:
			for total in [721,2400]:
				await measure(trial,fleet,total)
	quit(int(failed))

func measure(trial: int, fleet: int, total: int):
	seed(trial)
	var game = preload("res://table.tscn").instantiate()
	game.minimum_beans = total
	game.maximum_beans = total
	root.add_child(game)
	await physics_frame
	await physics_frame
	game.set_physics_process(false)
	game.coins = 100000
	var drones := []
	
	for i in fleet:
		game.buy_sorter(false,false)
		var m = game.preview_machine
		game.preview_machine = null
		m.position = Vector3.RIGHT.rotated(Vector3.UP,i*TAU/fleet)*(32 if fleet==16 else 16)
		m.input_rng.seed = trial*100+i
		m.place()
		m.install(true)
		game.machines.append(m)
		var d = m.flyer
		d.flight.rng.seed = trial*10+i
		d.equipped = i%2==1
		d.speed_level = i%3
		m.speed_level = 2
		drones.append(d)
	var pending := {}
	var ground := {}
	var times := PackedInt64Array()
	var elapsed := 0
	var counts := PackedInt32Array()
	counts.resize(fleet)
	var delivered := 0
	var last := 0
	var serial := 0
	var body := INF
	var load_gap := INF
	var idle := false
	for tick in 24000:
		await physics_frame
		idle = true
		var start := Time.get_ticks_usec()
		game.advance_fills()
		game.update_mound(DT)
		for d in drones: d.step(DT)
		var cost := Time.get_ticks_usec()-start
		times.append(cost)
		elapsed += cost
		for i in fleet:
			var d = drones[i]
			var f = d.flight
			if d.phase!=d.IDLE: idle = false
			if d.phase==d.LAND and d.machine.contents[0]:
				delivered += d.machine.contents[0].size()
				d.machine.contents[0].clear()
				d.machine.refresh_jar(0)
				last = tick+1
			if d.queued and not ground.has(d): ground[d] = tick
			if d.phase==d.IDLE and not d.queued: ground.erase(d)
			if d.phase==d.TAKEOFF and not pending.has(d):
				serial += 1
				pending[d] = { "id":serial, "start":tick, "hold":0, "standby":0, "near":-1, "passed":0,
					"pad":tick-ground.get(d,tick), "hover":0, "bypassed":0 }
				ground.erase(d)
			if d.phase in [d.LAND,d.IDLE] or (d.phase==d.PICKUP and f.stage>=f.HOIST):
				if pending.has(d):
					print("CANCEL ",trial," ",fleet," ",total," ",pending[d])
					pending.erase(d)
			if d.phase!=d.PICKUP: continue
			for j in i:
				var p = drones[j]
				if p.phase!=p.PICKUP: continue
				body = minf(body,d.position.distance_to(p.position))
				load_gap = minf(load_gap,f.jar.global_position.distance_to(p.flight.jar.global_position))
			if not pending.has(d): continue
			var record = pending[d]
			if f.holding: record.hold += 1
			if f.predecessor: record.standby += 1
			if record.near<0 and (d.position-game.centers[0]).slide(Vector3.UP).length()<=game.radii[0]+5:
				record.near = tick
			if record.near>=0 and (f.holding or f.predecessor) and f.velocity.length()<1.0:
				record.hover += 1
			if f.stage==f.CUT:
				for other in pending.values():
					if other.id<record.id: other.passed += 1
					if other.near>=0 and other.near<record.near: other.bypassed += 1
				counts[i] += 1
				assert(record.near>=0)
				# All durations are ticks. Distinguish dispatch inversions from arrivals.
				print("TRIP,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d" % [
					trial,fleet,total,i,record.id,record.hold,record.standby,
					tick-record.near,tick-record.start,record.passed,record.pad,
					record.hover,record.bypassed])
				if record.passed or record.bypassed:
					print("FAIL collection order ",trial," ",fleet," ",total," ",record.id)
					failed = true
				pending.erase(d)
		if idle and delivered==total: break
	if body<1.85 or load_gap<1.5:
		print("FAIL clearance ",trial,fleet,total,body,load_gap)
		failed = true
	for d in drones:
		if d.machine.incoming or d.machine.away(0) or (d.cargo and d.cargo.contents[0]):
			print("FAIL dock ",trial,fleet,total)
			failed = true
	if not idle or delivered!=total or pending or game.source or game.pickups_out or game.departure_queue or game.reserved_pickup_capacity:
		print("FAIL ",trial,fleet,total,delivered,pending.values())
		failed = true
	counts.sort()
	times.sort()
	print("%d,%d,%d,%d,%.2f,%.2f,%d,%d,%d,%d,%.2f,%.2f" % [trial,fleet,total,serial,total*3600.0/maxi(last,1),float(elapsed)/times.size(),times[int(times.size()*0.99)],times[-1],counts[0],counts[-1],body,load_gap])
	game.queue_free()
	await process_frame
