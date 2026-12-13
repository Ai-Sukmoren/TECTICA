extends SceneTree
## Deterministic visual regression. Drive the gameplay rig along a straight line on
## flat ground, sampling the same middle interval after each footfall for each pass.
##   godot --headless --path . -s res://tests/stride_contacts_test.gd
const Rig = preload("res://scripts/characters/soldier_rig.gd")
const Palettes = preload("res://scripts/core/palettes.gd")
const Types = preload("res://scripts/characters/zombie_types.gd")
const Player = preload("res://scripts/characters/player.gd")
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func tick(rig: Rig, dt: float) -> void:
	rig.global_position += rig.move_velocity * dt
	var steps := clampi(int(ceil(dt * 60.0)), 1, Rig.max_anim_steps)
	for step in steps:
		rig._update_state(dt / steps)
		rig._update_body(dt / steps)
		rig._update_legs(dt / steps)
	if rig.model_skin:
		rig.model_skin._retarget()

func stride(label: String, vel: Vector3, end: float, hz: int, scale := Vector3.ONE, imported := false) -> void:
	var rig := Rig.new()
	root.add_child(rig)
	rig.build(Palettes.player())
	rig.scale = scale
	rig.zombie = scale != Vector3.ONE
	rig.move_velocity = vel
	rig.crouch_target = 1.0 if label == "crouch" else 0.0
	rig.sprint_target = 1.0 if vel.length() > Player.SPEED_JOG else 0.0
	var bones := [-1, -1]
	var tread := PackedVector3Array()
	if imported:
		rig.use_tactical_model()
		if not rig.model_skin:
			print("SKIP imported skin unavailable")
			rig.free()
			return
		for c in rig.model_skin._chains:
			if c.re == "feet":
				bones[c.i] = c.e
	else:
		# The boots share a sole profile on both feet. Sample their actual
		# low tread vertices so the old block and new rounded boot both work.
		for child in rig.feet[0].get_children():
			if child is MeshInstance3D:
				for v in child.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					var pos: Vector3 = child.transform * v
					if pos.y < -0.07:
						tread.append(pos)
		assert(not tread.is_empty())
	var last := [Vector3.INF, Vector3.INF]
	var count := 0
	var drift := 0.0
	var gap := 0.0
	var sunk := 0.0
	var dt := 1.0 / hz
	for f in hz * 4:
		tick(rig, dt)
		if f < hz:
			continue
		for i in 2:
			var foot: Node3D = rig.feet[i]
			var xf := foot.global_transform
			var p := xf.origin
			if imported:
				var skin := rig.model_skin
				p = skin.skel.global_transform * skin._g[bones[i]].origin
			else:
				for v in tread:
					sunk = maxf(sunk, -(xf * v).y)
			var u := fposmod(rig.phase / TAU + i * 0.5, 1.0)
			if u > 0.08 and u < end:
				if last[i].is_finite():
					var dp: Vector3 = p - last[i]
					drift += Vector2(dp.x, dp.z).length() * hz
					count += 1
				gap = maxf(gap, absf(xf.origin.y - Rig.ANKLE_H * scale.y))
				last[i] = p
			else:
				last[i] = Vector3.INF
	drift /= maxf(1.0, count)
	var sole := "n/a" if imported else "%.2f" % (sunk * 1000.0)
	print("STRIDE %s %d Hz samples=%d mean_horizontal_mps=%.4f rig_max_height_error_mm=%.2f max_sole_penetration_mm=%s" % [label, hz, count, drift, gap * 1000.0, sole])
	if count == 0 or drift > 0.04 or gap > 0.004 or sunk > 0.004:
		failures += 1
	rig.free()

func pivot_test() -> void:
	var rig := Rig.new()
	root.add_child(rig)
	rig.build(Palettes.player())
	var dt := 1.0 / 60.0
	for i in 60:
		tick(rig, dt)
	rig.aim_yaw = deg_to_rad(105)
	var last := [rig.feet[0].global_position, rig.feet[1].global_position]
	var peak := 0.0
	var both_moving := 0
	for f in 90:
		tick(rig, dt)
		var moving := 0
		for i in 2:
			var p: Vector3 = rig.feet[i].global_position
			var d := p.distance_to(last[i])
			if d > 0.001:
				moving += 1
			last[i] = p
			peak = maxf(peak, d)
		if moving == 2:
			both_moving += 1
	print("PIVOT frames_with_both_feet_moving=%d/90 peak_frame_mm=%.2f" % [both_moving, peak * 1000.0])
	if both_moving > 2 or peak > 0.05:
		failures += 1
	rig.free()

func run() -> void:
	for hz in [30, 60, 144]:
		stride("sprint", Vector3.FORWARD * Player.SPEED_SPRINT, 0.18, hz)
	stride("walk", Vector3.FORWARD * Player.SPEED_WALK, 0.33, 60)
	stride("reverse", Vector3.BACK * Player.SPEED_WALK, 0.33, 60)
	stride("crouch", Vector3.FORWARD * Player.SPEED_CROUCH, 0.33, 60)
	stride("jog", Vector3.FORWARD * Player.SPEED_JOG, 0.2, 60)
	stride("strafe", Vector3.RIGHT * Player.SPEED_WALK, 0.24, 60)
	stride("boss", Vector3.FORWARD * 1.7, 0.30, 60, Vector3.ONE * Types.BOSS_SCALE)
	stride("bloater", Vector3.FORWARD * 1.3, 0.30, 60, Vector3(1.32, 1.04, 1.32))
	stride("Task Force", Vector3.FORWARD * Player.SPEED_SPRINT, 0.18, 60, Vector3.ONE, true)
	pivot_test()
	print("STRIDE failures=", failures)
	quit(1 if failures else 0)

