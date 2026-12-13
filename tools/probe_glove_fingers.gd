extends SceneTree
## Exports what tools/fit_glove_fingers.py needs to close the first-person glove's
## fingers round each weapon: for every gun / attachment variant and knife, the
## weapon's triangles near each hand in that hand's own space (hip hold, first
## person), the joint chains of glove_fingers.gd, and where the left hand sits in
## the right hand's space (a pistol's support hand wraps the firing hand).
## godot --headless --path . -s res://tools/probe_glove_fingers.gd -- out.json [ids...]
const Rig = preload("res://scripts/characters/soldier_rig.gd")
const Weapon = preload("res://scripts/weapons/weapon.gd")
const Data = preload("res://scripts/weapons/weapon_data.gd")
const Palettes = preload("res://scripts/core/palettes.gd")
const Glove = preload("res://scripts/characters/glove_fingers.gd")
const NEAR := 0.16   # only triangles this close to a palm can touch that hand

func _initialize() -> void:
	run.call_deferred()

func v3(p: Vector3) -> Array:
	return [p.x, p.y, p.z]

func xf(t: Transform3D) -> Array:
	return [v3(t.basis.x), v3(t.basis.y), v3(t.basis.z), v3(t.origin)]

func chains(side: float) -> Array:
	var out := []
	var roots: Array = Glove.roots(side)
	for c in 5:
		out.append({"root": xf(roots[c]), "len": Glove.lengths(c), "r": Glove.radii(c)})
	return out

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var only: Array = args.slice(1)
	var rig = Rig.new()
	root.add_child(rig)
	rig.build(Palettes.player())
	rig.set_process(false)
	rig.set_first_person(true)
	var all := {"chains": [chains(-1.0), chains(1.0)], "weapons": {}}
	for id in Data.WEAPONS:
		if not only.is_empty() and not id in only:
			continue
		var variants: Array = [{}]
		var opts: Dictionary = Data.WEAPONS[id].get("options", {})
		for u in opts.get("underbarrel", []):
			if u != "none":
				variants.append({"underbarrel": u})
		if "hex" in opts.get("handguard", []):
			variants.append({"handguard": "hex"})
		for attachments in variants:
			var w = Weapon.new()
			w.setup(id, attachments)
			rig.set_weapon(w, [])
			w.set_process(false)
			var key: String = Glove.fit_key(w)
			if all.weapons.has(key):
				rig.weapon = null
				w.free()
				continue
			rig.aim_target = 0.0
			rig.sprint_target = 0.0
			rig._free_arm = 0
			for i in 120:
				rig._animate(1.0 / 60.0)
			var hands := []
			for i in 2:
				var inv: Transform3D = rig.hands[i].global_transform.affine_inverse()
				var origin: Vector3 = rig.hands[i].global_position
				var tris := []
				for mi in w.find_children("*", "MeshInstance3D", true, false):
					if not mi.is_visible_in_tree() or mi.mesh == null:
						continue
					var m: Transform3D = inv * mi.global_transform
					var faces: PackedVector3Array = mi.mesh.get_faces()
					var gm: Transform3D = mi.global_transform
					for f in range(0, faces.size(), 3):
						var a: Vector3 = gm * faces[f]
						var b: Vector3 = gm * faces[f + 1]
						var c: Vector3 = gm * faces[f + 2]
						# keep a triangle when any corner or its centre is near the palm
						if minf(minf(a.distance_to(origin), b.distance_to(origin)), minf(c.distance_to(origin), ((a + b + c) / 3.0).distance_to(origin))) > NEAR \
								and _seg_far(a, b, c, origin):
							continue
						tris.append(v3(m * faces[f]))
						tris.append(v3(m * faces[f + 1]))
						tris.append(v3(m * faces[f + 2]))
				hands.append(tris)
			var l_in_r: Transform3D = rig.hands[1].global_transform.affine_inverse() * rig.hands[0].global_transform
			all.weapons[key] = {"melee": w.is_melee(), "pistol": w.is_pistol(), "faces": hands, "l_in_r": xf(l_in_r)}
			print("PROBE ", key, " faces L=", hands[0].size() / 3, " R=", hands[1].size() / 3)
			rig.weapon = null
			w.free()
	var f := FileAccess.open(out, FileAccess.WRITE)
	f.store_string(JSON.stringify(all))
	f.close()
	rig.free()
	quit()

## A long face (a handguard side) can pass by the palm with every corner far away.
func _seg_far(a: Vector3, b: Vector3, c: Vector3, p: Vector3) -> bool:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return true
	n = n.normalized()
	var d := (p - a).dot(n)
	if absf(d) > NEAR:
		return true
	var q := p - n * d
	# inside the triangle (barycentric sign test)?
	var inside := (b - a).cross(q - a).dot(n) >= 0.0 and (c - b).cross(q - b).dot(n) >= 0.0 and (a - c).cross(q - c).dot(n) >= 0.0
	return not inside
