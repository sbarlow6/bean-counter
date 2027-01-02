extends SceneTree

func _initialize():
	run.call_deferred()

func key(code: Key):
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	root.push_input(event)

func run():
	var game = load("res://table.tscn").instantiate()
	game.minimum_beans = 6000
	game.maximum_beans = 6000
	root.add_child(game)
	await physics_frame
	key(KEY_TAB)
	assert(game.store.visible)
	assert(game.upgrade.disabled and game.pan_button.disabled and game.sorter_button.disabled)
	game.coins = 5000
	game.refresh()
	for i in 3:
		assert(not game.upgrade.disabled and not game.pan_button.disabled)
		game.upgrade.pressed.emit()
		game.pan_button.pressed.emit()
		assert(game.capacity == 2+i and game.pan.capacity == 30+i*10)
		game.pan.center_slot(game.pan.capacity-1)
	assert(game.coins == 4808)
	for button in [game.upgrade,game.pan_button]:
		assert(button.disabled and button.text.ends_with("MAX"))
	key(KEY_TAB)
	assert(not game.store.visible)
	key(KEY_1)
	assert(not game.pan.visible)
	key(KEY_2)
	assert(game.pan.visible)
	for code in [KEY_G,KEY_P,KEY_B,KEY_I,KEY_O,KEY_H]:
		key(code)
	assert(game.coins == 4808 and not game.preview_machine and game.pan.visible)
	var prices = [game.sorter_price,game.optical_price,game.industrial_price]
	for button in [game.sorter_button,game.optical_button,game.industrial_button]:
		var before = game.coins
		key(KEY_TAB)
		button.pressed.emit()
		assert(not game.store.visible and game.preview_machine and game.coins == before)
		game.preview_machine.set_valid(false)
		game.machine_action()
		key(KEY_ESCAPE)
		assert(not game.preview_machine and game.coins == before)
		key(KEY_TAB)
		button.pressed.emit()
		game.preview_machine.set_valid(true)
		game.machine_action()
		assert(game.coins == before-prices.pop_front() and not game.preview_machine)
	print("Shop checks passed")
	quit()
