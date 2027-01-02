extends SceneTree

const WARMUP := 90
const LEG := 8
const ROUTE := ["front", "between_out", "rear", "away", "away", "rear", "between_in", "front"]
const GAP := PI / 12
const SEED := 812
const TYPES := [preload("res://sorter/machine.tscn"), preload("res://sorter/optical.tscn"), preload("res://sorter/industrial.tscn")]
const STILL := ["fixed_front", "fixed_rear", "fixed_rear_optical", "fixed_rear_industrial",
	"fixed_gap", "fixed_away", "fixed_deliveries"]
const EXTRA := ["cpu_render_ms", "gpu_render_ms", "objects", "bean_instances", "physics_active", "video_bytes", "texture_bytes", "buffer_bytes", "static_bytes", "occluders"]
var slow_samples := []
var next_sample := 0
var game
var tick := 0
var rows := []
var folder: String
var previous_leg := -2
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
	Engine.max_fps = 0
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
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
	next_sample = 0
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
	tick = -(LEG + 2) * Engine.physics_ticks_per_second
	physics_frame.connect(move_camera)
	print("Measuring idle fleet before upgrades")

func move_camera():
	if cancelled: return
	tick += 1
	if tick == 0:
		print("Warming up for ", WARMUP, " simulation seconds")
		for machine in game.machines: game.max_out_sorter(machine)
	if tick < 0:
		fixed_camera("fixed_idle")
		return
	var seconds := tick / float(Engine.physics_ticks_per_second) - WARMUP
	var leg := floori(seconds / LEG)
	if leg >= ROUTE.size():
		if leg < ROUTE.size()+STILL.size(): fixed_camera(STILL[leg-ROUTE.size()])
		return
	# Retrace the same path in reverse to reduce bias from increasing load.
	var u := clampf(seconds / LEG, 0, ROUTE.size())
	u = minf(u, ROUTE.size() - u)
	var radius := lerpf(25, 42, clampf(u - 1, 0, 1))
	var angle := GAP + clampf(u - 1, -1, 0) * TAU / 3 + clampf(u - 2, 0, 1) * PI / 2 - clampf(u - 3, 0, 1) * PI / 2
	game.player = Vector3.BACK.rotated(Vector3.UP, angle) * radius
	game.yaw = angle + (PI if u >= 3 or u < 1 else 0)
	game.pitch = -0.26
	game.update_view()

func fixed_camera(view: String):
	var angle := GAP if view == "fixed_gap" else 0.0
	if view == "fixed_rear_optical": angle = TAU/12
	if view == "fixed_rear_industrial": angle = TAU/6
	var radius := 39.0
	if view == "fixed_front": radius = 25.0
	if view == "fixed_deliveries": radius = 47.0
	game.player = Vector3.BACK.rotated(Vector3.UP, angle)*radius
	game.yaw = angle + (PI if view in ["fixed_front","fixed_away"] else 0.0)
	game.pitch = -0.26
	game.update_view()

func sample_render(row: Array):
	var rid := root.get_viewport_rid()
	for ms in [RenderingServer.viewport_get_measured_render_time_cpu(rid),
			RenderingServer.viewport_get_measured_render_time_gpu(rid)]:
		row.append(ms if ms > 0 and is_finite(ms) else null)
	row.append(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	row.append(game.batch.visible_instance_count)
	row.append(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS))
	# Reuse infrequent counters between samples to limit instrumentation cost.
	if Time.get_ticks_msec() >= next_sample:
		next_sample = Time.get_ticks_msec()+1000
		var active := 0
		for node in game.find_children("*","OccluderInstance3D",true,false):
			if node.is_visible_in_tree() and node.occluder: active += 1
		slow_samples = []
		for monitor in [Performance.RENDER_VIDEO_MEM_USED, Performance.RENDER_TEXTURE_MEM_USED,
				Performance.RENDER_BUFFER_MEM_USED, Performance.MEMORY_STATIC]:
			var value := Performance.get_monitor(monitor)
			slow_samples.append(value if value > 0 else null)
		slow_samples.append(active)
	row.append_array(slow_samples)

func capture(us: int, draw_us: int, ticks: int, costs: PackedInt64Array):
	if cancelled: return
	if actions:
		actions.tick += ticks
		if actions.tick > 9000:
			printerr("Action timeout: ",actions.stage)
			quit(1)
			return
	var leg := floori((tick / float(Engine.physics_ticks_per_second) - WARMUP) / LEG)
	if not actions and tick < 0:
		if tick < -LEG*Engine.physics_ticks_per_second: return
		leg = -1
	elif leg < 0 and not actions: return
	if leg >= ROUTE.size()+STILL.size():
		cancelled = true
		finish.call_deferred()
		return
	var view := "fixed_idle"
	if actions: view = actions.stage
	elif leg >= ROUTE.size(): view = STILL[leg-ROUTE.size()]
	elif leg >= 0: view = ROUTE[leg]
	if not actions and leg != previous_leg:
		previous_leg = leg
		print("Leg ", leg+1, ": ", view)
		# The interval crossing a camera cut belongs to neither view.
		return
	var moving := 0
	var loaded := 0
	for machine in game.machines:
		if machine.rover and machine.rover.phase != machine.rover.IDLE: moving += 1
		if not machine.contents[0].is_empty(): loaded += 1
	var row := [view, 0 if actions else leg+1, actions.tick if actions else tick, us/1000.0, ticks, max(0,draw_us)/1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		moving, loaded, game.falling.size(), game.flights.size()]
	for cost in costs: row.append(cost/1000.0)
	for cost in game.frame_monitor.sorter_us: row.append(cost/1000.0)
	sample_render(row)
	if actions: action_rows.append(row)
	else: rows.append(row)

