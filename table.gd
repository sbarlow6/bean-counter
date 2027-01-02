extends Node3D

@export var minimum_beans := 51000
@export var maximum_beans := 53000
@export var grab_prices := [2, 4, 6]
@export var hire_price := 100
@export var load_seconds := 0.5
@export var travel_seconds := 2.0
@export_group("White Sheet Pan")
@export_range(0,10000,1) var pan_price := 30
@export_range(0,86,1) var pan_down_angle_degrees := 35.0
@export_range(0.1,60,0.1) var pan_beans_per_second := 6.0
var pan := preload("res://sheet_pan.gd").new()
var pan_button := Button.new()
@export var pan_upgrade_prices := [60, 90]
var pan_level := 0
var store := ColorRect.new()
var controls := Label.new()
var store_note := Label.new()
var placement_cost := 0
var restore_pan := false
const Scoop := preload("res://scoop.gd")
var scooping := false
var stroke
@export_group("Spare container")
@export_range(0,10000,1) var spare_price := 100
const Spare := preload("res://sorter/spare.gd")
var spare_button := Button.new()
@export_group("Arduino sorter")
@export_range(0,10000,1) var sorter_price := 100
@export var speed_prices := Vector2i(25, 50)
@export var drone_speed_prices := Vector2i(50,100)
@export var equipment_price := 150
@export_range(0,10000,1) var delivery_price := 150
@export_range(0,10000,1) var input_price := 100
@export_group("Optical sorter")
@export_range(0,10000,1) var optical_price := 500
@export_group("Industrial sorter")
@export_range(0,10000,1) var industrial_price := 1000
const Industrial := preload("res://sorter/industrial.gd")
var industrial_button := Button.new()
const Optical := preload("res://sorter/optical.gd")
var optical_button := Button.new()
const Machine := preload("res://sorter/machine.gd")
var machines := []
var rover_map
var sorter_cheat_until := -1
var preview_machine: Machine
var carrying: Machine
var grabbing: Machine
var grab_duration := 0.0
var grab_bar := ProgressBar.new()
var player_pour: RefCounted
var sorter_button := Button.new()
var COUNT: int
const COLORS := ["ffe3af","eab05c","cf6436","a52420","521126"]
const NAMES := ["Cream","Honey","Copper","Ruby","Burgundy"]
const SIZE := 0.2
const REACH := 7.0
const HALF_EDGE := 61.0
const WALL_CENTER := HALF_EDGE + 0.5
const WALK_LIMIT := int(HALF_EDGE - 1.5)
const WALK_EXTENT := Vector3(WALK_LIMIT,0,WALK_LIMIT)
const DROP_EXTENT := Vector3(1,0,1) * (HALF_EDGE - 2.5)
var sorted_mounds := []
var piles := [[],[],[],[],[]]
var signs := []
var counters := []
var reticle := Panel.new()
var yaw := 0.0
var pitch := -0.90
var loose := {}
const DOUBLE_JUMP_BEANS := 10_000
const JUMP_SPEED := 11.0
const GRAVITY := 30.0
# Keep player on the ground plane for collision and placement checks.
var player := Vector3(0,0,4)
var jump_height := 0.0
var jump_velocity := 0.0
var jumps_used := 0
var camera := Camera3D.new()
var batch := MultiMesh.new()
var beans: Array[Bean] = []
var active := {}
var held: Array = []
var carried := {}
var header := Panel.new()
var stats := Label.new()
var elapsed := 0.0

# Sweep an oval cross-section along a curved spine, narrowing at the hilum.
static func bean_point(i: int, j: int) -> Vector3:
	var t := PI * (i / 14.0 - 0.5)
	var u := sin(t)
	var angle := TAU * j / 10.0
	var side := cos(angle)
	var fullness := cos(t) * (1.0 + 0.32 * u * u)
	# Tuck the inner edge in while keeping the outer arc continuous.
	var inset := 0.085 * exp(-6.5 * u * u) * pow(maxf(side, 0.0), 2.0)
	return Vector3(0.52 * u, 0.23 * fullness * sin(angle),
		0.095 * u * u - 0.025 + fullness * (0.29 * side - inset))

static func bean_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 15:
		for j in 10:
			var p := bean_point(i, j)
			var along := bean_point(i+1,j) - bean_point(i-1,j)
			var across := bean_point(i,j+1) - bean_point(i,j-1)
			var normal := along.cross(across).normalized()
			if i == 0 or i == 14:
				normal = Vector3(signf(p.x),0,0)
			surface.set_normal(normal)
			var hilum := i >= 6 and i <= 8 and j == 0
			surface.set_color(Color(0.82,0.76,0.72) if hilum else Color.WHITE)
			surface.add_vertex(p*SIZE)
	for i in 14:
		for j in 10:
			var a := i * 10 + j
			var b := i * 10 + (j+1)%10
			for index in [a,b,a+10,b,b+10,a+10]:
				surface.add_index(index)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.54
	# Reuse the same positions, normals and hilum colors when a bean is
	# only a few pixels wide. The renderer selects by projected error.
	var lods := {}
	for step in [2, 3]:
		var indices := PackedInt32Array()
		var rings := [0,2,4,6,8,10,12,14] if step == 2 else [0,3,7,11,14]
		var sides := [0,1,3,5,7,9] if step == 2 else [0,2,5,8]
		for i in rings.size()-1:
			for j in sides.size():
				var a: int = rings[i]*10+sides[j]
				var b: int = rings[i]*10+sides[(j+1)%sides.size()]
				var offset: int = (rings[i+1]-rings[i])*10
				if i > 0: indices.append_array(PackedInt32Array([a,b,a+offset]))
				if i < rings.size()-2: indices.append_array(PackedInt32Array([b,b+offset,a+offset]))
		lods[0.012 if step == 2 else 0.03] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,surface.commit_to_arrays(),[],lods)
	mesh.surface_set_material(0,mat)
	return mesh

func box(pos: Vector3, size: Vector3, visible_mesh := false):
	var wall := StaticBody3D.new()
	add_child(wall)
	wall.position = pos
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	wall.add_child(collider)
	if visible_mesh:
		var visual := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("284943")
		mesh.material = mat
		visual.mesh = mesh
		wall.add_child(visual)

var sounds := preload("res://audio/effects.gd").new()

var frame_monitor := preload('res://frame_monitor.gd').new()

func _ready():
	add_child(sounds)
	COUNT = randi_range(minimum_beans,maximum_beans)
	add_child(camera)
	camera.add_child(pan)
	pan.hide()
	camera.fov = 78
	camera.far = 90
	update_view()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("fff4e9")
	env.ambient_light_energy = 0.28
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("a9ceca")
	env.fog_enabled = true
	env.fog_density = 0.003
	env.fog_light_color = Color("a9ceca")
	camera.environment = env
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.rotation_degrees = Vector3(-57,-35,0)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 55
	sun.light_energy = 0.58
	box(Vector3(0,-0.5,0),Vector3(150,1,150),true)
	for side in [-1,1]:
		box(Vector3(WALL_CENTER*side,1,0),Vector3(1,2,2*WALL_CENTER),true)
		box(Vector3(0,1,WALL_CENTER*side),Vector3(2*WALL_CENTER,2,1),true)
	make_pile()
	rings.append(make_ring(0))
	for i in 5:
		centers.append(Vector3.FORWARD.rotated(Vector3.UP,deg_to_rad(86-i*43))*18.5)
		radii.append(0.0)
		rings.append(make_ring(i+1))
		make_sign(i)
	for shade in 5:
		sorted_mounds.append(preload("sorter/sorted_pile.gd").new(centers[shade+1],shade))
	layout()
	build_ui()
	build_shop()
	shade_layer.hide()
	refresh()
	add_child(frame_monitor)

func restart():
	get_tree().reload_current_scene()

class Bean:
	extends RefCounted
	var transform := Transform3D.IDENTITY
	var position: Vector3:
		get: return transform.origin
		set(value): transform.origin = value
	var index := -1
	var site := -1
	var draw := -1
	var proxy: RigidBody3D

@export_group("Pile")
const shell_depth := 2
@export_range(0.0,2.0) var restore_delay := 0.3
@export_range(1,128) var repairs_per_tick := 24
var capsule := CapsuleShape3D.new()
var pool := []
var visible_beans := []
var occupancy := []
var columns := {}
var column_at := []
var levels := PackedInt32Array()
var holes := {}
var excess := {}
var falling := {}
var unseen := 0.0
var bounds := AABB()
var outermost := -1
var nearby_columns := {}

# Dense instance indices are independent of permanent bean IDs.
func display(b, pose: Transform3D):
	b.transform = pose
	if b.draw < 0:
		b.draw = visible_beans.size()
		visible_beans.append(b)
		batch.visible_instance_count = visible_beans.size()
		batch.set_instance_color(b.draw,Color(COLORS[b.get_meta("shade")]))
	batch.set_instance_transform(b.draw,pose)

func conceal(b):
	if b.draw >= 0:
		var last = visible_beans.pop_back()
		if last != b:
			visible_beans[b.draw] = last
			last.draw = b.draw
			batch.set_instance_color(last.draw,Color(COLORS[last.get_meta("shade")]))
			batch.set_instance_transform(last.draw,last.transform)
		b.draw = -1
		batch.visible_instance_count = visible_beans.size()
	recycle(b)

func recycle(b):
	if b.proxy:
		b.proxy.freeze = true
		b.proxy.collision_layer = 0
		b.proxy.collision_mask = 0
		b.proxy.remove_meta("bean")
		pool.append(b.proxy)
		b.proxy = null

