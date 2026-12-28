extends SceneTree

const Table = preload("res://table.gd")
const Optical = preload("res://sorter/optical.gd")

func _initialize():
	run.call_deferred()

func check_paths():
	var data = preload("res://sorter/hopper_paths.res")
	for capacity in [100,1000]:
		assert(data.paths[capacity].size()==5)
		var fills = Table.Machine.JAR_FILLS.fills if capacity==100 else Optical.BUCKETS.fills
		for v in fills.size():
			var variant = data.paths[capacity][v]
			var points := PackedVector3Array()
			var draws := [0,0,0]
			assert(variant.size()==capacity)
			for i in capacity:
				var entry = fills[v][i]
				points.append(Vector3.ZERO)
				if entry is Dictionary:
					for moved in entry: points[moved] = entry[moved].back().origin
				else:
					points[i] = entry.back().origin
				var path = variant[i]
				assert(path[-1]==i)
				var seen := {}
				for slot in path:
					assert(slot>=0 and slot<=i and not seen.has(slot))
					seen[slot] = true
				# Check real inward moves below the midpoint in each third of a load.
				for j in range(1,path.size()):
					var src := points[path[j]]
					var dst := points[path[j-1]]
					var radius := Vector2(src.x,src.z).length()
					if src.y < -0.25 and radius>0.31 and Vector2(dst.x,dst.z).length()<radius-0.025:
						draws[floori(3.0*i/capacity)] += 1
						break
			print(capacity," lower wall draws by fill third ",draws)
			assert(draws.min()>=2)

func run():
	check_paths()
	var game := Table.new()
	game.minimum_beans = 1000
	game.maximum_beans = 1000
	root.add_child(game)
	for m in [preload("res://sorter/machine.tscn").instantiate() as Table.Machine,preload("res://sorter/optical.tscn").instantiate() as Optical]:
		var fast := m is Optical
		game.add_child(m)
		m.build(game)
		m.place()
		m.speed_level = 2 if fast else 3
		var count := 327 if fast else 73
		var feed: Array = m.contents[0]
		feed.assign(game.beans.slice(0,count))
		m.refresh_jar(0)
		var outlet = m.hopper.paths[count-1][0]
		var first = feed[outlet]
		assert(m.input_poses[outlet].origin.y < -0.38)
		var k: int = m.route(first) if fast else first.get_meta("shade")+1
		m.detach(k)
		m.tick(0.01)
		assert(m.hopper.exits.is_empty() and feed.size()==count)
		m.dock()
		m.tick(0.004)
		assert(feed.back()==first and m.hopper.moving.size()>0)
		assert(m.displays[0].visible_instance_count+m.hopper.exits.size()==count)
		# A transfer must not overtake a bean already in the mechanism.
		feed.append_array(game.beans.slice(count,count+7))
		count += 7
		m.refresh_jar(0)
		assert(feed.back()==first)
		for frame in 6000:
			m.tick(1.0/60)
			assert(m.displays[0].visible_instance_count+m.hopper.exits.size()==feed.size())
			if feed.is_empty(): break
		assert(feed.is_empty() and m.hopper.moving.is_empty())
		assert(m.contents[k][0]==first)
		var seen := {}
		for output in range(1,m.contents.size()):
			for b in m.contents[output]:
				assert(not seen.has(b))
				assert(output==(m.route(b) if fast else b.get_meta("shade")+1))
				seen[b] = true
		assert(seen.size()==count)
		for b in game.beans.slice(0,count): assert(seen.has(b))
	print("Hopper playback passed")
	quit()
