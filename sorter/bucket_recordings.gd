extends Resource

const FPS := 30
const CAPACITY := 1000
const BUCKET_SCALE := 2.25
const BEAN_SCALE := 1.32
const ENTRY := 1.45 / BUCKET_SCALE

# Each fill holds one independent jar-local pose track per arrival.
@export var fills: Array = []
