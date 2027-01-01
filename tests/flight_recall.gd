extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	for equipped in [false,true]:
		var game = preload("res://table.tscn").instantiate()
		game.minimum_beans = 45
		game.maximum_beans = 45
		root.add_child(game)
		await physics_frame
		await physics_frame
		game.coins = 10000
		game.buy_sorter(false,false)
		var m = game.preview_machine
		game.preview_machine = null
		m.position = Vector3(12,0,0)
		m.place()
		m.install(true)
		game.machines.append(m)
		var d = m.flyer
		d.equipped = equipped
		d.flight.rng.seed = 42
		for stage in [-1,d.flight.CLIMB,d.flight.CROSS,d.flight.APPROACH,d.flight.PAY_OUT]:
			var taken := []
			for tick in 1800:
				d.step(1.0/60)
				assert(not game.fills.has(d.flight.machine))
				if taken and d.phase==d.IDLE: break
				if taken: continue
				var ready: bool = d.phase==d.TAKEOFF if stage==-1 else d.phase==d.PICKUP and d.flight.stage==stage
				if not ready: continue
				if stage==d.flight.PAY_OUT and d.flight.length<3.0: continue
				assert(game.reserved_pickup_capacity==m.input_capacity)
				while game.source:
					var bean = game.source.back()
					game.take(bean)
					taken.append(bean)
			assert(taken.size()==45 and d.phase==d.IDLE)
			assert(m.incoming==0 and not m.away(0) and game.reserved_pickup_capacity==0)
			assert(d.position==m.to_global(m.landing_pad))
			for bean in taken: game.restore_source_bean(bean)
			for tick in 60: game.update_mound(1.0/60)
		game.queue_free()
		await process_frame
	print("PASS")
	quit()
