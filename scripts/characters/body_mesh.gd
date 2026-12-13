extends RefCounted
## Anatomical body parts for the procedural soldier and infected
## (soldier_rig.gd). Each part is lofted through elliptical cross-sections
## taken from human proportions (hip and buttock, quadriceps, calf bulge,
## deltoid and biceps, tapering forearm, V-shaped chest, jaw, cheekbones,
## brow) and smooth-shaded, for a realistic polygonal look. Parts hang from the
## same joints as before, so the animation is unchanged. Meshes are cached:
## every body shares them.
##
## A ring is [y, half width (x), half depth (z), centre z]; -Z is the front.

const ML = preload("res://scripts/core/mesh_lib.gd")

static var _cache := {}


## Rings are ordered top to bottom before joining. The optional fifth value
## tilts a fold across the limb. A power below 1 makes a soft rectangular
## section (the padding of a jacket, boot or bag), retaining curved corners.
static func loft(key: String, rings: Array, sides: int = 12, power: float = 1.0,
		sculpt := Callable()) -> ArrayMesh:
	if _cache.has(key):
		return _cache[key]
	var rs := rings.duplicate()
	rs.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
	var pts: Array = []
	for r in rs:
		var ring: Array = []
		for i in sides:
			var a := TAU * (float(i) + 0.5) / float(sides)
			var x := signf(sin(a)) * pow(absf(sin(a)), power)
			var z := signf(cos(a)) * pow(absf(cos(a)), power)
			var y := float(r[0])
			if r.size() > 4:
				y += float(r[4]) * (0.72 * x + 0.28 * sin(2.0 * a))
			var pt := Vector3(x * float(r[1]), y, float(r[3]) + z * float(r[2]))
			ring.append(sculpt.call(pt) if sculpt.is_valid() else pt)
		pts.append(ring)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for k in pts.size() - 1:
		var a: Array = pts[k]
		var b: Array = pts[k + 1]
		for i in sides:
			var j := (i + 1) % sides
			if a[i] != a[j]:
				_tri(st, a[i], a[j], b[j])
			if b[j] != b[i]:
				_tri(st, a[i], b[j], b[i])
	st.set_smooth_group(-1)
	_cap(st, pts[0], true)
	_cap(st, pts[pts.size() - 1], false)
	st.index()
	st.generate_normals()
	var mesh := st.commit()
	_cache[key] = mesh
	return mesh


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


## Cap each end only once. The previous coincident back faces could cancel
## normals after indexing and doubled the cap triangles on every crowd body.
static func _cap(st: SurfaceTool, ring: Array, top: bool) -> void:
	var c := Vector3.ZERO
	for p in ring:
		c += p
	c /= float(ring.size())
	if (ring[0] as Vector3).distance_to(c) < 0.002:
		return
	for i in ring.size():
		var j := (i + 1) % ring.size()
		if top:
			_tri(st, c, ring[j], ring[i])
		else:
			_tri(st, c, ring[i], ring[j])


## Pelvis on the hip joint: crotch, hip bones, buttocks behind.
static func pelvis() -> ArrayMesh:
	return loft("pelvis", [
		[0.11, 0.150, 0.105, 0.0],
		[0.04, 0.168, 0.115, 0.005],
		[-0.05, 0.170, 0.122, 0.018],
		[-0.12, 0.135, 0.105, 0.012],
		[-0.16, 0.070, 0.070, 0.0],
	], 16)


## Trouser folds gather above the knee brace and blouse over the boot.
static func thigh(length: float) -> ArrayMesh:
	return loft("thigh%.3f" % length, [
		[0.058, 0.074, 0.086, 0.009],
		[0.008, 0.095, 0.105, 0.012],
		[-length * 0.21, 0.093, 0.104, 0.002, 0.015],
		[-length * 0.28, 0.088, 0.094, -0.005, 0.018],
		[-length * 0.36, 0.091, 0.098, -0.009, -0.011],
		[-length * 0.62, 0.079, 0.085, -0.008, -0.019],
		[-length * 0.73, 0.074, 0.078, -0.006, 0.022],
		[-length * 0.78, 0.079, 0.082, -0.004, 0.019],
		[-length * 0.84, 0.068, 0.071, -0.001],
		[-length * 0.89, 0.074, 0.073, 0.003, -0.017],
		[-length * 0.97, 0.064, 0.067, 0.002, -0.009],
		[-length - 0.022, 0.055, 0.052, 0.001],
	], 12, 0.91)


