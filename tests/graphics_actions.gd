extends RefCounted
const Table = preload('res://table.gd')

# A fresh table isolates progress, purchases and traffic from the fleet route.
var game
var tree: SceneTree
var stage := "start"
var checks := {}
var details := {}
var tick := 0

func begin(label: String):
	stage = label
	print("Action: ",label)

func check(ok: bool, label: String) -> bool:
	checks[label] = ok
	if not ok: printerr("Failed in ",stage,": ",label)
	return ok

func wait_ticks(n: int):
	for i in n: await tree.physics_frame

func until(predicate: Callable, limit: int) -> bool:
	for i in limit:
		if predicate.call(): return true
		await tree.physics_frame
	return predicate.call()

func key(code: Key):
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	game._unhandled_input(event)

func pose(point: Vector3, yaw := 0.0, pitch := -0.9):
	game.player = point.slide(Vector3.UP)
	game.yaw = yaw
	game.pitch = pitch
	game.update_view()

func face(target: Vector3):
	var offset: Vector3 = target-game.camera.position
	pose(game.player,atan2(-offset.x,-offset.z),asin(clampf(offset.normalized().y,-1,1)))

func aim_socket(m, slot: int):
	var target: Vector3 = m.to_global(m.sockets[slot])
	pose(target + Vector3.BACK * (5 if slot != 0 else -5))
	face(target)

func place(button: Button, x: float) -> bool:
	pose(Vector3(x,0,45))
	var n: int = game.machines.size()
	key(KEY_TAB)
	button.pressed.emit()
	await wait_ticks(12)
	if not check(game.preview_machine != null and game.preview_machine.valid,"preview "+str(n)): return false
	game.primary_action()
	await wait_ticks(10)
	if game.machines.size()>n: game.machines.back().input_rng.seed = 812+n
	return check(game.machines.size()==n+1 and not game.machines.back().ghost,"place "+str(n))

func shop(m, nodes: Array) -> bool:
	var target: Vector3 = m.to_global(m.panel_bounds.get_center())
	pose(target+Vector3.BACK*5)
	face(target)
	game.primary_action()
	await wait_ticks(10)
	if not check(game.selected_machine==m and game.shop_panel.visible,"panel "+stage): return false
	if m is Table.Industrial:
		game.gate_choices[0].item_selected.emit(4)
		game.pickup_sliders[0].value = 95
		game.pickup_sliders[1].value = 1
		game.idle_delivery.button_pressed = false
		var index: int = game.reject_choice.get_item_index(2)
		game.reject_choice.select(index)
		game.reject_choice.item_selected.emit(index)
		if not check(m.targets[0]==4 and m.output_percent==95 and m.reject_percent==1 and not m.deliver_when_idle and m.reject_receiver==game.machines[1],"gate and receiver "+stage): return false
	elif m is Table.Optical:
		game.color_choice.item_selected.emit(3)
		if not check(m.target==3,"output color"): return false
	await wait_ticks(12)
	for control in game.shop_panel.get_children():
		if control is Button and control.text=="Upgrades": control.pressed.emit()
	if not check(game.upgrades.visible,"upgrade tree "+stage): return false
	for i in nodes:
		var click := InputEventMouseButton.new()
		click.position = game.upgrades.POINTS[i]
		click.pressed = true
		click.button_index = MOUSE_BUTTON_LEFT
		game.upgrades._gui_input(click)
		if not check(game.upgrades.owned(i),"upgrade "+stage+" "+str(i)): return false
		if i == 7: m.flyer.flight.rng.seed = 812
		await wait_ticks(5)
	key(KEY_ESCAPE)
	await wait_ticks(6)
	game.shop_close.pressed.emit()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return check(game.selected_machine==null and not game.shade_layer.visible,"close "+stage)

func grab(m, slot: int) -> bool:
	aim_socket(m,slot)
	game.primary_action()
	await wait_ticks(3)
	await until(func(): return not game.grabbing,240)
	return check(game.carrying==m and m.taken==slot,"take "+stage)

func dock(m, slot: int) -> bool:
	aim_socket(m,slot)
	game.primary_action()
	await wait_ticks(12)
	return check(not game.carrying and not m.away(slot),"dock "+stage)

func container(m, fill: bool) -> bool:
	if not await grab(m,0): return false
	pose(Vector3(25,0,48))
	game.primary_action()
	await wait_ticks(12)
	if not check(game.grounded.has(m.jars[0]),"ground "+stage): return false
	face(m.jars[0].global_position)
	game.primary_action()
	if not check(game.carrying==m and game.grounded.is_empty(),"recover "+stage): return false
	if fill:
		pose(Vector3(0,0,4))
		game.primary_action()
		await wait_ticks(5)
		await until(func(): return game.fills.is_empty(),300)
		if not check(not m.contents[0].is_empty() and game.fills.is_empty(),"scoop "+stage): return false
	return await dock(m,0)

