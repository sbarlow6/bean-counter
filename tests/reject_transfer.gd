extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	var game = preload("res://table.tscn").instantiate()
	game.minimum_beans = 2000
	game.maximum_beans = 2000
	root.add_child(game)
	var sender = preload("res://sorter/industrial.tscn").instantiate()
	var receiver = preload("res://sorter/optical.tscn").instantiate()
	for sorter in [sender,receiver]:
		game.add_child(sorter)
		sorter.build(game)
		sorter.place()
		sorter.speed_level = 2
	var slot: int = sender.reject_slot
	for i in 1000:
		var bean = game.source.back()
		game.take(bean)
		bean.set_meta("shade",3+i%2)
		sender.contents[slot].append(bean)
	sender.refresh_jar(slot)
	sender.tick(3.0)
	sender.detach(slot)
	game.carrying = sender
	game.start_player_pour(0,receiver)
	var resets := 0
	var frames := 0
	var batch: MultiMesh = receiver.displays[0]
	for frame in 360:
		sender.tick(1.0/60)
		receiver.tick(1.0/60)
		var before := batch.visible_instance_count
		game.advance_player_pour(1.0/60)
		if batch.visible_instance_count>before and before>0:
			frames += 1
			if DisplayServer.get_name()!="headless":
				for i in receiver.hopper.moving:
					if i>=before: continue
					var expected: Transform3D = receiver.hopper.moving[i].current
					if not batch.get_instance_transform(i).is_equal_approx(expected):
						resets += 1
		if not game.player_pour: break
	print("Top-up frames: ",frames,", interrupted poses: ",resets)
	assert(frames>10 and resets==0)
	assert(not game.player_pour and sender.contents[slot].is_empty())
	assert(receiver.contents[0].size()+receiver.contents[2].size()==1000)
	assert(receiver.incoming==0 and receiver.contents[2].size()>0)
	print("Industrial reject transfer passed")
	quit()