static func shin(length: float) -> ArrayMesh:
	return loft("shin%.3f" % length, [
		[0.027, 0.053, 0.054, 0.001],
		[-length * 0.08, 0.063, 0.068, 0.004],
		[-length * 0.23, 0.060, 0.069, 0.012],
		[-length * 0.32, 0.066, 0.076, 0.017, -0.013],
		[-length * 0.49, 0.061, 0.066, 0.013, 0.016],
		[-length * 0.55, 0.064, 0.068, 0.012, 0.013],
		[-length * 0.60, 0.056, 0.057, 0.010, 0.002],
		[-length * 0.67, 0.064, 0.064, 0.007, -0.021],
		[-length * 0.73, 0.057, 0.055, 0.003, -0.013],
		[-length * 0.76, 0.044, 0.044, 0.002],
		[-length, 0.039, 0.043, 0.0],
	], 12, 0.93)


## Boot upper from the padded ankle to the instep and asymmetric toe box.
## The sole's contact plane stays at the rig's ankle height.
static func boot(side: float, sole: bool) -> ArrayMesh:
	var rows := [
		[0.115, 0.055, 0.056, 0.004], [0.108, 0.060, 0.060, 0.004],
		[0.084, 0.061, 0.060, 0.004], [0.073, 0.055, 0.056, 0.005],
		[0.034, 0.052, 0.066, -0.005], [0.010, 0.051, 0.088, -0.024],
		[-0.008, 0.053, 0.108, -0.042], [-0.015, 0.055, 0.124, -0.058],
		[-0.03, 0.057, 0.134, -0.067], [-0.058, 0.057, 0.136, -0.068],
		[-0.069, 0.056, 0.136, -0.068],
	]
	if sole:
		rows = [
			[-0.060, 0.059, 0.137, -0.068], [-0.067, 0.061, 0.14, -0.068],
			[-0.083, 0.060, 0.139, -0.068], [-0.088, 0.057, 0.136, -0.068],
		]
	return loft("boot%d%s" % [int(side), str(sole)], rows, 20, 0.58, func(v: Vector3):
		var toe := smoothstep(0.11, 0.207, -v.z)
		v.x -= side * toe * 0.006
		v.y += toe * toe * 0.010
		return v)


## Taper the hard shell in front of the pad, leaving soft cloth at the hinge.
static func pad() -> ArrayMesh:
	return loft("joint_pad", [
		[0.075, 0.031, 0.013, 0.013],
		[0.057, 0.057, 0.023, 0.005], [0.017, 0.061, 0.029, 0.000],
		[-0.03, 0.057, 0.025, -0.001], [-0.067, 0.045, 0.017, 0.004],
		[-0.076, 0.03, 0.012, 0.008],
	], 12, 0.68)


## Lower torso on the spine joint: waist up to the bottom of the ribs.
static func abdomen() -> ArrayMesh:
	return loft("abdomen", [
		[0.25, 0.158, 0.110, 0.0],
		[0.14, 0.142, 0.102, 0.0],
		[0.02, 0.140, 0.100, -0.004],
		[-0.08, 0.152, 0.106, 0.0],
	], 16)


## Upper torso on the chest joint: ribcage widening to the shoulders (a V
## from behind), sloping trapezius up to the neck.
static func chest_body() -> ArrayMesh:
	return loft("chest", [
		[0.335, 0.062, 0.058, 0.004],
		[0.300, 0.120, 0.078, 0.010],
		[0.250, 0.195, 0.100, 0.008],
		[0.170, 0.205, 0.122, 0.0],
		[0.060, 0.188, 0.124, -0.004],
		[-0.050, 0.162, 0.112, 0.0],
	], 16)