func expose(b, layer: int):
	if not b.proxy:
		if pool:
			b.proxy = pool.pop_back()
		else:
			var rigid := RigidBody3D.new()
			rigid.freeze = true
			rigid.gravity_scale = 3
			rigid.linear_damp = 2.8
			rigid.angular_damp = 4
			var hit := CollisionShape3D.new()
			hit.shape = capsule
			hit.rotation.z = PI/2
			rigid.add_child(hit)
			add_child(rigid)
			b.proxy = rigid
		b.proxy.continuous_cd = false
		b.proxy.set_meta("bean",b)
		b.proxy.collision_layer = layer
		b.proxy.collision_mask = 0
	b.proxy.transform = b.transform
	display(b,b.transform)

func make_pile():
	var visual := MultiMeshInstance3D.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = bean_mesh()
	batch.instance_count = COUNT
	batch.visible_instance_count = 0
	visual.multimesh = batch
	add_child(visual)
	capsule.radius = 0.248*SIZE
	capsule.height = 1.02*SIZE
	# Fill staggered layers from the core out, with irregular edges.
	slots.clear()
	var extent := ceilf(pow(COUNT*0.57,1.0/3.0))+1.0
	var rows := ceili(extent/0.65)
	var cols := ceili(extent/1.05)
	for layer in ceili(extent/0.86):
		for row in range(-rows,rows+1):
			for col in range(-cols,cols+1):
				var x := (col + 0.5 * (row & 1)) * 1.05
				var z := row * 0.65 + (layer % 2) * 0.28
				if Vector2(x,z).length() + layer * 0.86 < extent:
					slots.append(Vector3(x,layer,z))
	slots.shuffle()
	slots.sort_custom(func(a,b): return Vector2(a.x,a.z).length()+a.y*0.86 < Vector2(b.x,b.z).length()+b.y*0.86)
	var shades := []
	for i in COUNT:
		shades.append(randi()%5)
	# Keep the totals close while leaving the exact breakdown a mystery.
	for i in range(COUNT-50):
		shades[i] = i%5
	shades.shuffle()
	occupancy.resize(COUNT)
	outermost = COUNT-1
	for i in COUNT:
		var p := slots[i]
		var row := roundi((p.z-fmod(p.y,2)*0.28)/0.65)
		var key := Vector2i(roundi(p.x/1.05-0.5*(row&1)),row)
		if not columns.has(key):
			columns[key] = []
		column_at.append(key)
		levels.append(columns[key].size())
		columns[key].append(i)
		slots[i] = Vector3(p.x,0.25+p.y*0.498,p.z)*SIZE
		bounds = bounds.expand(slots[i])
		var b := Bean.new()
		b.set_meta("id",i)
		b.set_meta("shade",shades[i])
		var basis := Basis.from_euler(Vector3(randf_range(-0.22,0.22),randf_range(-0.44,0.44)+PI*(randi()%2),0))
		b.set_meta("basis",basis)
		b.transform = Transform3D(basis,slots[i])
		b.site = i
		b.index = i
		beans.append(b)
		source.append(b)
		occupancy[i] = b
	bounds = bounds.grow(SIZE)
	for key in columns:
		heights[key] = columns[key].size()
		surface_index[key] = surface_points.size()
		surface_points.append(slots[top(key)])
		nearby_columns[key] = []
		for offset in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN,Vector2i(2*(key.y&1)-1,1),Vector2i(2*(key.y&1)-1,-1)]:
			if columns.has(key+offset):
				nearby_columns[key].append(key+offset)
		for i in mini(shell_depth,heights[key]):
			expose(occupancy[columns[key][-1-i]],2)

var heights := {}
# One stable entry per column. A negative height marks an empty column.
var surface_index := {}
var surface_points := PackedVector3Array()

# Only these two sets differ from the ideal prefix of the radial slot order.
func classify(i: int):
	holes.erase(i)
	excess.erase(i)
	if i < source.size():
		if not occupancy[i]: holes[i] = true
	elif occupancy[i]:
		excess[i] = true

func top(key):
	return columns[key][heights[key]-1]

func uncover(key):
	var depth: int = heights[key]-shell_depth
	if depth >= 0:
		var b = occupancy[columns[key][depth]]
		if not b.proxy: expose(b,2)

func slide(b, i: int, animate: bool):
	outermost = maxi(outermost,i)
	occupancy[i] = b
	b.site = i
	classify(i)
	if animate and b.draw >= 0:
		falling[b] = [b.transform,0.0,randf_range(0.16,0.28)]
	else:
		falling.erase(b)
		b.position = slots[i]
		expose(b,2)

func add_top(b, i: int, animate := false):
	var key = column_at[i]
	heights[key] += 1
	surface_points[surface_index[key]] = slots[i]
	slide(b,i,animate)
	var depth: int = heights[key]-shell_depth-1
	if depth >= 0:
		var buried = occupancy[columns[key][depth]]
		falling.erase(buried)
		buried.position = slots[buried.site]
		conceal(buried)

func remove_top(key):
	var i: int = top(key)
	var b = occupancy[i]
	occupancy[i] = null
	heights[key] -= 1
	surface_points[surface_index[key]] = slots[top(key)] if heights[key] else Vector3.DOWN
	classify(i)
	uncover(key)
	return b

func excavate(b):
	var key = column_at[b.site]
	var col = columns[key]
	var last = source.pop_back()
	if last != b:
		source[b.index] = last
		last.index = b.index
	b.index = -1
	classify(source.size())
	falling.erase(b)
	for level in range(levels[b.site],heights[key]-1):
		slide(occupancy[col[level+1]],col[level],true)
	remove_top(key)
	b.site = -1
	# Let the steepest adjacent stack spill into the cut.
	for step in 4:
		var high = key
		for neighbor in nearby_columns[key]:
			if heights[neighbor] > heights[high]: high = neighbor
		if heights[high]-heights[key] < 3: break
		add_top(remove_top(high),columns[key][heights[key]],true)
		key = high

func outer_slot() -> int:
	while outermost >= 0 and not occupancy[outermost]:
		outermost -= 1
	return outermost

func update_mound(dt):
	for b in falling.keys():
		var f = falling[b]
		f[1] += dt
		var t := minf(1,f[1]/f[2])
		var pose: Transform3D = f[0]
		var arc := sin(PI*t)
		if t >= 1:
			pose = f[4] if f.size()>3 else Transform3D(pose.basis,slots[b.site])
		elif f.size()>3:
			pose = pose.interpolate_with(f[4],t*(2-t))
			pose.origin.y += arc*0.12
			pose.basis = pose.basis.rotated(f[3],TAU*t)
		else:
			pose.origin = pose.origin.lerp(slots[b.site],t*t)
			pose.origin.y += arc*0.025
			pose.basis = pose.basis.rotated(Vector3.RIGHT,arc*0.35)
		display(b,pose)
		b.proxy.transform = pose
		if t >= 1: falling.erase(b)
	if not holes or scooping or falling or fills:
		unseen = 0
		return
	# Bound the actual remaining cone, including outliers left after a cut.
	# Both its circular base and apex must be outside the same frustum plane.
	var edge := slots[outer_slot()]
	var radius := Vector2(edge.x,edge.z).length()+edge.y*0.86/0.498
	var apex := Vector3.UP*radius*0.498/0.86
	var hidden := false
	for plane in camera.get_frustum():
		var footprint := radius*Vector2(plane.normal.x,plane.normal.z).length()
		if plane.distance_to(apex) > SIZE and plane.distance_to(Vector3.ZERO) > footprint+SIZE:
			hidden = true
			break
	unseen = unseen+dt if hidden else 0.0
	if not hidden or unseen < restore_delay: return
	for j in mini(repairs_per_tick,holes.size()):
		var key = column_at[holes.find_key(true)]
		var donor = column_at[excess.find_key(true)]
		add_top(remove_top(donor),columns[key][heights[key]])

var slots: Array[Vector3] = []
var source := []
# Capacity committed to input drones that have not finished their cuts.
var reserved_pickup_capacity := 0
# One collector, two standby positions and at most one replacement climbing.
const PICKUP_POSITIONS := 3
const PICKUP_LIMIT := PICKUP_POSITIONS+1
var collection_queue := []
var pickups_out: int:
	get: return collection_queue.size()
var departure_queue := []
var delivered := []
var rings := []
var centers := [Vector3.ZERO]
var radii := [0.0]
var workers := []
var coins := 0
var capacity := 1
var finished := false
var flights := {}
var pour_ui_delay := 0.0
var recent_reward: Label
var ui := CanvasLayer.new()
var upgrade := Button.new()
const WORKER_PURCHASES := false
var balance := Label.new()
var hint := Label.new()
var progress := ProgressBar.new()

func make_ring(index):
	var ring := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.992 if index == 0 else 0.98
	mesh.outer_radius = 1.01
	mesh.rings = 120
	mesh.ring_segments = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("81aea0" if index == 0 else COLORS[index-1])
	mesh.material = mat
	ring.mesh = mesh
	add_child(ring)
	return ring

func render_body(body):
	display(body,body.proxy.transform)

func home(body) -> Vector3:
	return sorted_mounds[body.get_meta("shade")].pose(body.get_meta("slot"),999).origin

func settle(body):
	active.erase(body)
	body.proxy.freeze = true
	render_body(body)

