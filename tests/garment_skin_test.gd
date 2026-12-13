extends SceneTree
## Regression for imported garment bindings. A normal sum of one is insufficient:
## every helper must bind to the same rest surface as its twist neighbour.
const Fit = preload("res://scripts/characters/garment_skin.gd")
const SkinModel = preload("res://scripts/characters/model_skin.gd")

func _initialize() -> void:
	check.call_deferred()

func check() -> void:
	if DisplayServer.get_name() == "headless":
		print("SKIP run in a window. The dummy renderer ignores skin buffer writes.")
		quit()
		return
	if not ResourceLoader.exists(SkinModel.TACTICAL_SOLDIER):
		print("SKIP imported skin unavailable")
		quit()
		return
	var scene := (load(SkinModel.TACTICAL_SOLDIER) as PackedScene).instantiate()
	root.add_child(scene)
	var skel := scene.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var by_joint := {}
	var bad := 0
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var src := mi.mesh
		var skin := mi.skin
		Fit.fit(mi, skel)
		if src == mi.mesh: continue
		var binds := {}
		for i in skin.get_bind_count():
			var name := String(skin.get_bind_name(i))
			var bone := skel.find_bone(name)
			if bone < 0:
				bad += 1
				continue
			if "ShareBone" in name: binds[i] = name
		var old := src.surface_get_arrays(0)
		var new := mi.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = old[Mesh.ARRAY_VERTEX]
		var max_delta := 0.0
		var n := 0
		var xf: Array[Transform3D] = []
		for i in skin.get_bind_count():
			var bone := skel.find_bone(skin.get_bind_name(i))
			xf.append(skel.get_bone_global_rest(bone) * mi.skin.get_bind_pose(i))
		for v in vertices.size():
			var sum := 0.0
			var delta := Vector3.ZERO
			for k in range(4*v, 4*v+4):
				var w: float = new[Mesh.ARRAY_WEIGHTS][k]
				var j: int = new[Mesh.ARRAY_BONES][k]
				sum += w
				if binds.has(j) and w > 0.0:
					by_joint[binds[j]] = 1 + by_joint.get(binds[j],0)
					n += 1
				delta += (xf[j] * vertices[v]) * w
				var old_index: int = old[Mesh.ARRAY_BONES][k]
				if binds.has(old_index) and old[Mesh.ARRAY_WEIGHTS][k] > 0: bad += 1
				delta -= (xf[old_index] * vertices[v]) * float(old[Mesh.ARRAY_WEIGHTS][k])
			if absf(sum-1.0) > 0.0001: bad += 1
			max_delta = maxf(max_delta, (skel.global_basis * delta).length())
		print("SKIN ", mi.name, " total=", vertices.size(), " blended=", n, " peak_rest_displacement_mm=", 1000.0*max_delta)
		if max_delta > 0.001: bad += 1
	if by_joint.size() != 4: bad += 1
	print("SKIN joints=", by_joint," failures=",bad)
	scene.free()
	quit(1 if bad else 0)
