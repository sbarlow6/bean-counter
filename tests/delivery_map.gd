extends SceneTree

func _initialize():
	run.call_deferred()

func mouse(pos: Vector2, button: MouseButton, down := true):
	var e := InputEventMouseButton.new()
	e.position = pos
	e.button_index = button
	e.pressed = down
	root.push_input(e,true)
	if down and button != MOUSE_BUTTON_LEFT:
		mouse(pos,button,false)

func click(pos: Vector2):
	mouse(pos,MOUSE_BUTTON_LEFT)
	mouse(pos,MOUSE_BUTTON_LEFT,false)

func run():
	var game = load("res://table.tscn").instantiate()
	game.minimum_beans = 6000
	game.maximum_beans = 6000
	root.add_child(game)
	game.set_physics_process(false)
	game.coins = 5000
	for i in 2:
		game.buy_sorter(i == 0)
		var m = game.preview_machine
		game.preview_machine = null
		m.position = Vector3(12+i*30,0,12)
		game.machines.append(m)
		m.place()
	var source = game.machines[0]
	game.open_shop(source)
	await process_frame
	click(game.reject_choice.get_global_rect().get_center())
	await process_frame
	var map = game.delivery_map
	assert(map.get_global_rect() == game.upgrades.get_global_rect())
	assert(map.size == Vector2(880,600))
	assert(map.area.size.x > map.area.size.y)
	assert(map.visible and map.selected == 0 and not map.valid(1))
	assert(map.camera.get_world_3d() == game.get_world_3d())
	assert(map.area.grow(-18).has_point(map.screen(2)))
	click(map.global_position+map.screen(2))
	assert(source.reject_receiver == game.machines[1] and map.selected == 2)
	click(map.global_position+map.screen(0))
	assert(source.reject_receiver == null and map.selected == 0)
	var mid = map.global_position+map.area.get_center()
	for i in 20: mouse(mid,MOUSE_BUTTON_WHEEL_DOWN)
	assert(map.camera.size == 2*game.HALF_EDGE and map.center == Vector2.ZERO)
	for i in 20: mouse(mid,MOUSE_BUTTON_WHEEL_UP)
	assert(map.camera.size == 4)
	mouse(mid,MOUSE_BUTTON_LEFT)
	var motion := InputEventMouseMotion.new()
	motion.position = mid+Vector2(200,0)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion,true)
	mouse(motion.position,MOUSE_BUTTON_LEFT,false)
	assert(map.center.x < 0)
	map.frame(Vector2(300,300),10)
	assert(map.center.is_equal_approx(Vector2.ONE*game.HALF_EDGE-map.area.size*5/map.area.size.y))
	click(map.done.get_global_rect().get_center())
	assert(game.shop_panel.visible and not map.visible)
	game.close_shop()
	game.queue_free()
	await process_frame
	print("Delivery map passed")
	quit()
