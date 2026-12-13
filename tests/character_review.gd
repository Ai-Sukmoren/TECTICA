extends SceneTree
## Run with --windowed --resolution 1280x720 --disable-vsync --fixed-fps 60
## -s res://tests/character_review.gd -- <output directory> proof|camera|roster|menu|sweep|interaction|film|bench|coverage
## Bench measures real elapsed time. Keep the same simulation step on both builds.
const Main = preload("res://scripts/main.gd")
const Settings = preload("res://scripts/core/settings.gd")
const Outfits = preload("res://scripts/skins/outfits.gd")
var main
var p
var out: String
var mode: String
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1

func _initialize() -> void:
	run.call_deferred()

func frames(n: int) -> void:
	for i in n:
		await process_frame

func run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0].replace("\\","/")
	mode = args[1]
	DirAccess.make_dir_recursive_absolute(out)
	seed(154)
	load("res://scripts/core/profile.gd").current = "Review"
	Main.saved_mode = "ch1" if mode == "menu" else "zombie"
	Main.saved_map = "forest"
	Main._new_player_checked = true
	Main.quick_restart = mode != "menu"
	Main.saved_first_person = mode != "menu"
	change_scene_to_file("res://scenes/main.tscn")
	await frames(90)
	main = current_scene
	p = main.player
	if mode == "menu":
		await menu()
		Settings.mark_clean_exit()
		quit(1 if failures else 0)
		return
	p.health = 100000.0
	main.director.timer = 9999.0
	main.hud.visible = false
	main.hud.set_process_input(false)
	main.hud.set_process_unhandled_input(false)
	main.tod.running = false
	main.tod.hour = 15.0
	main.tod.apply_now()
	Settings.set_preset(2)
	Settings.v.fov = 86.0
	main.apply_graphics()
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	p.set_process_input(false)
	p.set_outfit("night_ops")
	p.set_loadout([["hk33", {}], ["g17", {}], ["knife_combat", {}]])
	p.set_first_person(true)
	reset_start()
	await frames(70)
	print("REVIEW ", mode, " size=", root.size, " profile=", Settings.v.preset, " fp=", p.first_person, " model=", p.rig.model_skin, " map=", Main.saved_map, " start=", p.global_position)
	match mode:
		"bench": await bench()
		"sweep": await sweep()
		"coverage": await coverage()
		"film": await film()
		"interaction": await interaction()
		"roster": await roster()
		"proof": await motion("night_ops", 86)
		"camera":
			for outfit in ["night_ops", "desert"]:
				for fov in [60, 86, 120]:
					await motion(outfit, fov)
	Settings.mark_clean_exit()
	quit(1 if failures else 0)

func menu() -> void:
	var closet = preload("res://scripts/skins/collection.gd")
	var orig: String = closet.outfit
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280,720)
	main.tod.running = false
	main.tod.hour = 15.0
	main.tod.apply_now()
	var first := ["night_ops", "desert", "recon"]
	var looks := first.duplicate()
	for id in Outfits.OUTFITS:
		if not id in first: looks.append(id)
	for outfit in looks:
		closet.outfit = outfit
		await frames(70 if outfit in first else 21)
		check(p.outfit == outfit,"menu outfit " + outfit)
		await shot("menu_" + outfit)
		if p.rig.get("title_idle") != null:
			var cam := root.get_camera_3d()
			var xf: Transform3D = p.rig.weapon_anchor.global_transform
			var line := cam.unproject_position(xf * (Vector3.FORWARD * 0.45)) - cam.unproject_position(xf.origin)
			var angle := rad_to_deg(line.angle())
			print("ANGLING ", outfit, " screen degrees=", angle)
			check(p.rig.title_idle and angle > 28.0 and angle < 53.0, "title pose " + outfit)
			var skin = p.rig.model_skin
			if skin:
				for side in 2:
					var c: Dictionary = skin._chains[side]
					var projected := []
					for joint in [c.u,c.l,c.e]:
						projected.append(cam.unproject_position(skin.skel.global_transform * skin._g[joint].origin))
					print("CHAIN ", side, " screen=",projected," gap=",palm_gap(side))
					check(palm_gap(side) < 1.0,"title palm contact")
		print("MENU outfit=", p.outfit, " item=", p.rig.weapon.id, " active=", root.get_camera_3d().name, " player=", p.global_position, " chest=",p.rig.chest.global_position)
	closet.outfit = orig
	await frames(35)
	if p.rig.get("title_idle") != null:
		# Both ends of the camera arc, including the old panoramic cut.
		for when in ["turn","return"]:
			await frames(175 if when == "turn" else 540)
			check(p.rig.title_idle and root.get_camera_3d() == main.hud.menu_cam, "long idle")
			await shot("hold_" + when)
	main.hud._deploy()
	await frames(6)
	print("DEPLOY paused=", paused, " camera=", root.get_camera_3d().name)
	check(not paused and not p.rig.get("title_idle") and root.get_camera_3d().name != "MenuCamera", "menu release")
	print("MENU failures=",failures)

