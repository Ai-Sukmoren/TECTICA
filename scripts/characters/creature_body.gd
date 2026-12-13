extends Node3D
## Procedural, non-humanoid infected bodies (zombie dog, bat). The owning
## zombie keeps its humanoid rig hidden for the shared logic; this node draws
## and animates the creature from the parent's velocity / attack / death.

const M = preload("res://scripts/core/materials.gd")
const ML = preload("res://scripts/core/mesh_lib.gd")
const Body = preload("res://scripts/characters/body_mesh.gd")

## Bats hover this high above their (ground-level) body origin.
const BAT_HOVER := 1.75

var kind := "dog"
var attack_t := 0.0
var _attack_len := 0.8
var _phase := 0.0
var _dead_t := -1.0
var _body: Node3D
var _head: Node3D
var _legs: Array[Node3D] = []
var _lower: Array[Node3D] = []
var _paws: Array[Node3D] = []
var _wings: Array[Node3D] = []
var _tips: Array[Node3D] = []
var _tail: Node3D
var _jaw: Node3D
var _clock := 0.0
var _gait := 0.0
var _bound := 0.0

# Starting proportions in metres, relative to the existing capsule. A planted
# paw must touch the actor's floor under the chest bob. Lower the shoulder or
# shorten the stride if the chain reaches full extension before toe-off.
const UPPER := 0.265
const LOWER := 0.345
const PAW_H := 0.032
# Bottom of the existing dog capsule relative to the actor in init_zombie.
const DOG_FLOOR := 0.45 - 0.85 * 0.5
const ALONG_BACK := Vector3(PI * 0.5, 0, 0)


func build(p_kind: String) -> void:
	kind = p_kind
	_phase = randf() * TAU
	if kind == "bat":
		_build_bat()
	else:
		position.y = DOG_FLOOR
		_build_dog()


func play_attack(t: float) -> void:
	attack_t = t
	_attack_len = maxf(t, 0.05)


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi


func _pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


## Batch repeated details on the same joint so each set costs one draw.
static var _parts := {}

static func _copies(key: String, mesh: Mesh, transforms: Array) -> ArrayMesh:
	if not _parts.has(key):
		var st := SurfaceTool.new()
		for xf in transforms:
			st.append_from(mesh, 0, xf)
		_parts[key] = st.commit()
	return _parts[key]