func layout():
	for k in 6:
		if k==0:
			var p := slots[maxi(0,source.size()-1)]/SIZE
			radii[k] = maxf(0.75,SIZE*(Vector2(p.x,p.z).length()+(p.y-0.25)*0.86/0.498+0.65))
		else:
			radii[k] = sorted_mounds[k-1].radius
		rings[k].mesh.inner_radius = 1.01 - 0.19/radii[k]
		rings[k].position = centers[k]
		rings[k].scale = Vector3(radii[k],1,radii[k])

func wake(body):
	body.proxy.freeze = false
	body.proxy.sleeping = false
	active[body] = 0.0

# Use Jolt's spatial index instead of scanning every bean per grab.
func nearby(pos: Vector3, half_size: Vector3) -> Array:
	var shape := BoxShape3D.new()
	shape.size = half_size*2
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform.origin = pos
	query.collision_mask = 2|8
	return get_world_3d().direct_space_state.intersect_shape(query,512)

func take(body):
	if loose.has(body):
		loose[body].queue_free()
		loose.erase(body)
	else:
		excavate(body)
	active.erase(body)
	conceal(body)

func make_sign(i):
	var board := Node3D.new()
	add_child(board)
	board.position = centers[i+1]*1.34
	board.look_at(Vector3.ZERO,Vector3.UP,true)
	var post := BoxMesh.new()
	post.size = Vector3(0.24,6,0.24)
	part(board,post,Vector3(0,3,0),Color("774525"))
	var plate := BoxMesh.new()
	plate.size = Vector3(5.8,3.9,0.25)
	part(board,plate,Vector3(0,6,0),Color("173c36"))
	var sample = part(board,batch.mesh,Vector3(0,6.55,0.74),Color(COLORS[i]))
	sample.rotation_degrees = Vector3(90,0,18)
	sample.scale = Vector3.ONE*2.7/SIZE
	var caption := Label3D.new()
	board.add_child(caption)
	caption.position = Vector3(0,4.91,0.17)
	caption.font_size = 64
	caption.pixel_size = 0.012
	caption.modulate = Color("fff1cf")
	signs.append(caption)

func update_view():
	camera.fov = 32 if not carrying and not preview_machine and not pan.visible and held.is_empty() and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) else 78
	camera.rotation = Vector3(pitch,yaw,0)
	
	# Keep the rim and its contents clear of the scoreboard at steep angles.
	var alpha := 1.0 - smoothstep(1.12,1.28,-pitch) if pan.visible and not finished else 1.0
	for item in [header,stats,balance,progress] + counters:
		item.modulate.a = alpha
	# Rise over the mound so the eye and carried beans stay above its surface.
	var rise := maxf(0.0,(radii[0]-player.length())*0.54-1.7)
	camera.position = player+Vector3.UP*(5.2+rise+jump_height)
	if pan.visible:
		position_pan()

func aimed():
	var from := camera.position
	var ray := PhysicsRayQueryParameters3D.create(from,from-camera.basis.z*REACH,2|4|8)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	# A growing sorted pile can cover a missed drop. Its marker remains selectable.
	if loose:
		var nearest := REACH
		var selected = null
		for b in loose:
			var offset: Vector3 = b.position - from
			var depth := offset.dot(-camera.basis.z)
			if depth <= 0 or offset.length() > nearest:
				continue
			if offset.cross(camera.basis.z).length() < 0.1 or (loose[b].position-from).cross(camera.basis.z).length() < 0.27:
				selected = b
				nearest = offset.length()
		if selected:
			return selected
	if hit.is_empty() and source and from.length() < radii[0]+REACH:
		# A centre ray can pass between staggered capsules. Sample the
		# first occupied patch, never a buried bean at table height.
		for step in 35:
			var point := from-camera.basis.z*(step+0.5)*SIZE
			if not bounds.has_point(point): continue
			var best := INF
			var nearest_bean = null
			for candidate in nearby(point,Vector3.ONE*0.095):
				var bean = candidate.collider.get_meta("bean")
				var d := point.distance_squared_to(bean.position)
				if d < best:
					best = d
					nearest_bean = bean
			if nearest_bean: return nearest_bean
	if hit.is_empty() or hit.collider.collision_layer == 4:
		return null
	return hit.collider.get_meta("bean")

func pick():
	var anchor = aimed()
	if not anchor or not (anchor.index >= 0 or loose.has(anchor)):
		return
	var pos: Vector3 = anchor.position
	var shade = anchor.get_meta("shade")
	for i in capacity:
		if i > 0:
			anchor = null
			var best := 12.25*SIZE*SIZE
			for hit in nearby(pos,Vector3.ONE*3.5*SIZE):
				var b = hit.collider.get_meta("bean")
				if held.has(b):
					continue
				if b.get_meta("shade") != shade or flights.has(b) or camera.position.distance_to(b.position)>REACH+0.5:
					continue
				var d := pos.distance_squared_to(b.position)
				if d < best:
					best = d
					anchor = b
			if not anchor:
				break
		take(anchor)
		held.append(anchor)
	layout()
	refresh()
	show_hand()

func landing() -> Vector3:
	var forward := -camera.basis.z
	var reach := 4.5
	if forward.y < -0.01:
		reach = minf(reach,camera.position.y*Vector2(forward.x,forward.z).length()/-forward.y)
	return player+Vector3.FORWARD.rotated(Vector3.UP,yaw)*reach

func zone() -> int:
	var point := landing()
	for k in range(1,6):
		if point.distance_to(centers[k]) <= radii[k] or player.distance_to(centers[k]) < radii[k]:
			return k
	return 0

func drop():
	var group := held
	for b in group:
		release_visual(b)
	held = []
	if zone() == group[0].get_meta("shade")+1:
		deposit(group)
		return

	sounds.effect("tap" if group.size() == 1 else "pour")
	# Misses are a separate pool. Only the player can recover these beans.
	var target := landing().clamp(-DROP_EXTENT,DROP_EXTENT)
	for i in group.size():
		var b = group[i]
		var spread := camera.basis.x*(i-(group.size()-1)*0.5)*1.08*SIZE
		var start := camera.position + Vector3.FORWARD.rotated(Vector3.UP,yaw)*0.9 + spread
		b.transform = Transform3D(b.get_meta("basis"),start)
		expose(b,8)
		b.proxy.continuous_cd = true
		b.proxy.collision_mask = 15
		var marker := Label3D.new()
		marker.text = "▼"
		marker.modulate = Color("ffdb77")
		marker.font_size = 52
		marker.pixel_size = 0.008
		marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		marker.no_depth_test = true
		add_child(marker)
		loose[b] = marker
		wake(b)
		b.proxy.linear_velocity = (target + spread - start).slide(Vector3.UP)*3.05
		b.proxy.angular_velocity = Vector3(1.2,0.5,2.0)
		render_body(b)
	refresh()

func deposit(group, pouring := false, landing_cue = null):
	if group.is_empty(): return
	if landing_cue == null:
		landing_cue = sounds.landing_cue(group.size())
	var mound = sorted_mounds[group[0].get_meta("shade")]
	var pile = piles[group[0].get_meta("shade")]
	var before := delivered.size()
	var old_radius: float = mound.radius
	for b in group:
		mound.reserve(pile.size())
		b.set_meta("slot",pile.size())
		b.set_meta("done",true)
		pile.append(b)
		delivered.append(b)
	if not pouring or mound.radius!=old_radius: layout()
	for b in group:
		var drop: float = b.position.y-mound.pose(b.get_meta("slot"),0).origin.y
		var duration := sqrt(maxf(0.02,drop)/14.7) if pouring else randf_range(0.24,0.37)
		flights[b] = {"start":b.transform,"age":0.0,"duration":duration,
			"arc":14.7*duration*duration if pouring else 6.6, "landing":landing_cue}
		for other in loose:
			if other.position.distance_squared_to(home(b)) < 4.0:
				wake(other)
	@warning_ignore("integer_division")
	var earned := delivered.size()/5 - before/5
	coins += earned
	if not pouring:
		sounds.payout(earned)
		reward(group.size(),earned)
		refresh()
	elif pour_ui_delay<=0:
		pour_ui_delay = 0.1
	if delivered.size() == COUNT:
		finish()

func _unhandled_input(event):
	if store.visible:
		if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_TAB, KEY_ESCAPE]:
			set_store(false)
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_M:
		if not finished and Time.get_ticks_msec() <= sorter_cheat_until:
			sorter_cheat_until = -1
			max_out_sorter(machines.back())
		return
	if grabbing and not event is InputEventMouseMotion: return
	if selected_machine:
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			if upgrades.visible: upgrades.back()
			else: close_shop()
		return
	if finished:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_SPACE:
				if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
					jump()
			KEY_ESCAPE:
				if preview_machine:
					preview_machine.queue_free()
					preview_machine = null
					placement_cost = 0
					pan.visible = restore_pan
					update_view()
					refresh()
					return
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
			KEY_C:
				coins += 100
				sounds.payout(100)
				refresh()
			KEY_TAB:
				if not preview_machine and not scooping:
					set_store(true)
				return
			KEY_1: equip_pan(false)
			KEY_2: equip_pan(true)
			KEY_R: restart()
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and event.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if event is InputEventMouseMotion:
		var sensitivity := 0.0025*camera.fov/78.0
		yaw -= event.screen_relative.x*sensitivity
		pitch = clampf(pitch-event.screen_relative.y*sensitivity,-1.52,1.45)
		update_view()
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		primary_action()
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT and event.pressed and carrying:
		if not player_pour and not fills.has(carrying) and can_fill():
			fill_jar(carrying)

