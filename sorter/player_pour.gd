extends "pour_playback.gd"

const RETURN_TIME := 0.42
var ready_pose: Transform3D
var start_pose: Transform3D
var height: float
var reach_time: float
var rate: float

func begin(sender, pile: int, destination) -> bool:
	if destination and destination.incoming and ground_slot < 0: return false
	if pile > 0 and sender.load_color(sender.taken) != pile: return false
	if not prepare(sender,sender.taken,pile,destination): return false
	if receiver and ground_slot < 0: receiver.incoming += 1
	# Leave the camera's coordinate frame until the jar is back in hand.
	start_pose = jar.global_transform
	jar.top_level = true
	jar.global_transform = start_pose
	var direction := (target-start_pose.origin).slide(Vector3.UP)
	heading = Basis(Vector3.UP,atan2(direction.x,direction.z))
	height = target.y+0.87*size+0.72
	ready_pose = pour_pose(0,height)
	reach_time = clampf(start_pose.origin.distance_to(ready_pose.origin)/10.0,0.32,0.85)
	rate = lerpf(1.85,1.28,sqrt(float(limit)/machine.limit(slot)))
	stage = EXTEND
	return true

func tip(t: float, pitch: float):
	jar.global_transform = pour_pose(pitch,height)
	animate_load(t,pitch)

func advance(dt: float) -> bool:
	if transit: catch_stream(dt)
	time += dt*rate if stage==TIP else dt
	match stage:
		EXTEND:
			var t := smoothstep(0,reach_time,time)
			jar.transform = start_pose.interpolate_with(ready_pose,t)
			jar.position.y += sin(PI*t)*0.35
			if time<reach_time: return false
			stage = TIP
		TIP:
			if not advance_tip(): return false
			stage = RIGHT
		RIGHT:
			var duration := maxf(RETURN_TIME,reach_time)
			var remaining := 1-smoothstep(0,duration,time)
			tip(stop_time*remaining,stop_angle*remaining)
			var hand: Transform3D = game.camera.global_transform*mount
			jar.transform = jar.transform.interpolate_with(hand,1-remaining)
			if time<duration or transit: return false
			jar.top_level = false
			jar.transform = mount
			if receiver and ground_slot < 0:
				receiver.incoming -= 1
			return true
	time = 0
	return false
