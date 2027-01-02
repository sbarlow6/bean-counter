extends SceneTree

const Table = preload("res://table.gd")

func _initialize():
	run.call_deferred()

func run():
	var game := Table.new()
	game.minimum_beans = 2000
	game.maximum_beans = 2000
	root.add_child(game)
	game.coins = 999
	game.buy_sorter(false,true)
	assert(not game.preview_machine)
	game.coins = 1075
	game.industrial_button.pressed.emit()
	var m := game.preview_machine as Table.Industrial
	assert(m and game.coins==75)
	game.preview_machine = null
	game.machines.append(m)
	m.place()
	assert(m.capacity==1000 and m.input_capacity==2000)
	game.open_shop(m)
	game.change_gate(1,0)
	assert(m.targets==[0,1,2])
	game.change_gate(4,0)
	assert(m.targets==[4,1,2])
	for i in 2000:
		game.beans[i].set_meta("shade",i%5)
	m.contents[0].assign(game.beans)
	m.refresh_jar(0)
	assert(m.displays[0].visible_instance_count==2000)
	m.detach(1)
	m.tick(0.5)
	assert(m.waiting_for_output()==1 and m.contents[0].size()==2000)
	m.dock()
	m.elapsed = 0
	var remaining := 2000
	for rate in [30,40,50]:
		if rate>30: game.purchase(0)
		for frame in 60: m.tick(1.0/60)
		remaining -= rate
		assert(m.contents[0].size()==remaining)
		assert(m.stream.visible_instance_count == m.hopper.exits.size())
		assert(m.stream.visible_instance_count > 0)
	assert(game.prices()[0]==-1 and game.coins==0)
	game.change_gate(3,0)
	assert(m.targets==[4,1,2])
	game.close_shop()
	for frame in 2400: m.tick(1.0/60)
	assert(m.contents[0].is_empty())
	assert(m.stream.visible_instance_count == 0)
	var seen := {}
	for k in range(1,5):
		assert(m.contents[k].size()==(800 if k==4 else 400))
		for b in m.contents[k]:
			assert(m.route(b)==k and not seen.has(b))
			seen[b] = true
		m.contents[k].clear()
		m.refresh_jar(k)
	assert(seen.size()==2000)
	for b in game.beans:
		b.set_meta("shade",3)
		m.contents[0].append(b)
	m.refresh_jar(0)
	for frame in 1200: m.tick(1.0/60)
	var queued := m.hopper.exits.size()
	assert(m.contents[4].size()==1000 and queued>0)
	for frame in 100: m.tick(1.0/60)
	assert(m.hopper.exits.is_empty() and m.waiting_for_output()==4)
	assert(m.contents[4].size()==1000+queued)
	assert(m.single_color_pile()==4 and m.contents[0].size()==1000-queued)
	m.contents[4].clear()
	m.refresh_jar(4)
	m.tick(0.02)
	assert(m.contents[0].size()<1000-queued)
	m.tick(0.4)
	var in_flight := m.hopper.exits.size()
	remaining = m.contents[0].size()
	assert(in_flight>1)
	m.detach(0)
	assert(not m.away(0))
	m.tick(m.remaining_time())
	assert(m.taken==0 and m.contents[0].size()==remaining-in_flight)
	m.dock()
	m.install(false)
	m.reject_percent = 100
	m.tick(0.5)
	m.reject_percent = 1
	m.tick(0.001)
	assert(m.draining and not m.away(4))
	m.tick(m.remaining_time())
	assert(m.hopper.exits.is_empty())
	m.tick(0.001)
	assert(m.away(4))
	print("Industrial sorter passed")
	quit()