func primary_action():
	if machine_action():
		return
	if pan.visible:
		use_pan()
	elif held:
		drop()
	else:
		pick()


func next_pan_price() -> int:
	return pan_price if pan_level == 0 else pan_upgrade_prices[pan_level-1]

func buy_spare():
	if finished or carrying or grabbing or preview_machine or not hands_free() or coins < spare_price:
		return
	coins -= spare_price
	pan.hide()
	carrying = Spare.new()
	add_child(carrying)
	carrying.build(self)
	update_view()
	set_store(false)

func buy_pan():
	if finished or pan_level >= 3 or coins < next_pan_price() or scooping:
		return
	coins -= next_pan_price()
	pan_level += 1
	pan.capacity = 30 + 10*(pan_level-1)
	pan.center_slots.clear()
	if pan_level == 1:
		equip_pan(true)
	refresh()

func equip_pan(enabled: bool):
	if finished or held or pan.cargo or scooping or carrying or preview_machine or (enabled and not pan_level):
		return
	pan.visible = enabled
	update_view()
	refresh()

func use_pan():
	if scooping:
		return
	if pan.cargo:
		if over_source():
			var returned := pan.withdraw(-1,pan.cargo.size())
			for bean in returned:
				release_visual(bean)
				restore_source_bean(bean)
			sounds.effect("pour")
			layout()
			refresh()
			return
		var group := pan.unload(zone()-1)
		for b in group:
			release_visual(b)
		if group:
			deposit(group)
		return
	if source.is_empty():
		return
	var anchor = aimed()
	var pos: Vector3
	if anchor and anchor.index >= 0:
		pos = anchor.position
	elif pitch < 0 and landing().length() <= radii[0] and camera.position.length() <= REACH:
		pos = landing()
	else:
		return
	# Lock the stroke to the selected surface, even if the player turns.
	if not anchor or loose.has(anchor):
		var best := INF
		for key in heights:
			if not heights[key]: continue
			var b = occupancy[top(key)]
			var distance := pos.distance_squared_to(b.position)
			if distance < best and camera.position.distance_to(b.position) <= REACH:
				best = distance
				anchor = b
		if best == INF:
			return
		pos = anchor.position
	sounds.effect("scoop")
	stroke = Scoop.new(self,pos)
	scooping = true
	refresh()

func position_pan():
	if not scooping: pan.follow_pitch(pitch,camera.fov)

func advance_scoop(dt):
	var done: bool = stroke.advance(dt)
	hint.text = "Scooping    ·    %d / %d" % [stroke.caught.size(),pan.capacity]
	if done:
		if stroke.caught: sounds.effect("pan")
		scooping = false
		stroke = null
		refresh()

func update_pan(dt):
	if scooping:
		advance_scoop(dt)
		return
	if pan.cargo.is_empty():
		hint.text = "Click the mixed pile to scoop up to %d beans" % pan.capacity
		return
	var sorting := -rad_to_deg(pitch) >= pan_down_angle_degrees
	pan.advance(dt,pan_beans_per_second*(1.0+0.3*(pan_level-1)),sorting,carried)
	if not pan.ready_to_empty:
		var action := "Sorting" if sorting else "Look down at least %d° to sort" % pan_down_angle_degrees
		hint.text = "%s    ·    %d / %d" % [action,int(pan.sorted_count),pan.cargo.size()]
		return
	var counts := [0,0,0,0,0]
	for b in pan.cargo:
		counts[b.get_meta("shade")] += 1
	var k := zone()-1
	if k >= 0 and counts[k]:
		hint.text = "Click to deliver %d %s beans" % [counts[k],NAMES[k]]
	else:
		var remaining := PackedStringArray()
		for i in 5:
			if counts[i]:
				remaining.append("%s %d" % [NAMES[i],counts[i]])
		hint.text = "Visit a matching pile    ·    "+"   /   ".join(remaining)

# Carried meshes inherit camera motion immediately, including mouse events
# between physics ticks. Only the world copy participates in the big batch.
func attach_visual(b, parent: Node3D) -> MeshInstance3D:
	var model = part(parent,batch.mesh,Vector3.ZERO,Color(COLORS[b.get_meta("shade")]))
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	carried[b] = model
	conceal(b)
	return model

func release_visual(b):
	var model: MeshInstance3D = carried[b]
	display(b,global_transform.affine_inverse()*model.global_transform)
	model.hide()
	model.queue_free()
	carried.erase(b)

func show_hand():
	for i in held.size():
		var pose := Transform3D(Basis.from_euler(Vector3(1.5,0,0.42)).scaled(Vector3.ONE*0.52),Vector3(0.88+(i%2)*0.47,-0.65-floorf(i/2.0)*0.33,-1.72)*SIZE)
		attach_visual(held[i],camera).transform = pose

func jump():
	var limit := 2 if delivered.size() >= DOUBLE_JUMP_BEANS else 1
	if jumps_used < limit:
		jump_velocity = JUMP_SPEED
		jumps_used += 1

func advance_jump(dt: float):
	jump_velocity -= GRAVITY * dt
	jump_height += jump_velocity * dt
	if jump_height <= 0.0:
		jump_height = 0.0
		jump_velocity = 0.0
		jumps_used = 0

func walk(move: Vector3, dt: float):
	player += move.normalized().rotated(Vector3.UP,yaw)*dt*10
	player = player.clamp(-WALK_EXTENT,WALK_EXTENT)
	for machine in machines:
		var local: Vector3 = machine.to_local(player)
		var spine := Vector3(0,0,clampf(local.z,machine.spine_start,machine.spine_end))
		var offset := local-spine
		if offset.length()<3.25:
			player = machine.to_global(spine+offset.normalized()*3.25)
	for machine in machines:
		if machine.rover:
			var delta: Vector3 = player-machine.rover.position
			if delta.length() < 1.35:
				player = machine.rover.position+delta.normalized()*1.35
	update_view()

func _physics_process(dt):
	frame_monitor.begin_tick()
	if pour_ui_delay>0:
		pour_ui_delay -= dt
		if pour_ui_delay<=0: refresh()
	advance_fills()
	frame_monitor.mark(0)
	update_mound(dt)
	frame_monitor.mark(1)
	if not finished:
		elapsed += dt
		for machine in machines:
			var before_tick: int = machine.contents[0].size()
			var started := Time.get_ticks_usec() if frame_monitor.benchmark_frame.is_valid() else 0
			machine.tick(dt)
			if started:
				var kind := 2 if machine is Industrial else (1 if machine is Optical else 0)
				frame_monitor.sorter_us[kind] += Time.get_ticks_usec() - started
			if machine is Industrial and selected_machine==machine:
				for i in 3:
					gate_choices[i].disabled = machine.away(i+1) or not machine.contents[i+1].is_empty()
			if not machine is Optical and machine.contents[0].size() < before_tick:
				sounds.machine_effect(machine, "sorter")
				sounds.machine_effect(machine, "jar")
		frame_monitor.mark(2)
		for worker in workers:
			step_worker(worker,dt)
		frame_monitor.mark(3)
		if grabbing:
			grab_bar.value = 1.0-grabbing.remaining_time()/grab_duration
			if grabbing.pending_take < 0:
				carrying = grabbing
				grabbing = null
				grab_bar.hide()
				update_view()
				refresh()
		if jumps_used and not grabbing:
			advance_jump(dt)
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				update_view()
		if not grabbing and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var move := Vector3(float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A)),0,float(Input.is_physical_key_pressed(KEY_S))-float(Input.is_physical_key_pressed(KEY_W)))
			walk(move,dt)
		if pan.visible:
			update_pan(dt)
		elif held:
			var k = held[0].get_meta("shade")+1
			var action := "Click to drop"
			if zone():
				action = "Click to sort" if zone()==k else "Wrong pile · Click to drop"
			hint.text = "%d × %s     /     %s" % [held.size(),NAMES[k-1],action]
		else:
			var b = aimed()
			var jump_hint := "double jump" if delivered.size() >= DOUBLE_JUMP_BEANS else "jump"
			hint.text = "Click to pick up  ·  "+NAMES[b.get_meta("shade")] if b else "WASD move  ·  Space %s  ·  Right click zoom  ·  Click to pick up  ·  Esc cursor" % jump_hint
		machine_hint()
		for b in loose:
			loose[b].position = b.position + Vector3.UP*0.25
		if loose:
			hint.text += "    ·    %d loose" % loose.size()
	frame_monitor.mark(4)
	advance_player_pour(dt)
	for b in flights.keys():
		if sorted_mounds[b.get_meta("shade")].advance(self,b,flights[b],dt):
			flights.erase(b)
	frame_monitor.mark(5)
	for b in active.keys():
		render_body(b)
		active[b] += dt
		var resting: bool = active[b] > 1.25 and b.proxy.linear_velocity.length_squared() < 0.01 and b.proxy.angular_velocity.length_squared() < 0.12
		if b.proxy.sleeping or resting:
			settle(b)
	frame_monitor.mark(6)

func buy_grab():
	if finished or capacity > grab_prices.size() or coins < grab_prices[capacity-1]:
		return
	coins -= grab_prices[capacity-1]
	capacity += 1
	refresh()

func part(parent,mesh,pos,color):
	var model := MeshInstance3D.new()
	model.mesh = mesh
	parent.add_child(model)
	model.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	model.material_override = material
	return model

