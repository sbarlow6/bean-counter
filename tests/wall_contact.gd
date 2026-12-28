extends SceneTree
const Data = preload("res://sorter/sorter_runs.res")
const Table = preload("res://table.gd")
const Bucket = preload("res://sorter/bucket_recordings.gd")

func _initialize():
	var vertices: PackedVector3Array = Table.bean_mesh().surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for i in vertices.size(): vertices[i] *= Bucket.BEAN_SCALE/Data.SIZE
	var wall := 0.48*cos(PI/24)
	for level in 3:
		var max_gap := 0.0
		var rebounds := 0
		var flush := 0
		assert(Data.tracks[level].size()==Bucket.CAPACITY)
		for hit in Data.impacts[level]:
			var track: Array = Data.tracks[level][hit.x]
			var pose: Transform3D = track[hit.y]
			var angle: float = (hit.z+0.5)*TAU/24
			var normal := Vector3(sin(angle),0,cos(angle))
			var reach := 0.0
			for offset in [-1,0,1]:
				var face := normal.rotated(Vector3.UP,offset*TAU/24)
				for v in vertices: reach = maxf(reach,face.dot(pose*v))
			var gap := absf(wall-reach)
			max_gap = maxf(max_gap,gap)
			if gap<0.0001: flush += 1
			var before: Vector3 = track[hit.y-1].origin
			var after: Vector3 = track[hit.y+1].origin
			if normal.dot(pose.origin-before)>0.004 and normal.dot(after-pose.origin)<-0.002:
				rebounds += 1
		print(Data.RATES[level]," beans/s: ",flush,"/",Data.impacts[level].size()," flush, max gap ",max_gap," rebounds ",rebounds)
		assert(max_gap<0.0001 and rebounds>250)
	quit()