## Use the running level and real spawn paths. A fixed inspection camera is
## used only for body comparisons. First-person takes use the gameplay camera.
func roster() -> void:
	p.set_first_person(false)
	p.camera_rig.set_process(false)
	main.hud.set_process(false)
	p.input_blocked = true
	var cam := Camera3D.new()
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	main.add_child(cam)
	cam.current = true
	cam.fov = 32
	var mark := Vector3(1, 0.02, 86)
	var eye := mark + Vector3(2.06,1.27,-3.38)
	cam.global_position = eye
	cam.look_at(mark + Vector3.UP * 0.95)
	for outfit in Outfits.OUTFITS:
		p.set_outfit(outfit)
		p.aim_yaw = 0
		p.global_position = mark
		p.velocity = Vector3.ZERO
		p.cine_velocity = Vector3.ZERO
		p.reset_physics_interpolation()
		await frames(42)
		await shot("player_" + outfit)
		p.cine_velocity = Vector3.FORWARD * 2.5
		for i in 32:
			await process_frame
			cam.global_position = p.global_position + Vector3(3.67,1.25,-1.64)
			cam.look_at(p.global_position + Vector3.UP * 0.95)
		print("WALK ",outfit," speed=",p.rig.move_velocity.length()," weight=",p.rig.move_blend," pos=",p.global_position)
		check(p.rig.move_blend > 0.75 and p.rig.move_velocity.length() > 2, "stride " + outfit)
		await shot("stride_" + outfit)
		cam.global_position = eye
		cam.look_at(mark + Vector3.UP * 0.95)
	p.cine_velocity = Vector3.ZERO
	p.global_position = mark + Vector3.FORWARD * 7
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()
	cam.global_position = eye
	for variant in 12:
		seed(154 + variant)
		var guard = main.spawn_enemy({"pos":mark, "dummy":true, "yaw":0.0}, "", variant)
		await frames(42)
		await shot("militia_%02d" % variant)
		main.enemies.erase(guard)
		guard.queue_free()
		await frames(2)
	for kind in ["walker","runner","crawler","brute","armored","berserker","bloater","boss","dog","bat"]:
		seed(154)
		var ok: bool = main.director._spawn_one(kind)
		assert(ok)
		var z = main.enemies.back()
		z.global_position = mark + Vector3.BACK * 0.46
		z.aim_yaw = 0
		z.rig.snap_yaw(0)
		z.reset_physics_interpolation()
		var h: float = {"dog":0.47,"bat":1.78,"boss":1.48,"brute":1.1,"crawler":0.7}.get(kind,0.94)
		var dist: float = {"dog":0.72,"bat":0.7,"boss":1.58,"brute":1.2}.get(kind,1.04)
		cam.global_position = mark + Vector3(2.35*dist, h+0.29, -3.44*dist)
		cam.look_at(mark + Vector3.UP * h)
		await frames(24)
		await shot("wave_" + kind)
		main.enemies.erase(z)
		z.queue_free()
		await frames(2)
	print("ROSTER failures=",failures)

