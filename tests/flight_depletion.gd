extends SceneTree

# Headless comparison of two dispatch policies without changing production flights.
const HZ := 60
const DT := 1.0/HZ
const POSITIONS := [Vector3(-12,0,0),Vector3(12,0,0),Vector3(0,0,12),Vector3(0,0,-12)]
var completed := 0

# Only the comparison group bypasses production dispatch.
class GraceDrone extends "res://sorter/drone.gd":
	func reserve_pickup() -> bool:
		return true

class Policy:
	var predictive: bool
	var grace := {}
	var launches := 0
	var cancellations := 0
	var resumed := 0
	var cuts := 0

	func step(d, remaining: int):
		var f = d.flight
		var idle: bool = d.phase==d.IDLE
		var taking: bool = d.phase==d.PICKUP
		var cutting: bool = taking and f.stage==f.CUT
		if remaining==0 and taking and f.stage<f.CUT and not predictive:
			if not grace.has(d): grace[d] = [0,d.position]
			var hold = grace[d]
			hold[0] += 1
			if hold[0]<=2*HZ:
				f.steer(hold[1],DT)
				f.suspend_load(DT,f.mount_offset().y)
				f.draw_line()
				return
			grace.erase(d)
		if remaining==0 and (d.phase==d.TAKEOFF or (taking and f.stage<f.CUT)):
			cancellations += 1
		d.step(DT)
		if idle and d.phase==d.TAKEOFF: launches += 1
		if taking and not cutting and f.stage==f.CUT:
			assert(remaining>0)
			cuts += 1

	func resume_group():
		# Drop every stale reservation before the first drone replans.
		for d in grace:
			var f = d.flight
			resumed += 1
			f.route.clear()
			f.approach_route.clear()
			f.predecessor = null
			f.holding = false
			f.at_hold_height = false
			f.over_standby = false
			f.hold_position = d.position
			f.blocked_by = null
			f.job = null
			f.stage = f.CLIMB
		grace.clear()

func _initialize():
	run.call_deferred()

func run():
	assert(Engine.physics_ticks_per_second==HZ)
	print("seed,drones,initial,refill_delay,policy,launches,empty_returns,canceled,resumed,cuts,last_delivery_s,all_idle_s,mean_tick_us,total_ms")
	for trial in [42,137,911]:
		for count in [2,3,4]:
			for scenario in [[45,0],[220,0],[45,1],[45,4]]:
				for predict in [false,true]:
					await measure(trial,count,scenario[0],scenario[1],predict)
	if completed!=72:
		push_error("Incomplete depletion benchmark")
		quit(1)
		return
	print("BENCHMARK COMPLETE")
	quit()

func measure(trial: int, count: int, initial: int, delay: int, predict: bool):
	seed(trial)
	var game = preload("res://table.tscn").instantiate()
	var total := initial+(45 if delay else 0)
	game.minimum_beans = total
	game.maximum_beans = total
	root.add_child(game)
	await physics_frame
	await physics_frame
	var refill := []
	while game.source.size()>initial:
		var b = game.source.back()
		game.take(b)
		refill.append(b)
	game.layout()
	game.coins = 10000
	var drones := []
	for i in count:
		game.buy_sorter(false,false)
		var m = game.preview_machine
		game.preview_machine = null
		m.position = POSITIONS[i]
		m.place()
		if predict:
			m.install(true)
		else:
			m.flyer = GraceDrone.new()
			game.add_child(m.flyer)
			m.build_landing_pad()
			m.flyer.setup(m,true)
		game.machines.append(m)
		m.flyer.flight.rng.seed = trial*10+i
		drones.append(m.flyer)
	var policy := Policy.new()
	policy.predictive = predict
	var delivered := 0
	var successful := 0
	var due := -1
	var last := 0
	var elapsed := 0
	var ticks := 0
	for tick in 120*HZ:
		game.advance_fills()
		game.update_mound(DT)
		if refill and due<0 and game.source.is_empty(): due = tick+delay*HZ
		if tick==due:
			for b in refill: game.restore_source_bean(b)
			refill.clear()
			game.layout()
		var idle := true
		var start := Time.get_ticks_usec()
		if policy.grace and game.source: policy.resume_group()
		for d in drones: policy.step(d,game.source.size())
		elapsed += Time.get_ticks_usec()-start
		ticks = tick+1
		for d in drones:
			if d.phase!=d.IDLE: idle = false
			if d.phase==d.LAND and d.machine.contents[0].size()>0:
				successful += 1
				delivered += d.machine.contents[0].size()
				d.machine.contents[0].clear()
				d.machine.refresh_jar(0)
				last = ticks
		if idle and delivered==total: break
	if delivered!=total or not game.source.is_empty() or game.reserved_pickup_capacity!=0:
		print("FAIL ",[trial,count,initial,delay,predict,delivered,game.source.size(),game.reserved_pickup_capacity])
		for d in drones: print([d.phase,d.flight.stage,d.flight.holding,d.flight.predecessor,d.position,d.machine.contents[0].size()])
		game.queue_free()
		await process_frame
		return
	for d in drones: assert(d.phase==d.IDLE and d.machine.incoming==0)
	var empty := policy.launches-successful
	assert(empty==policy.cancellations and policy.cuts==successful)
	completed += 1
	print("%d,%d,%d,%d,%s,%d,%d,%d,%d,%d,%.2f,%.2f,%.3f,%.3f" % [
		trial,count,initial,delay,"predict" if predict else "grace",policy.launches,
		empty,policy.cancellations,policy.resumed,policy.cuts,last*DT,ticks*DT,
		float(elapsed)/ticks,elapsed/1000.0])
	game.queue_free()
	await process_frame
