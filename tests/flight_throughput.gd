extends SceneTree

# Run headless with --fixed-fps 60. Isolate input supply from sorter backpressure.
const HZ := 60
const WARMUP := 60*HZ
const WINDOW := 300*HZ
const LOCATIONS := [Vector3(-12,0,0),Vector3(12,0,0),Vector3(0,0,12),Vector3(0,0,-12)]

func _initialize():
	run.call_deferred()

func run():
	assert(Engine.physics_ticks_per_second==HZ)
	if "--profile" in OS.get_cmdline_user_args():
		print("seed,drones,beans_per_minute,mean_us,p99_us,p999_us,max_us,over_16ms,with_mound_us")
		for trial in [42,137,911]:
			for count in [2,3,4]:
				await measure(trial,count,2,true)
		quit()
		return
	print("seed,drones,standby,beans,trips,beans_per_minute,paired_seconds,per_drone,cut_seconds,unfilled_standby_seconds")
	var trials := [42,137,911,2026,617,83]
	if OS.get_cmdline_user_args():
		trials.clear()
		for value in OS.get_cmdline_user_args(): trials.append(int(value))
	for trial in trials:
		for count in [2,3,4]:
			for slots in [1,2]:
				await measure(trial,count,slots)
	print("BENCHMARK COMPLETE")
	quit()

func measure(trial: int, count: int, slots: int, profile := false):
	seed(trial)
	var game = preload("res://table.tscn").instantiate()
	game.minimum_beans = 51000
	game.maximum_beans = 51000
	root.add_child(game)
	await physics_frame
	await physics_frame
	game.coins = 10000
	var drones := []
	var totals := PackedInt32Array()
	totals.resize(count)
	for i in count:
		game.buy_sorter(false,false)
		var m = game.preview_machine
		game.preview_machine = null
		m.position = LOCATIONS[i]
		m.place()
		m.install(true)
		game.machines.append(m)
		m.flyer.flight.rng.seed = trial*10+i
		m.flyer.flight.standby_slots = slots
		drones.append(m.flyer)
	var trips := 0
	var paired := 0
	var beans := 0
	var cutting := 0
	var unfilled := 0
	if profile:
		profile_flights(game,drones,trial)
		game.queue_free()
		await process_frame
		return
	for tick in WARMUP+WINDOW:
		game.advance_fills()
		game.update_mound(1.0/HZ)
		var staged := 0
		var active := false
		var waiting := false
		for i in count:
			var d = drones[i]
			var returning: bool = d.phase==d.PICKUP
			d.step(1.0/HZ)
			if d.flight.predecessor: staged += 1
			if d.flight.stage==d.flight.CUT: active = true
			if d.flight.holding: waiting = true
			if returning and d.phase==d.LAND:
				var load_size: int = d.machine.contents[0].size()
				if tick>=WARMUP:
					beans += load_size
					totals[i] += load_size
					trips += 1
				d.machine.contents[0].clear()
				d.machine.refresh_jar(0)
		assert(staged<=slots)
		if tick>=WARMUP and staged==2: paired += 1
		if tick>=WARMUP and active:
			cutting += 1
			if waiting and staged<slots: unfilled += 1
	print("%d,%d,%d,%d,%d,%.1f,%.2f,%s,%.2f,%.2f" % [trial,count,slots,beans,trips,
		beans*60.0*HZ/WINDOW,float(paired)/HZ,str(totals).replace(", ","/"),float(cutting)/HZ,float(unfilled)/HZ])
	game.queue_free()
	await process_frame

# --headless --fixed-fps 60 --script res://tests/flight_throughput.gd -- --profile
func profile_flights(game, drones: Array, trial: int):
	const WARM := 30*HZ
	const SAMPLE := 120*HZ
	var times := PackedInt64Array()
	var total := 0
	var full := 0
	var beans := 0
	for tick in WARM+SAMPLE:
		var begin := Time.get_ticks_usec()
		game.advance_fills()
		game.update_mound(1.0/HZ)
		var start := Time.get_ticks_usec()
		for d in drones: d.step(1.0/HZ)
		var end := Time.get_ticks_usec()
		if tick>=WARM:
			times.append(end-start)
			total += end-start
			full += end-begin
		for d in drones:
			if d.phase==d.LAND and d.machine.contents[0].size()>0:
				if tick>=WARM: beans += d.machine.contents[0].size()
				d.machine.contents[0].clear()
				d.machine.refresh_jar(0)
	times.sort()
	print("%d,%d,%.1f,%.3f,%d,%d,%d,%d,%.3f" % [trial,drones.size(),beans/2.0,
		float(total)/SAMPLE,times[int(SAMPLE*0.99)],times[int(SAMPLE*0.999)],times[-1],
		SAMPLE-times.bsearch(16667),float(full)/SAMPLE])