func reset_start() -> void:
	p.global_position = Vector3(1, 1.0, 92)
	p.aim_yaw = 0.0
	p.fp_pitch = -0.08
	p.velocity = Vector3.ZERO
	p.reset_physics_interpolation()

func shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var pic := root.get_texture().get_image()
	var err := pic.save_jpg(out + "/" + tag + ".jpg", 0.96)
	assert(err == OK)
	var cam := root.get_camera_3d()
	print("SHOT ",tag, " fov=%.2f" % cam.fov," pos=", cam.global_position, " run=", snappedf(p.rig.sprint_amt,0.01), " crouch=",p.crouching, " slot=", p.weapon_index)

func sample_arm() -> Vector3:
	var r = p.rig
	var skin = r.model_skin
	var hand: Node3D = r.hands[1]
	if skin != null:
		var c: Dictionary = skin._chains[1]
		var w: Transform3D = skin._g[c.e]
		var f: Basis = w.basis * c.hand_basis.inverse()
		var dir: Vector3 = (w.origin - skin._g[c.l].origin).normalized()
		var neutral: Vector3 = f * c.neutral_forearm
		var gap: float = hand.global_position.distance_to(skin.skel.global_transform * (w.origin + f * c.contact))
		return Vector3(rad_to_deg(neutral.angle_to(dir)), rad_to_deg(asin(clampf(dir.dot(f.z),-1,1))),gap*1000)
	var e: Node3D = r.elbows[1]
	var a: Vector2 = r.wrist_angles(hand.global_basis, e.global_position-hand.global_position, 1)
	var held: Transform3D = r._palm_on_surface(r.hold_markers()[1].global_transform,1)
	return Vector3(rad_to_deg(hand.global_basis.z.angle_to(e.global_position-hand.global_position)), a.x, held.origin.distance_to(hand.global_position)*1000)

func motion(outfit: String, fov: int) -> void:
	var tag := "%s_%d_" % [outfit, fov]
	p.set_outfit(outfit)
	p.set_first_person(true)
	p.switch_to(0)
	reset_start()
	Settings.v.fov = float(fov)
	await frames(65)
	await shot(tag + "idle")
	Input.action_press("move_forward")
	Input.action_press("walk")
	await frames(36)
	await shot(tag + "walk")
	Input.action_release("walk")
	Input.action_press("sprint")
	var peak := Vector3.ZERO
	for i in 96:
		await process_frame
		if i >= 36:
			var a := sample_arm()
			peak = peak.max(a.abs())
			if i % 10 == 0:
				print("ARM ",tag,i," ",a)
		if i in [12, 40, 48, 56, 64]:
			await shot(tag + "sprint_%02d" % i)
	print("PEAK ",tag," ",peak)
	Input.action_release("move_forward")
	Input.action_release("sprint")
	await frames(36)
	if mode == "proof": return
	p.set_crouch(true)
	await frames(36)
	await shot(tag + "crouch")
	p.set_crouch(false)
	Input.action_press("aim")
	await frames(48)
	await shot(tag + "aim")
	Input.action_release("aim")
	await frames(28)
	p.rig.play_inspect()
	await frames(58)
	await shot(tag + "inspect")
	p.rig.cancel_inspect()
	await frames(24)
	for slot in [1,2]:
		p.switch_to(slot)
		await frames(10)
		await shot(tag + "switch_%d" % slot)
		await frames(40)
		reset_start()
		Input.action_press("move_forward")
		Input.action_press("sprint")
		await frames(55)
		await shot(tag + "run_%d" % slot)
		Input.action_release("sprint")
		Input.action_release("move_forward")
		await frames(40)

