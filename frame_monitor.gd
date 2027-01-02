extends Node

# Measure consecutive idle callbacks with a monotonic clock. Simulation delta
# can be clamped, and several physics ticks can precede a single callback.
const PHASES := ["fills", "mound", "machines", "workers", "player_ui", "flights", "bodies"]
const WINDOW := 5_000_000
const MAX_DETAILS := 12
var output: FileAccess
var last := 0
var drawn := 0
var start := 0
var baseline := 0.0
var samples: Array[int] = []
var spikes := 0
var ticks := 0
var costs := PackedInt64Array()
var checkpoint := 0
var worst := 0
var next_sample := 0
var benchmark_frame: Callable
var sorter_us := PackedInt64Array([0, 0, 0])

func _ready():
	costs.resize(PHASES.size())
	if benchmark_frame.is_valid():
		RenderingServer.frame_post_draw.connect(after_draw)
		return
	var headless := DisplayServer.get_name() == "headless"
	if not OS.is_debug_build() or (headless and not "--profile-frames" in OS.get_cmdline_user_args()):
		set_process(false)
		return
	var path := "res://.godot/frames-test.jsonl" if headless else "user://frames.jsonl"
	output = FileAccess.open(path, FileAccess.WRITE)
	if not output:
		push_warning("Frame log unavailable: %s" % FileAccess.get_open_error())
		set_process(false)
		return
	print("Frame log: ", ProjectSettings.globalize_path(path))
	write({"session": Time.get_datetime_string_from_system(), "beans": get_parent().COUNT})
	output.flush()
	RenderingServer.frame_post_draw.connect(after_draw)

func after_draw():
	drawn = Time.get_ticks_usec()

func begin_tick():
	if output or benchmark_frame.is_valid():
		ticks += 1
		checkpoint = Time.get_ticks_usec()

func mark(index: int):
	if output or benchmark_frame.is_valid():
		var now := Time.get_ticks_usec()
		costs[index] += now - checkpoint
		checkpoint = now

func write(data: Dictionary):
	output.store_line(JSON.stringify(data))

func _process(_delta):
	var now := Time.get_ticks_usec()
	if last and benchmark_frame.is_valid():
		benchmark_frame.call(now - last, drawn - last, ticks, costs)
		sorter_us.fill(0)
	elif last:
		var elapsed := now - last
		samples.append(elapsed)
		if not baseline and samples.size() == 15:
			var warmup := samples.duplicate()
			warmup.sort()
			baseline = warmup[7]
		var detail := false
		if baseline and elapsed >= maxf(12000, baseline * 1.5):
			spikes += 1
			detail = spikes <= MAX_DETAILS or elapsed > worst
		var periodic := now >= next_sample
		if periodic:
			next_sample = now + 250_000
		if detail or periodic:
			record_frame(now, elapsed, periodic, detail)
		worst = maxi(worst, elapsed)
		if now - start >= WINDOW:
			summarize(now)
	else:
		start = now
	last = now
	ticks = 0
	costs.fill(0)

func record_frame(now: int, elapsed: int, periodic: bool, detail: bool):
	var game = get_parent()
	var data := {"periodic": periodic, "spike_detail": detail,
		"player_x": game.player.x, "player_z": game.player.z,
		"yaw": game.yaw, "pitch": game.pitch, "fov": game.camera.fov,
		"falling": game.falling.size(),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"at_ms": now / 1000.0, "frame_ms": elapsed / 1000.0,
		"baseline_ms": baseline / 1000.0, "ticks": ticks,
		"machines": game.machines.size(), "workers": game.workers.size(),
		"active": game.active.size(), "flights": game.flights.size(),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"physics_pairs": Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS)}
	# Use the same footprint as player collision, including long sorters.
	var nearest := INF
	for i in game.machines.size():
		var machine = game.machines[i]
		var local: Vector3 = machine.to_local(game.player)
		var dz := local.z - clampf(local.z, machine.spine_start, machine.spine_end)
		var distance := Vector2(local.x, dz).length()
		if distance < nearest:
			nearest = distance
			data["nearest_sorter"] = i
			data["local_x"] = local.x
			data["local_z"] = local.z
			data["past_start"] = machine.spine_start - local.z
			data["past_end"] = local.z - machine.spine_end
	var remaining := elapsed
	for i in PHASES.size():
		data[PHASES[i] + "_ms"] = costs[i] / 1000.0
		remaining -= costs[i]
	if drawn >= last:
		data["to_post_draw_ms"] = (drawn - last) / 1000.0
		remaining -= drawn - last
	data["other_ms"] = remaining / 1000.0
	write(data)

func summarize(now: int):
	samples.sort()
	baseline = samples[samples.size() >> 1]
	write({"at_ms": now / 1000.0, "frames": samples.size(), "spikes": spikes,
		"median_ms": baseline / 1000.0, "p95_ms": samples[ceili(samples.size()*0.95)-1] / 1000.0,
		"p99_ms": samples[ceili(samples.size()*0.99)-1] / 1000.0, "max_ms": worst / 1000.0})
	output.flush()
	start = now
	samples.clear()
	spikes = 0
	worst = 0

func _exit_tree():
	if output:
		if samples:
			summarize(Time.get_ticks_usec())
		output.close()
