extends RefCounted

const DATA = preload("hopper_paths.res")
var paths: Array
class Fall:
	var start: Transform3D
	var current: Transform3D
	var age: float
	var duration: float

	func _init(pose: Transform3D, delay: float, seconds: float):
		start = pose
		current = pose
		age = -delay
		duration = seconds

var moving: Dictionary[int, Fall] = {}
# In-flight beans remain owned by the input until their output accepts them.
# They occupy the tail of contents in reverse delivery order.
var exits: Array[Transform3D] = []
var spans: Array[float] = []
var pipeline := 1

func reset():
	moving.clear()
	exits.clear()
	spans.clear()
	pipeline = 1

func next(feed: Array):
	if exits: return feed.back()
	return feed[paths[feed.size()-1][0]]

func release(machine, span: float):
	var feed: Array = machine.contents[0]
	var batch: MultiMesh = machine.displays[0]
	var count := batch.visible_instance_count
	var path: PackedInt32Array = paths[count-1]
	var departing = feed[path[0]]
	var origin: Transform3D = machine.input_poses[path[0]]
	if moving.has(path[0]): origin = moving[path[0]].current
	moving.erase(path[0])
	# Each survivor inherits the next vacancy. Start from its current pose
	# even when a rapid optical discharge interrupts an unfinished fall.
	for j in range(1,path.size()):
		var src := path[j]
		var dst := path[j-1]
		var start: Transform3D = machine.input_poses[src]
		if moving.has(src): start = moving[src].current
		moving.erase(src)
		feed[dst] = feed[src]
		batch.set_instance_color(dst,Color(machine.game.COLORS[feed[dst].get_meta("shade")]))
		batch.set_instance_transform(dst,start)
		var fast: bool = machine.input_scale>1
		var delay := float(j)/path.size()*(0.07 if fast else 0.22)
		moving[dst] = Fall.new(start,delay,0.13 if fast else 0.28)
	feed[count-1] = departing
	batch.visible_instance_count = count-1
	origin.origin = machine.sockets[0]+origin.origin*machine.input_scale
	origin.basis = origin.basis.scaled(Vector3.ONE*machine.input_scale)
	exits.append(origin)
	spans.append(span)

func start_fall(index: int, pose: Transform3D, seconds: float):
	moving[index] = Fall.new(pose,0.0,seconds)

func advance(machine,dt: float):
	if moving.is_empty(): return
	var poses: Array[Transform3D] = machine.input_poses
	var batch: MultiMesh = machine.displays[0]
	var height: float = 0.021/machine.input_scale
	for i in moving.keys():
		var fall: Fall = moving[i]
		fall.age += dt
		if fall.age<0: continue
		var t := minf(1,fall.age/fall.duration)
		var pose := fall.start.interpolate_with(poses[i],smoothstep(0,0.85,t))
		var shake := sin(t*TAU*1.5)*(1-t)
		pose.origin.y += absf(shake)*height
		pose.basis = pose.basis.rotated(Vector3.FORWARD,shake*0.19)
		fall.current = pose
		batch.set_instance_transform(i,pose)
		if t>=1: moving.erase(i)

func deliver(feed: Array):
	exits.pop_front()
	spans.pop_front()
	if feed.size()==1: pipeline = 1
	return feed.pop_back()

func outlet(index: int, t: float, socket: Vector3, size: float) -> Transform3D:
	var pose := exits[index]
	var throat := socket+Vector3.DOWN*0.57*size
	pose.origin = pose.origin.lerp(throat,smoothstep(0,0.6,t))
	pose.origin.y -= 0.24*size*smoothstep(0.5,1,t)
	pose.basis = pose.basis.rotated(Vector3.RIGHT,t*1.7)
	return pose
