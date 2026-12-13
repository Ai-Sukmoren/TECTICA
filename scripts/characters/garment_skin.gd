extends RefCounted
## Character Creator exported the hinge helpers but left them unweighted.
## Share only the cloth already crossing each hinge. Keep rigid accessories,
## hard seams, all source files and all other skeletons untouched.
static var _cache := {}

static func fit(mi: MeshInstance3D, skel: Skeleton3D) -> void:
	if not mi.mesh is ArrayMesh or mi.skin == null or mi.mesh.get_surface_count() != 1:
		return
	var src := mi.mesh as ArrayMesh
	var mat := src.surface_get_material(0)
	if mat == null or mat.resource_name not in ["Mark_Kitel_1", "Mark_Pants_1"]:
		return
	if not _cache.has(src):
		var arm := mat.resource_name == "Mark_Kitel_1"
		var skin := _bind_hinges(mi.skin, skel, arm)
		if skin == null: return
		_cache[src] = [_fit_hinges(src, skin, arm), skin]
	mi.mesh = _cache[src][0]
	mi.skin = _cache[src][1]


## Unweighted helpers in this GLB have placeholder inverse binds. The mesh
## was bound in a different pose from the exported node rest transforms.
## Rebase both neighbouring twist binds in helper space. Equal amounts
## transfer from each, so the new bind sits halfway between them.
static func _bind_hinges(src: Skin, skel: Skeleton3D, arm: bool) -> Skin:
	var skin := src.duplicate() as Skin
	for side in ["CC_Base_L_", "CC_Base_R_"]:
		var hinge := -1
		var upper := -1
		var lower := -1
		for i in src.get_bind_count():
			var name := String(src.get_bind_name(i))
			if name.begins_with(side + ("ElbowShareBone" if arm else "KneeShareBone")):
				hinge = i
			elif name.begins_with(side + ("UpperarmTwist02" if arm else "ThighTwist02")):
				upper = i
			elif name.begins_with(side + ("ForearmTwist01" if arm else "CalfTwist01")):
				lower = i
		if mini(hinge, mini(upper, lower)) < 0: return null
		var h := skel.find_bone(src.get_bind_name(hinge))
		var u := skel.find_bone(src.get_bind_name(upper))
		var l := skel.find_bone(src.get_bind_name(lower))
		if mini(h, mini(u, l)) < 0: return null
		var from := skel.get_bone_global_rest(u) * src.get_bind_pose(upper)
		var to := skel.get_bone_global_rest(l) * src.get_bind_pose(lower)
		# Skinning is linear. Interpolate the transformed points, not a
		# quaternion around the distant origin of the garment.
		var basis := Basis(from.basis.x.lerp(to.basis.x, 0.5), from.basis.y.lerp(to.basis.y, 0.5), from.basis.z.lerp(to.basis.z, 0.5))
		skin.set_bind_pose(hinge, skel.get_bone_global_rest(h).affine_inverse() * Transform3D(basis, from.origin.lerp(to.origin, 0.5)))
	return skin


static func _fit_hinges(src: ArrayMesh, skin: Skin, arm: bool) -> ArrayMesh:
	# Work on a copy of the skin stream only. Rebuilding from surface arrays
	# here loses the importer's LOD index buffers. These surfaces use four
	# unsigned 16-bit indices followed by four UNORM16 weights.
	var fmt := src.surface_get_format(0)
	var n := src.surface_get_array_len(0)
	var stride := RenderingServer.mesh_surface_get_format_skin_stride(fmt, n)
	if stride != 16 or RenderingServer.mesh_surface_get_format_offset(fmt, n, Mesh.ARRAY_WEIGHTS) != 8:
		return src
	var data: PackedByteArray = RenderingServer.mesh_get_surface(src.get_rid(), 0).get("skin_data", PackedByteArray())
	if data.size() != n * stride:
		return src
	var upper := "UpperarmTwist" if arm else "ThighTwist"
	var lower := "ForearmTwist" if arm else "CalfTwist"
	var hinge := "ElbowShareBone" if arm else "KneeShareBone"
	var groups := {}
	var helpers := {}
	for i in skin.get_bind_count():
		var name := String(skin.get_bind_name(i))
		for side in [-1, 1]:
			var prefix := "CC_Base_L_" if side == -1 else "CC_Base_R_"
			if name.begins_with(prefix + upper):
				groups[i] = side
			elif name.begins_with(prefix + lower):
				groups[i] = 2 * side
			elif name.begins_with(prefix + hinge):
				helpers[side] = i
	if helpers.size() != 2:
		return src
	var changed := 0
	for offset in range(0, data.size(), stride):
		var u := -1
		var l := -1
		var spare := -1
		var side := 0
		for j in 4:
			var k := offset + 2*j
			var w := data.decode_u16(k+8)
			if w == 0:
				spare = k
				continue
			var group: int = groups.get(data.decode_u16(k), 0)
			if group == 0: continue
			if side != 0 and side * group < 0:
				spare = -1
				break
			side = signi(group)
			if absi(group) == 1 and (u < 0 or w > data.decode_u16(u+8)):
				u = k
			elif absi(group) == 2 and (l < 0 or w > data.decode_u16(l+8)):
				l = k
		if u < 0 or l < 0 or spare < 0:
			continue
		# Equal contributions keep the centre of rotation at the seam. The
		# smaller influence sets the taper, zero at either rigid end.
		var a := data.decode_u16(u+8)
		var b := data.decode_u16(l+8)
		var transfer := roundi(mini(a,b) * 0.52)
		if transfer == 0: continue
		data.encode_u16(u+8, a-transfer)
		data.encode_u16(l+8, b-transfer)
		data.encode_u16(spare, helpers[side])
		data.encode_u16(spare+8, 2*transfer)
		changed += 1
	if changed == 0:
		return src
	var fitted := src.duplicate() as ArrayMesh
	fitted.surface_update_skin_region(0, 0, data)
	return fitted
