extends "pour_playback.gd"

func begin(scoop, sorter) -> bool:
	full_delivery = true
	if not prepare(scoop,0,0,sorter): return false
	heading = sorter.global_basis.orthonormalized()
	stage = TIP
	return true

func tip(t: float, pitch: float):
	var pose := pour_pose(pitch,mount.origin.y)
	jar.global_transform = mount.interpolate_with(pose,smoothstep(0,0.65,pitch))
	animate_load(t,pitch)

func advance(dt: float) -> bool:
	time += dt
	if transit: catch_stream(dt)
	if stage==TIP:
		if advance_tip():
			stage = RIGHT
			time = 0
		return false
	var remaining := 1-smoothstep(0,0.85,time)
	tip(stop_time*remaining,stop_angle*remaining)
	return remaining==0 and transit.is_empty()

