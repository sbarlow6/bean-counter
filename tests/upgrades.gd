extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	for tier in 3:
		var game = load("res://table.tscn").instantiate()
		game.minimum_beans = 4000
		game.maximum_beans = 4000
		root.add_child(game)
		game.set_physics_process(false)
		game.coins = 5000
		game.buy_sorter(tier==1,tier==2)
		var m = game.preview_machine
		game.pitch = -1.0
		game.yaw = 0
		game.player = Vector3(55.5,0,42)
		game.update_preview()
		assert(not m.valid) # The rack fits here, but the dock crosses the margin.
		game.player.x = 44
		game.update_preview()
		assert(m.valid)
		game.preview_machine = null
		m.position = Vector3(12,0,12)
		m.rotation.y = 0
		game.machines.append(m)
		m.place()
		game.open_shop(m)
		game.upgrades.show()
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = game.upgrades.POINTS[2]
		game.upgrades._gui_input(click)
		assert(m.speed_level==0)
		click.position = game.upgrades.POINTS[1]
		game.upgrades._gui_input(click)
		assert(m.speed_level==1)
		await process_frame
		var before = game.coins
		game.purchase(4)
		assert(game.coins==before)
		for action in [0,0,1,2,3,4,5,6,7,8]: game.purchase(action)
		assert(m.speed_level==2 and m.rover.speed_level==2 and m.flyer.speed_level==2)
		for i in 11: assert(game.upgrades.owned(i))
		before = game.coins
		for i in 9: game.purchase(i)
		assert(game.coins==before)
		game.close_shop()
		var k = m.reject_slot if tier else 1
		var original = m.jars[k]
		var top = m.jars[0]
		var single = game.source.back()
		game.take(single)
		single.set_meta("shade",0)
		m.contents[k].append(single)
		m.refresh_jar(k)
		m.detach(k)
		assert(m.labels[k].get_parent()==m and m.stripes[k].get_parent()==m)
		game.carrying = m
		game.player = Vector3(33,0,33)
		game.pitch = -0.4
		game.set_down()
		assert(game.grounded.has(original))
		m.detach(0)
		game.carrying = m
		game.camera.position = m.to_global(m.sockets[k])+Vector3.BACK*5
		game.camera.look_at(m.to_global(m.sockets[k]))
		game.machine_action()
		assert(m.jars[k]==top and m.jars[0]==original and m.away(0))
		game.camera.position = original.position+Vector3.BACK*4
		game.camera.look_at(original.position)
		game.machine_action()
		assert(game.carrying==m and m.taken==0)
		m.dock()
		game.carrying = null
		assert(game.grounded.is_empty())
		assert(m.contents[0]==[single] and m.contents[k].is_empty())
		m.contents[0].clear()
		m.refresh_jar(0)
		game.restore_source_bean(single)
		for i in m.capacity:
			var bean = game.source.back()
			game.take(bean)
			bean.set_meta("shade",0)
			m.contents[1].append(bean)
		m.refresh_jar(1)
		var full = m.jars[1]
		m.rover.step(0.016)
		assert(m.jars[1]!=full and not m.away(1) and m.contents[1].is_empty())
		for frame in 3500:
			m.rover.step(1.0/60)
			if m.rover.phase==0: break
		assert(m.rover.phase==0 and m.rover.cargo.contents[1].is_empty())
		assert(m.rover.position.distance_to(m.to_global(m.dock_position()))<0.05)
		assert(game.piles[0].size()==m.capacity)
		var count = game.source.size()
		for frame in 2500:
			m.flyer.step(1.0/60)
			game.advance_fills()
			assert(not m.away(0) and m.jars[0]==original)
			if m.flyer.phase==0: break
		assert(m.flyer.phase==0 and m.incoming==0 and m.contents[0].size()>0)
		assert(m.contents[0].size()+game.source.size()==count)
		print("Tier ",tier," delivered ",m.contents[0].size())
		game.queue_free()
		await process_frame
	quit()

