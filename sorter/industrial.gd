extends "res://sorter/optical.gd"

const COLUMNS := 100
var targets := [0,1,2]
var paths := []
var gates: Array[Vector3] = []
var tips: Array[Vector3] = []
var lights := []
var feed_point: Vector3
var discharge: Vector3

func _init():
	super()
	spine_start = -4.0
	spine_end = 2.0
	rack_bounds = AABB(Vector3(-2.95,0,-5.45),Vector3(5.9,11.2,9.1))
	input_capacity = 2000
	reject_slot = 4
	rates = [30,40,50]
	belt_slots = 48
	contents = [[],[],[],[],[]]
	falling = [{},{},{},{},{}]
	fill_level = [-1,-1,-1,-1,-1]

func build(table):
	super.build(table)
	feed_point = $Belt.transform * $Belt/Feed.position
	discharge = $Belt.transform * $Belt/Discharge.position
	for i in 3:
		var gate: Node3D = get_node("Gate%d" % (i+1))
		gates.append(gate.position)
		tips.append(gate.transform * gate.get_node("Tip").position)
		lights.append([gate.get_node("Light"),get_node("Lamp%d" % (i+1))])

func jar_name(i: int) -> String:
	if i==0: return "Input"
	if i==reject_slot: return "Rejects"
	return game.NAMES[targets[i-1]]

func destination(i: int) -> int:
	return 0 if i==reject_slot else targets[i-1]+1

func route(bean) -> int:
	var index := targets.find(bean.get_meta("shade"))
	return reject_slot if index<0 else index+1

# A column empties from below, leaving a vacancy at the top of the stack.
func input_paths(_variant: int) -> Array:
	if paths.is_empty():
		for i in input_capacity:
			paths.append(PackedInt32Array(range(i%COLUMNS,i+1,COLUMNS)))
	return paths

func apply_input_deposit(index: int):
	var column := index%COLUMNS
	var angle := column*2.399963
	var radius := 0.43*sqrt((column+0.5)/COLUMNS)
	var height := -0.57+0.059*floorf(float(index)/COLUMNS)
	var center := Vector3(radius*cos(angle),height,radius*sin(angle))
	var rotation := Basis(Vector3.UP,index*2.399963)
	set_input_pose(index,Transform3D(rotation,center),BUCKETS.BEAN_SCALE)

func update_stream(state: String, interval: float, feed: Array):
	status.text = state
	for i in 3:
		for light in lights[i]:
			light.material_override.albedo_color = Color(game.COLORS[targets[i]])
	var upcoming := [0,0,0,0,0]
	for j in belt_slots:
		var model: MeshInstance3D = stream[j]
		model.visible = not away(0) and j<hopper.exits.size()
		if not model.visible: continue
		var bean = feed[-1-j]
		var k := route(bean)
		var index := mini(contents[k].size()+upcoming[k],capacity-1)
		upcoming[k] += 1
		var t := clampf(1.0-(j+1-elapsed/interval)/hopper.spans[j],0,1)
		var level: int = speed_level if fill_level[k]<0 else fill_level[k]
		var entry := run_pose(k,index,level,RUNS.frame_at(level,0))
		entry.origin = sockets[k]+entry.origin*jar_scale
		entry.basis = entry.basis.scaled(Vector3.ONE*BUCKETS.BEAN_SCALE)
		var pose := hopper.outlet(j,minf(1,t/0.12),sockets[0],input_scale)
		# Spread successive beans over the width of the slide.
		var lane := Vector3.RIGHT*0.74*sin((bean.get_instance_id()%10007)*2.399963)
		var reject := k==reject_slot
		var gate := discharge if reject else gates[k-1]
		var launch := 0.22+0.62*feed_point.distance_to(gate)/feed_point.distance_to(discharge)
		if t<0.18:
			pose.origin = pose.origin.lerp(feed_point+lane,smoothstep(0.12,0.18,t))
		elif t<launch:
			pose.origin = feed_point.lerp(gate,(t-0.18)/(launch-0.18))+lane
		else:
			var tip := gate+lane if reject else tips[k-1]
			var drop := launch if reject else launch+0.20
			if t<drop:
				var u := (t-launch)/(drop-launch)
				pose.origin = (gate+lane).lerp(tip,u)
				pose.origin.y += 0.65*u*(1-u)
			else:
				var u := (t-drop)/(1.0-drop)
				pose = pose.interpolate_with(entry,u)
				pose.origin = tip.lerp(entry.origin,u)
				pose.origin.y = lerpf(tip.y,entry.origin.y,u*u)
		model.material_override.albedo_color = Color(game.COLORS[bean.get_meta("shade")])
		model.transform = pose