func summary(group: Array) -> Dictionary:
	var times := []
	var total := 0.0
	var slow := 0
	var sums := PackedFloat64Array()
	sums.resize(22)
	for row in group:
		times.append(row[3])
		total += row[3]
		if row[3] > 1000.0/60: slow += 1
		for i in range(4,22): sums[i] += row[i]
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
	result.mean_falling = sums[10]/n
	result.mean_flights = sums[11]/n
	result.peak_flights = group.map(func(r): return r[11]).max()
	for hz in [120,30]:
		result["over_8_33_pct" if hz == 120 else "over_33_33_pct"] = 100.0*times.filter(func(t): return t > 1000.0/hz).size()/n
	for i in EXTRA.size():
		var values := []
		var sum := 0.0
		for row in group:
			var value = row[22+i]
			if value != null:
				values.append(value)
				sum += value
		var name: String = EXTRA[i]
		result["mean_"+name] = sum/values.size() if values else null
		if i < 2:
			values.sort()
			result["p95_"+name] = values[ceili(values.size()*0.95)-1] if values else null
			result[name+"_samples"] = values.size()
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
	var moving := rows.filter(func(r): return r[1] >= 1 and r[1] <= ROUTE.size())
	if moving.is_empty():
		printerr("No moving route samples")
		quit(1)
		return
	var results := {"all":summary(moving)}
	var valid: bool = root.size == Vector2i(1920, 1080) and groups.has("fixed_idle") and results.all.mean_moving_rovers>0 and results.all.mean_loaded>0
	for view in ROUTE + STILL:
		if not groups.has(view): valid = false
	for view in groups:
		results[view] = summary(groups[view])
		if results[view].mean_draw_calls <= 0 or results[view].mean_to_post_draw_ms <= 0: valid = false
	if valid:
		valid = results.fixed_idle.peak_flights == 0 and results.fixed_deliveries.peak_flights > 1
	# Preserve the full fixed view and isolate frames with overlapping bean flights.
	var overlap := rows.filter(func(r): return r[0] == "fixed_deliveries" and r[11] > 1)
	if overlap: results["overlapping_flights"] = summary(overlap)
	report.store_string(JSON.stringify({"gpu":RenderingServer.get_video_adapter_name(),
		"godot":Engine.get_version_info().string, "size":str(root.size), "seed":SEED,
		"warmup_s":WARMUP, "leg_s":LEG, "fleet":[4,4,4], "valid":valid, "results":results,
		"action_report":"actions.json", "schema":2, "cpu":OS.get_processor_name(),
		"renderer":RenderingServer.get_current_rendering_method(), "driver":RenderingServer.get_current_rendering_driver_name(),
		"debug":OS.is_debug_build(), "display":DisplayServer.get_name(), "scale":root.scaling_3d_scale,
		"vsync":DisplayServer.window_get_vsync_mode(), "fps_limit":Engine.max_fps,
		"physics_hz":Engine.physics_ticks_per_second, "beans":game.COUNT, "occlusion":root.use_occlusion_culling,
		"sun_shadows":game.find_children("*","DirectionalLight3D",true,false)[0].shadow_enabled}, "  "))
	report.close()
	print("Valid: ", valid, " FPS: ", results.all.fps, " p99 ms: ", results.all.p99_ms)
	quit(0 if valid else 1)

func export_frames(filename: String, samples: Array) -> Dictionary:
	var csv := FileAccess.open(folder+"/"+filename, FileAccess.WRITE)
	if not csv: return {}
	csv.store_line("view,leg,tick,frame_ms,ticks,to_post_draw_ms,draw_calls,primitives,moving_rovers,loaded,falling,flights,fills_ms,mound_ms,machines_ms,workers_ms,player_ui_ms,flights_ms,bodies_ms,arduino_ms,optical_ms,industrial_ms,"+",".join(EXTRA))
	var groups := {}
	for row in samples:
		csv.store_csv_line(PackedStringArray(row.map(func(v): return "" if v == null else str(v))))
		if not groups.has(row[0]): groups[row[0]] = []
		groups[row[0]].append(row)
	csv.close()
	return groups
