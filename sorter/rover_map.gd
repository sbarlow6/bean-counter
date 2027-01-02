extends RefCounted

# One grid per table. Only route queries change its temporary traffic mask.
var grid := AStarGrid2D.new()
var solids: Array[Vector3] = []

var temporary := {}

func _init(game):
	var limit: int = game.WALK_LIMIT
	grid.region = Rect2i(-limit,-limit,2*limit+1,2*limit+1)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	refresh(game)

func refresh(game):
	var disks: Array[Vector3] = []
	for m in game.machines:
		for p in m.footprint():
			disks.append(Vector3(p.x,p.z,3.35))
	for jar in game.grounded:
		disks.append(Vector3(jar.position.x,jar.position.z,1.1+0.56*jar.scale.x))
	for i in 6:
		var c: Vector3 = game.centers[i]
		disks.append(Vector3(c.x,c.z,game.radii[i]+0.55))
	if disks == solids: return
	solids = disks

	grid.fill_solid_region(grid.region,false)
	for d in solids: block(Vector2(d.x,d.y),d.z,false)

func block(center: Vector2, radius: float, dynamic: bool):
	var extent := ceili(radius)
	var cell := Vector2i(center.round())
	for x in range(-extent,extent+1):
		for y in range(-extent,extent+1):
			var p := cell+Vector2i(x,y)
			if not grid.is_in_boundsv(p) or Vector2(p).distance_squared_to(center)>=radius*radius: continue
			if dynamic:
				if grid.is_point_solid(p): continue
				temporary[p] = true
			grid.set_point_solid(p)

# Permit escape from overlapping clearances, including newly placed objects.
func clear_segment(a: Vector2,b: Vector2,disks: Array) -> bool:
	for d in disks:
		var c := Vector2(d.x,d.y)
		var r: float = d.z
		var nearest := Geometry2D.get_closest_point_to_segment(c,a,b)
		if nearest.distance_squared_to(c)+0.000001 < minf(r*r,a.distance_squared_to(c)): return false
	return true

func plan(a: Vector2,goal: Vector2,reach: float,traffic: Array) -> PackedVector2Array:
	var end := goal.move_toward(a,maxf(0,reach-0.15))
	if clear_segment(a,end,solids) and clear_segment(a,end,traffic):
		return PackedVector2Array([end])
	for d in traffic: block(Vector2(d.x,d.y),d.z+0.25,true)
	var start := Vector2i(a.round())
	var blocked := grid.is_point_solid(start)
	grid.set_point_solid(start,false)
	var target := Vector2i(end.round())
	if grid.is_point_solid(target) or Vector2(target).distance_to(goal)>reach:
		target = Vector2i(goal.round())
	var raw := grid.get_point_path(start,target,true)
	grid.set_point_solid(start,blocked)
	for p in temporary: grid.set_point_solid(p,false)
	temporary.clear()
	if raw.size(): raw.remove_at(0)
	if reach == 0 and a.distance_to(goal)<1.6 and clear_segment(a,goal,solids):
		return PackedVector2Array([goal])
	# String pull with continuous clearance, including at diagonal corners.
	var result := PackedVector2Array()
	var i := 0
	while i<raw.size():
		var j := raw.size()-1
		while j>i and (not clear_segment(a,raw[j],solids) or not clear_segment(a,raw[j],traffic)):
			j -= 1
		a = raw[j]
		result.append(a)
		i = j+1
	return result
