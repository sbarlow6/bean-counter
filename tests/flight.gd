extends SceneTree

func _initialize():
	call_deferred("run")

func run():
	for scenario in [[1,50000],[2,50000],[3,50000],[1,1]]:
		var tier = scenario[0]
		var count = scenario[1]
		var game = load("res://table.tscn").instantiate()
		seed(42)
		game.minimum_beans = count
		game.maximum_beans = count
		root.add_child(game)
		await physics_frame
		await physics_frame
		game.coins = 1000
		game.buy_sorter(tier==2,tier==3)
		var m = game.preview_machine
		game.preview_machine = null
		m.position = Vector3(6,0,10)
		m.rotation.y = 1.2
		m.place()
		assert(not m.has_node("LandingPad"))
		m.install(true)
		assert(m.get_node("LandingPad").is_visible_in_tree())
		assert(m.landing_pad.slide(Vector3.UP)==m.dock_position())
		assert(m.scoop_socket.x==m.landing_pad.x and m.scoop_socket.z<m.landing_pad.z)
		assert(is_equal_approx(m.scoop_socket.y,m.sockets[0].y))
		var drone = m.flyer
		var jar = m.jars[0]
		var stages := {}
		var pulled := false
		for frame in 1400:
			drone.step(1.0/60)
			if game.fills.has(m):
				var job = game.fills[m]
				if job.elapsed == 0:
					var start: Vector3 = job.bucket_pose(0).origin
					assert(start.dot(job.contact.basis.z)>drone.flight.site.dot(job.contact.basis.z))
					assert((drone.position-start).slide(Vector3.UP).length()<0.06)
					assert((jar.position-start).slide(Vector3.UP).length()<0.06)
				var t = (job.elapsed-job.REACH)/job.duration
				if t>0.35 and t<0.65:
					var rim = jar.position+jar.basis.y*0.65
					var lead = (rim-drone.position).dot(job.contact.basis.z)
					assert(lead>0.15)
					pulled = true
				if t>=1:
					assert(jar.position.y>job.bucket_pose(0).origin.y)
			var stage = drone.flight.stage
			stages[stage] = true
			if drone.phase==drone.IDLE: break
			await physics_frame
		assert(drone.position==m.to_global(m.landing_pad))
		assert(pulled and stages.size()==9 and not m.away(0))
		print("Returned ",m.contents[0].size()," of ",mini(count,m.input_capacity))
		assert(m.contents[0].size()>0 and m.contents[0].size()<=m.input_capacity)
		assert(m.contents[0].size()+game.source.size()==count)
		assert(is_equal_approx(jar.scale.x,m.input_scale))
		assert(jar.position==m.sockets[0] and not jar.top_level)
		game.queue_free()
		await process_frame
	print("PASS")
	quit()
