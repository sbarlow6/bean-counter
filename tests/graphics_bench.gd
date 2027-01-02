extends SceneTree

const WARMUP := 90
const LEG := 8
const ROUTE := ["front", "between_out", "rear", "away", "away", "rear", "between_in", "front"]
const GAP := PI / 12
const SEED := 812
const TYPES := [preload("res://sorter/machine.tscn"), preload("res://sorter/optical.tscn"), preload("res://sorter/industrial.tscn")]
var game
var tick := 0
var rows := []
var folder: String
var previous_leg := -1
var cancelled := false
var actions
var action_rows := []
var actions_only := "--actions-only" in OS.get_cmdline_user_args()

func _initialize():
	setup.call_deferred()

func setup():
	if DisplayServer.get_name() == "headless" and not actions_only:
		printerr("A graphics display is required.")
		quit(1)
		return
	root.size = Vector2i(1920, 1080)
	folder = "res://.godot/graphics-" + Time.get_datetime_string_from_system().replace(":", "-")
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder)) != OK:
		quit(1)
		return
	print("Benchmark directory: ", ProjectSettings.globalize_path(folder))
	actions = preload("graphics_actions.gd").new()
	new_table()
	var passed: bool = await actions.run(game)
	passed = save_actions(passed)
	if not passed or actions_only:
		quit(0 if passed else 1)
		return
	game.queue_free()
	actions = null
	await game.tree_exited
	await process_frame
	new_table()
	setup_fleet()

func new_table():
	seed(SEED)
	game = preload("res://table.tscn").instantiate()
	game.minimum_beans = 52000
	game.maximum_beans = 52000
	game.frame_monitor.benchmark_frame = capture
	root.add_child(game)
	game.set_process_unhandled_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func setup_fleet():
	for i in 12:
		var m = TYPES[i % 3].instantiate()
		m.input_rng.seed = SEED + i
		if i % 3 == 1: m.target = i % 5
		if i % 3 == 2: m.targets = [i % 5, (i+1) % 5, (i+2) % 5]
		game.add_child(m)
		m.build(game)
		var angle := TAU * i / 12
		m.position = Vector3.BACK.rotated(Vector3.UP, angle) * 33
		m.rotation.y = angle + PI
		m.place()
		game.machines.append(m)
		game.max_out_sorter(m)
	physics_frame.connect(move_camera)
	print("Warming up for ", WARMUP, " simulation seconds")

func move_camera():
	if cancelled: return
	tick += 1
	var seconds := tick / float(Engine.physics_ticks_per_second) - WARMUP
	var leg := floori(seconds / LEG)
	if leg >= ROUTE.size(): return
	# Retrace the same path in reverse to reduce bias from increasing load.
	var u := clampf(seconds / LEG, 0, ROUTE.size())
	u = minf(u, ROUTE.size() - u)
	var radius := lerpf(25, 42, clampf(u - 1, 0, 1))
	var angle := GAP + clampf(u - 1, -1, 0) * TAU / 3 + clampf(u - 2, 0, 1) * PI / 2 - clampf(u - 3, 0, 1) * PI / 2
	game.player = Vector3.BACK.rotated(Vector3.UP, angle) * radius
	game.yaw = angle + (PI if u >= 3 or u < 1 else 0)
	game.pitch = -0.26
	game.update_view()

func capture(us: int, draw_us: int, ticks: int, costs: PackedInt64Array):
	if cancelled: return
	if actions:
		actions.tick += ticks
		if actions.tick > 9000:
			printerr("Action timeout: ",actions.stage)
			quit(1)
			return
	var leg := floori((tick / float(Engine.physics_ticks_per_second) - WARMUP) / LEG)
	if leg < 0 and not actions: return
	if leg >= ROUTE.size():
		cancelled = true
		finish.call_deferred()
		return
	if not actions and leg != previous_leg:
		previous_leg = leg
		print("Leg ", leg+1, ": ", ROUTE[leg])
		# The interval crossing a camera cut belongs to neither view.
		return
	var moving := 0
	var loaded := 0
	for machine in game.machines:
		if machine.rover and machine.rover.phase != machine.rover.IDLE: moving += 1
		if not machine.contents[0].is_empty(): loaded += 1
	var row := [actions.stage if actions else ROUTE[leg], 0 if actions else leg+1, actions.tick if actions else tick, us/1000.0, ticks, max(0,draw_us)/1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		moving, loaded, game.falling.size(), game.flights.size()]
	for cost in costs: row.append(cost/1000.0)
	for cost in game.frame_monitor.sorter_us: row.append(cost/1000.0)
	if actions: action_rows.append(row)
	else: rows.append(row)