func buy_worker():
	if not WORKER_PURCHASES or finished or coins < hire_price:
		return
	coins -= hire_price
	var cart := Node3D.new()
	add_child(cart)
	var person := CapsuleMesh.new()
	person.radius = 0.42
	person.height = 1.75
	part(cart,person,Vector3(-0.49,0.9,1.14),Color("ffe1a3"))
	var bin := BoxMesh.new()
	bin.size = Vector3(1.72,0.55,1.22)
	part(cart,bin,Vector3(0,0.55,0),Color("965432"))
	var wheel := CylinderMesh.new()
	wheel.top_radius = 0.28
	wheel.bottom_radius = 0.28
	wheel.height = 0.18
	for side in [-1,1]:
		part(cart,wheel,Vector3(0.48,0.29,side*0.62),Color("252e2c")).rotation.x = PI/2
	var lane := (workers.size()%2*2-1)*(1.6+1.7*floorf(workers.size()/2.0))
	var w := { "cart":cart,"cargo":[],"phase":0,"time":0.0,"lane":lane,"shade":workers.size()%5 }
	workers.append(w)
	cart.position = dock(w,0)
	refresh()

func dock(w,k):
	var direction: Vector3 = centers[w.shade+1].normalized()
	return direction*(radii[0]+0.9 if k==0 else 18.5-radii[w.shade+1]-0.8)+direction.cross(Vector3.UP)*w.lane

func step_worker(w,dt):
	w.time += dt
	match w.phase:
		0:
			w.cart.position = dock(w,0)
			if w.time >= load_seconds and source.size():
				w.time = 0.0
				var b = null
				for j in range(source.size()-1,-1,-1):
					if source[j].get_meta("shade")==w.shade:
						b = source[j]
						break
				if not b:
					if w.cargo:
						w.phase = 1
					else:
						w.shade = source.back().get_meta("shade")
					return
				take(b)
				w.cargo.append(b)
				layout()
				refresh()
			if w.cargo.size()==20 or (source.is_empty() and w.cargo.size()):
				w.phase = 1
				w.time = 0.0
		1,3:
			var t := smoothstep(0,travel_seconds,w.time)
			w.cart.position = dock(w,0).lerp(dock(w,1),t if w.phase==1 else 1-t)
			if w.time >= travel_seconds:
				w.phase = (w.phase+1)%4
				w.time = 0.0
		2:
			if w.time >= 0.5:
				deposit(w.cargo)
				w.cargo = []
				w.phase = 3
				w.time = 0.0
	for i in w.cargo.size():
		var b = w.cargo[i]
		var pos = w.cart.position+Vector3((i%4-1.5)*0.4,1+floorf(i/12.0)*0.26,(floori(i/4.0)%3-1)*0.36)
		display(b,Transform3D(Basis.IDENTITY,pos))
func style(color):
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(color)
	panel.set_corner_radius_all(14)
	return panel

func place(control,anchor,pos,size,font_size,parent=ui):
	parent.add_child(control)
	control.set_anchors_and_offsets_preset(anchor)
	control.position += pos
	control.custom_minimum_size = size
	control.size = size
	control.add_theme_font_size_override("font_size",font_size)
	if control is Label:
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE
		control.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		control.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		control.add_theme_color_override("font_color",Color("fff1cf"))
	if control is Button:
		control.focus_mode = Control.FOCUS_NONE
		for state in ["normal","hover","pressed","disabled"]:
			var shade = {"normal":"ffce72","hover":"ffe2a1","pressed":"efb453","disabled":"23443e"}[state]
			control.add_theme_stylebox_override(state,style(shade))
			control.add_theme_color_override("font_"+("" if state=="normal" else state+"_")+"color",Color("bdd3c8" if state=="disabled" else "23392e"))

func build_ui():
	add_child(ui)
	var banner := header
	place(banner,Control.PRESET_CENTER_TOP,Vector2(-400,0),Vector2(800,125),16)
	banner.add_theme_stylebox_override("panel",style("12362ff4"))
	for i in 5:
		var counter := Label.new()
		place(counter,Control.PRESET_CENTER_TOP,Vector2(-376+i*152,77),Vector2(144,38),18)
		counters.append(counter)
		var swatch := ColorRect.new()
		place(swatch,Control.PRESET_CENTER_TOP,Vector2(-380+i*152,89),Vector2(12,15),14)
		swatch.color = Color(COLORS[i])
		swatch.reparent(header)
	place(reticle,Control.PRESET_CENTER,Vector2(-3,-3),Vector2(6,6),12)
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dot = style("fff9df")
	dot.border_color = Color("102422")
	dot.set_border_width_all(1)
	reticle.add_theme_stylebox_override("panel",dot)
	place(stats,Control.PRESET_CENTER_TOP,Vector2(-360,12),Vector2(420,46),27)
	place(balance,Control.PRESET_CENTER_TOP,Vector2(60,12),Vector2(300,46),25)
	balance.add_theme_color_override("font_color",Color("ffcf73"))
	place(progress,Control.PRESET_CENTER_TOP,Vector2(-295,54),Vector2(590,7),12)
	progress.add_theme_font_size_override("font_size",1)
	progress.show_percentage = false
	progress.max_value = COUNT
	progress.add_theme_stylebox_override("background",style("23443e"))
	progress.add_theme_stylebox_override("fill",style("ffcf73"))
	place(grab_bar,Control.PRESET_CENTER,Vector2(-140,80),Vector2(280,14),12)
	grab_bar.show_percentage = false
	grab_bar.max_value = 1.0
	grab_bar.step = 0.0
	grab_bar.add_theme_stylebox_override("background",style("23443e"))
	grab_bar.add_theme_stylebox_override("fill",style("ffcf73"))
	var caption := Label.new()
	caption.text = "Grabbing"
	place(caption,Control.PRESET_CENTER_TOP,Vector2(-140,-36),Vector2(280,32),22,grab_bar)
	grab_bar.hide()
	place(hint,Control.PRESET_CENTER_BOTTOM,Vector2(-450,-105),Vector2(900,40),20)
	hint.add_theme_constant_override("outline_size",7)
	place(controls,Control.PRESET_CENTER_BOTTOM,Vector2(-400,-62),Vector2(800,44),21)
	controls.add_theme_constant_override("outline_size",7)
	ui.add_child(store)
	store.color = Color("081a20bf")
	store.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	store.hide()
	var panel := Panel.new()
	place(panel,Control.PRESET_CENTER,Vector2(-380,-220),Vector2(760,440),18,store)
	panel.add_theme_stylebox_override("panel",style("12362f"))
	var title := Label.new()
	title.text = "SHOP"
	place(title,0,Vector2(20,12),Vector2(720,54),32,panel)
	place(upgrade,0,Vector2(24,82),Vector2(228,100),18,panel)
	place(pan_button,0,Vector2(266,82),Vector2(228,100),18,panel)
	place(spare_button,0,Vector2(508,82),Vector2(228,100),18,panel)
	spare_button.pressed.connect(buy_spare)
	upgrade.pressed.connect(buy_grab)
	pan_button.pressed.connect(buy_pan)
	var buttons := [sorter_button,optical_button,industrial_button]
	for i in buttons.size():
		place(buttons[i],0,Vector2(24+i*242,198),Vector2(228,100),19,panel)
		buttons[i].pressed.connect(buy_sorter.bind(i==1,i==2))
	for button in buttons + [upgrade,pan_button,spare_button]:
		button.add_theme_stylebox_override("disabled",style("424b4c"))
		button.add_theme_color_override("font_disabled_color",Color("bdc3c3"))
	place(store_note,0,Vector2(20,310),Vector2(720,44),18,panel)
	var close := Button.new()
	place(close,0,Vector2(260,368),Vector2(240,48),18,panel)
	close.text = "Close   [Tab / Esc]"
	close.pressed.connect(set_store.bind(false))

func set_store(open: bool):
	store.visible = open
	reticle.visible = not open
	hint.visible = not open
	controls.visible = not open
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
	refresh()

func offer(button: Button, title: String, price: int, blocked := false):
	button.text = title + "\n" + ("MAX" if price < 0 else "%d coins" % price)
	button.disabled = blocked or price < 0 or coins < price

func refresh():
	if selected_machine: refresh_shop()
	var blocked := not hands_free() or carrying != null or preview_machine != null
	store_note.text = "Free your hands to buy a container or place a sorter." if blocked else "Sorters are charged on placement. Press Esc to cancel."
	offer(spare_button,"Spare container\n1,000 beans",spare_price,blocked)
	offer(industrial_button,"Industrial sorter",industrial_price,blocked)
	offer(optical_button,"Optical sorter",optical_price,blocked)
	offer(sorter_button,"Arduino sorter",sorter_price,blocked)
	var tier := mini(3,pan_level+1)
	var name_text := "Sheet Pan" if tier == 1 else "Sheet Pan %d" % tier
	name_text += "\n%d beans  ·  +%d%% speed" % [30+10*(tier-1),30*(tier-1)] if tier > 1 else "\n30 beans"
	offer(pan_button,name_text,-1 if pan_level >= 3 else next_pan_price())
	offer(upgrade,"Grab %d at a time" % mini(4,capacity+1),-1 if capacity > grab_prices.size() else grab_prices[capacity-1])
	controls.text = "[Tab] SHOP     ·     [1] Open hand     ·     [2] Sheet Pan" + (" (locked)" if not pan_level else "")
	if preview_machine:
		controls.text = "[Click] Place for %d coins     ·     [Esc] Cancel" % placement_cost
	stats.text = "%s / %s beans counted" % [delivered.size(),COUNT]
	progress.value = delivered.size()
	balance.text = "%d coins    ·    %d / 5" % [coins,delivered.size()%5]
	for i in 5:
		counters[i].text = "%s  %d" % [NAMES[i],piles[i].size()]
		signs[i].text = counters[i].text

