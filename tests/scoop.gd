extends SceneTree

func _initialize():
	call_deferred("run")

func check_scoop_audio(s):
	var player = s.sounds.get_child(-1)
	assert(player is AudioStreamPlayer)
	assert(player.stream == s.sounds.CLIPS["scoop"] and player.playing)

func run():
	var s = load("res://table.tscn").instantiate()
	seed(42)
	s.minimum_beans = 50000
	s.maximum_beans = 50000
	root.add_child(s)
	await physics_frame
	await physics_frame
	print("Shell ",s.visible_beans.size()," nodes ",get_node_count())
	s.pick()
	assert(s.held.size()==1)
	var loose = s.held[0]
	s.drop()
	assert(s.loose.has(loose))
	for i in 60: await physics_frame
	s.coins = 1030
	s.buy_pan()
	s.use_pan()
	check_scoop_audio(s)
	for i in 80: await physics_frame
	assert(s.pan.cargo.size()==30)
	s.update_pan(6)
	for i in 5:
		s.player = s.centers[i+1]
		s.update_view()
		s.use_pan()
	assert(s.delivered.size()==30)
	s.equip_pan(false)
	s.player = Vector3(0,0,4)
	s.update_view()
	s.buy_sorter(true)
	var m = s.preview_machine
	s.preview_machine = null
	s.carrying = m
	m.place()
	m.detach(0)
	for j in 60: await physics_frame
	s.primary_action()
	assert(s.carrying == m and s.fills.has(m))
	check_scoop_audio(s)
	for i in 110:
		await physics_frame
		if not s.fills: break
	print("Cut size ",s.holes.size())
	assert(m.contents[0].size()==1000)
	for i in 60: await physics_frame
	assert(s.holes.size()>0)
	s.player = Vector3(0,0,16)
	s.yaw = PI
	s.update_view()
	for i in 120: await physics_frame
	print("After turn ",s.holes.size()," ",s.excess.size())
	assert(s.holes.is_empty() and s.excess.is_empty())
	assert(s.loose.has(loose))
	m.contents[2].append_array(m.contents[0])
	m.contents[0].clear()
	m.refresh_jar(0)
	m.dock()
	m.refresh_jar(2)
	m.detach(2)
	s.start_player_pour(0)
	var checked_rim := false
	for frame in 360:
		s.advance_player_pour(1.0/60)
		if s.player_pour and s.player_pour.sent>0 and m.contents[2]:
			var rim: Vector3 = m.jars[2].to_global(Vector3(0,0.71,0.46))
			assert(rim.slide(Vector3.UP).length()<0.001)
			checked_rim = true
		s.update_mound(1.0/60)
	assert(checked_rim and not m.jars[2].top_level)
	assert(not s.player_pour and m.contents[2].is_empty())
	assert(s.source.size()==49969)
	for i in s.source.size():
		assert(s.source[i].index==i)
		assert(s.occupancy[i].site==i)
		assert(s.occupancy[i].position==s.slots[i])
	print("PASS")
	quit()