func _build_dog() -> void:
	var hide := M.matte("hound_coat", Color("#393e40"), 0.9)
	var raw := M.solid(Color(0.45, 0.12, 0.1), 0.45)
	var bone := M.solid(Color(0.78, 0.74, 0.62), 0.7)
	var eye := M.emissive("zombie_eye", Color(1.0, 0.75, 0.2), 6.0)
	_body = _pivot(self, Vector3(0, 0.54, 0))
	# Haunch, tucked waist, deep brisket and rising scruff. For horizontal
	# lofts, each ring specifies z, width, depth and downward offset.
	var trunk := Body.loft("hound_trunk", [
		[0.385, 0.057, 0.072, -0.012], [0.3, 0.13, 0.14, 0.003],
		[0.22, 0.128, 0.14, 0.002], [0.09, 0.096, 0.11, -0.025],
		[-0.05, 0.126, 0.153, 0.005], [-0.16, 0.145, 0.183, 0.012],
		[-0.25, 0.138, 0.176, -0.006], [-0.31, 0.119, 0.154, -0.043],
		[-0.39, 0.086, 0.092, -0.105], [-0.435, 0.077, 0.08, -0.117]])
	_mesh(_body, trunk, hide, Vector3.ZERO, ALONG_BACK)
	_mesh(_body, ML.sphere(0.1, false, 12), raw, Vector3(0.087, 0, -0.025),
			Vector3(0, -0.18, 0), Vector3(0.58, 0.96, 1.48))
	var rib := Body.loft("hound_rib", [[0.08, 0.006, 0.005, 0.026], [0.038, 0.009, 0.01, 0.0],
		[-0.03, 0.008, 0.008, 0.0], [-0.078, 0.005, 0.006, 0.025]], 6)
	var ribs := []
	for i in 4:
		ribs.append(Transform3D(Basis(Vector3.UP, -PI * 0.5) * Basis(Vector3.BACK, 0.22),
				Vector3(0.157 - 0.009 * i, 0.0, -0.105 + i * 0.052)))
	_mesh(_body, _copies("ribs", rib, ribs), bone, Vector3.ZERO)
	_head = _pivot(_body, Vector3(0, 0.13, -0.398))
	_mesh(_head, Body.loft("hound_skull", [
		[0.073, 0.074, 0.065, 0], [-0.005, 0.109, 0.1, -0.005],
		[-0.075, 0.103, 0.101, -0.002], [-0.132, 0.082, 0.069, 0.003],
		[-0.157, 0.06, 0.051, 0.017], [-0.237, 0.049, 0.04, 0.027],
		[-0.27, 0.043, 0.032, 0.027]]), hide, Vector3.ZERO, ALONG_BACK)
	_mesh(_head, ML.sphere(0.035, false, 10), M.solid(Color("#181818"), 0.35),
			Vector3(0, -0.02, -0.27), Vector3.ZERO, Vector3(1.16, 0.8, 0.65))
	_jaw = _pivot(_head, Vector3(0, -0.062, -0.103))
	_mesh(_jaw, Body.loft("hound_jaw", [[0.046, 0.065, 0.037, 0.0],
		[-0.046, 0.047, 0.024, 0.016], [-0.152, 0.035, 0.014, 0.017]], 8),
		raw, Vector3.ZERO, ALONG_BACK)
	var ear := Body.loft("hound_ear", [[0.119, 0.003, 0.004, 0.047],
		[0.052, 0.029, 0.015, 0.025], [0.0, 0.042, 0.037, 0.0]], 8)
	var teeth := []
	for sx in [-1.0, 1.0]:
		_mesh(_head, ear, hide, Vector3(sx * 0.062, 0.058, -0.035), Vector3(0.1, 0, -sx * 0.23))
		var e := _mesh(_head, ML.sphere(0.013, false, 8), eye, Vector3(sx * 0.056, 0.026, -0.143),
				Vector3(0, 0, sx * 0.21), Vector3(1.25, 0.68, 0.85))
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for k in 2:
			teeth.append(Transform3D(Basis(Vector3.RIGHT, PI - 0.18),
					Vector3(sx * (0.033 + k * 0.01), -0.067, -0.231 + k * 0.045)))
	_mesh(_head, _copies("teeth", ML.cylinder(0.001, 0.008, 0.032, 6), teeth), bone, Vector3.ZERO)
	var paw := Body.loft("hound_paw", [[0.054, 0.023, 0.026, 0.0], [0.01, 0.036, 0.049, -0.012],
		[-0.014, 0.039, 0.06, -0.025], [-PAW_H, 0.036, 0.055, -0.025]], 10)
	for i in 4:
		var front := i < 2
		var leg := _pivot(_body, Vector3(-0.096 if i % 2 == 0 else 0.096, -0.01, -0.24 if front else 0.264))
		var lower := _pivot(leg, Vector3.DOWN * UPPER)
		var foot := _pivot(lower, Vector3.DOWN * LOWER)
		_mesh(leg, Body.loft("hound_upper", [[0.111, 0.013, 0.019, 0.0],
			[0.092, 0.041, 0.051, 0.0], [0.058, 0.063, 0.074, 0.0], [-0.038, 0.077, 0.084, -0.01],
			[-0.118, 0.065, 0.07, -0.018], [-0.207, 0.042, 0.041, 0.0],
			[-UPPER, 0.035, 0.039, 0.0], [-UPPER - 0.022, 0.029, 0.028, 0.0]], 10),
			hide, Vector3.ZERO, Vector3.ZERO, Vector3(0.87, 1, 0.85) if front else Vector3.ONE)
		var hock := 0.008 if front else 0.072
		_mesh(lower, Body.loft("hound_front" if front else "hound_back",
			[[0.026, 0.03, 0.03, 0], [-0.04, 0.038, 0.04, 0.01], [-0.171, 0.026, 0.027, hock],
			[-0.203, 0.027, 0.03, hock], [-0.297, 0.022, 0.022, hock * 0.32],
			[-LOWER, 0.026, 0.028, 0.0]], 8), hide, Vector3.ZERO)
		_mesh(foot, paw, hide, Vector3.ZERO)
		_legs.append(leg)
		_lower.append(lower)
		_paws.append(foot)
	_tail = _pivot(_body, Vector3(0, 0.08, 0.36))
	_mesh(_tail, Body.loft("hound_tail", [[0.34, 0.008, 0.01, 0.13], [0.27, 0.021, 0.022, 0.127],
		[0.16, 0.026, 0.024, 0.066], [0.085, 0.03, 0.028, 0.017], [-0.029, 0.032, 0.03, 0.0]], 8),
		hide, Vector3.ZERO, ALONG_BACK)
	_dog_pose(0.0, 0.0, 0.0)


