extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	var game = preload("res://table.tscn").instantiate()
	game.minimum_beans = 2000
	game.maximum_beans = 2000
	root.add_child(game)
	await physics_frame
	var fleet := []
	for side in [-1,1]:
		var m = preload("res://sorter/industrial.tscn").instantiate()
		game.add_child(m)
		m.build(game)
		m.position = Vector3(20*side,0,35)
		m.place()
		m.install(false)
		game.machines.append(m)
		fleet.append(m.rover)
	var a = fleet[0]
	var b = fleet[1]
	for hz in [30,60,120]:
		for mode in ["head-on","crossing","corner","dock","contact","following","cart","gap"]:
			for r in fleet:
				r.motor.stop()
				r.phase = r.RETURN
				r.retry = 0
			a.position = Vector3(-9,0,35)
			b.position = Vector3(9,0,35)
			a.base = b.position
			b.base = a.position
			a.motor.yaw = 0
			b.motor.yaw = PI
			if mode=="following":
				b.position.x = -6
				b.base.x = 12
				b.motor.yaw = 0
				a.speed_level = 2
			if mode=="cart":
				game.workers.append({"cart":{"position":Vector3(0,0,29)},"phase":0})
			if mode=="gap":
				for z in [32.5,37.5]:
					game.grounded[{"position":Vector3(0,0,z),"scale":Vector3.ONE*2}] = true
			if mode=="crossing":
				b.position = Vector3(0,0,26)
				b.base = Vector3(0,0,44)
				b.motor.yaw = PI/2
			if mode=="contact":
				a.position.x = -0.92
				b.position.x = 0.92
				for r in fleet:
					r.retry = 2
					r.path = PackedVector2Array([r.flat(r.base)])
					r.motor.speed = 4
			if mode=="corner":
				a.position.x = -29
				b.phase = b.LOWER
				a.base = Vector3(-10,0,35)
			if mode=="dock":
				b.position = a.base
				b.phase = b.LOWER
			var bumped := false
			for f in 18*hz:
				if mode=="cart": game.workers[0].cart.position.z = minf(43,29+3.0*f/hz)
				if mode=="dock" and f==5*hz:
					assert(a.phase==a.RETURN)
					b.position.z += 5
				for r in fleet:
					if r.phase!=r.RETURN: continue
					var before: Vector2 = r.flat(r.position)
					var yaw: float = r.motor.yaw
					r.drive(1.0/hz)
					if r.motor.state==r.motor.BUMP: bumped = true
					assert(absf(angle_difference(yaw,r.motor.yaw))<=5.01/hz)
					assert(game.rover_map.clear_segment(before,r.flat(r.position),game.rover_map.solids))
				assert(a.position.distance_to(b.position)>1.75)
				if a.phase==a.LOWER and b.phase==b.LOWER: break
			game.workers.clear()
			game.grounded.clear()
			a.speed_level = 0
			print(mode," ",hz," ",a.position," ",b.position," bump ",bumped)
			assert(a.phase==a.LOWER and b.phase==b.LOWER)
			if mode=="contact": assert(bumped)
	print("PASS")
	quit()
