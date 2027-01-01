extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	print("seed,sorted120,last_pickup_s,sorted_s,mean_us,p99_us,max_us,late")
	for trial in [42,137,911]:
		seed(trial)
		var game = preload("res://table.tscn").instantiate()
		game.minimum_beans = 721
		game.maximum_beans = 721
		root.add_child(game)
		await physics_frame
		await physics_frame
		game.coins = 100000
		for i in 8:
			game.buy_sorter(false,false)
			var m = game.preview_machine
			game.preview_machine = null
			m.position = Vector3.RIGHT.rotated(Vector3.UP,i*PI/4)*16
			m.input_rng.seed = trial*100+i
			m.place()
			m.install(true)
			game.machines.append(m)
			m.flyer.flight.rng.seed = trial*10+i
			m.flyer.equipped = i%2==1
			m.flyer.speed_level = i%3
			m.speed_level = 2
		var times := PackedInt64Array()
		var total := 0
		var sorted120 := 0
		var last := 0
		await process_frame
		var start := Time.get_ticks_usec()
		for frame in 18000:
			await process_frame
			var now := Time.get_ticks_usec()
			times.append(now-start)
			total += now-start
			start = now
			if game.source: last = frame+1
			if (frame+1)%60: continue
			var sorted := 0
			for m in game.machines:
				for i in range(1,m.contents.size()): sorted += m.contents[i].size()
			if frame==7199: sorted120 = sorted
			if sorted==721:
				if frame<7199: sorted120 = sorted
				break
			if frame==17999:
				push_error("Timeout at %d sorted" % sorted)
				quit(1)
				return
		times.sort()
		print("%d,%d,%.2f,%.2f,%.2f,%d,%d,%d" % [trial,sorted120,last/60.0,times.size()/60.0,float(total)/times.size(),times[int(times.size()*0.99)],times[-1],times.size()-times.bsearch(16667)])
		game.queue_free()
		await process_frame
	quit()
