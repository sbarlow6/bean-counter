extends "res://sorter/optical.gd"

# A detached bucket has one unrestricted slot and no rack or sorting belt.
func _init():
	super()
	contents = [[]]
	reject_slot = 0
	input_scale = 2.25
	jar_scale = input_scale

func jar_name(_i: int) -> String:
	return "Spare container"

func can_receive_pour() -> bool:
	return game.grounded.has(jars[0])

func _physics_process(dt: float):
	hopper.advance(self,dt)

func build(table):
	game = table
	var bucket := preload("res://sorter/bucket.tscn").instantiate()
	add_child(bucket)
	bucket.scale = Vector3.ONE * input_scale
	make_jar(0,bucket)
	bucket.get_node("Count").show()
	# The label, stripe and backing plate belong to a rack only.
	hide()
	detach(0)
