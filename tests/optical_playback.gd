extends SceneTree

const Table = preload("res://table.gd")
const Optical = preload("res://sorter/optical.gd")
const Data = Optical.BUCKETS

func _initialize():
	run.call_deferred()

func check_geometry(mesh: ArrayMesh):
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var excess := -1.0
	var bottom := 1.0
	var peak := -1.0
	for fill in Data.fills:
		assert(fill.size() == Data.CAPACITY)
		for track in fill:
			assert(track.size() == 46)
			assert(is_equal_approx(track[0].origin.y,Data.ENTRY))
			peak = maxf(peak,track.back().origin.y)
			for pose: Transform3D in track:
				if pose.origin.y > -0.53 and Vector2(pose.origin.x,pose.origin.z).length() < 0.40:
					continue
				for v in vertices:
					var p := pose*(v*Data.BEAN_SCALE/Data.BUCKET_SCALE)
					excess = maxf(excess,Vector2(p.x,p.z).length()-0.48)
					bottom = minf(bottom,p.y)
	print("Wall excess ",excess," bottom ",bottom," peak ",peak)
	assert(excess <= 0 and bottom >= -0.6075 and peak < 0.62)

func check_flight(m: Optical):
	for level in Optical.RATES.size():
		var handoff: int = Optical.RUNS.BELT_FRAMES[level]+24
		assert(Optical.RUNS.frame_at(level,0)==handoff)
		for k in [1,2]:
			for i in [0,499,999]:
				var first := m.run_pose(k,i,level,0)
				var start: Vector3 = m.sockets[k]+first.origin*m.jar_scale
				assert(is_equal_approx(start.y,(Optical.START.y+Optical.END.y)*0.5))
				var before := m.run_pose(k,i,level,handoff-1)
				var at := m.run_pose(k,i,level,handoff)
				var after := m.run_pose(k,i,level,handoff+1)
				assert(before.origin.distance_to(at.origin)<0.05)
				assert(at.origin.distance_to(after.origin)<0.05)
				assert(is_equal_approx(at.basis.determinant(),1.0))

func run():
	var game := Table.new()
	game.minimum_beans = 1000
	game.maximum_beans = 1000
	root.add_child(game)
	var m := preload("res://sorter/optical.tscn").instantiate() as Optical
	game.add_child(m)
	m.build(game)
	m.place()
	check_flight(m)
	var receiver := preload("res://sorter/machine.tscn").instantiate() as Table.Machine
	game.add_child(receiver)
	receiver.build(game)
	receiver.place()
	var match_bean = game.beans[0]
	m.target = match_bean.get_meta("shade")
	for level in Optical.RATES.size():
		m.speed_level = level
		m.contents[0].assign(game.beans)
		m.refresh_jar(0)
		var first_voice := m.next_voice
		for step in 60:
			m.tick(1.0/60)
			var delivered: int = m.contents[1].size()+m.contents[2].size()
			assert(m.next_voice == (first_voice + delivered) % 4)
		assert(m.voices.size() == 4)
		for voice in m.voices:
			assert(voice.playing and voice.max_polyphony == 1)
		assert(m.contents[1].size()+m.contents[2].size()==Optical.RATES[level])
		for k in [1,2]:
			assert(m.displays[k].visible_instance_count==m.contents[k].size())
			for bean in m.contents[k]:
				assert(m.route(bean)==k)
		assert(m.falling[2].size()>1)
		var queued := m.hopper.exits.size()
		assert(m.stream.visible_instance_count == queued)
		var feed_count: int = m.contents[0].size()
		m.detach(2)
		m.tick(m.remaining_time())
		assert(m.taken==2 and m.hopper.exits.is_empty())
		assert(m.contents[0].size()==feed_count-queued)
		var before: int = m.contents[2].size()
		var still_falling: Dictionary = m.falling[2].duplicate()
		still_falling.erase(before-1)
		still_falling.erase(before-2)
		for j in 98:
			receiver.contents[0].append(match_bean)
		receiver.refresh_jar(0)
		game.carrying = m
		var held_pose: Transform3D = m.jars[2].transform
		var checked_rim := false
		game.start_player_pour(0,receiver)
		assert(receiver.incoming==1 and m.contents[2].size()==before)
		for frame in 300:
			game.advance_player_pour(1.0/60)
			if not game.player_pour: break
			if not checked_rim and game.player_pour.sent>0:
				var pose: Transform3D = m.jars[2].global_transform
				var rim := pose*Vector3(0,0.71,0.46)
				var mouth: Vector3 = receiver.jars[0].to_global(Vector3.UP*0.72)
				assert(rim.y>mouth.y and (rim-mouth).slide(Vector3.UP).length()<0.001)
				game.yaw += 0.5
				game.update_view()
				assert(m.jars[2].global_transform.is_equal_approx(pose))
				checked_rim = true
		assert(checked_rim and not m.jars[2].top_level)
		assert(m.jars[2].transform.is_equal_approx(held_pose))
		assert(not game.player_pour and receiver.incoming==0 and receiver.contents[0].size()==100)
		game.carrying = null
		assert(m.contents[2].size()==before-2)
		assert(m.falling[2]==still_falling)
		receiver.contents[0].clear()
		receiver.refresh_jar(0)
		m.contents[0].clear()
		m.refresh_jar(0)
		m.tick(2.0)
		assert(m.falling[1].is_empty() and m.falling[2].is_empty())
		m.dock()
		for k in [1,2]:
			m.contents[k].clear()
			m.refresh_jar(k)
	for j in 1000:
		m.contents[0].append(match_bean)
	m.refresh_jar(0)
	for step in 2000:
		m.tick(1.0/60)
	assert(m.contents[1].size()==1000 and m.falling[1].size()>=44)
	m.contents[0].append(match_bean)
	var blocked_voice := m.next_voice
	m.tick(2.0)
	assert(m.next_voice == blocked_voice)
	assert(m.contents[0].size()==1 and m.falling[1].is_empty())
	m.contents[1].clear()
	m.refresh_jar(1)
	m.tick(0.01)
	assert(m.contents[1].size()==1 and m.falling[1].has(0))
	print("Optical playback passed")
	check_geometry(game.batch.mesh)
	quit()