func palm_gap(i: int) -> float:
	var r = p.rig
	var skin = r.model_skin
	if skin != null:
		var c: Dictionary = skin._chains[i]
		var w: Transform3D = skin._g[c.e]
		var contact: Vector3 = skin.skel.global_transform * (w.origin + (w.basis * c.hand_basis.inverse()) * c.contact)
		return contact.distance_to(skin.tactical_hold(r.weapon, i).origin) * 1000
	return r.hands[i].global_position.distance_to(r._palm_on_surface(r.hold_markers()[i].global_transform, i).origin) * 1000

func sweep() -> void:
	for outfit in ["night_ops", "desert"]:
		p.set_outfit(outfit)
		p.set_first_person(true)
		for fov in range(60,121,2):
			reset_start()
			Settings.v.fov = float(fov)
			await frames(50 if fov == 60 else 28)
			Input.action_press("move_forward")
			Input.action_press("sprint")
			await frames(35)
			var gap := Vector2.ZERO
			var bend := 0.0
			for frame in 36:
				await process_frame
				bend = maxf(bend, sample_arm().x)
				gap = gap.max(Vector2(palm_gap(0),palm_gap(1)))
			var cam := root.get_camera_3d()
			print("SWEEP ",outfit, " fov=",cam.fov," sprint=",p.rig.sprint_amt," bend=",bend," mm=",gap)
			check(cam == p.camera_rig.fp_cam and absf(cam.fov-fov) < 0.05 and p.rig.sprint_amt > 0.97, "FP camera state")
			check(gap.is_finite() and gap.x < 1.0 and gap.y < 1.0 and is_finite(bend), "FP palm contact")
			Input.action_release("sprint")
			Input.action_release("move_forward")
	print("SWEEP failures=",failures)

func verify_view(fov: int, label: String) -> void:
	var cam := root.get_camera_3d()
	check(cam == p.camera_rig.fp_cam and absf(cam.fov-fov) < 0.05, "FP view " + label)
	for hand in p.rig.hands:
		check(hand.global_transform.is_finite(),"hand transform " + label)

func coverage() -> void:
	for outfit in Outfits.OUTFITS:
		p.set_outfit(outfit)
		p.set_first_person(true)
		reset_start()
		await frames(45)
		Input.action_press("move_forward")
		Input.action_press("sprint")
		await frames(56)
		verify_view(86,outfit)
		check(p.rig.sprint_amt > 0.95, "sprint " + outfit)
		await shot("sprint_" + outfit)
		Input.action_release("move_forward")
		Input.action_release("sprint")
		await frames(28)
	# Reuse one staged fallen training actor to exercise the normal
	# interaction reach and release on both rigs for every FOV tick.
	var body = main.spawn_enemy({"pos":Vector3(1,0,86),"dummy":true,"yaw":0.0},"",1)
	body.set_meta("knocked_out",true)
	body.is_dead = true
	body.collision_layer = 0
	body.rig.play_death(Vector3.FORWARD)
	await frames(65)
	for outfit in ["night_ops","desert"]:
		p.set_outfit(outfit)
		p.set_first_person(true)
		for fov in range(60,121,2):
			p.switch_to(0)
			Settings.v.fov = float(fov)
			reset_start()
			await frames(55)
			verify_view(fov,"idle")
			check(p.weapon_index == 0 and p.rig.sprint_amt < 0.02,"settled")
			Input.action_press("move_forward")
			Input.action_press("walk")
			await frames(20)
			verify_view(fov,"walk")
			check(p.walking and p.velocity.length() > 0.1,"walking")
			Input.action_release("walk")
			Input.action_press("sprint")
			await frames(35)
			verify_view(fov,"sprint")
			check(p.rig.sprint_amt > 0.95,"sprinting")
			Input.action_release("sprint")
			Input.action_release("move_forward")
			p.set_crouch(true)
			await frames(25)
			verify_view(fov,"crouch")
			check(p.rig.crouch_amt > 0.9,"crouch")
			body.global_position = p.global_position + Vector3.FORWARD
			p.start_drag(body)
			await frames(25)
			verify_view(fov,"reach")
			check(p.rig._reach_w > 0.95,"reach")
			p.drop_body()
			p.set_crouch(false)
			for slot in [1,2]:
				p.switch_to(slot)
				await frames(12)
				verify_view(fov,"transition")
				await frames(32)
				verify_view(fov,"equipped")
				check(p.weapon_index == slot and p.rig._reach_w < 0.02,"slot " + str(slot))
			print("COVERAGE ",outfit," fov=",fov," cumulative failures=",failures)
	print("COVERAGE failures=",failures)

