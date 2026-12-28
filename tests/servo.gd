extends SceneTree

const Table = preload("res://table.gd")

func _initialize():
	run.call_deferred()

func run():
	var game := Table.new()
	game.minimum_beans = 1000
	game.maximum_beans = 1000
	root.add_child(game)
	var machine := preload("res://sorter/machine.tscn").instantiate() as Table.Machine
	game.add_child(machine)
	machine.build(game)
	machine.place()
	for level in 4:
		machine.speed_level = level
		var duration: float = [0.99, 0.66, 0.495, 0.33][level]
		var shade := 0 if level % 2 == 0 else 4
		for bean in game.beans.slice(level * 2, level * 2 + 2):
			bean.set_meta("shade", shade)
			machine.contents[0].append(bean)
		machine.refresh_jar(0)
		var start := machine.chute.rotation.y
		machine.tick(0.05)
		var servo := machine.servo
		assert(servo.playing and servo.get_parent() == machine.chute)
		assert(is_equal_approx(start, machine.chute.rotation.y) == (level == 0))
		machine.tick(0.02)
		assert(not is_equal_approx(start, machine.chute.rotation.y))
		machine.tick(duration * 0.5 - 0.07)
		assert(is_equal_approx(servo.stream.get_length() / servo.pitch_scale, duration))
		var midway := machine.chute.rotation.y
		assert(not is_equal_approx(start, midway))
		await physics_frame
		await physics_frame
		machine.detach(shade + 1)
		machine.tick(0.1)
		assert(servo.stream_paused and machine.chute.rotation.y == midway)
		machine.dock()
		machine.tick(duration * 0.5 + 0.00001)
		assert(not servo.playing and not is_equal_approx(midway, machine.chute.rotation.y))
		machine.tick(machine.INTERVALS[level] - machine.elapsed)
		machine.tick(0.01)
		assert(not servo.playing)
		machine.tick(machine.INTERVALS[level] - machine.elapsed)
		assert(machine.contents[0].is_empty())
	await create_timer(0.25).timeout
	print("Servo timing passed")
	quit()