func reward(n,earned):
	if is_instance_valid(recent_reward):
		recent_reward.queue_free()
	var label := Label.new()
	recent_reward = label
	var pos := get_viewport().get_visible_rect().size*0.5+Vector2.DOWN*85
	place(label,Control.PRESET_TOP_LEFT,pos-Vector2(140,35),Vector2(280,50),29)
	label.text = "+%d" % n
	if earned:
		label.text += "    +%d coin%s" % [earned,"s" if earned>1 else ""]
	label.add_theme_color_override("font_outline_color",Color("23392e"))
	label.add_theme_constant_override("outline_size",7)
	var rise := label.create_tween()
	rise.tween_property(label,"position:y",label.position.y-55,0.85)
	rise.parallel().tween_property(label,"modulate:a",0,0.45).set_delay(0.4)
	rise.tween_callback(label.queue_free)

func finish():
	sounds.effect("complete")
	if store.visible: set_store(false)
	controls.hide()
	if selected_machine: close_shop()
	finished = true
	if preview_machine: preview_machine.hide()
	update_view()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	reticle.hide()
	hint.hide()
	var panel := Panel.new()
	place(panel,Control.PRESET_CENTER,Vector2(-250,-175),Vector2(500,350),18)
	panel.add_theme_stylebox_override("panel",style("193c36"))
	var result := Label.new()
	place(result,Control.PRESET_CENTER,Vector2(-240,-152),Vector2(480,202),26)
	result.text = "All %d beans counted!\n\nTime   %02d:%02d\nCoins earned   %d\nWorkers hired   %d" % [COUNT,floori(elapsed/60),int(elapsed)%60,floori(COUNT/5.0),workers.size()]
	var again := Button.new()
	place(again,Control.PRESET_CENTER,Vector2(-130,76),Vector2(260,66),23)
	again.text = "Play again"
	again.pressed.connect(restart)


















func hands_free() -> bool:
	return not scooping and held.is_empty() and pan.cargo.is_empty()

func buy_sorter(optical := false, industrial := false):
	var cost := industrial_price if industrial else optical_price if optical else sorter_price
	if finished or carrying or preview_machine or coins<cost or not hands_free():
		return
	placement_cost = cost
	restore_pan = pan.visible
	if store.visible: set_store(false)
	pan.hide()
	if industrial:
		preview_machine = preload("sorter/industrial.tscn").instantiate()
	elif optical:
		preview_machine = preload("sorter/optical.tscn").instantiate()
	else:
		preview_machine = preload("sorter/machine.tscn").instantiate()
	add_child(preview_machine)
	preview_machine.build(self)
	update_preview()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	refresh()

func update_preview():
	var dist := clampf(5.2/tan(maxf(0.1,-pitch)),7.0,12)
	var pos := player+Vector3.FORWARD.rotated(Vector3.UP,yaw)*dist
	preview_machine.position = pos
	preview_machine.rotation.y = yaw
	var ok := true
	for point in preview_machine.footprint():
		if maxf(absf(point.x),absf(point.z)) >= HALF_EDGE - 4.5: ok = false
		for i in 6:
			if point.distance_to(centers[i])<radii[i]+3.4: ok = false
		for m in machines:
			for other in m.footprint():
				if point.distance_to(other)<9: ok = false
			if point.distance_to(m.to_global(m.dock_position()))<5: ok = false
		for jar in grounded:
			if point.distance_to(jar.position.slide(Vector3.UP))<4.2: ok = false
	var pad := preview_machine.to_global(preview_machine.dock_position())
	if maxf(absf(pad.x),absf(pad.z))>HALF_EDGE-2.5: ok = false
	for i in 6:
		if pad.distance_to(centers[i])<radii[i]+2.4: ok = false
	for jar in grounded:
		if pad.distance_to(jar.position.slide(Vector3.UP))<3.5: ok = false
	for m in machines:
		if pad.distance_to(m.to_global(m.dock_position()))<4.5: ok = false
		for point in m.footprint():
			if pad.distance_to(point)<5: ok = false
	preview_machine.set_valid(ok)

var grounded := {}

func ground_target() -> Array:
	var best := 10.0
	var result := []
	for jar in grounded:
		var p := camera.to_local(jar.global_position)
		if p.z>=0 or -p.z>=best: continue
		if Vector2(p.x,maxf(0,absf(p.y)-0.32*jar.scale.x)).length()<0.54*jar.scale.x:
			best = -p.z
			result = grounded[jar]
	return result

func clear_ground(point: Vector3, radius: float) -> bool:
	if maxf(absf(point.x),absf(point.z))>HALF_EDGE-radius: return false
	if player.distance_to(point)<radius+0.45: return false
	for i in 6:
		if point.distance_to(centers[i])<radii[i]+radius: return false
	for jar in grounded:
		if point.distance_to(jar.position.slide(Vector3.UP))<radius+0.56*jar.scale.x: return false
	for m in machines:
		if point.distance_to(m.to_global(m.dock_position()))<radius+2: return false
		if m.rover and point.distance_to(m.rover.position)<radius+1.4: return false
		for center in m.footprint():
			if point.distance_to(center)<radius+2.9: return false
	return true

func set_down():
	if not carrying or player_pour or fills.has(carrying): return
	var i := carrying.taken
	var size := carrying.input_scale if i==0 else carrying.jar_scale
	var point := landing()
	if not clear_ground(point,0.56*size): return
	var jar: Node3D = carrying.jars[i]
	jar.reparent(self,false)
	jar.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*size),point+Vector3.UP*0.69*size)
	grounded[jar] = [carrying,i]
	carrying.taken = -1
	carrying = null
	refresh()

func socket_target() -> Array:
	var best := INF
	var result := []
	for rack in machines:
		for i in rack.jars.size():
			if not (rack == carrying and i == carrying.taken) and not grounded.has(rack.jars[i]): continue
			if rack != carrying and carrying.limit(carrying.taken) != rack.limit(i): continue
			var p := camera.to_local(rack.to_global(rack.sockets[i]))
			var miss := Vector2(p.x,p.y).length()
			if p.z>=0 or -p.z>10 or miss>0.8*(rack.input_scale if i==0 else rack.jar_scale): continue
			if miss/-p.z<best:
				best = miss/-p.z
				result = [rack,i]
	return result

func fits_socket(beans: Array, rack: Machine, slot: int) -> bool:
	if beans.size()>rack.limit(slot): return false
	if slot==0 or rack.destination(slot)==0: return true
	for bean in beans:
		if bean.get_meta("shade")+1!=rack.destination(slot): return false
	return true

func can_exchange(rack: Machine, slot: int) -> bool:
	var k := carrying.taken
	# The displaced jar stays on the ground, where its color is unrestricted.
	return fits_socket(carrying.contents[k],rack,slot) and rack.contents[slot].size() <= carrying.limit(k)

var mixed_warning: Label

func warn_mixed():
	if is_instance_valid(mixed_warning): mixed_warning.queue_free()
	mixed_warning = Label.new()
	place(mixed_warning,Control.PRESET_CENTER,Vector2(-275,-104),Vector2(550,54),29)
	mixed_warning.text = "mixed beans not allowed"
	mixed_warning.add_theme_color_override("font_color",Color("ff997d"))
	mixed_warning.add_theme_constant_override("outline_size",8)
	var flash := mixed_warning.create_tween()
	flash.tween_property(mixed_warning,"modulate:a",0.4,0.12)
	flash.tween_property(mixed_warning,"modulate:a",1.0,0.12)
	flash.tween_property(mixed_warning,"modulate:a",0.0,0.35).set_delay(0.85)
	flash.tween_callback(mixed_warning.queue_free)

func attach_container(rack: Machine, slot: int):
	var k := carrying.taken
	if not can_exchange(rack,slot):
		if slot>0 and rack.destination(slot)>0 and carrying.contents[k] and not carrying.load_color(k):
			warn_mixed()
		return
	if rack == carrying and slot == k:
		carrying.dock()
	else:
		grounded[rack.jars[slot]] = [carrying,k]
		carrying.exchange_shell(slot,rack)
	carrying = null
	refresh()

func jar_target(include_outputs := false) -> Array:
	var best := INF
	var result := []
	for machine in machines:
		for i in machine.sockets.size():
			if (i==0 and machine.incoming) or machine.away(i) or (carrying and i!=0 and not include_outputs): continue
			var pos: Vector3 = camera.to_local(machine.to_global(machine.sockets[i]))
			var d := -pos.z
			if d<=0 or d>10: continue
			var size: float = machine.input_scale if i==0 else machine.jar_scale
			var miss := Vector2(pos.x,maxf(0,absf(pos.y)-0.34*size)).length()
			var score := Vector2(pos.x,pos.y).length()/d + d*0.001
			if miss<0.53*size and score<best:
				best = score
				result = [machine,i]
	return result

func aiming_at_rack() -> bool:
	var origin := carrying.to_local(camera.position)
	var dir := carrying.global_basis.inverse()*-camera.basis.z
	return carrying.rack_bounds.intersects_segment(origin,origin+dir*10)!=null

