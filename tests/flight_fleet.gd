extends SceneTree

const DT := 1.0/60
var failures := 0
var large := "--large" in OS.get_cmdline_user_args()

func _initialize():
	run.call_deferred()

func run():
	print("seed,case,beans,bpm,last_s,idle_s,launches,mean_us,p99_us,max_us,late,min_body,min_load,min_cross,min_cable")
	for trial in [42,137,911]:
		for scenario in ["one","tail","mixed","recall","refill","production"]:
			if large and scenario not in ["mixed","recall","refill"]: continue
			await measure(trial,scenario)
	quit(int(failures>0))

func measure(trial: int, scenario: String):
	seed(trial)
	var game = preload("res://table.tscn").instantiate()
	var total: int = {"one":1,"tail":45,"mixed":721,"recall":820,"refill":820,"production":3000}[scenario]
	var live := scenario=="production"
	game.minimum_beans = total
	game.maximum_beans = total
	root.add_child(game)
	await physics_frame
	await physics_frame
	game.set_physics_process(false)
	game.coins = 100000
	var drones := []
	var fleet := 16 if large else 8
	var dispatch: bool = "pickups_out" in game
	for i in fleet:
		game.buy_sorter(false,false)
		var m = game.preview_machine
		game.preview_machine = null
		m.position = Vector3.RIGHT.rotated(Vector3.UP,i*TAU/fleet)*(32 if large else 16)
		m.input_rng.seed = trial*100+i
		m.place()
		m.install(true)
		game.machines.append(m)
		var d = m.flyer
		d.flight.rng.seed = trial*10+i
		d.equipped = live or i%2==1
		d.speed_level = i%3
		m.speed_level = 2
		drones.append(d)
		if live:
			for j in 22:
				var b = game.source.back()
				game.take(b)
				game.conceal(b)
				m.contents[0].append(b)
			m.refresh_jar(0)
	var times := PackedInt64Array()
	var elapsed := 0
	var last := 0
	var delivered := 0
	var launches := 0
	var removed := []
	var minimum := [INF,INF,INF,INF]
	var idle := false
	for tick in 10800:
		await physics_frame
		if tick==210 and scenario in ["recall","refill"]:
			while game.source:
				var b = game.source.back()
				game.take(b)
				removed.append(b)
			game.layout()
		if tick==240 and scenario=="refill":
			for b in removed: game.restore_source_bean(b)
			removed.clear()
			game.layout()
		idle = true
		var start := Time.get_ticks_usec()
		game.advance_fills()
		game.update_mound(DT)
		for d in drones:
			var ready: bool = d.phase==d.IDLE
			if live: d.machine.tick(DT)
			else: d.step(DT)
			if ready and d.phase==d.TAKEOFF: launches += 1
			if d.phase!=d.IDLE: idle = false
		if dispatch: assert(game.pickups_out<=game.PICKUP_LIMIT)
		var cost := Time.get_ticks_usec()-start
		times.append(cost)
		elapsed += cost
		for i in drones.size():
			var d = drones[i]
			if not live and d.phase==d.LAND and d.machine.contents[0]:
				delivered += d.machine.contents[0].size()
				d.machine.contents[0].clear()
				d.machine.refresh_jar(0)
				last = tick+1
			assert(d.machine.contents[0].size()<=d.machine.input_capacity+d.machine.refill_threshold())
			if d.phase!=d.PICKUP: continue
			for j in i:
				var p = drones[j]
				if p.phase!=p.PICKUP: continue
				var a: Vector3 = d.position
				var b: Vector3 = p.position
				var c: Vector3 = d.flight.jar.global_position
				var e: Vector3 = p.flight.jar.global_position
				if a.distance_to(b)<minf(minimum[0],1.85) and tick%3==0:
					print("CLOSE ",[trial,scenario,tick,i,j,a,b,d.flight.stage,p.flight.stage,d.flight.holding,p.flight.holding,d.flight.predecessor,p.flight.predecessor])
				minimum[0] = minf(minimum[0],a.distance_to(b))
				minimum[1] = minf(minimum[1],c.distance_to(e))
				minimum[2] = minf(minimum[2],minf(a.distance_to(e),b.distance_to(c)))
				minimum[3] = minf(minimum[3],minf(a.distance_to(Geometry3D.get_closest_point_to_segment(a,b,e)),b.distance_to(Geometry3D.get_closest_point_to_segment(b,a,c))))
		if live and tick==7199: break
		if not live and idle and delivered+removed.size()==total and (scenario!="refill" or tick>240): break
	if minimum[0]<1.85 or minimum[1]<1.5 or minimum[2]<1.45 or minimum[3]<1.0:
		failures += 1
		print("FAIL clearance ",trial,scenario,minimum)
	if live:
		last = times.size()
		for d in drones:
			for k in range(1,d.machine.contents.size()): delivered += d.machine.contents[k].size()
	else:
		var ok: bool = idle and delivered+removed.size()==total and not game.source and not game.reserved_pickup_capacity
		if dispatch and (game.pickups_out or game.departure_queue): ok = false
		for d in drones:
			if d.machine.incoming or d.machine.away(0) or (d.cargo and d.cargo.contents[0]): ok = false
		if not ok:
			failures += 1
			print("FAIL ",scenario,game.source.size(),game.reserved_pickup_capacity)
	times.sort()
	print("%d,%s,%d,%.2f,%.2f,%.2f,%d,%.3f,%d,%d,%d,%.2f,%.2f,%.2f,%.2f" % ([trial,scenario,delivered,delivered*3600.0/maxi(last,1),last*DT,times.size()*DT,launches,float(elapsed)/times.size(),times[int(times.size()*0.99)],times[-1],times.size()-times.bsearch(16667)]+minimum))
	game.queue_free()
	await process_frame

