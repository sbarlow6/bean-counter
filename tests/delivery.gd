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
		if slot==2:
			m.reject_receiver = receiver
			m.deliver_when_idle = false
			m.reject_percent = 14
			drone.step(1.2)
			assert(drone.phase==drone.IDLE and receiver.incoming==0)
			m.deliver_when_idle = true
			assert(drone.select_output(0.9)==-1)
			assert(drone.select_output(0.11)==2)
			var input = game.source.back()
			game.take(input)
			input.set_meta("shade",m.target)
			m.contents[0].append(input)
			m.refresh_jar(0)
			drone.step(1.2)
			assert(drone.phase==drone.IDLE)
			# A missing output stalls the next bean. Docking it clears the timer.
			m.detach(1)
			drone.step(0.75)
			assert(drone.phase==drone.IDLE)
			m.dock()
			drone.step(0.5)
			assert(drone.phase==drone.IDLE)
			m.detach(1)
			drone.step(0.5)
			assert(drone.phase==drone.IDLE)
			m.dock()
			m.reject_percent = 13
			# A 100-bean input needs ten open slots before dispatch.
			receiver.contents[0].resize(91)
			drone.step(1.0/60)
			assert(drone.phase==drone.IDLE and receiver.incoming==0 and not m.draining)
			receiver.contents[0].resize(90)
			for frame in 179: drone.step(1.0/60)
			assert(drone.phase==drone.IDLE and receiver.incoming==0)
			drone.step(1.0/60)
			assert(drone.slot==2 and receiver.incoming==1)
			receiver.contents[0].clear()
			m.contents[0].clear()
			m.refresh_jar(0)
			game.restore_source_bean(input)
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
			if drone.phase==drone.IDLE and checked_stack: break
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
	receiver.speed_level = 2
	for j in 2400: receiver.tick(1.0/60)
	assert(receiver.contents[2].size()==40)
	m.reject_percent = 3
	for j in 1600:
		drone.step(1.0/60)
		receiver.tick(1.0/60)
		if drone.phase==drone.IDLE and m.contents[2].is_empty(): break
	assert(m.contents[2].is_empty() and receiver.incoming==0)
	assert(drone.delivery.landing_cue.played)
	assert(drone.delivery.landing_cue.clip == game.sounds.landing_cue(30).clip)
	assert(receiver.contents[0].size()+receiver.contents[2].size()==130)
	receiver.install(false)
	receiver.output_percent = 60
	receiver.deliver_when_idle = false
	# Pick up exactly at the configured threshold with input still waiting.
	for j in 5400:
		receiver.tick(1.0/60)
		if receiver.rover.phase==drone.IDLE and game.piles[1]: break
	assert(receiver.rover.phase==drone.IDLE)
	assert(game.piles[1].size()==60)
	assert(receiver.rover.delivery.tracks.size()>=game.piles[1].size())
	assert(game.piles[1].size()+receiver.contents[0].size()+receiver.contents[2].size()==130)
	m.reject_receiver = null
	var total = game.source.size()
	var balance = game.coins
	var returned := []
	for i in m.capacity:
		var bean = game.source.back()
		game.take(bean)
		game.conceal(bean)
		returned.append(bean)
		m.contents[2].append(bean)
	m.refresh_jar(2)
	var streaming := false
	for frame in 2400:
		drone.step(1.0/60)
		game.update_mound(1.0/60)
		if drone.phase==drone.POUR and drone.delivery.transit and game.source.size()>total-m.capacity:
			streaming = true
		if drone.phase==drone.IDLE and m.contents[2].is_empty(): break
	assert(streaming and drone.phase==drone.IDLE and m.contents[2].is_empty())
	assert(drone.delivery.landing_cue.played)
	for frame in 120: game.update_mound(1.0/60)
	assert(game.source.size()==total and game.coins==balance)
	for bean in returned:
		assert(game.source[bean.index]==bean and game.occupancy[bean.site]==bean)
		assert(bean.position.is_equal_approx(game.slots[bean.site]))
	# A held standard jar should keep its original destination while turning.
	for i in 25:
		var bean = game.source.back()
		game.take(bean)
		bean.set_meta("shade",3)
		receiver.contents[4].append(bean)
		receiver.refresh_jar(4)
		receiver.animate_drop(4,1.0)
	receiver.detach(4)
	if receiver.pending_take >= 0:
		receiver.tick(receiver.remaining_time())
	assert(receiver.taken==4 and receiver.hopper.exits.is_empty())
	game.carrying = receiver
	game.player = game.centers[4]
	game.update_view()
	var held_pose = receiver.jars[4].transform
	assert(game.machine_action() and game.player_pour)
	var pour = game.player_pour
	var saw_partial := false
	for frame in 300:
		game.advance_player_pour(1.0/60)
		if not game.player_pour: break
		if not saw_partial and pour.sent>0 and pour.sent<25:
			saw_partial = true
			assert(not receiver.jars[4].transform.is_equal_approx(held_pose))
			var world_pose: Transform3D = receiver.jars[4].global_transform
			var rim := world_pose*Vector3(0,0.71,0.34)
			assert((rim-game.centers[4]).slide(Vector3.UP).length()<0.001)
			game.yaw += 0.5
			game.update_view()
			assert(receiver.jars[4].global_transform.is_equal_approx(world_pose))
			assert(game.machine_action() and game.player_pour==pour)
	assert(saw_partial and not game.player_pour and receiver.contents[4].is_empty())
	assert(receiver.jars[4].transform.is_equal_approx(held_pose))
	assert(not receiver.jars[4].top_level)
	assert(game.piles[3].size()==25 and game.coins==balance+5)
	receiver.dock()
	var optical = preload("res://sorter/optical.tscn").instantiate()
	game.add_child(optical)
	optical.build(game)
	optical.place()
	optical.speed_level = 2
	for i in 1200:
		var bean = game.source.back()
		game.take(bean)
		if i<900: optical.contents[0].append(bean)
		else: m.contents[2].append(bean)
	optical.refresh_jar(0)
	m.refresh_jar(2)
	m.detach(2)
	game.carrying = m
	game.start_player_pour(0,optical)
	var topped_off := false
	for frame in 360:
		optical.tick(1.0/60)
		game.advance_player_pour(1.0/60)
		# At 30 beans/sec every second tick must deliver, even during recovery.
		assert(optical.contents[1].size()+optical.contents[2].size()==floori((frame+1)/2.0))
		var airborne: int = game.player_pour.transit.size() if game.player_pour else 0
		assert(optical.contents[0].size()+airborne<=1000)
		if optical.contents[0].size()+airborne==1000: topped_off = true
		if not game.player_pour: break
	var processed: int = optical.contents[1].size()+optical.contents[2].size()
	assert(not game.player_pour and topped_off)
	assert(processed+m.contents[2].size()+optical.contents[0].size()==1200)
	for frame in 6: optical.tick(1.0/60)
	assert(optical.contents[1].size()+optical.contents[2].size()==processed+3)
	m.dock()
	game.carrying = null
	m.reject_receiver = receiver
	receiver.contents[0].resize(91)
	drone.equipped = true
	for remaining in [0,25]:
		while m.contents[2].size() < m.capacity:
			var reject = game.source.back()
			game.take(reject)
			reject.set_meta("shade",1)
			m.contents[2].append(reject)
		m.refresh_jar(2)
		var full = m.jars[2]
		for frame in 90: drone.step(1.0/60)
		assert(drone.phase==drone.IDLE and receiver.incoming==0)
		assert(drone.cargo.jars[1]==full and drone.cargo.contents[1].size()==m.capacity)
		assert(not m.away(2) and m.contents[2].size()==remaining)
		if remaining==0:
			# Simulate a partial pour and return with 25 rejects.
			while drone.cargo.contents[1].size()>25:
				game.restore_source_bean(drone.cargo.contents[1].pop_back())
			drone.cargo.refresh_jar(1)
			# Space opens during the cooldown. Swap before the next attempt.
			receiver.contents[0].resize(90)
	var next_reject = game.source.back()
	game.take(next_reject)
	next_reject.set_meta("shade",1)
	m.contents[0].append(next_reject)
	m.refresh_jar(0)
	receiver.contents[0].resize(91)
	for frame in 90: m.tick(1.0/60)
	assert(m.contents[2].size()==26 and drone.phase==drone.IDLE)
	receiver.contents[0].resize(90)
	for frame in 90: drone.step(1.0/60)
	assert(drone.phase==drone.IDLE and receiver.incoming==0)
	drone.step(1.0/60)
	assert(drone.phase==drone.OUTBOUND and receiver.incoming==1)
	# Let the final simulated delivery's flights and sounds finish before shutdown.
	await create_timer(2.5).timeout
	print("PASS")
	quit()