static func neck() -> ArrayMesh:
	return loft("neck", [
		[0.422, 0.046, 0.049, 0.009],
		[0.373, 0.052, 0.059, 0.012],
		[0.340, 0.055, 0.060, 0.010],
		[0.308, 0.069, 0.071, 0.011],
		[0.272, 0.109, 0.082, 0.014],
	], 16)


static func neck_wrap() -> ArrayMesh:
	return loft("neck_wrap", [
		[0.353, 0.067, 0.067, 0.006, 0.009],
		[0.341, 0.081, 0.081, 0.005, 0.011],
		[0.331, 0.078, 0.080, 0.003, 0.008],
		[0.316, 0.094, 0.097, -0.001, -0.006],
		[0.305, 0.091, 0.097, -0.005, -0.010],
		[0.287, 0.111, 0.108, -0.007, 0.004],
		[0.271, 0.117, 0.119, -0.012, 0.011],
		[0.25, 0.101, 0.103, 0.0, 0.003],
	], 16)


## Build an actual eye recess with a raised brow and cheek arches. Hollow out
## the infected temples and jaw independently of the mask and eye geometry.
static func head(infected := false) -> ArrayMesh:
	return loft("head_infected" if infected else "head", [
		[0.127, 0.016, 0.018, 0.009],
		[0.119, 0.046, 0.058, 0.009],
		[0.098, 0.068, 0.086, 0.009],
		[0.069, 0.080, 0.098, 0.005],
		[0.034, 0.085, 0.103, 0.003],
		[0.013, 0.084, 0.105, 0.002],
		[0.005, 0.083, 0.104, 0.002],
		[-0.008, 0.082, 0.099, 0.002],
		[-0.018, 0.083, 0.099, 0.001],
		[-0.027, 0.083, 0.098, -0.002],
		[-0.046, 0.075, 0.091, -0.008],
		[-0.060, 0.071, 0.084, -0.016],
		[-0.074, 0.065, 0.076, -0.023],
		[-0.091, 0.054, 0.059, -0.036],
		[-0.106, 0.034, 0.041, -0.053],
		[-0.114, 0.021, 0.023, -0.061],
	], 32, 1.0, func(v: Vector3):
		var x := absf(v.x)
		if v.z < -0.044:
			var orbit := Vector2((x - 0.034) / 0.022, (v.y + 0.008) / 0.012)
			var arch := Vector2((x - 0.044) / 0.024, (v.y + 0.027) / 0.016)
			v.z += exp(-orbit.length_squared()) * (0.010 if infected else 0.006)
			v.z -= exp(-arch.length_squared()) * 0.006
		if infected:
			var hollow := Vector2((x - 0.061) / 0.022, (v.y + 0.054) / 0.018)
			v.x *= 1.0 - 0.13 * exp(-hollow.length_squared())
		return v)


## Short beard over the jaw and chin (from below the cheekbones), set forward so its back half stays
## inside the head (sideburns at the cheeks, no neck beard behind).
static func beard() -> ArrayMesh:
	return loft("beard", [
		[-0.038, 0.083, 0.058, -0.040],
		[-0.052, 0.081, 0.072, -0.034],
		[-0.070, 0.071, 0.070, -0.036],
		[-0.092, 0.054, 0.056, -0.040],
		[-0.110, 0.032, 0.036, -0.050],
		[-0.121, 0.012, 0.015, -0.058],
	], 16)


## Nasal bridge from the glabella to the tip, widening at the wings.
static func nose() -> ArrayMesh:
	return loft("nose", [
		[0.031, 0.009, 0.006, 0.0], [0.015, 0.007, 0.010, -0.002],
		[-0.004, 0.010, 0.015, -0.006], [-0.012, 0.013, 0.017, -0.007],
		[-0.017, 0.017, 0.014, -0.005], [-0.022, 0.012, 0.011, -0.002],
		[-0.025, 0.005, 0.009, 0.001],
	], 12)