func can_fill() -> bool:
	if source.is_empty() or pitch>=0: return false
	var b = aimed()
	return (b and b.index >= 0) or (landing().length()<=radii[0] and camera.position.length()<=REACH)

var fills := {}

func fill_jar(machine: Machine):
	if not source or fills.has(machine): return
	var slot := machine.taken if carrying == machine else 0
	var count := mini(machine.limit(slot)-machine.contents[slot].size(),source.size())
	if count <= 0: return
	var point := landing()
	if carrying == machine:
		sounds.effect("scoop")
		var anchor = aimed()
		if anchor and anchor.index >= 0: point = anchor.position
		fills[machine] = Scoop.new(self,point,machine,slot)
		return
	else:
		sounds.machine_effect(machine, "scoop")
		# Trim the excess left by previous cuts before opening another patch.
		var site: int = excess.find_key(true) if excess else source.size()-1
		point = slots[site]
	fills[machine] = {"point":point,"remaining":count,"total":count,
		"candidates":[]}

func refill_patch(job):
	# Work down through successive exposed layers of the same scoop.
	var point: Vector3 = job.point
	var candidates: Array = job.candidates
	var radius := 1.5 if job.total > 100 else 0.85
	for hit in nearby(point,Vector3.ONE*radius):
		var b = hit.collider.get_meta("bean")
		if b.index >= 0: candidates.append(b)
	if not candidates:
		var best := INF
		for key in heights:
			if not heights[key]: continue
			var p: Vector3 = slots[top(key)]
			var distance := point.distance_squared_to(p)
			if distance < best:
				job.point = p
				best = distance
		return
	candidates.sort_custom(func(a,b): return point.distance_squared_to(a.position)>point.distance_squared_to(b.position))

func advance_fills():
	for machine in fills.keys():
		var job = fills[machine]
		if job is Scoop:
			if job.advance(get_physics_process_delta_time()): fills.erase(machine)
			continue
		if source and not job.candidates: refill_patch(job)
		for i in mini(job.remaining,clampi(ceili(job.total/30.0),4,34)):
			if not job.candidates or not source: break
			var b = job.candidates.pop_back()
			# A watched drone can run indefinitely without a hidden repair.
			# Limit accumulated cuts by skimming the outermost layer.
			if holes.size() >= maxi(1,ceili(source.size()*0.025)):
				b = occupancy[outer_slot()]
			if b.index < 0 or b.draw < 0: continue
			take(b)
			machine.contents[0].append(b)
			job.remaining -= 1
		machine.refresh_jar(0)
		layout()
		if not source or not job.remaining:
			fills.erase(machine)

func over_source() -> bool:
	return can_fill() or (pitch<0 and landing().length()<=radii[0] and camera.position.length()<=REACH)

func start_player_pour(pile: int, receiver = null, ground_slot := -1):
	if player_pour: return
	var pour = preload("sorter/player_pour.gd").new()
	pour.ground_slot = ground_slot
	if pour.begin(carrying,pile,receiver):
		player_pour = pour

func advance_player_pour(dt: float):
	if player_pour and player_pour.advance(dt):
		player_pour = null
		refresh()

func source_peak(count: int) -> float:
	# Invert the radial layer ordering used by make_pile.
	var p := slots[clampi(count-1,0,COUNT-1)]
	return p.y+Vector2(p.x,p.z).length()*0.498/0.86

func restore_source_bean(bean):
	bean.index = source.size()
	source.append(bean)
	classify(bean.index)
	var key = column_at[holes.find_key(true)]
	var site: int = columns[key][heights[key]]
	expose(bean,2)
	add_top(bean,site,true)
	var delta: Vector3 = slots[site]-bean.position
	var axis := Vector3.UP.cross(delta)
	if axis.length_squared()<0.00001: axis = Vector3.RIGHT
	# Extend the normal fall with a roll axis and the original packed pose.
	falling[bean] = [bean.transform,0.0,0.14+delta.length()/6.0,
		axis.normalized(),Transform3D(bean.get_meta("basis"),slots[site])]

func fill_container(rack: Machine, slot: int):
	var beans: Array = rack.contents[slot]
	var space := rack.limit(slot)-beans.size()
	if space <= 0: return
	var required := rack.destination(slot) if slot > 0 and not rack.away(slot) else 0
	var group := []
	if held:
		for bean in held.duplicate():
			if group.size() >= space: break
			if required and bean.get_meta("shade")+1 != required: continue
			held.erase(bean)
			group.append(bean)
	elif pan.cargo:
		var color: int = required if required else rack.load_color(slot)
		group = pan.withdraw(color-1,space)
	if group.is_empty(): return
	for bean in group:
		release_visual(bean)
		conceal(bean)
	beans.append_array(group)
	rack.refresh_jar(slot)
	sounds.effect("tap" if group.size()==1 else "pour")
	refresh()

# The HUD and left click resolve the same target in the same order.
func container_action(execute := false) -> String:
	if player_pour: return "Pouring"
	if fills.has(carrying): return "Scooping"
	var k := carrying.taken
	var count: int = carrying.contents[k].size()
	var blocked := "Aim at clear ground to set down"
	var ground := ground_target() if count else []
	if ground:
		var other: Machine = ground[0]
		var index: int = ground[1]
		var room: int = other.limit(index)-other.contents[index].size()
		if room > 0:
			if execute: start_player_pour(0,other,index)
			var label := "spare container" if other is Spare else "container"
			return "Click to pour %d into %s" % [mini(count,room),label]
		return "Container full"
	var socket := socket_target()
	if socket:
		var compatible := can_exchange(socket[0],socket[1])
		if execute: attach_container(socket[0],socket[1])
		if not compatible: return "Incompatible contents"
		return "Click to attach to "+socket[0].jar_name(socket[1])
	if count:
		var receiver := jar_target(true)
		if receiver and receiver[1]==0:
			if receiver[0].contents[0].size() >= receiver[0].input_capacity: return "Input full"
			if execute: start_player_pour(0,receiver[0])
			return "Click to top up input"
		var pile := carrying.load_color(k)
		if receiver and receiver[0].destination(receiver[1])>0 and not pile:
			if execute: warn_mixed()
			return "Incompatible contents"
		if pile and zone() == pile:
			if execute: start_player_pour(pile)
			return "Click to deliver to the %s pile" % NAMES[pile-1]
		if over_source():
			var top_up := count < carrying.limit(k) and not source.is_empty()
			if execute: start_player_pour(0)
			return "Click to return beans to the mixed pile" + ("   ·   Right-click to scoop more" if top_up else "")
	elif can_fill():
		if execute: fill_jar(carrying)
		return "Click to scoop from the mixed pile"
	if not carrying is Spare and aiming_at_rack():
		var compatible := can_exchange(carrying,k)
		if execute: attach_container(carrying,k)
		return "Click to reattach" if compatible else "Incompatible contents"
	var size := carrying.input_scale if k==0 else carrying.jar_scale
	if not clear_ground(landing(),0.56*size): return blocked
	if execute: set_down()
	return "Click to set down"

func machine_action() -> bool:
	if player_pour or (carrying and fills.has(carrying)): return true
	if preview_machine:
		if preview_machine.valid and coins >= placement_cost:
			coins -= placement_cost
			placement_cost = 0
			preview_machine.place()
			machines.append(preview_machine)
			sorter_cheat_until = Time.get_ticks_msec() + 1000
			preview_machine = null
			refresh()
		return true
	if carrying:
		container_action(true)
		return true
	var placed_jar := ground_target()
	if not scooping and (held or pan.cargo):
		var container := placed_jar if placed_jar else jar_target()
		if container:
			fill_container(container[0],container[1])
			return true
	if placed_jar and hands_free():
		carrying = placed_jar[0]
		grounded.erase(carrying.jars[placed_jar[1]])
		pan.hide()
		carrying.detach(placed_jar[1])
		update_view()
		refresh()
		return true
	var selected := panel_target()
	if selected:
		open_shop(selected)
		return true
	var target := jar_target()
	if target.is_empty(): return false
	if not hands_free(): return true
	var m: Machine = target[0]
	var i: int = target[1]
	pan.hide()
	begin_grab(m,i)
	return true

func begin_grab(m: Machine, i: int):
	m.detach(i)
	if m.pending_take >= 0:
		grabbing = m
		grab_duration = m.remaining_time()
		grab_bar.value = 0
		grab_bar.show()
	else:
		carrying = m
	update_view()
	refresh()

func machine_hint():
	if grabbing:
		hint.text = ""
		return
	if preview_machine:
		update_preview()
		hint.text = "Click to place the sorter" if preview_machine.valid else "Leave room for the sorter and its drone dock"
	elif carrying:
		var k := carrying.taken
		var n: int = carrying.contents[k].size()
		var action := container_action()
		hint.text = "%s   %d / %d    ·    %s" % [carrying.jar_name(k),n,carrying.limit(k),action]
	elif not scooping and (held or pan.cargo):
		var container := ground_target()
		if not container: container = jar_target()
		if container:
			var rack: Machine = container[0]
			var slot: int = container[1]
			var count: int = rack.contents[slot].size()
			var color: int = rack.destination(slot) if slot > 0 and not rack.away(slot) else 0
			if not color and pan.cargo: color = rack.load_color(slot)
			var what: String = NAMES[color-1] if color else "all"
			hint.text = "Container full" if count>=rack.limit(slot) else "Click to add %s beans   (%d / %d)" % [what,count,rack.limit(slot)]
		elif pan.cargo and over_source():
			hint.text = "Click to return all pan beans to the mixed pile"
	elif hands_free() and ground_target():
		var placed_jar := ground_target()
		hint.text = "Click to pick up container   ·   %d beans" % placed_jar[0].contents[placed_jar[1]].size()
	elif panel_target():
		hint.text = "Click for upgrades and color settings" if panel_target() is Optical else "Click for sorter upgrades"
	elif hands_free():
		var target := jar_target()
		if target:
			var i: int = target[1]
			var n: int = target[0].contents[i].size()
			var m: Machine = target[0]
			hint.text = "Click to take %s   ·   %d / %d" % [m.jar_name(i),n,m.limit(i)]

