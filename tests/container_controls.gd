extends SceneTree

var game
var rack

func _initialize():
	run.call_deferred()

func aim(point: Vector3):
	var delta: Vector3 = point-game.camera.position
	game.pitch = asin(delta.normalized().y)
	game.yaw = atan2(-delta.x,-delta.z)
	game.update_view()

func face_slot(slot: int):
	var point: Vector3 = rack.to_global(rack.sockets[slot])
	game.player = point.slide(Vector3.UP)+Vector3.BACK*4
	game.update_view()
	aim(point)

func scoop(owner, slot: int):
	game.player = Vector3(0,0,4)
	game.pitch = -0.95
	game.yaw = 0
	game.update_view()
	game.primary_action()
	assert(game.fills.has(owner))
	for frame in 150:
		await physics_frame
		if not game.fills.has(owner): break
	assert(not game.fills.has(owner))
	assert(owner.contents[slot].size()>1 and owner.contents[slot].size()<=owner.limit(slot))
	assert(owner.load_color(slot)==0)
	assert(owner.contents[slot].size()+game.source.size()==game.COUNT)

func pour():
	game.primary_action()
	assert(game.player_pour)
	for frame in 420:
		game.advance_player_pour(1.0/60)
		if not game.player_pour: return
	assert(false)

func run():
	seed(42)
	for tier in 3:
		game = preload("res://table.tscn").instantiate()
		game.minimum_beans = 12000
		game.maximum_beans = 12000
		root.add_child(game)
		await physics_frame
		game.coins = 5000
		game.buy_sorter(tier==1,tier==2)
		rack = game.preview_machine
		game.preview_machine = null
		rack.position = Vector3(0,0,30)
		rack.rotation.y = 0
		game.machines.append(rack)
		rack.place()
		for slot in [0,1,rack.contents.size()-1]:
			game.begin_grab(rack,slot)
			await scoop(rack,slot)
			var amount: int = rack.contents[slot].size()
			if slot == 1:
				face_slot(slot)
				game.primary_action()
				assert(game.carrying==rack and rack.taken==slot)
				assert(game.mixed_warning.text=="mixed beans not allowed" and game.mixed_warning.is_visible_in_tree())
				assert(rack.contents[slot].size()==amount)
				face_slot(0)
				pour()
				assert(rack.contents[slot].is_empty() and rack.contents[0].size()==amount)
				game.attach_container(rack,slot)
				game.begin_grab(rack,0)
			game.player = Vector3(0,0,4)
			game.update_view()
			aim(Vector3.ZERO)
			pour()
			assert(game.source.size()==game.COUNT)
			game.attach_container(rack,rack.taken)
			assert(not game.carrying)
			print("Tier ",tier," slot ",slot," passed with ",amount," beans")
			for frame in 30: await physics_frame
		if tier==1:
			game.buy_spare()
			await scoop(game.carrying,0)
			pour()
			assert(game.source.size()==game.COUNT)
			print("Spare scoop passed")
		game.queue_free()
		await process_frame
	print("Container controls passed")
	quit()
