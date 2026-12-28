extends SceneTree

const Table = preload("res://table.gd")
const Optical = preload("res://sorter/optical.gd")

func _initialize():
	run.call_deferred()

func run():
	var game := Table.new()
	game.minimum_beans = 1000
	game.maximum_beans = 1000
	root.add_child(game)
	for m in [preload("res://sorter/machine.tscn").instantiate() as Table.Machine,preload("res://sorter/optical.tscn").instantiate() as Optical]:
		game.add_child(m)
		m.build(game)
		m.place()
		var batch: MultiMesh = m.displays[0]
		var poses := {}
		var size: float = Optical.BUCKETS.BEAN_SCALE/m.jar_scale if m is Optical else Table.Machine.JAR_FILLS.BEAN_SCALE
		for count in [12,m.capacity,8,24,0]:
			m.contents[0] = game.beans.slice(0,count)
			m.refresh_jar(0)
			assert(batch.visible_instance_count==count)
			if count==0:
				assert(m.input_poses.is_empty() and not m.fill_variants.has(0))
				continue
			if count!=8:
				poses.clear()
				for i in count:
					var entry = m.fill_variants[0][i]
					if m is Optical:
						poses[i] = entry.back()
					else:
						for j in entry: poses[j] = entry[j].back()
			for i in count:
				var expected: Transform3D = Transform3D(m.input_rotation,Vector3.ZERO)*poses[i]
				expected.basis = expected.basis.scaled(Vector3.ONE*size)
				if RenderingServer.get_current_rendering_method() != "dummy" and DisplayServer.get_name() != "headless":
					assert(batch.get_instance_transform(i).is_equal_approx(expected))
				assert(m.input_poses[i].is_equal_approx(expected))
	print("PASS")
	quit()
