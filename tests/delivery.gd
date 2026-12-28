extends SceneTree

func _initialize(): call_deferred("run")

func run():
	var game = load("res://table.tscn").instantiate()
	game.minimum_beans = 8000
	game.maximum_beans = 8000
	root.add_child(game)
	await physics_frame
	game.coins = 5000
	game.buy_sorter(true)
	var m = game.preview_machine
	game.preview_machine = null
	m.position = game.centers[1]+Vector3.BACK*8
	m.rotation.y = 0
	m.place()
	m.install(false)
	game.buy_sorter(false)
	var receiver = game.preview_machine
	game.preview_machine = null
	receiver.position = m.position+Vector3.RIGHT*9
	receiver.place()
	var drone = m.rover
	for slot in [1,2]:
		var n := 1000 if slot==1 else 130
		for i in n:
			var b = game.source.back()
			game.take(b)
			b.set_meta("shade",slot-1)
			m.contents[slot].append(b)
		m.refresh_jar(slot)
		for i in n: m.animate_bucket_bean(slot,i,20.0)
		if slot==2: m.reject_receiver = receiver
		var resting := []
		for i in n: resting.append(m.displays[slot].get_instance_transform(i))
		var saw_stream := false
		var shook := false
		var planned_height := 0.0
		var checked_stack := false
		for frame in 1700:
			drone.step(1.0/60)
			if drone.phase==drone.POUR:
				if not planned_height: planned_height = drone.delivery.height
				assert(drone.delivery.height==planned_height)
				if drone.delivery.stage==drone.delivery.TIP:
					assert(is_equal_approx(m.jars[slot].position.y,planned_height))
					if drone.delivery.time>0.5 and not checked_stack:
						for i in n:
							var actual = m.displays[slot].get_instance_transform(i)
							assert(actual.is_equal_approx(resting[i]))
						checked_stack = true
				if drone.delivery.sent>0 and drone.delivery.sent<n: saw_stream = true
				if drone.delivery.stop_time>=3: shook = true
				assert(drone.delivery.sent+m.contents[slot].size()==n)
			if drone.phase==drone.IDLE: break
		print("slot ",slot," remaining ",m.contents[slot].size()," phase ",drone.phase)
		assert(checked_stack and saw_stream and drone.phase==drone.IDLE)
		assert(m.jars[slot].get_parent()==m)
		if slot==1:
			# A streamed delivery pays once for the entire load.
			assert(game.sounds.get_child_count()==1)
			assert(game.sounds.get_child(0).stream.data==game.sounds.coin_clip(200).data)
			assert(is_equal_approx(planned_height,game.sorted_mounds[0].peak+0.87*m.jar_scale+0.72))
			assert(shook and game.piles[0].size()==1000)
			var cue = game.flights[game.piles[0][0]].landing
			assert(cue.spatial and not cue.played)
			assert(cue.clip == game.sounds.landing_cue(1000).clip)
			for bean in game.piles[0]:
				assert(game.flights[bean].landing == cue)
			for j in 150: await physics_frame
			assert(cue.played)
			assert(game.flights.is_empty())
		else:
			assert(not shook and receiver.contents[0].size()==100)
			assert(drone.delivery.landing_cue.played)
			assert(drone.delivery.landing_cue.clip == game.sounds.landing_cue(100).clip)
			assert(m.contents[2].size()==30 and receiver.incoming==0)
			assert(game.visible_beans.size()<=game.COUNT)
	# Process the received beans through the normal hopper and send the
	# resulting standard jar back out while a second transfer tops it up.
	receiver.speed_level = 3
	for j in 2400: receiver.tick(1.0/60)
	assert(receiver.contents[2].size()==40)
	for j in 1600:
		drone.step(1.0/60)
		receiver.tick(1.0/60)
		if drone.phase==drone.IDLE: break
	assert(m.contents[2].is_empty() and receiver.incoming==0)
	assert(drone.delivery.landing_cue.played)
	assert(drone.delivery.landing_cue.clip == game.sounds.landing_cue(30).clip)
	assert(receiver.contents[0].size()+receiver.contents[2].size()==130)
	receiver.install(false)
	for j in 1800:
		receiver.tick(1.0/60)
		if receiver.rover.phase==drone.IDLE: break
	assert(receiver.rover.phase==drone.IDLE)
	assert(game.piles[1].size()>40)
	assert(receiver.rover.delivery.tracks.size()>=game.piles[1].size())
	assert(game.piles[1].size()+receiver.contents[0].size()+receiver.contents[2].size()==130)
	# Let the final simulated delivery's flights and sounds finish before shutdown.
	await create_timer(2.5).timeout
	print("PASS")
	quit()
