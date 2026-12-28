# godot --headless --script sorter/bake_hoppers.gd
extends SceneTree

# A vacancy propagates up through the physics-baked packing. Store only the
# indices that move, from the outlet to the slot vacated at the surface.
func cascade(points: PackedVector3Array, count: int, spacing: float) -> PackedInt32Array:
	var outlet := -1
	var best := INF
	# Sample across the throat so a high-speed feed doesn't pull repeatedly
	# from the same column before its neighbors have time to fall.
	var direction := Vector2.from_angle(count*2.399963)
	var throat := direction*0.14
	for i in count:
		var p := points[i]
		var score := p.y+0.8*Vector2(p.x,p.z).distance_to(throat)
		if score<best:
			best = score
			outlet = i
	var path := PackedInt32Array([outlet])
	# Periodically draw a row inward along the floor before the layers above
	# collapse. Rotate the draw direction and vary its height around the wall.
	var period := 3 if spacing>0.1 else 6
	var goal := count-1
	if count%period==0 and outlet!=goal:
		var height := -0.60+spacing*(0.6+0.55*(floori(float(count)/period)%4))
		var wall := Vector3(direction.x*0.43,height,direction.y*0.43)
		best = 0.18*0.18
		for i in count-1:
			var score := points[i].distance_squared_to(wall)
			if score<best and i!=outlet:
				best = score
				goal = i
	while outlet != count-1:
		var top := points[goal]
		var hole := points[outlet]
		var distance := hole.distance_to(top)
		var next := goal
		best = distance*distance
		# Prefer a short fall into the opening over a long lateral slide.
		for i in count-1:
			var delta := points[i]-hole
			var remaining := points[i].distance_to(top)
			if remaining >= distance-0.18*spacing: continue
			if i in path: continue
			var score := delta.length_squared()+spacing*(0.7*remaining+2.0*maxf(0,-delta.y))
			if score<best:
				best = score
				next = i
		outlet = next
		path.append(next)
		if outlet==goal: goal = count-1
	return path

func _initialize():
	var result := {}
	for data in [preload("jar_fills.res"),preload("bucket_fills.res")]:
		var capacity: int = data.fills[0].size()
		result[capacity] = []
		for fill in data.fills:
			var points := PackedVector3Array()
			var paths := []
			for i in capacity:
				points.append(Vector3.ZERO)
				if fill[i] is Dictionary:
					for moved in fill[i]: points[moved] = fill[i][moved].back().origin
				else:
					points[i] = fill[i].back().origin
				paths.append(cascade(points,i+1,0.17 if capacity==100 else 0.08))
			result[capacity].append(paths)
	var resource := preload("hopper_paths.gd").new()
	resource.paths = result
	var error := ResourceSaver.save(resource,"res://sorter/hopper_paths.res",ResourceSaver.FLAG_COMPRESS)
	assert(error == OK)
	print("Baked all hopper paths")
	quit()