func manual() -> bool:
	begin("movement")
	pose(Vector3(0,0,26))
	for direction in [Vector3.FORWARD,Vector3.RIGHT,Vector3.BACK,Vector3.LEFT]:
		var start: Vector3 = game.player
		for i in 15:
			game.walk(direction,1.0/Engine.physics_ticks_per_second)
			await tree.physics_frame
		if not check((game.player-start).dot(direction)>1.0,"walk "+str(direction)): return false
	var turn := InputEventMouseMotion.new()
	turn.screen_relative = Vector2(80,20)
	if DisplayServer.get_name() != "headless":
		key(KEY_ESCAPE)
		game._unhandled_input(turn)
		key(KEY_ESCAPE)
		if not check(game.yaw<0 and game.pitch < -0.9 and Input.mouse_mode==Input.MOUSE_MODE_VISIBLE,"look and release cursor"): return false
	# Headless drivers cannot capture a pointer. Use the same jump routine.
	game.jump()
	await wait_ticks(12)
	if not check(game.jump_height>0,"jump"): return false
	await wait_ticks(48)
	if not check(game.jumps_used==0,"land"): return false
	# Only the count gates double jump. Restore the empty ledger before play.
	game.delivered.resize(game.DOUBLE_JUMP_BEANS)
	game.jump()
	await wait_ticks(12)
	game.jump()
	game.delivered.clear()
	if not check(game.jumps_used==2,"double jump"): return false
	await wait_ticks(65)
	if DisplayServer.get_name() != "headless":
		var zoom := InputEventMouseButton.new()
		zoom.button_index = MOUSE_BUTTON_RIGHT
		zoom.pressed = true
		Input.parse_input_event(zoom)
		await wait_ticks(4)
		game.update_view()
		var narrow: bool = game.camera.fov==32
		var release := zoom.duplicate()
		release.pressed = false
		Input.parse_input_event(release)
		await wait_ticks(4)
		game.update_view()
		if not check(narrow and game.camera.fov==78,"zoom"): return false
	begin("hand_sort")
	pose(Vector3(0,0,4))
	await wait_ticks(3)
	game.primary_action()
	if not check(game.held.size()==1,"pick"): return false
	var bean = game.held[0]
	pose(Vector3(0,0,24))
	game.primary_action()
	await wait_ticks(110)
	if not check(game.loose.has(bean),"miss"): return false
	pose(bean.position+Vector3.BACK*3)
	face(bean.position)
	game.primary_action()
	if not check(game.held.has(bean),"recover loose bean"): return false
	pose(game.centers[bean.get_meta("shade")+1])
	game.primary_action()
	await wait_ticks(24)
	if not check(game.delivered.has(bean),"hand delivery"): return false
	key(KEY_TAB)
	game.upgrade.pressed.emit()
	key(KEY_TAB)
	if not check(game.capacity==2,"grab upgrade"): return false
	pose(Vector3(0,0,4))
	game.primary_action()
	if not check(game.held.size()==2,"multi-grab"): return false
	pose(game.centers[game.held[0].get_meta("shade")+1])
	game.primary_action()
	var delivered: int = game.delivered.size()
	begin("sheet_pan")
	pose(Vector3(0,0,4))
	key(KEY_TAB)
	game.pan_button.pressed.emit()
	key(KEY_TAB)
	game.primary_action()
	if not check(await until(func(): return game.pan.ready_to_empty,600),"scoop and sort"): return false
	var count: int = game.pan.cargo.size()
	for i in range(1,6):
		pose(game.centers[i])
		game.primary_action()
		await wait_ticks(10)
	key(KEY_1)
	return check(not game.pan.visible and game.delivered.size()==count+delivered and count>0,"unload pan")

func swap_jars(m) -> bool:
	begin("ground_output")
	if not await grab(m,1): return false
	pose(Vector3(-20,0,46))
	game.primary_action()
	var first = m.jars[1]
	if not check(game.grounded.has(first),"set aside output"): return false
	begin("swap")
	if not await grab(m,2): return false
	aim_socket(m,1)
	game.primary_action()
	await wait_ticks(12)
	if not check(m.jars[2]==first and game.grounded.has(first),"exchange sockets"): return false
	pose(Vector3(-20,0,46))
	face(first.global_position)
	game.primary_action()
	if not check(game.carrying==m and m.taken==2,"recover displaced shell"): return false
	return await dock(m,2)

