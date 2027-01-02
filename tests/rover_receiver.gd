extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	for kind in ["machine","optical","industrial"]:
		for angle in [0.0,PI/2,0.68]:
			assert(await transfer(kind,angle,false))
	assert(await transfer("machine",0,true))
	print("PASS")
	quit()

func transfer(kind: String,angle: float,blocked: bool) -> bool:
	var game = preload("res://table.tscn").instantiate()
	game.minimum_beans = 2000
	game.maximum_beans = 2000
	root.add_child(game)
	await physics_frame
	var receiver = load("res://sorter/"+kind+".tscn").instantiate()
	var sender = preload("res://sorter/industrial.tscn").instantiate()
	for m in [receiver,sender]:
		game.add_child(m)
		m.build(game)
		m.position = Vector3(0,0,38)
		m.rotation.y = angle
		if m==sender: m.position += m.basis.x*(-13)
		m.place()
		game.machines.append(m)
	if blocked: game.player = receiver.to_global(receiver.sockets[0]+Vector3.FORWARD*4.4).slide(Vector3.UP)
	sender.install(false)
	sender.reject_receiver = receiver
	sender.reject_percent = 1
	var r = sender.rover
	for i in 40:
		var bean = game.source.back()
		game.take(bean)
		game.conceal(bean)
		sender.contents[sender.reject_slot].append(bean)
	sender.refresh_jar(sender.reject_slot)
	var aisle := 0
	var rear := false
	for frame in 1800:
		r.step(1.0/60)
		var p: Vector3 = receiver.to_local(r.position)
		if p.x< -3 and p.x> -9 and p.z>receiver.spine_start and p.z<4: aisle += 1
		if r.phase==r.POUR:
			rear = p.z<receiver.spine_start-3
			assert(p.slide(Vector3.UP).distance_to(receiver.sockets[0].slide(Vector3.UP))<=4.6)
		if r.phase==r.IDLE and receiver.contents[0].size()==40:
			print(kind," ",angle," blocked ",blocked," rear ",rear," aisle ",aisle," total ",frame+1)
			assert(receiver.incoming==0)
			game.free()
			return rear!=blocked
	print("timeout ",r.phase," ",r.position," ",r.path)
	game.free()
	return false
