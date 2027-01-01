extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	var key := InputEventKey.new()
	key.physical_keycode = KEY_M
	key.pressed = true
	for tier in 3:
		var game = load("res://table.tscn").instantiate()
		game.minimum_beans = 6000
		game.maximum_beans = 6000
		root.add_child(game)
		game.coins = 5000
		game.buy_sorter(tier==1,tier==2)
		var m = game.preview_machine
		game._unhandled_input(key)
		assert(m.speed_level==0)
		m.set_valid(true)
		game.machine_action()
		var deadline = game.sorter_cheat_until
		assert(deadline > Time.get_ticks_msec() + 900)
		game.sorter_cheat_until -= 1001
		game._unhandled_input(key)
		assert(m.speed_level==0 and not m.rover and not m.flyer)
		game.sorter_cheat_until = deadline
		var before = game.coins
		game._unhandled_input(key)
		game.open_shop(m)
		for i in 11: assert(game.upgrades.owned(i))
		assert(game.coins==before)
		game.queue_free()
		await process_frame
		print("Cheat passed for tier ",tier)
	quit()
