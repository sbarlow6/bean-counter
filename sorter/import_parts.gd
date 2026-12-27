extends SceneTree
# Rebuild with godot --headless --script sorter/import_parts.gd
func _initialize():
	var folder := "res://referenceAssets/Colour-Sorter-3D-Print-Files/"
	for file in DirAccess.get_files_at(folder):
		if not file.ends_with(".stl"): continue
		var stream := FileAccess.open(folder+file,FileAccess.READ)
		stream.seek(80)
		var mesh := SurfaceTool.new()
		mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
		for face in stream.get_32():
			var n := vec(stream)
			var vertices := [vec(stream),vec(stream),vec(stream)]
			stream.get_16()
			for v in vertices:
				mesh.set_normal(n.normalized())
				mesh.add_vertex(v)
		var name := file.get_basename().trim_prefix("Colour ").to_lower().replace(" ","_")
		ResourceSaver.save(mesh.commit(),"res://sorter/"+name+".res")
	quit()

func vec(f) -> Vector3:
	return Vector3(f.get_float(),f.get_float(),f.get_float()) * Basis(Vector3(1,0,0),Vector3(0,0,1),Vector3(0,1,0))