func _dog_pose(delta: float, speed: float, strike: float) -> void:
	_gait = lerpf(_gait, smoothstep(0.0, 0.85, speed), 1.0 - exp(-14.0 * delta))
	_bound = lerpf(_bound, smoothstep(1.6, 4.8, speed), 1.0 - exp(-7.0 * delta))
	var stride := lerpf(0.74, 1.46, _bound)
	_phase = fposmod(_phase + TAU * speed * delta / stride, TAU)
	var bob := sin(_phase * 2.0 - 0.35) * _gait
	_body.position = Vector3(0, 0.54 + 0.017 * bob + 0.004 * sin(_clock * 3.1) - strike * 0.037, -strike * 0.18)
	_body.rotation.x = 0.058 * cos(_phase) * _bound + 0.09 * strike
	_head.rotation.x = -0.09 - strike * 0.33 - _body.rotation.x * 0.58 - 0.038 * bob
	_head.rotation.y = 0.049 * sin(_clock * 2.45) * (1.0 - _gait)
	_tail.rotation = Vector3(0.16 * bob, 0.11 * sin(_clock * 3.0) + 0.22 * sin(_phase) * _gait, 0)
	var attack := 1.0 - attack_t / _attack_len
	var gape := smoothstep(0, 0.28, attack) * (1.0 - smoothstep(0.36, 0.5, attack))
	_jaw.rotation.x = -0.11 - 0.47 * gape - 0.045 * _gait * (1.0 - strike)

	# During stance the local paw retreats exactly as far as the actor advances.
	# A cubic return matches that velocity at both ends of the swing.
	var stance := 0.39 / stride
	var inv := _body.transform.affine_inverse()
	for i in _legs.size():
		var front := i < 2
		var offset := (0.0 if front else 0.5) + (lerpf(0.31, 0.15, _bound) if i % 2 else 0.0)
		var u := fposmod(_phase / TAU + offset, 1.0)
		var z := (u - stance * 0.5) * stride
		var lift := 0.0
		if u > stance:
			var t := (u - stance) / (1.0 - stance)
			z -= stride * smoothstep(0.0, 1.0, t)
			lift = sin(PI * t)
			lift *= lift
		var leg := _legs[i]
		var target := Vector3(leg.position.x, PAW_H + lift * _gait * 0.135,
				leg.position.z + z * _gait - strike * 0.18)
		var v := inv * target - leg.position
		var bend := acos(clampf((v.length_squared() - UPPER * UPPER - LOWER * LOWER) / (2.0 * UPPER * LOWER), -1.0, 1.0))
		if not front:
			bend = -bend
		var reach := atan2(-v.z, -v.y) - atan2(LOWER * sin(bend), UPPER + LOWER * cos(bend))
		leg.rotation.x = reach
		_lower[i].rotation.x = bend
		_paws[i].rotation.x = -reach - bend - _body.rotation.x - lift * _gait * 0.54


