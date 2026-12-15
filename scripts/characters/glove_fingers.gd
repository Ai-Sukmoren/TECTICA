extends RefCounted
## First-person glove with jointed fingers. Same palm, knuckles and size as the
## one-piece Body.glove(), but each finger has three joints (knuckle, middle,
## tip) and the thumb two, so the hand can close round whatever it holds.
## Only the local first-person player builds it; bots and third person keep the
## merged one-piece glove.
##
## How far each joint closes on each gun is measured offline from the gun's
## real surface: tools/probe_glove_fingers.gd exports it, tools/fit_glove_fingers.py
## closes every finger until it touches and writes glove_finger_fit.gd.
##
## Hand space (the rig's Hand node): -Z runs down the fingers, -side * X is the
## palm, fingers are stacked along Y (index on top). Each chain's root basis has
## local -Z down the digit and local +X toward the palm, so a joint closes with
## Basis(Vector3.UP, -angle).

const Body = preload("res://scripts/characters/body_mesh.gd")
const Fit = preload("res://scripts/characters/glove_finger_fit.gd")

## Index, middle, ring, little: phalanx lengths (m) and girth.
const FINGER_LEN := [[0.044, 0.026, 0.021], [0.047, 0.029, 0.022], [0.044, 0.027, 0.021], [0.036, 0.021, 0.018]]
const FINGER_R := [0.0102, 0.0106, 0.0100, 0.0090]
const THUMB_LEN := [0.036, 0.030]
const THUMB_R := [0.0122, 0.0110]
## Joint limits (rad): knuckles may lift a little off the gun, nothing bends backwards past that.
const FINGER_MIN := [-0.35, 0.0, 0.0]
const FINGER_MAX := [1.45, 1.75, 1.3]
const THUMB_MIN := [-0.4, 0.0]
const THUMB_MAX := [1.2, 1.3]
## A relaxed, half-closed hand (no fit for this weapon, or the hand is open).
const RELAXED := [0.35, 0.55, 0.35]
const OPEN := [0.08, 0.14, 0.08]
const THUMB_RELAXED := [0.25, 0.3]
const THUMB_OPEN := [-0.15, 0.05]


## Root transform of every chain in hand space: [index, middle, ring, little, thumb].
static func roots(side: float) -> Array:
	var out := []
	var finger_basis := Basis(Vector3(-side, 0, 0), Vector3(0, -side, 0), Vector3(0, 0, 1))
	for k in 4:
		var fy := 0.032 - k * 0.0215
		out.append(Transform3D(finger_basis, Vector3(side * 0.02, fy, -0.036 + absf(k - 1.2) * 0.002)))
	# The thumb leaves the heel of the palm on the same line as Body.glove()'s thumb.
	var d := Basis.from_euler(Vector3(PI * 0.5, -side * 0.5, 0)) * Vector3.UP
	var c := Vector3(-side * 0.002, 0.052, -0.03)
	var palm := Vector3(-side, 0, 0)
	var x := (palm - d * palm.dot(d)).normalized()
	out.append(Transform3D(Basis(x, d.cross(x), d), c + d * 0.034))
	return out


static func lengths(chain: int) -> Array:
	return THUMB_LEN if chain == 4 else FINGER_LEN[chain]


static func radii(chain: int) -> Array:
	if chain == 4:
		return THUMB_R
	var r: float = FINGER_R[chain]
	return [r, r * 0.96, r * 0.9]


## Weapons whose surface under a hand changes with an attachment get their own fit.
static func fit_key(weapon: Node3D) -> String:
	var key := String(weapon.stats.model)
	var under := String(weapon.attachments.get("underbarrel", "none"))
	if under != "none" and under != "":
		key += "+" + under
	if weapon.attachments.get("handguard", "") == "hex":
		key += "+hex"
	return key