## Fit the deltoid into the shoulder socket and carry the sleeve over the
## elbow. Bare upper arms keep a smooth contour underneath a short sleeve.
static func upper_arm(length: float, bare := false) -> ArrayMesh:
	var rows := [
		[0.069, 0.025, 0.030, 0.005],
		[0.050, 0.058, 0.062, 0.003],
		[0.008, 0.076, 0.082, 0.0],
		[-length * 0.18, 0.072, 0.071, -0.001],
		[-length * 0.34, 0.063, 0.067, -0.002],
		[-length * 0.53, 0.060, 0.066, -0.006],
	]
	if not bare:
		rows.append_array([
			[-length * 0.60, 0.067, 0.067, -0.005, -0.014],
			[-length * 0.69, 0.059, 0.059, -0.004, 0.008],
			[-length * 0.78, 0.063, 0.063, -0.002, 0.019],
			[-length * 0.85, 0.054, 0.052, 0.0, 0.009],
			[-length * 0.90, 0.058, 0.059, 0.003, -0.004],
		])
	rows.append_array([[-length, 0.051, 0.050, 0.003], [-length - 0.024, 0.041, 0.043, 0.001]])
	return loft("uarm%.3f%s" % [length, str(bare)], rows, 16)


## The lower sleeve closes continuously over the elbow and gathers beneath
## the wrist strap. Keep the bare wrist broad enough to overlap the cuff at
## full extension, with a slight taper on the inner side of the forearm.
static func forearm(length: float, thin: bool = false) -> ArrayMesh:
	if thin:
		return loft("bare_arm%.3f" % length, [
			[0.021, 0.043, 0.043, 0.0],
			[-length * 0.09, 0.045, 0.043, -0.001],
			[-length * 0.26, 0.047, 0.044, -0.003],
			[-length * 0.42, 0.044, 0.041, -0.004],
			[-length * 0.66, 0.036, 0.033, -0.002],
			[-length * 0.86, 0.032, 0.026, -0.001],
			[-length * 0.94, 0.033, 0.026, 0.0],
			[-length, 0.030, 0.024, 0.0],
		], 16)
	return loft("farm%.3f" % length, [
		[0.025, 0.043, 0.045, 0.0],
		[-length * 0.04, 0.055, 0.053, 0.002],
		[-length * 0.13, 0.059, 0.057, 0.001, 0.014],
		[-length * 0.18, 0.053, 0.052, 0.001, 0.012],
		[-length * 0.26, 0.059, 0.055, -0.001, -0.010],
		[-length * 0.33, 0.055, 0.050, -0.002, -0.015],
		[-length * 0.44, 0.053, 0.050, -0.003, 0.010],
		[-length * 0.60, 0.047, 0.044, -0.002, 0.020],
		[-length * 0.68, 0.050, 0.047, -0.002, 0.009],
		[-length * 0.74, 0.046, 0.042, 0.0, -0.005],
		[-length * 0.81, 0.048, 0.045, 0.0, -0.009],
		[-length * 0.88, 0.040, 0.036, 0.0],
	], 16, 0.94)


static func rolled_cuff() -> ArrayMesh:
	return loft("roll", [
		[0.016, 0.053, 0.052, 0.0], [-0.017, 0.058, 0.058, -0.001, 0.006],
		[-0.024, 0.061, 0.06, -0.001, 0.004], [-0.038, 0.059, 0.058, -0.001],
		[-0.043, 0.055, 0.054, -0.002], [-0.049, 0.060, 0.058, -0.002, -0.003],
		[-0.067, 0.058, 0.056, -0.003, -0.007], [-0.073, 0.050, 0.050, -0.003, -0.006],
	], 16)