func summary(group: Array) -> Dictionary:
	var times := []
	var total := 0.0
	var slow := 0
	var sums := PackedFloat64Array()
	sums.resize(group[0].size())
	for row in group:
		times.append(row[3])
		total += row[3]
		if row[3] > 1000.0/60: slow += 1
		for i in range(4,row.size()): sums[i] += row[i]
	times.sort()
	var n := times.size()
	var result := {"frames":n, "fps":1000*n/total, "over_16_67_pct":100.0*slow/n,
		"median_ms":times[n >> 1], "p95_ms":times[ceili(n*0.95)-1],
		"p99_ms":times[ceili(n*0.99)-1], "max_ms":times.back(),
		"mean_to_post_draw_ms":sums[5]/n, "mean_draw_calls":sums[6]/n,
		"mean_primitives":sums[7]/n, "mean_moving_rovers":sums[8]/n,
		"mean_loaded":sums[9]/n, "ticks":int(sums[4])}
	var phases: Array = game.frame_monitor.PHASES + ["arduino","optical","industrial"]
	for i in phases.size():
		result[phases[i]+"_ms_per_tick"] = sums[12+i]/maxf(1,sums[4])
	return result

func save_actions(passed: bool) -> bool:
	var report := FileAccess.open(folder+"/actions.json",FileAccess.WRITE)
	var groups := export_frames("actions.csv",action_rows)
	if not report or groups.is_empty():
		printerr("Could not save action benchmark")
		return false
	var results := {}
	for view in groups: results[view] = summary(groups[view])
	if DisplayServer.get_name() != "headless":
		passed = passed and root.size == Vector2i(1920,1080)
		for view in ["movement","construction","reject_pour","flight_path"]:
			if not results.has(view) or results[view].mean_draw_calls <= 0:
				printerr("No rendered frames for ",view)
				passed = false
	report.store_string(JSON.stringify({"passed":passed,"checks":actions.checks,
		"details":actions.details,"results":results,"display":DisplayServer.get_name(),
		"size":str(root.size),"seed":SEED,"gpu":RenderingServer.get_video_adapter_name()}, "  "))
	report.close()
	print("Action checks passed: ",passed," ",actions.details)
	return passed

func finish():
	var report := FileAccess.open(folder+"/summary.json", FileAccess.WRITE)
	if not report or rows.is_empty():
		printerr("Could not save benchmark")
		quit(1)
		return
	var groups := export_frames("frames.csv",rows)
	var results := {"all":summary(rows)}
	var valid: bool = root.size == Vector2i(1920, 1080) and groups.size()==5 and results.all.mean_moving_rovers>0 and results.all.mean_loaded>0
	for view in groups:
		results[view] = summary(groups[view])
		if results[view].mean_draw_calls <= 0 or results[view].mean_to_post_draw_ms <= 0: valid = false
	report.store_string(JSON.stringify({"gpu":RenderingServer.get_video_adapter_name(),
		"godot":Engine.get_version_info().string, "size":str(root.size), "seed":SEED,
		"warmup_s":WARMUP, "leg_s":LEG, "fleet":[4,4,4], "valid":valid, "results":results,
		"action_report":"actions.json"}, "  "))
	report.close()
	print("Valid: ", valid, " FPS: ", results.all.fps, " p99 ms: ", results.all.p99_ms)
	quit(0 if valid else 1)

func export_frames(filename: String, samples: Array) -> Dictionary:
	var csv := FileAccess.open(folder+"/"+filename, FileAccess.WRITE)
	if not csv: return {}
	csv.store_line("view,leg,tick,frame_ms,ticks,to_post_draw_ms,draw_calls,primitives,moving_rovers,loaded,falling,flights,fills_ms,mound_ms,machines_ms,workers_ms,player_ui_ms,flights_ms,bodies_ms,arduino_ms,optical_ms,industrial_ms")
	var groups := {}
	for row in samples:
		csv.store_csv_line(PackedStringArray(row))
		if not groups.has(row[0]): groups[row[0]] = []
		groups[row[0]].append(row)
	csv.close()
	return groups