func interaction() -> void:
	for outfit in ["night_ops","desert"]:
		p.set_outfit(outfit)
		p.set_first_person(true)
		for fov in [60,86,120]:
			Settings.v.fov = float(fov)
			reset_start()
			p.fp_pitch = -0.82
			await frames(55)
			var body = main.spawn_enemy({"pos":p.global_position + Vector3.FORWARD,"dummy":true,"yaw":0.0},"",1)
			body.set_meta("knocked_out", true)
			body.is_dead = true
			body.collision_layer = 0
			body.rig.play_death(Vector3.FORWARD)
			await frames(65)
			p.start_drag(body)
			await frames(45)
			check(p.dragging == body and p.rig._reach_w > 0.95, "interaction reach")
			await shot("%s_%d_interaction" % [outfit,fov])
			p.drop_body()
			await frames(45)
			check(p.dragging == null and p.rig._reach_w < 0.01, "interaction release")
			main.enemies.erase(body)
			body.queue_free()
	print("INTERACTION failures=",failures)

func film() -> void:
	# Real input. For the second take, track the body from outside the player.
	var follow: Camera3D
	for take in 2:
		if take == 1:
			p.set_first_person(false)
			p.camera_rig.set_process(false)
			follow = Camera3D.new()
			main.add_child(follow)
			follow.fov = 34
			follow.current = true
		reset_start()
		await frames(60)
		p.rig.phase = 0.0
		for i in 240:
			match i:
				24:
					Input.action_press("move_forward")
					Input.action_press("walk")
				64:
					Input.action_release("walk")
					Input.action_press("sprint")
				164:
					Input.action_release("move_forward")
					Input.action_release("sprint")
				196: p.set_crouch(true)
				226: p.set_crouch(false)
			await process_frame
			if take == 1:
				follow.global_position = p.global_position + Vector3(3.44,1.22,-1.55)
				follow.look_at(p.global_position + Vector3.UP * 0.94)
			await RenderingServer.frame_post_draw
			var pic := root.get_texture().get_image()
			check(pic.save_jpg(out + "/f%04d.jpg" % (i + 240 * take), 0.95) == OK, "film still")
	print("FILM failures=",failures)

func bench() -> void:
	var d = main.director
	d.wave = 14
	d.to_spawn = 0
	d.timer = 9999.0
	var kinds := ["walker","runner","crawler","brute","armored","berserker","dog","bat","walker","runner","walker","armored"]
	for count in [3,36]:
		seed(158)
		for i in range(main.enemies.size(), count):
			if not d._spawn_one(kinds[i % kinds.size()]):
				push_error("spawn failed")
				quit(1)
				return
			var z = main.enemies.back()
			z.global_position = Vector3(1+(i%6-2.5)*1.18,0.65,86-floori(i/6.0)*1.42)
			z.reset_physics_interpolation()
		await frames(120)
		var data := PackedFloat64Array()
		var start := Time.get_ticks_usec()
		var last := start
		for i in 600:
			await process_frame
			var t := Time.get_ticks_usec()
			data.append((t-last)/1000.0)
			last=t
		var file := FileAccess.open(out+"/frames_%d.csv" % count,FileAccess.WRITE)
		file.store_line("frame_ms")
		for t in data: file.store_line(str(t))
		file.close()
		data.sort()
		print("BENCH n=",data.size()," alive=",d.alive()," mean=", (last-start)/600000.0, " p50=",data[299]," p95=",data[569]," draw=",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		await shot("wave_%02d" % count)