## Lower the shell behind the ear and lift the brow over the goggles.
static func helmet(rim := false) -> ArrayMesh:
	var rows := [
		[0.113, 0.031, 0.034, 0.002], [0.106, 0.060, 0.073, 0.003],
		[0.083, 0.090, 0.107, 0.003], [0.049, 0.109, 0.128, 0.001],
		[0.023, 0.115, 0.136, -0.002], [-0.008, 0.116, 0.137, -0.002],
		[-0.022, 0.114, 0.135, -0.002],
	]
	if rim:
		rows = [[-0.014, 0.117, 0.138, -0.002], [-0.020, 0.119, 0.14, -0.002],
				[-0.026, 0.115, 0.135, -0.002]]
	return loft("helmet_rim" if rim else "helmet", rows, 24, 0.89, func(v: Vector3):
		var rear := smoothstep(-0.06, 0.11, v.z)
		v.y -= 0.036 * rear * (1.0 - smoothstep(0.0, 0.09, v.y))
		return v)


## Lens and two mouldings bow around the face on the same radius. Raise
## the bottom edge over the bridge of the nose.
static func visor(strip: int) -> ArrayMesh:
	var half := 0.079 if strip != 0 else 0.076
	var y := 0.022 * strip
	var depth := 0.009 if strip != 0 else 0.002
	var h := 0.006 if strip != 0 else 0.019
	return loft("visor%d" % strip, [
		[y + h, half, depth, 0.0], [y, half, depth, 0.0], [y - h, half, depth, 0.0]
	], 32, 0.62, func(v: Vector3):
		var t := absf(v.x) / 0.079
		v.z += 0.037 * t * t
		v.y += 0.010 * (1.0 - smoothstep(0.0, 0.3, t)) * (1.0 - smoothstep(-0.014, 0.0, v.y))
		v.y += 0.004 * t
		return v)


static func cap() -> ArrayMesh:
	return loft("cap", [
		[0.134, 0.020, 0.021, 0.005], [0.128, 0.049, 0.062, 0.003],
		[0.111, 0.076, 0.092, 0.002], [0.084, 0.089, 0.108, -0.001],
		[0.044, 0.095, 0.112, 0.0], [0.035, 0.097, 0.114, 0.0],
		[0.028, 0.096, 0.112, 0.0],
	], 20)


static func cap_bill() -> ArrayMesh:
	return loft("bill", [[0.044, 0.080, 0.061, -0.122], [0.037, 0.080, 0.061, -0.122]],
		24, 0.7, func(v: Vector3):
			v.y += (v.z + 0.12) * 0.12 - v.x * v.x * 2.4
			return v)


## Give a plate carrier tapered upper corners and a broad back behind
## the shoulder straps. The centre panel stays flat for the webbing.
static func carrier() -> ArrayMesh:
	return loft("carrier", [
		[0.168, 0.125, 0.034, 0.0], [0.153, 0.147, 0.041, 0.0],
		[0.094, 0.172, 0.042, 0.0], [0.032, 0.177, 0.041, 0.0],
		[-0.142, 0.171, 0.041, 0.0], [-0.164, 0.155, 0.037, 0.0],
	], 20, 0.26)


static func field_pack() -> ArrayMesh:
	return loft("field_pack", [
		[0.178, 0.10, 0.064, 0.0], [0.151, 0.140, 0.08, 0.0],
		[0.098, 0.152, 0.085, 0.0, 0.008], [0.080, 0.149, 0.077, 0.0, 0.008],
		[0.066, 0.153, 0.085, 0.0, 0.005], [-0.009, 0.157, 0.086, 0.0],
		[-0.133, 0.15, 0.083, 0.0], [-0.165, 0.13, 0.076, 0.0],
		[-0.178, 0.109, 0.061, 0.0],
	], 20, 0.46)


## Low-poly ball to fill a bending joint (knee, elbow).
static func joint(radius: float) -> ArrayMesh:
	return loft("joint%.3f" % radius, [
		[radius, 0.0, 0.0, 0.0],
		[radius * 0.6, radius * 0.8, radius * 0.8, 0.0],
		[0.0, radius, radius, 0.0],
		[-radius * 0.6, radius * 0.8, radius * 0.8, 0.0],
		[-radius, 0.0, 0.0, 0.0],
	], 10)