func run(table) -> bool:
	game = table
	tree = game.get_tree()
	game.coins = 50000
	game.refresh()
	await wait_ticks(5)
	if not await manual(): return false
	begin("construction")
	if not await place(game.sorter_button,-14): return false
	if not await place(game.optical_button,0): return false
	if not await place(game.industrial_button,14): return false
	var arduino = game.machines[0]
	var optical = game.machines[1]
	var industrial = game.machines[2]
	begin("jar")
	if not await container(arduino,false): return false
	if not await swap_jars(arduino): return false
	begin("optical_menu")
	if not await shop(optical,[1,2]): return false
	begin("industrial_menu")
	if not await shop(industrial,[1,2]): return false
	begin("bucket")
	if not await container(industrial,true): return false
	begin("manual_pour")
	await wait_ticks(120)
	if not await grab(industrial,1): return false
	var n: int = game.delivered.size()
	pose(game.centers[industrial.destination(1)])
	game.primary_action()
	if not check(game.player_pour!=null,"start output pour"): return false
	await until(func(): return not game.player_pour,480)
	if not check(game.delivered.size()>n and industrial.contents[1].is_empty(),"empty output"): return false
	if not await dock(industrial,1): return false
	begin("manual_rejects")
	if not await grab(industrial,industrial.reject_slot): return false
	aim_socket(arduino,0)
	game.primary_action()
	if not check(game.player_pour!=null,"manual reject pour"): return false
	await until(func(): return not game.player_pour,480)
	if not check(not arduino.contents[0].is_empty(),"top up Arduino"): return false
	if not await dock(industrial,industrial.reject_slot): return false
	begin("rover_menu")
	if not await shop(industrial,[3,4,5,6]): return false
	if not await transfer(industrial,optical): return false
	begin("flyer_menu")
	if not await shop(optical,[7,8,9,10]): return false
	if not await overflight(optical.flyer): return false
	begin("return_rejects")
	if not await grab(optical,optical.reject_slot): return false
	var rejected: Array = optical.contents[optical.reject_slot].duplicate()
	pose(Vector3(0,0,4))
	game.primary_action()
	if not check(game.player_pour!=null and game.player_pour.to_source,"pour into mixed pile"): return false
	await until(func(): return not game.player_pour,480)
	if not check(rejected.size()>0 and rejected.all(func(b): return b.index>=0),"rejects restored"): return false
	return await dock(optical,optical.reject_slot)

func transfer(sender, receiver) -> bool:
	begin("block_rover")
	var rover = sender.rover
	if not check(await until(func(): return rover.phase==rover.OUTBOUND and rover.receiver==receiver and rover.motor.speed>2,900),"reject dispatch"): return false
	var cargo: Array = (rover.cargo.contents[1] if rover.cargo else sender.contents[sender.reject_slot]).duplicate()
	var expected := {}
	for bean in cargo: expected[bean] = true
	var direction := Vector2.from_angle(rover.motor.yaw)
	pose(rover.position+Vector3(direction.x,0,direction.y)*2.1)
	face(rover.position)
	await wait_ticks(30)
	if not check(not rover.motor.traffic.is_empty() and Vector2(rover.motor.traffic[0].x,rover.motor.traffic[0].y).distance_to(Vector2(game.player.x,game.player.z))<0.1,"player sensed"): return false
	begin("reject_delivery")
	pose(receiver.position+Vector3(5,0,-8))
	face(receiver.to_global(receiver.sockets[0]))
	if not check(await until(func(): return rover.phase==rover.POUR and rover.receiver==receiver,1500),"automatic pour"): return false
	begin("reject_pour")
	var received := {}
	for i in 600:
		for bean in receiver.contents[0]:
			if expected.has(bean): received[bean] = true
		if rover.phase!=rover.POUR: break
		await tree.physics_frame
	details["rejects_loaded"] = cargo.size()
	details["rejects_received"] = received.size()
	return check(cargo.size()>0 and received.size()==cargo.size() and receiver.incoming==0,"all rejects entered optical input")

func overflight(flyer) -> bool:
	begin("flight_path")
	if not check(await until(func(): return flyer.phase==flyer.PICKUP and flyer.flight.stage==flyer.flight.CROSS,1200),"flyer outbound"): return false
	var target: Vector3 = flyer.position.lerp(flyer.flight.hover,0.45)
	pose(target)
	var closest := INF
	for i in 300:
		face(flyer.position)
		closest = minf(closest,(flyer.position-game.player).slide(Vector3.UP).length())
		if flyer.flight.stage!=flyer.flight.CROSS: break
		await tree.physics_frame
	details["overflight_horizontal_gap"] = closest
	if not check(closest<1.5,"flyer crossed overhead"): return false
	begin("flyer_refill")
	pose(flyer.machine.position+Vector3(6,0,7))
	face(flyer.machine.to_global(flyer.machine.sockets[0]))
	return check(await until(func(): return flyer.phase==flyer.LAND and flyer.machine.contents[0].size()>0,1800),"flyer refilled input")
