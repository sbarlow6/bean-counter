extends Control

const POINTS := [Vector2(440,312),Vector2(440,212),Vector2(440,112),
	Vector2(290,312),Vector2(180,230),Vector2(80,156),Vector2(180,398),
	Vector2(590,312),Vector2(700,230),Vector2(800,156),Vector2(700,398)]
const PARENT := [0,0,1,0,3,4,3,0,7,8,7]
const ACTION := [-1,0,0,1,3,4,5,2,6,7,8]
const TITLES := ["Sorter","Speed I","Speed II","Delivery drone","Delivery speed I",
	"Delivery speed II","Spare container","Input drone","Input speed I","Input speed II","Permanent scoop"]
const ICONS := ["","I","II","OUT","I","II","⇄","IN","I","II","+"]
const BG := Color("102f2d")
const GOLD := Color("ffce72")
const MINT := Color("64efbd")
const LINE := Color("71958d")
var game
var hover := -1

func setup(table):
	game = table
	table.place(self,PRESET_CENTER,Vector2(-440,-300),Vector2(880,600),16,table.shade_layer)
	var button := Button.new()
	table.place(button,0,Vector2(350,538),Vector2(180,42),17,self)
	button.text = "Back   ·   Esc"
	button.pressed.connect(back)
	mouse_exited.connect(func():
		hover = -1
		queue_redraw()
	)
	hide()

func back():
	hide()
	game.shop_panel.show()

func owned(i: int) -> bool:
	var m = game.selected_machine
	if i==0: return true
	if i<=2: return m.speed_level>=i
	var drone = m.rover if i<7 else m.flyer
	if not drone: return false
	var branch := (i-3)%4
	return drone.equipped if branch==3 else drone.speed_level>=branch

func cost(i: int) -> int:
	if i<=2: return game.speed_prices[i-1]
	if i==3: return game.delivery_price
	if i==7: return game.input_price
	if i in [6,10]: return game.equipment_price
	return game.drone_speed_prices[(i-4)%4]

func description(i: int) -> String:
	var m = game.selected_machine
	match i:
		1,2:
			if "rates" in m: return "Sort %d beans per second." % m.rates[i]
			return "Sort one bean per second." if i==2 else "Sort one bean every two seconds."
		3: return "Carry output containers to their destinations."
		7: return "Fly to the mixed pile to refill the input."
		4,8: return "Increase travel speed from 80% to 100%."
		5,9: return "Increase travel speed from 100% to 125%."
		6: return "Leave an empty container at pickup so sorting can continue."
	return "Fetch a scoop early based on sorting speed and estimated delivery time."

func _gui_input(event):
	if not event is InputEventMouse: return
	hover = -1
	for i in range(1,POINTS.size()):
		if event.position.distance_to(POINTS[i])<=39: hover = i
	mouse_default_cursor_shape = CURSOR_ARROW
	if hover>0 and owned(PARENT[hover]) and not owned(hover) and game.coins>=cost(hover):
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
		if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
			game.purchase(ACTION[hover])
	queue_redraw()

func caption(p: Vector2, value: String, size_px: int, color: Color):
	draw_string(ThemeDB.fallback_font,p+Vector2(-420,size_px*0.35),value,HORIZONTAL_ALIGNMENT_CENTER,840,size_px,color)

func _draw():
	if not game.selected_machine: return
	draw_style_box(game.style(BG),Rect2(Vector2.ZERO,size))
	caption(Vector2(440,35),"UPGRADES     /     %d coins" % game.coins,21,GOLD)
	# Draw each layer as a union so the channels fork around the nodes.
	for layer in 3:
		for i in range(1,POINTS.size()):
			if layer==2 and not owned(i): continue
			draw_line(POINTS[PARENT[i]],POINTS[i],[LINE,BG,MINT][layer],[18,13,11][layer],true)
		for i in POINTS.size():
			if layer==2 and not owned(i): continue
			draw_circle(POINTS[i],[39,36,35][layer],[LINE,BG,MINT][layer],true,-1,true)
	for i in POINTS.size():
		var p: Vector2 = POINTS[i]
		var locked := not owned(PARENT[i])
		var ink := MINT if owned(i) else LINE if locked else GOLD
		draw_circle(p,26,BG,true,-1,true)
		draw_circle(p,26,ink,false,2,true)
		if i==hover: draw_circle(p,43,Color.WHITE,false,2,true)
		if i==0:
			for j in 3:
				draw_line(p+Vector2(-12+j*4,-7+j*7),p+Vector2(12-j*4,-7+j*7),ink,4,true)
		elif locked:
			draw_arc(p+Vector2(0,-3),7,PI,TAU,20,ink,3,true)
			draw_rect(Rect2(p-Vector2(10,3),Vector2(20,14)),ink)
			draw_circle(p+Vector2(0,3),2,BG)
		else:
			caption(p,ICONS[i],17,ink)
		if i==1: caption(p+Vector2(102,0),"Sorter speed",15,ink)
		if i in [3,6,7,10]: caption(p+Vector2(0,54),TITLES[i],15,ink)
	if hover>0:
		var state := "Installed" if owned(hover) else "%d coins" % cost(hover)
		if not owned(PARENT[hover]): state += "   ·   Requires "+TITLES[PARENT[hover]]
		elif not owned(hover): state += "   ·   Click to buy" if game.coins>=cost(hover) else "   ·   Not enough coins"
		caption(Vector2(440,484),TITLES[hover]+"   /   "+state,18,GOLD)
		caption(Vector2(440,511),description(hover),16,Color.WHITE)
	else:
		caption(Vector2(440,495),"Hover over an upgrade for details",17,Color("bfd7cf"))

