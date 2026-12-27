extends Node3D

const CAPACITY := 30
const WIDTH := 2.56
const DEPTH := WIDTH * 9.0 / 16.0
const LIP := DEPTH / 2.0 - 0.022
const ROWS := 6
const COLUMN_STEP := 0.235
const GAP := 0.07
const BED := 0.061
var cargo := []
var paths := {}
var swaps := []
var applied := 0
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

func fill(beans: Array):
	cargo = beans
	ready_to_empty = false
	sorted_count = 0
	var groups := [[],[],[],[],[]]
	for i in cargo.size():
		var b = cargo[i]
		groups[b.get_meta("shade")].append(b)
		paths[b] = [Vector3.ZERO,randf_range(-0.65,0.65)]
	# Reserve enough columns for each shade, even for a single-color scoop.
	var width := 0.0
	for group in groups:
		if group:
			width += ceili(float(group.size())/ROWS)*COLUMN_STEP+GAP
	var x := (COLUMN_STEP+GAP-width)/2
	var order := 0
	var ordered := []
	for group in groups:
		if group.is_empty():
			continue
		for j in group.size():
			var row_count := mini(ROWS,group.size()-ROWS*floori(float(j)/ROWS))
			var target := Vector3(x+floori(float(j)/ROWS)*COLUMN_STEP,BED,(j%ROWS-(row_count-1)*0.5)*0.21)
			paths[group[j]].append_array([target,order])
			ordered.append(group[j])
			order += 1
		x += ceili(float(group.size())/ROWS)*COLUMN_STEP+GAP

	# Plan exchanges on a copy so every paused bean has its own space.
	swaps.clear()
	applied = 0
	var occupied := cargo.duplicate()
	for i in cargo.size():
		paths[cargo[i]][0] = paths[ordered[i]][2]
	for i in cargo.size():
		var target = ordered[i]
		var j := occupied.find(target)
		swaps.append([target,occupied[i]])
		occupied[j] = occupied[i]
		occupied[i] = target

func advance(dt: float, speed: float, sorting: bool, carried: Dictionary):
	if sorting and not ready_to_empty:
		sorted_count = minf(cargo.size(),sorted_count+dt*speed)
		ready_to_empty = sorted_count >= cargo.size()
	while applied < int(sorted_count):
		var pair = swaps[applied]
		var old = paths[pair[0]][0]
		paths[pair[0]][0] = paths[pair[1]][0]
		paths[pair[1]][0] = old
		applied += 1
	for b in cargo:
		var path = paths[b]
		var pos: Vector3 = path[0]
		var angle: float = 0.0 if path[3] < applied else path[1]
		if not ready_to_empty:
			var pair = swaps[applied]
			var side: int = pair.find(b)
			if side >= 0:
				var t := smoothstep(0,1,sorted_count-applied)
				pos = pos.lerp(paths[pair[1-side]][0],t)
				pos.y += sin(t*PI)*(0.19 if side==0 else 0.015)
				if side==0:
					angle *= 1-t
		var pose := Transform3D(Basis(Vector3.UP,angle),pos)
		carried[b].transform = pose
func unload(shade: int) -> Array:
	var group := []
	if ready_to_empty:
		for b in cargo.duplicate():
			if b.get_meta("shade")==shade:
				group.append(b)
				cargo.erase(b)
				paths.erase(b)
	if cargo.is_empty():
		ready_to_empty = false
		sorted_count = 0
	return group




