extends Control

const Upgrades := preload("res://sorter/upgrades.gd")
const MAP := Rect2(20,62,840,424)

signal back

var view := SubViewport.new()
var camera := Camera3D.new()
var done := Button.new()
var instructions := ""
var area := Rect2()
var center := Vector2.ZERO
var edge: float
var points: Array[Vector2] = []
var selected := -1
var source
var game
var dragging := false
var moved := false
var start: Vector2
var original: Vector2

func _ready():
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.gui_disable_input = true
	add_child(view)
	view.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.rotation.x = -PI/2
	camera.current = true
	done.pressed.connect(func(): back.emit())

func open(table, machine):
	game = table
	source = machine
	edge = game.HALF_EDGE
	camera.environment = game.camera.environment
	show()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	refresh(true)

func close():
	hide()
	dragging = false
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	source = null

# Indices match the table's pile and machine routing IDs.
func refresh(fit := false):
	points.clear()
	points.append(Vector2.ZERO)
	selected = 0
	for m in game.machines:
		var p: Vector3 = m.to_global(m.sockets[0])
		if m == source.reject_receiver:
			selected = points.size()
		points.append(Vector2(p.x,p.z))
	if source.matching_pile:
		var p: Vector3 = game.centers[source.matching_pile]
		points.append(Vector2(p.x,p.z))
	if source.reject_pile:
		selected = points.size()-1 if source.reject_pile == source.matching_pile else -1
	instructions = "Drag to pan   ·   Scroll to zoom   ·   Click to select"
	if selected == -1:
		instructions += "   •   Waiting for " + game.NAMES[source.reject_pile-1]
	if fit:
		var bounds := Rect2()
		for i in points.size():
			if valid(i): bounds = bounds.expand(points[i])
		frame(bounds.get_center(),maxf(12,maxf(bounds.size.x*MAP.size.y/MAP.size.x,bounds.size.y)*1.25+3))
	queue_redraw()

func valid(i: int) -> bool:
	return i == 0 or i > game.machines.size() or game.machines[i-1] != source

func frame(target: Vector2, span: float):
	camera.size = clampf(span,4,edge*2)
	# Keep the full table visible at minimum zoom without showing beyond its walls.
	var width := minf(MAP.size.x,floorf(2*edge*MAP.size.y/camera.size))
	area = Rect2(MAP.get_center()-Vector2(width,MAP.size.y)/2,Vector2(width,MAP.size.y))
	view.size = Vector2i(area.size)
	var limit := Vector2.ONE*edge-area.size*(camera.size/(2*area.size.y))
	limit = limit.max(Vector2.ZERO)
	center = target.clamp(-limit,limit)
	camera.position = Vector3(center.x,80,center.y)
	queue_redraw()

func screen(i: int) -> Vector2:
	return area.get_center()+(points[i]-center)*area.size.y/camera.size

func choose(pos: Vector2):
	var nearest := -1
	var distance := 20.0
	for i in points.size():
		if not valid(i): continue
		var d := pos.distance_to(screen(i))
		if d < distance:
			distance = d
			nearest = i
	if nearest < 0: return
	var count: int = game.machines.size()
	source.reject_receiver = game.machines[nearest-1] if nearest > 0 and nearest <= count else null
	source.reject_pile = source.matching_pile if nearest > count else 0
	refresh()

func _gui_input(event):
	if event is InputEventMouseMotion and dragging:
		var delta: Vector2 = event.position-start
		if delta.length() > 4: moved = true
		if moved: frame(original-delta*camera.size/area.size.y,camera.size)
	if not event is InputEventMouseButton: return
	var inside := area.has_point(event.position)
	if event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed and dragging and not moved and inside:
			choose(event.position)
		dragging = event.pressed and inside
		moved = false
		start = event.position
		original = center
	elif event.pressed and inside and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		dragging = false
		var span := clampf(camera.size*(0.8 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.25),4,edge*2)
		frame(center+(event.position-area.get_center())*(camera.size-span)/area.size.y,span)

func _draw():
	if not source: return
	draw_style_box(game.style(Upgrades.BG),Rect2(Vector2.ZERO,size))
	draw_string(ThemeDB.fallback_font,Vector2(20,42),"CHOOSE DELIVERY DESTINATION",HORIZONTAL_ALIGNMENT_CENTER,840,21,Upgrades.GOLD)
	draw_string(ThemeDB.fallback_font,Vector2(20,518),instructions,HORIZONTAL_ALIGNMENT_CENTER,840,17,Color("bfd7cf"))
	draw_texture_rect(view.get_texture(),area,false)
	draw_rect(area,Upgrades.LINE,false,2)
	for i in points.size():
		if i != selected and valid(i): marker(i)
	if selected >= 0: marker(selected)

func marker(i: int):
	var p := screen(i)
	if not area.has_point(p): return
	draw_arc(p,16,0,TAU,48,Upgrades.BG,6,true)
	draw_arc(p,16,0,TAU,48,Upgrades.GOLD,3,true)
	if i == selected:
		draw_circle(p,12,Upgrades.MINT,true,-1,true)
		draw_polyline(PackedVector2Array([p+Vector2(-6,0),p+Vector2(-2,4),p+Vector2(6,-5)]),Upgrades.BG,3,true)
