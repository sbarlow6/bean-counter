# Run with --headless -s tests/frame_monitor.gd -- --profile-frames
extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	Engine.max_fps = 30
	var game = preload("res://table.tscn").instantiate()
	root.add_child(game)
	var monitor = game.frame_monitor
	if not monitor.output:
		quit(1)
		return
	var machine = preload("res://sorter/machine.tscn").instantiate()
	game.add_child(machine)
	machine.position = game.player + Vector3.FORWARD * 8
	machine.build(game)
	game.machines.append(machine)
	for i in 35:
		await process_frame
	monitor.begin_tick()
	OS.delay_msec(100)
	monitor.mark(2)
	await process_frame
	await process_frame
	game.free()
	var found := false
	for line in FileAccess.get_file_as_string("res://.godot/frames-test.jsonl").split("\n", false):
		var row = JSON.parse_string(line)
		if row.get("machines_ms", 0) >= 99 and row.frame_ms >= 99 and row.baseline_ms > 25 and row.get("past_end", 0) > 0:
			found = true
	if not found:
		push_error("Missing simulated machine stall")
	quit(0 if found else 1)