# ------------------------------------------------------------------ gloves
# Hand space (soldier_rig "Hand" node): +X * side is the back of the hand,
# +Y the thumb side, -Z the fingers. The parts keep the old block glove's
# finger and thumb positions, so every grip still lands where it did.

## Merges [mesh, Transform3D] parts (primitives of one vertex format) into a
## single cached mesh: one draw call per glove material.
static func merge(key: String, parts: Array) -> ArrayMesh:
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	for part in parts:
		st.append_from(part[0], 0, part[1])
	st.index()
	var mesh := st.commit()
	_cache[key] = mesh
	return mesh


static func _xf(pos: Vector3, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> Transform3D:
	return Transform3D(Basis.from_euler(rot).scaled_local(scl), pos)


## The heel narrows into the cuff. The row of knuckles follows the arch of
## the hand. Both the articulated glove and the world mesh use this pad.
static func palm(side: float) -> ArrayMesh:
	var heel := loft("palm_shell", [
		[0.054, 0.018, 0.027, 0.001], [0.037, 0.024, 0.032, 0.001],
		[0.012, 0.025, 0.039, 0.001], [-0.012, 0.024, 0.043, 0.0],
		[-0.031, 0.022, 0.043, 0.0], [-0.041, 0.016, 0.039, 0.0],
		[-0.047, 0.006, 0.029, 0.0],
	], 16, 0.76)
	var pad := loft("thenar_pad", [
		[0.030, 0.006, 0.009, 0.0], [0.015, 0.016, 0.018, 0.0],
		[-0.009, 0.018, 0.019, 0.0], [-0.038, 0.011, 0.012, 0.0],
	], 12)
	return merge("glove_palm%d" % int(side), [
		[heel, _xf(Vector3(side * 0.007, 0, 0), Vector3(PI * 0.5, 0, 0))],
		[pad, _xf(Vector3(side * 0.002, 0.036, 0.007), Vector3(PI * 0.38, -side * 0.24, 0))],
	])


## Infected reach with unevenly flexed fingers. Bake the pose into the
## existing hand part so a crowd needs no per-digit animation or draws.
static func reaching_hand(side: float) -> ArrayMesh:
	var key := "reaching_hand%d" % int(side)
	if _cache.has(key): return _cache[key]
	var parts := [[palm(side), Transform3D.IDENTITY]]
	for i in 4:
		var r := 0.0102 - absf(i - 1.0) * 0.00074
		var curl := 0.22 + 0.085 * i + 0.065 * side
		var at := Vector3(side * 0.011, 0.032 - i * 0.021, -0.033)
		for j in 3:
			var length := (0.041 if j == 0 else (0.026 if j == 1 else 0.021)) * (1.0 - 0.09 * absf(i - 1.0))
			var rot := Vector3(0.17 - i * 0.125, side * (curl * (j + 1) - 0.13), 0)
			var d := Basis.from_euler(rot) * Vector3.FORWARD
			var joint := loft("reach%d%d" % [i,j], [
				[0.006, r * 0.58, r * 0.58, 0], [0.0, r, r, 0],
				[-length * 0.82, r * 0.9, r * 0.88, 0], [-length, r * 0.6, r * 0.58, 0]
			], 8)
			parts.append([joint, Transform3D(Basis.from_euler(rot) * Basis(Vector3.RIGHT, PI * 0.5), at)])
			at += d * length
			r *= 0.9
	parts.append([ML.capsule(0.012, 0.068), _xf(Vector3(-side * 0.019, 0.047, -0.026), Vector3(1.3, side * 0.82, 0))])
	return merge(key, parts)


## Glove shell: rounded palm and thenar pad, three-segment fingers with
## rounded knuckles, tapered fingertips, two-segment thumb.
static func glove(side: float) -> ArrayMesh:
	var s := side
	var parts: Array = []
	parts.append([palm(side), Transform3D.IDENTITY])
	for k in 4:
		var fy := 0.032 - k * 0.0215
		var flen := 0.064 - absf(k - 1.2) * 0.006
		var tip := 1.0 - absf(k - 1.2) * 0.04   # little finger slimmest
		parts.append([ML.capsule(0.0108 * tip, flen), _xf(Vector3(s * 0.02, fy, -0.062), Vector3(PI * 0.5, 0, 0))])
		parts.append([ML.sphere(0.0112 * tip, false, 10), _xf(Vector3(s * 0.019, fy, -0.09))])
		parts.append([ML.capsule(0.0102 * tip, 0.048), _xf(Vector3(-s * 0.004, fy, -0.09), Vector3(0, 0, PI * 0.5))])
		parts.append([ML.sphere(0.0099 * tip, false, 10), _xf(Vector3(-s * 0.027, fy, -0.088))])
		parts.append([ML.capsule(0.0088 * tip, 0.036), _xf(Vector3(-s * 0.031, fy, -0.073), Vector3(PI * 0.5, s * 0.5, 0))])
	var trot := Vector3(PI * 0.5, -s * 0.5, 0)
	var d := Basis.from_euler(trot) * Vector3.UP
	var c := Vector3(-s * 0.002, 0.052, -0.03)
	parts.append([ML.capsule(0.0128, 0.046), _xf(c + d * 0.012, trot)])
	parts.append([ML.sphere(0.0124, false, 10), _xf(c - d * 0.005)])
	parts.append([ML.capsule(0.011, 0.034), _xf(c - d * 0.02, trot)])
	return merge("glove%d" % int(s), parts)


## Glove trim: padded back plate, a hard knuckle pad per finger, suede palm
## patch and the hook-and-loop wrist tab.
static func glove_trim(side: float) -> ArrayMesh:
	var s := side
	var parts: Array = []
	parts.append([ML.rbox(Vector3(0.012, 0.072, 0.054), 0.005), _xf(Vector3(s * 0.029, 0.002, -0.006))])
	for k in 4:
		var fy := 0.032 - k * 0.0215
		parts.append([ML.rbox(Vector3(0.007, 0.016, 0.017), 0.0033), _xf(Vector3(s * 0.029, fy, -0.047))])
	parts.append([ML.rbox(Vector3(0.006, 0.062, 0.05), 0.0025), _xf(Vector3(-s * 0.018, -0.004, -0.002))])
	parts.append([ML.rbox(Vector3(0.008, 0.05, 0.02), 0.003), _xf(Vector3(s * 0.027, 0.0, 0.038))])
	return merge("glove_trim%d" % int(s), parts)


## Glove gauntlet round the wrist in forearm (Elbow) space: `wrist` is the
## hand's offset (-FOREARM). Flares over the sleeve hem.
static func glove_cuff(wrist: float) -> ArrayMesh:
	return loft("glove_cuff%.3f" % wrist, [
		[wrist+0.073, 0.044, 0.041, 0], [wrist+0.070, 0.048, 0.045, 0],
		[wrist+0.065, 0.048, 0.045, 0], [wrist+0.062, 0.046, 0.043, 0],
		[wrist+0.043, 0.043, 0.039, 0], [wrist+0.031, 0.041, 0.036, 0],
		[wrist+0.023, 0.039, 0.035, 0], [wrist+0.012, 0.035, 0.030, 0],
		[wrist+0.005, 0.031, 0.025, 0],
	], 20, 0.93)


## Wrist strap round the gauntlet with its pull tab.
static func glove_strap(wrist: float) -> ArrayMesh:
	return merge("glove_strap%.3f" % wrist, [
		[ML.cylinder(0.046, 0.043, 0.018, 22), _xf(Vector3(0, wrist + 0.041, 0), Vector3.ZERO, Vector3(1,1,0.90))],
		[ML.rbox(Vector3(0.027, 0.017, 0.007), 0.003), _xf(Vector3(0, wrist + 0.041, -0.041))],
	])
