extends SceneTree

const Table = preload("res://table.gd")
const Machine = preload("res://sorter/machine.gd")

func _initialize():
	run.call_deferred()

func run():
	var game := Table.new()
	game.minimum_beans = 500
	game.maximum_beans = 500
	root.add_child(game)
	var machine := preload("res://sorter/machine.tscn").instantiate() as Machine
	game.add_child(machine)
	machine.build(game)
	machine.place()
	var vertices = game.batch.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var excess := -1.0
	var bottom := 1.0
	var tracks := 0
	assert(Machine.JAR_FILLS.fills.size()==5)
	for fill in Machine.JAR_FILLS.fills:
		assert(fill.size() == 100)
		for j in 100:
			assert(fill[j][j].size()==31)
			assert(fill[j][j][0].origin.is_equal_approx(Vector3.UP*0.68))
			tracks += fill[j].size()
			for track in fill[j].values():
				for pose: Transform3D in track:
					for v: Vector3 in vertices:
						var p := pose*(v*Machine.JAR_FILLS.BEAN_SCALE)
						var radius := lerpf(0.48,0.36,clampf((p.y-0.42)/0.16,0,1))
						excess = maxf(excess,Vector2(p.x,p.z).length()-radius)
						bottom = minf(bottom,p.y)
	print("Wall excess ",excess," bottom ",bottom," tracks ",tracks)
	assert(excess <= 0 and bottom >= -0.6075)
	for level in 4:
		machine.speed_level = level
		for i in 100:
			machine.contents[0].append(game.beans[0])
		machine.refresh_jar(0)
		var k: int = game.beans[0].get_meta("shade")+1
		for j in 100:
			for step in int(Machine.INTERVALS[level]*60):
				machine.tick(1.0/60.0)
			assert(machine.contents[k].size()==j+1)
			assert(machine.displays[k].visible_instance_count==j+1)
		machine.detach(k)
		machine.tick(0.25)
		assert(machine.drop_times.has(k))
		if level%2:
			machine.tick(0.8)
			assert(machine.drop_times.is_empty())
		machine.contents[k].clear()
		machine.refresh_jar(k)
		machine.dock()
		assert(machine.drop_times.is_empty() and machine.displays[k].visible_instance_count==0)
	print("Playback passed")
	quit()