## Inner and outer panels meet along the wrist's Z axis. The tips can fold
## through the upstroke without opening a gap in the membrane.
const WRIST := Vector3(0.18, 0.016, -0.094)

func _wing_panel(parent: Node3D, side: float, outer: bool, skin: Material, fur: Material) -> void:
	var key := "wing_%d_%d" % [int(side), int(outer)]
	if not _parts.has(key):
		var points := [Vector3.ZERO, Vector3(0.245, -0.026, -0.022),
			Vector3(0.158, -0.011, 0.072), Vector3(0.142, -0.014, 0.163),
			Vector3(0.083, -0.007, 0.142), Vector3(0.038, -0.011, 0.215),
			Vector3(0, 0, 0.18)] if outer else [Vector3.ZERO, WRIST, WRIST + Vector3.BACK * 0.18,
			Vector3(0.135, -0.007, 0.134), Vector3(0.079, 0.002, 0.097), Vector3(0, 0, 0.105)]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)
		for i in range(1, points.size() - 1):
			for idx in [0, i, i + 1, i + 1, i, 0]:
				var p: Vector3 = points[idx]
				st.add_vertex(Vector3(side * p.x, p.y, p.z))
		st.generate_normals()
		_parts[key] = st.commit()
		var rays := []
		for i in ([1, 3, 5] if outer else [1]):
			var end: Vector3 = points[i]
			end.x *= side
			var axis := Basis(Quaternion(Vector3.UP, end.normalized()))
			axis.y *= end.length()
			rays.append(Transform3D(axis, end * 0.5))
		_copies(key + "_rays", ML.cylinder(0.002, 0.006, 1.0, 6), rays)
	_mesh(parent, _parts[key], skin, Vector3.ZERO)
	_mesh(parent, _parts[key + "_rays"], fur, Vector3.ZERO)


func _build_bat() -> void:
	var fur := M.matte("bat_fur", Color(0.16, 0.12, 0.11), 0.95)
	var skin := M.matte("bat_membrane", Color(0.32, 0.15, 0.14), 0.59)
	var eye := M.emissive("bat_eye", Color(1.0, 0.25, 0.1), 7.0)
	_body = _pivot(self, Vector3(0, BAT_HOVER, 0))
	_mesh(_body, Body.loft("bat_body", [[0.164, 0.013, 0.018, 0.016], [0.097, 0.046, 0.044, 0.011],
		[0.037, 0.068, 0.065, 0.005], [-0.042, 0.089, 0.078, 0], [-0.116, 0.053, 0.053, 0.0]]),
		fur, Vector3.ZERO, ALONG_BACK)
	_head = _pivot(_body, Vector3(0, 0.018, -0.123))
	_mesh(_head, Body.loft("bat_head", [[0.044, 0.042, 0.04, 0], [0, 0.065, 0.06, 0],
		[-0.035, 0.054, 0.044, 0.004], [-0.064, 0.028, 0.022, 0.012]]), fur, Vector3.ZERO, ALONG_BACK)
	_mesh(_head, ML.sphere(0.023, false, 8), skin, Vector3(0, -0.016, -0.062),
			Vector3.ZERO, Vector3(1.12, 0.68, 0.76))
	var ear := Body.loft("bat_ear", [[0.098, 0.002, 0.003, -0.018], [0.073, 0.015, 0.009, 0],
		[0.038, 0.027, 0.013, 0.007], [0, 0.02, 0.016, 0]], 8)
	for sx in [-1.0, 1.0]:
		_mesh(_head, ear, skin, Vector3(sx * 0.035, 0.022, 0.008), Vector3(0.18, 0, -sx * 0.38))
		var e := _mesh(_head, ML.sphere(0.009, false, 8), eye, Vector3(sx * 0.025, 0.011, -0.055))
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var wing := _pivot(_body, Vector3(sx * 0.049, 0.012, -0.036))
		var tip := _pivot(wing, Vector3(WRIST.x * sx, WRIST.y, WRIST.z))
		_wing_panel(wing, sx, false, skin, fur)
		_wing_panel(tip, sx, true, skin, fur)
		_wings.append(wing)
		_tips.append(tip)


