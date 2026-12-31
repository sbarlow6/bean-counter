extends SceneTree
func _initialize(): call_deferred("run")
func run():
	for mode in [1,2,3]:
		var s = load("res://table.tscn").instantiate()
		seed(42)
		s.minimum_beans=50000
		s.maximum_beans=50000
		root.add_child(s)
		await physics_frame
		await physics_frame
		s.coins=1000
		var job
		s.buy_sorter(mode==2,mode==3)
		var m=s.preview_machine
		s.preview_machine=null
		m.place()
		m.hide()
		s.player=Vector3(0,0,s.radii[0]+2.0)
		s.pitch=-1.2
		s.update_view()
		m.detach(0)
		s.carrying=m
		s.fill_jar(m)
		job=s.fills[m]
		for i in 110:
			await physics_frame
		print(mode," count ",job.caught.size()," peak ",job.peak," spilled ",job.spilled," emitted ",job.emitted," remaining ",s.source.size())
		assert(m.labels[0].text=="Input" and m.jars[0].get_node("Count").text==str(job.caught.size()))
		assert(job.peak<=250 and job.grains.is_empty())
		assert(job.caught.size()>0 and job.caught.size()<m.input_capacity)
		var before=m.contents[0].duplicate()
		s.player=Vector3(0,0,4)
		s.pitch=-0.9
		s.update_view()
		s.fill_jar(m)
		for j in 110: await physics_frame
		print("topup ",before.size()," -> ",m.contents[0].size())
		assert(m.contents[0].size()>before.size())
		assert(before==m.contents[0].slice(0,before.size()))
		assert(s.source.size()+m.contents[0].size()==50000)
		s.queue_free()
		await process_frame
	print("PASS")
	quit()
