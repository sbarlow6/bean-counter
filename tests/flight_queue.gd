extends SceneTree

# Force the short obstruction window independently of rover animation timing.
func _initialize():
	run.call_deferred()

func run():
	seed(42)
	var game = preload("res://table.tscn").instantiate()
	game.minimum_beans = 1200
	game.maximum_beans = 1200
	root.add_child(game)
	await physics_frame
	await physics_frame
	game.set_physics_process(false)
	game.coins = 100000
	var fleet := []
	for i in 4:
		game.buy_sorter(false,false)
		var machine = game.preview_machine
		game.preview_machine = null
		machine.position = Vector3.RIGHT.rotated(Vector3.UP,i*PI/2)*16
		machine.place()
		machine.install(true)
		game.machines.append(machine)
		var d = machine.flyer
		d.flight.rng.seed = 42+i
		d.step(1.0/60)
		fleet.append(d)
	var first = fleet[0]
	var second = fleet[1]
	var third = fleet[2]
	var fourth = fleet[3]
	assert(game.collection_queue==[first,second,third] and fourth.queued)
	assert(not second.flight.has_turn())
	for d in game.collection_queue:
		d.phase = d.PICKUP
		d.flight.attach(d.machine.jars[0])
		d.flight.holding = true
	first.flight.retry_lane = 0.25
	first.flight.hold_age = 0.99
	assert(not second.flight.has_turn())
	first.flight.hold_age = 1.0
	assert(second.flight.has_turn() and not third.flight.has_turn())
	assert(second.flight.choose_site())
	second.flight.holding = false
	assert(first.flight.yielded_once and not third.flight.has_turn())
	assert(game.collection_queue.front()==first and first.flight.has_turn())
	# A canceled reservation is idempotent and the ground queue advances.
	first.release_pickup()
	first.release_pickup()
	fourth.step(1.0/60)
	assert(game.collection_queue==[second,third,fourth] and game.departure_queue.is_empty())
	assert(third.flight.has_turn() and not fourth.flight.has_turn())
	# A distant replacement can climb during a cut, but only after both
	# standby routes are assigned and enough of the cut has elapsed.
	second.flight.stage = second.flight.CUT
	third.flight.predecessor = weakref(second)
	fourth.phase = fourth.PICKUP
	first.machine.position = Vector3.RIGHT*48
	first.speed_level = 0
	second.flight.job.duration = 10.0
	assert(not first.reserve_pickup())
	fourth.flight.predecessor = weakref(third)
	assert(not first.reserve_pickup())
	second.flight.job.elapsed = 10.7
	assert(first.reserve_pickup())
	assert(game.collection_queue==[second,third,fourth,first])
	assert(game.departure_queue.is_empty())
	for d in fleet: d.release_pickup()
	assert(not game.collection_queue and game.reserved_pickup_capacity==0)
	game.queue_free()
	await process_frame
	print("PASS")
	quit()
