extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	for count in [1,6,12]:
		seed(812)
		var game = preload("res://table.tscn").instantiate()
		game.minimum_beans = 8000
		game.maximum_beans = 8000
		root.add_child(game)
		await physics_frame
		game.player = Vector3(0,0,12)
		var fleet := []
		var last := []
		var loaded := 0
		for i in count:
			var m = preload("res://sorter/industrial.tscn").instantiate()
			game.add_child(m)
			m.build(game)
			m.position = Vector3.BACK.rotated(Vector3.UP,TAU*i/count)*33
			m.place()
			m.install(false)
			game.machines.append(m)
			m.reject_percent = 1
			fleet.append(m.rover)
			last.append(0)
		var samples := []
		var total := 0
		var trips := 0
		var stalled := {}
		var overdue := {}
		var longest := 0
		var waiting := 0
		for frame in 7200:
			game.player.x = 9*sin(frame/120.0)
			for r in fleet:
				var m = r.machine
				if r.phase == r.IDLE and m.contents[m.reject_slot].is_empty():
					for j in 40:
						var b = game.source.back()
						game.take(b)
						game.conceal(b)
						m.contents[m.reject_slot].append(b)
						loaded += 1
					m.refresh_jar(m.reject_slot)
			var start := Time.get_ticks_usec()
			for r in fleet: r.step(1.0/60)
			var elapsed := Time.get_ticks_usec()-start
			total += elapsed
			samples.append(elapsed)
			for i in count:
				var r = fleet[i]
				if r.phase == r.IDLE: trips += 1
				if r.phase != r.OUTBOUND and r.phase != r.RETURN:
					last[i] = frame
					overdue.erase(i)
				longest = maxi(longest,frame-last[i])
				if r.phase==r.OUTBOUND and r.position.length()<=game.radii[0]+1.7: waiting += 1
				if frame-last[i]==1501:
					print("delay ",i," ",frame," ",r.position," reach ",game.radii[0]+1.7," path ",r.path.slice(0,2))
					stalled[i] = r.phase
					overdue[i] = r.phase
			game.update_mound(1.0/60)
		var accounted: int = game.source.size()
		for r in fleet:
			accounted += r.machine.contents[r.machine.reject_slot].size()+r.delivery.transit.size()
		assert(accounted==8000)
		samples.sort()
		print("longest_s ",longest/60.0," lane_wait_s ",waiting/60.0," unresolved ",overdue)
		print("fleet ",count," beans ",loaded+game.source.size()-8000," trips ",trips," stalled ",stalled," mean_us ",total/7200.0," p95 ",samples[6840]," p99 ",samples[7128])
		game.free()
	quit()
