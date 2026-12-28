extends Resource

@export var runs := {}

static func pitch(t: float) -> float:
	var shake := clampf((t-2.24)/0.72,0,1)
	return 2.28*smoothstep(0,2.21,t)+0.4*smoothstep(2.24,2.96,t)+0.095*sin(shake*TAU*2)*(1-shake)
