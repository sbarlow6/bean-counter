extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	await check_pour(PI)
	await check_pour(1.25)
	print("PASS")
	quit()

func check_pour(angle: float):
	var game = preload("res://table.tscn").instantiate()
	game.minimum_beans = 8000
	game.maximum_beans = 8000
	root.add_child(game)
	await physics_frame
	var rovers := []
	for side in [-1,1]:
		var m = preload("res://sorter/industrial.tscn").instantiate()
		game.add_child(m)
		m.build(game)
		m.position = Vector3(side*12,0,0)
		m.place()
		m.install(false)
		game.machines.append(m)
		var rover = m.rover
		rovers.append(rover)
		rover.slot = m.reject_slot
		for i in 100:
			var bean = game.source.back()
			game.take(bean)
			game.conceal(bean)
			m.contents[rover.slot].append(bean)
		m.refresh_jar(rover.slot)
		var jar = m.jars[rover.slot]
		jar.reparent(rover)
		jar.position = Vector3.UP*(0.65+0.69*m.jar_scale)
		rover.position = Vector3.RIGHT*side*(game.radii[0]+1.5)
		rover.phase = rover.OUTBOUND
	var a = rovers[0]
	var b = rovers[1]
	a.step(1.0/60)
	assert(a.phase==a.POUR and a.delivery.target.x<0)
	b.position = a.position.rotated(Vector3.UP,angle)
	b.step(1.0/60)
	assert(b.phase==b.POUR)
	assert(b.delivery.source_offset.length()>0)
	if angle<PI:
		assert(b.delivery.source_offset.normalized().dot(b.position.normalized())<0.99)
	for frame in 1200:
		for rover in rovers:
			if rover.phase==rover.POUR: rover.step(1.0/60)
		game.update_mound(1.0/60)
		var gap = a.delivery.jar.global_position.distance_to(b.delivery.jar.global_position)
		assert(gap>0.86*(a.delivery.size+b.delivery.size))
		if a.phase==a.RETURN and b.phase==b.RETURN: break
	assert(a.phase==a.RETURN and b.phase==b.RETURN)
	assert(game.source.size()==8000)
	game.queue_free()
	await process_frame
