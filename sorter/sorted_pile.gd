extends RefCounted

const DATA = preload("pile_tracks.res")
const CELL := 0.21
var origin: Vector3
var rotation: Basis
var surface := {}
var peak := 0.0
var radius := 3.2

func _init(center: Vector3, shade: int):
	origin = center
	rotation = Basis(Vector3.UP,2.4*shade)

func track(index: int) -> Array:
	return DATA.tracks[index%DATA.tracks.size()]

func pose(index: int, frame: float) -> Transform3D:
	var frames := track(index)
	var i := mini(int(frame),frames.size()-1)
	var local: Transform3D = frames[i]
	if i+1<frames.size():
		local = local.interpolate_with(frames[i+1],frame-i)
	# Extend oversized custom games in layers beyond the normal 53k game.
	var offset := Vector3.UP*3.55*floorf(float(index)/DATA.tracks.size())
	return Transform3D(rotation,origin+offset)*local

func projected_peak(first: int, count: int) -> float:
	var highest := peak
	for index in range(first,first+count):
		highest = maxf(highest,pose(index,999).origin.y-origin.y+0.1)
	return highest

func reserve(index: int):
	var p: Vector3 = track(index).back().origin
	peak = projected_peak(index,1)
	radius = maxf(radius,Vector2(p.x,p.z).length()+0.14)

func cell(p: Vector3) -> Vector2i:
	return Vector2i((Vector2(p.x,p.z)/CELL).floor())

func settle(game, bean):
	# Retain a thick visible skin and just one static contact per surface cell.
	var key := cell(bean.position)
	var column: Array = surface.get_or_add(key,[])
	var old = column.front() if column else null
	var i := 0
	while i<column.size() and column[i].position.y>=bean.position.y: i += 1
	column.insert(i,bean)
	if i==0:
		if old: game.recycle(old)
		game.expose(bean,4)
	while column.back().position.y<column[0].position.y-0.38:
		game.conceal(column.pop_back())

func advance(game,bean,f,dt: float) -> bool:
	if f.age < f.duration and f.age + dt >= f.duration:
		game.sounds.land(f.landing, origin)
	f.age += dt
	var index: int = bean.get_meta("slot")
	var frame: float = maxf(0,f.age-f.duration)*20
	var goal := pose(index,frame)
	if f.age<f.duration:
		var t: float = f.age/f.duration
		goal = f.start.interpolate_with(goal,t)
		goal.origin.y += f.arc*t*(1-t)
	game.display(bean,goal)
	if frame<track(index).size()-1: return false
	settle(game,bean)
	return true
