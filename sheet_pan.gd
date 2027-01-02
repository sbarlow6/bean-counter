extends Node3D

var capacity := 30
const WIDTH := 2.56
const DEPTH := WIDTH * 9.0 / 16.0
const LIP := DEPTH / 2.0 - 0.022
const CORNERS := [Vector2(-1,-1),Vector2(1,-1),Vector2(-1,1),Vector2(1,1)]
const BED := 0.061
var cargo := []
var paths := {}
var sorted_count := 0.0
var ready_to_empty := false

func _ready():
	rotation.x = deg_to_rad(53)
	position = Vector3(0,-0.46,-2.65)
	# A shallow enamel base, raised sides and rolled edges.
	piece(Vector3.ZERO,Vector3(WIDTH-0.04,0.025,DEPTH-0.04),"e9e8e4")
	for side in [-1,1]:
		piece(Vector3(0,0.035,side*LIP),Vector3(WIDTH-0.04,0.075,0.019),"c7ced5")
		piece(Vector3(0,0.075,side*LIP),Vector3(WIDTH,0.014,0.044),"ffffff")
		piece(Vector3(side*(WIDTH/2-0.022),0.035,0),Vector3(0.02,0.075,DEPTH-0.04),"c7ced5")
		piece(Vector3(side*(WIDTH/2-0.022),0.075,0),Vector3(0.044,0.014,DEPTH-0.04),"ffffff")

func follow_pitch(pitch: float, fov: float):
	# Place the far lip in projected screen space, independent of resolution.
	var down := clampf(-pitch/1.52,0.0,1.0)
	transform = Transform3D(Basis(Vector3.RIGHT,deg_to_rad(lerpf(53.0,90.0,down))),Vector3(0,0,-2.65))
	var rim := basis * Vector3(0,0.082,-DEPTH/2)
	var screen_y := lerpf(-0.978,0.987,down) - 0.18*smoothstep(0,0.035,pitch)
	position.y = screen_y * tan(deg_to_rad(fov)*0.5) * (-position.z-rim.z) - rim.y

func piece(at: Vector3, size: Vector3, tint: String):
	var model := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(tint)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box.material = mat
	model.mesh = box
	model.position = at
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(model)

var center_slots: Array[Vector3] = []

# Keep the same landing spots throughout the scoop and subsequent sorting.
func scatter_center():
	# Work in bean lengths and widths so the spacing follows the bean shape.
	var bounds := Vector2(0.45/0.214,0.59/0.15)
	var points: Array[Vector2] = []
	for i in capacity:
		points.append(Vector2(randf_range(-1,1),randf_range(-1,1))*bounds)
	# Separate close neighbors without snapping them to rows.
	for step in 100:
		var settled := true
		for i in points.size():
			for j in i:
				var delta := points[i]-points[j]
				if delta.length_squared() >= 1.002:
					continue
				settled = false
				var push := (delta.normalized()*1.01-delta)*0.55
				points[i] = (points[i]+push).clamp(-bounds,bounds)
				points[j] = (points[j]-push).clamp(-bounds,bounds)
		if settled:
			break
	center_slots.clear()
	for point in points:
		center_slots.append(Vector3(point.x*0.214,BED,point.y*0.15))
	center_slots.sort_custom(func(a,b): return a.length_squared() < b.length_squared())

func center_slot(i: int) -> Vector3:
	if center_slots.is_empty():
		scatter_center()
	return center_slots[i]

func corner_slot(shade: int, i: int) -> Vector3:
	var corner: Vector2 = CORNERS[shade]
	# Stack unusually large groups in layers of twelve inside the rim.
	var layer := floori(i/12.0)
	var col := i%3
	var row := floori((i%12)/3.0)
	return Vector3(corner.x*(1.116-col*0.222+randf_range(-0.006,0.006)),BED+layer*0.094,corner.y*(0.563-row*0.155+randf_range(-0.008,0.008)))

func fill(beans: Array):
	cargo = beans
	ready_to_empty = false
	sorted_count = 0
	paths.clear()
	var picks := []
	var burgundy := []
	for i in cargo.size():
		var b = cargo[i]
		if b.get_meta("shade") < CORNERS.size():
			picks.append(b)
		else:
			burgundy.append(b)
		paths[b] = {
			"start": center_slot(i),
			"angle": randf_range(-0.42,0.42),
			"bend": randf_range(-0.09,0.09),
			"lift": randf_range(0.105,0.16),
			"end_angle": randf_range(-0.22,0.22)
		}
	picks.shuffle()
	var counts := [0,0,0,0]
	for i in picks.size():
		var b = picks[i]
		var shade: int = b.get_meta("shade")
		paths[b].target = corner_slot(shade,counts[shade])
		paths[b].order = i
		counts[shade] += 1
	# Close gaps in the center in original pickup order.
	for i in burgundy.size():
		var path: Dictionary = paths[burgundy[i]]
		path.target = center_slot(i)
		path.order = picks.size()+i

func advance(dt: float, speed: float, sorting: bool, carried: Dictionary):
	if sorting and not ready_to_empty:
		sorted_count = minf(cargo.size(),sorted_count+dt*speed)
		ready_to_empty = sorted_count >= cargo.size()
	for b in cargo:
		var path: Dictionary = paths[b]
		var t := smoothstep(0.0,0.92,sorted_count-path.order)
		var start: Vector3 = path.start
		var target: Vector3 = path.target
		var pos := start.lerp(target,t)
		var arc := sin(PI*t)*minf(1.0,start.distance_to(target)*3.0)
		pos.y += arc*path.lift
		pos.z += arc*path.bend
		var angle := lerpf(path.angle,path.end_angle,t)
		carried[b].transform = Transform3D(Basis(Vector3.UP,angle),pos)

func unload(shade: int) -> Array:
	if not ready_to_empty: return []
	return withdraw(shade,cargo.size())

func withdraw(shade: int, limit: int) -> Array:
	var group := []
	var removed := []
	for b in cargo.duplicate():
		if group.size() >= limit: break
		if shade >= 0 and b.get_meta("shade") != shade: continue
		group.append(b)
		removed.append(paths[b].order)
		cargo.erase(b)
		paths.erase(b)
	# Preserve progress when only part of an unsorted load was transferred.
	removed.sort()
	removed.reverse()
	for order in removed:
		for path in paths.values():
			if path.order > order: path.order -= 1
		if sorted_count > order: sorted_count = maxf(order,sorted_count-1)
	if cargo.is_empty():
		center_slots.clear()
		ready_to_empty = false
		sorted_count = 0
	return group