var selected_machine: Machine
var shade_layer := ColorRect.new()
var shop_title := Label.new()
var upgrades := preload("sorter/upgrades.gd").new()
var pickup_sliders := [HSlider.new(),HSlider.new()]
var pickup_labels := [Label.new(),Label.new()]
var gate_choices := [OptionButton.new(),OptionButton.new(),OptionButton.new()]
var color_choice := OptionButton.new()
var reject_choice := OptionButton.new()
var shop_panel := Panel.new()
var shop_close := Button.new()
var idle_delivery := CheckBox.new()

func panel_target() -> Machine:
	for m in machines:
		var origin: Vector3 = m.to_local(camera.global_position)
		var ray: Vector3 = m.global_basis.inverse() * -camera.global_basis.z
		if origin.z > m.panel_bounds.position.z and m.panel_bounds.intersects_segment(origin,origin+ray*REACH) != null:
			return m
	return null

func build_shop():
	ui.add_child(shade_layer)
	shade_layer.color = Color("081a20ab")
	shade_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := shop_panel
	place(panel,Control.PRESET_CENTER,Vector2(-250,-290),Vector2(500,580),18,shade_layer)
	panel.add_theme_stylebox_override("panel",style("12362f"))
	place(shop_title,0,Vector2(16,12),Vector2(468,84),22,panel)
	var button := Button.new()
	place(button,0,Vector2(24,100),Vector2(452,46),18,panel)
	button.text = "Upgrades"
	button.pressed.connect(func():
		shop_panel.hide()
		upgrades.show()
		upgrades.queue_redraw()
	)
	upgrades.setup(self)
	for i in 2:
		var slider: HSlider = pickup_sliders[i]
		place(pickup_labels[i],0,Vector2(24,150+64*i),Vector2(452,30),17,panel)
		place(slider,0,Vector2(24,180+64*i),Vector2(452,26),16,panel)
		slider.min_value = 1
		slider.max_value = 100
		slider.step = 1
		slider.value_changed.connect(change_pickup.bind(i))
	place(reject_choice,0,Vector2(24,286),Vector2(452,40),17,panel)
	for i in gate_choices.size():
		var choice: OptionButton = gate_choices[i]
		place(choice,0,Vector2(24+152*i,336),Vector2(148,40),16,panel)
		choice.fit_to_longest_item = false
		for color in NAMES:
			choice.add_item("%d · %s" % [i+1,color])
		choice.item_selected.connect(change_gate.bind(i))
	place(color_choice,0,Vector2(24,336),Vector2(452,40),17,panel)
	for color in NAMES:
		color_choice.add_item("Output color · "+color)
	color_choice.item_selected.connect(change_color)
	reject_choice.item_selected.connect(change_receiver)
	place(idle_delivery,0,Vector2(24,384),Vector2(452,38),17,panel)
	idle_delivery.text = "Deliver partial jars after 1 second idle"
	idle_delivery.toggled.connect(func(enabled: bool):
		selected_machine.deliver_when_idle = enabled
	)
	var close := shop_close
	place(close,0,Vector2(150,510),Vector2(200,46),18,panel)
	close.text = "Close   ·   Esc"
	close.pressed.connect(close_shop)

func open_shop(machine: Machine):

	selected_machine = machine
	shop_panel.show()
	upgrades.hide()
	var height := 494 if machine is Optical else 328
	idle_delivery.position.y = height-110
	idle_delivery.set_pressed_no_signal(machine.deliver_when_idle)
	shop_panel.custom_minimum_size.y = height
	shop_panel.size.y = height
	shop_panel.offset_top = -height/2.0
	shop_panel.offset_bottom = height/2.0
	shop_close.position.y = height-62
	if machine is Optical:
		refresh_receivers(machine)
	refresh_shop()
	shade_layer.show()
	reticle.hide()
	hint.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func close_shop():
	selected_machine = null
	shade_layer.hide()
	reticle.show()
	hint.show()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func prices() -> Array:
	var m := selected_machine
	return [speed_prices[m.speed_level] if m.speed_level < 2 else -1,
		-1 if m.rover else delivery_price, -1 if m.flyer else input_price]

func refresh_receivers(machine: Optical):
	reject_choice.clear()
	reject_choice.add_item("Rejects → Big pile",0)
	for i in machines.size():
		var other = machines[i]
		if other == machine: continue
		var kind := "Industrial" if other is Industrial else "Optical" if other is Optical else "Arduino"
		reject_choice.add_item("Rejects → %s #%d input" % [kind,i+1],i+1)
		if other == machine.reject_receiver:
			reject_choice.select(reject_choice.item_count-1)
	var pile := machine.matching_pile
	if pile:
		reject_choice.add_item("Rejects → %s pile" % NAMES[pile-1],machines.size()+pile)
		if machine.reject_pile == pile:
			reject_choice.select(reject_choice.item_count-1)
	elif machine.reject_pile:
		reject_choice.select(-1)
		reject_choice.text = "Rejects → Waiting for %s" % NAMES[machine.reject_pile-1]

func change_receiver(index: int):
	var id := reject_choice.get_item_id(index)
	selected_machine.reject_receiver = machines[id-1] if id > 0 and id <= machines.size() else null
	selected_machine.reject_pile = maxi(0,id-machines.size())

func change_gate(index: int, gate: int):
	var m := selected_machine as Industrial
	if not m: return
	if not m.contents[gate+1] and not m.away(gate+1) and index not in m.targets:
		m.targets[gate] = index
		m.refresh_jar(gate+1)
	refresh_shop()

func change_color(index: int):
	var m := selected_machine
	if m.contents[1]: return
	m.target = index
	m.refresh_jar(1)
	refresh_shop()

func change_pickup(value: float, i: int):
	if i == 0:
		selected_machine.output_percent = int(value)
	else:
		selected_machine.reject_percent = int(value)
	update_pickup(i,int(value))

func update_pickup(i: int, percent: int):
	var count := roundi(selected_machine.capacity*percent/100.0)
	pickup_labels[i].text = "%s minimum   ·   %d%%   (%d beans)" % ["Output" if i==0 else "Reject",percent,count]
	pickup_sliders[i].set_value_no_signal(percent)

func refresh_shop():
	var m := selected_machine
	var optical := m is Optical
	var level := m.speed_level
	var kind := "Industrial" if m is Industrial else "Optical" if optical else "Arduino"
	var speed := "%s s per bean" % Machine.INTERVALS[level]
	update_pickup(0,m.output_percent)
	for control in [pickup_labels[1],pickup_sliders[1],reject_choice,color_choice]:
		control.visible = optical
	color_choice.visible = optical and not m is Industrial
	for i in gate_choices.size():
		var choice: OptionButton = gate_choices[i]
		choice.visible = m is Industrial
		if m is Industrial:
			choice.select(m.targets[i])
			choice.disabled = not m.contents[i+1].is_empty() or m.away(i+1)
			choice.tooltip_text = "Empty and return this jar to change its color" if choice.disabled else "Select a distinct color"
			for shade in NAMES.size():
				choice.set_item_disabled(shade,shade in m.targets and shade!=m.targets[i])
	if optical:
		speed = "%d beans/sec" % m.rates[level]
		update_pickup(1,m.reject_percent)
		color_choice.select(m.target)
		color_choice.disabled = not m.contents[1].is_empty()
		color_choice.text = color_choice.get_item_text(m.target)
		if color_choice.disabled:
			color_choice.text += "  ·  Empty output to change"
	shop_title.text = "%s sorter #%d     ·     %d coins\n%s" % [kind,machines.find(m)+1,coins,speed]
	upgrades.queue_redraw()

func increase_sorter_speed(machine: Machine):
	if not machine is Optical:
		var level := machine.speed_level
		machine.elapsed *= float(Machine.INTERVALS[level+1]) / Machine.INTERVALS[level]
	machine.speed_level += 1

func max_out_sorter(machine: Machine):
	while machine.speed_level < 2:
		increase_sorter_speed(machine)
	if not machine.rover: machine.install(false)
	if not machine.flyer: machine.install(true)
	for drone in [machine.rover, machine.flyer]:
		drone.speed_level = 2
		drone.equipped = true
	refresh()

func purchase(i: int):
	if not selected_machine or finished: return
	if i >= 3:
		var drone = selected_machine.rover if i < 6 else selected_machine.flyer
		if not drone: return
		var branch := (i-3)%3
		var price: int = equipment_price if branch==2 else drone_speed_prices[branch]
		if coins < price: return
		if branch==2:
			if drone.equipped: return
			drone.equipped = true
		else:
			if drone.speed_level != branch: return
			drone.speed_level += 1
		coins -= price
		refresh()
		return
	var cost: int = prices()[i]
	if cost < 0 or coins < cost: return
	coins -= cost
	if i == 0:
		increase_sorter_speed(selected_machine)
	else:
		selected_machine.install(i == 2)
	refresh()
