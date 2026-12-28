extends SceneTree

func _initialize():
	call_deferred("run")

func run():
	var s = load("res://table.tscn").instantiate()
	seed(42)
	s.minimum_beans = 50000
	s.maximum_beans = 50000
	root.add_child(s)
	await physics_frame
	await physics_frame
	print("Shell ",s.visible_beans.size()," nodes ",get_node_count())
	s.coins = 1000
	s.buy_sorter(true)
	var m = s.preview_machine
	s.player = Vector3(0,0,16)
	s.yaw = PI
	s.update_view()
	for j in 50:
		s.fill_jar(m)
		for step in 120:
			await physics_frame
			if not s.fills and not s.holes: break
		assert(m.contents[0].size()==1000)
		assert(s.holes.is_empty() and s.excess.is_empty())
		var groups = [[],[],[],[],[]]
		for b in m.contents[0]: groups[b.get_meta("shade")].append(b)
		m.contents[0].clear()
		m.refresh_jar(0)
		for g in groups: s.deposit(g)
		if j%10==9: print("remaining ",s.source.size()," nodes ",get_node_count()," shown ",s.visible_beans.size())
	for i in 180: await physics_frame
	assert(s.finished)
	var seen = {}
	for b in s.beans:
		if b.draw >= 0:
			assert(not seen.has(b.draw))
			seen[b.draw] = true
			assert(s.visible_beans[b.draw]==b)
		if b.site>=0:
			assert(s.occupancy[b.site]==b)
			var key = s.column_at[b.site]
			assert((b.draw>=0)==(s.levels[b.site]>=s.heights[key]-s.shell_depth))
		else:
			var i = b.get_meta("slot")
			var pile = s.piles[b.get_meta("shade")]
			assert(pile[i]==b)
			var mound = s.sorted_mounds[b.get_meta("shade")]
			assert(b.position.is_equal_approx(s.home(b)))
			var column = mound.surface[mound.cell(b.position)]
			assert((b.draw>=0)==column.has(b))
			assert((b.proxy!=null)==(column.front()==b))
	assert(s.flights.is_empty())
	print("seen ", seen.size())
	print("PASS")
	quit()
