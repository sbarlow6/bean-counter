extends Resource

const FPS := 30
# Each deposit maps moving bean indices to one second of jar-local poses.
@export var fills: Array = []
const BEAN_SCALE := 1.27