func _process(delta: float) -> void:
	var z = get_parent()
	if z == null or _body == null:
		return
	if bool(z.is_dead):
		if _dead_t < 0.0:
			_dead_t = 0.0
		_dead_t += delta
		_animate_death(delta)
		return
	var v: Vector3 = z.velocity
	_clock += delta
	var spd := Vector2(v.x, v.z).length()
	# The body is modelled facing -Z. Face the way it is actually moving (nav
	# paths bend around cover); when standing / attacking, face its target.
	var yaw := atan2(-v.x, -v.z) if spd > 0.6 and attack_t <= 0.0 else float(z.aim_yaw)
	var turn := wrapf(yaw - rotation.y, -PI, PI)
	rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-12.0 * delta))
	attack_t = maxf(attack_t - delta, 0.0)
	var strike := sin(clampf(1.0 - attack_t / _attack_len, 0.0, 1.0) * PI) if attack_t > 0.0 else 0.0
	if kind == "bat":
		_phase += delta * (22.0 + spd * 2.0)
		var flap := sin(_phase)
		for i in _wings.size():
			var sx := -1.0 if i == 0 else 1.0
			_wings[i].rotation = Vector3(0.16 * cos(_phase), -sx * 0.14 * flap, sx * (0.14 + flap * 0.77))
			_tips[i].rotation.z = sx * (-0.13 - cos(_phase) * 0.55 - strike * 0.13)
		_body.position = Vector3(sin(_phase * 0.09) * 0.12, BAT_HOVER + sin(_phase * 0.13) * 0.10 - flap * 0.012 - strike * 0.35, -strike * 0.4)
		var bank := clampf(turn * 0.9, -0.51, 0.51) + sin(_phase * 0.07) * 0.12
		_body.rotation = Vector3(-0.10 - strike * 0.56, 0, lerpf(_body.rotation.z, bank, 1.0 - exp(-8.0 * delta)))
		_head.rotation = Vector3(0.08 + strike * 0.19, 0, -_body.rotation.z * 0.64)
	else:
		_dog_pose(delta, spd, strike)


func _animate_death(delta: float) -> void:
	var k := 1.0 - exp(-10.0 * delta)
	_body.position.z = lerpf(_body.position.z, 0.0, k)
	_body.rotation.x = lerpf(_body.rotation.x, 0.0, k)
	if kind == "bat":
		_body.position.y = lerpf(_body.position.y, 0.08, k)
		_body.rotation.z = lerpf(_body.rotation.z, PI, k)
		for i in _wings.size():
			_wings[i].rotation = _wings[i].rotation.lerp(Vector3.ZERO, k)
			_tips[i].rotation.z = lerpf(_tips[i].rotation.z, 0.0, k)
	else:
		_body.rotation.z = lerpf(_body.rotation.z, PI * 0.5, k)
		_body.position.y = lerpf(_body.position.y, 0.166, k)
		for i in _legs.size():
			var bend := 1.0 if i < 2 else -1.0
			_legs[i].rotation.x = lerpf(_legs[i].rotation.x, -bend * 0.91, k)
			_lower[i].rotation.x = lerpf(_lower[i].rotation.x, bend * 1.48, k)
	if _dead_t > 1.2:
		set_process(false)
