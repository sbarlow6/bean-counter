extends Resource

const RATES := [10,20,30]
const START := Vector3(0,5.78,-1.25)
const END := Vector3(0,3.96,0.96)
const SOCKET := Vector3(1.23,1.66,1.18)
const SIZE := 2.25
const ENTRY_TIME := 0.20
const FPS := 120
const BELT_FRAMES := [65,26,14]
@export var tracks: Array = []
@export var impacts: Array = []
var contact_frames := {}

# A 60 Hz tick can skip the 120 Hz sample at the exact reversal. Keep the
# last contact in that tick visible, then resume the original clock.
func playback_frame(level: int, index: int, age: float) -> float:
	var frame := frame_at(level,age)
	if age>0.41: return frame
	if contact_frames.is_empty():
		for speed in impacts.size():
			for hit in impacts[speed]:
				contact_frames[Vector3i(speed,hit.x,hit.y)] = true
	var key := Vector3i(level,index,roundi(frame))
	if contact_frames.has(key): return key.z
	key.z -= 1
	if contact_frames.has(key): return key.z
	return frame

# Time zero is the output handoff. Use dense sampling through wall impact.
static func frame_at(level: int, age: float) -> float:
	var ticks := age*FPS
	return BELT_FRAMES[level]+24+minf(ticks,48)+clampf(ticks-48,0,48)/4+maxf(0,ticks-96)/8