## Palm (the merged palm and thenar pad of Body.glove) plus a node chain per digit.
## Returns {"joints": [[Node3D...] x5]}; the meshes take `material`.
static func build(hand: Node3D, side: float, material: Material) -> Dictionary:
	var root := Node3D.new()
	root.name = "FPGlove"
	hand.add_child(root)
	var palm := MeshInstance3D.new()
	palm.mesh = Body.palm(side)
	palm.material_override = material
	root.add_child(palm)
	var joints := []
	var rts := roots(side)
	for chain in 5:
		var parent: Node3D = root
		var list := []
		var lens: Array = lengths(chain)
		var rs: Array = radii(chain)
		for j in lens.size():
			var joint := Node3D.new()
			joint.transform = rts[chain] if j == 0 else Transform3D(Basis.IDENTITY, Vector3(0, 0, -float(lens[j - 1])))
			if j == 0:
				joint.set_meta("root", (rts[chain] as Transform3D).basis)
			parent.add_child(joint)
			var seg := MeshInstance3D.new()
			var r: float = rs[j]
			var tip := j == lens.size() - 1
			seg.mesh = _segment(chain, j, lens[j], r, tip)
			seg.rotation.x = PI * 0.5
			seg.material_override = material
			joint.add_child(seg)
			list.append(joint)
			parent = joint
		joints.append(list)
	return {"root": root, "joints": joints}


## Padded knuckle, compression crease and tapered pad. Keep the fitted
## lengths and pad radius, with overlap only at the moving joints.
static func _segment(chain: int, j: int, length: float, r: float, tip: bool) -> ArrayMesh:
	var end := -length + (r if tip else 0.0)
	return Body.loft("digit%d_%d" % [chain, j], [
		[r*0.95, r*0.29, r*0.31, 0], [r*0.68, r*0.78, r*0.79, 0],
		[r*0.23, r, r, 0], [-r*0.14, r, r*1.01, 0],
		[-r*0.32, r*0.91, r*0.92, 0], [-r*0.45, r*0.94, r*0.96, 0],
		[end*0.8, r*0.94, r*0.90, 0], [end, r*0.97, r*0.91, 0],
		[end-r*0.62, r*0.78, r*0.73, 0], [end-r*0.93, r*0.44, r*0.41, 0],
		[end-r, r*0.18, r*0.19, 0],
	], 12, 0.83)


## The measured hold for a weapon: {"r": [[a,a,a] x4, [t,t]], "l": ..., "trigger": [a,a,a]},
## or an empty dictionary when the weapon was never measured. A gun without its own
## measurement may name a similar gun's to borrow ("hold" in weapon_data.gd).
static func fit_for(weapon: Node3D) -> Dictionary:
	if weapon == null:
		return {}
	for key in [fit_key(weapon), String(weapon.stats.model), String(weapon.stats.get("hold", ""))]:
		if Fit.DATA.has(key):
			return Fit.DATA[key]
	return {}


## Pose one hand. `fit` is that hand's measured angles ([] = relaxed), `open` 0..1
## opens the hand (plant, free arm, magazine grab, throw), `trigger` 0..1 moves the
## firing index from along the frame onto the trigger (right hand only, `trigger_fit`).
static func apply(joints: Array, fit: Array, open: float, trigger: float, trigger_fit: Array) -> void:
	for chain in 5:
		var list: Array = joints[chain]
		for j in list.size():
			var closed: float
			if chain == 4:
				closed = float(fit[4][j]) if fit.size() == 5 else float(THUMB_RELAXED[j])
			else:
				closed = float(fit[chain][j]) if fit.size() == 5 else float(RELAXED[j])
				if chain == 0 and not trigger_fit.is_empty():
					closed = lerpf(closed, float(trigger_fit[j]), trigger)
			var opened: float = float(THUMB_OPEN[j]) if chain == 4 else float(OPEN[j]) * (0.75 + chain * 0.29)
			var bend := Basis(Vector3.UP, -lerpf(closed, opened, open))
			var joint := list[j] as Node3D
			# the first joint keeps its root orientation (down the digit, +X toward the palm)
			joint.basis = (joint.get_meta("root") as Basis) * bend if j == 0 else bend
