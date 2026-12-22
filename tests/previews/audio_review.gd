extends SceneTree
## --write-movie <path>.avi --fixed-fps 30 -s res://tests/previews/audio_review.gd -- film
## --fixed-fps 60 --disable-vsync -s res://tests/previews/audio_review.gd -- bench
const Main = preload("res://scripts/main.gd")
const Settings = preload("res://scripts/core/settings.gd")
const Sound = preload("res://scripts/fx/sfx.gd")
var m
var p
var d
var mode: String
var failures := 0

func _initialize():
	run.call_deferred()

func frames(n: int):
	for i in n: await process_frame

func mark_section(label: String):
	print("MARK ",label," frame=",Engine.get_process_frames()," shots=",p.shots_fired," active=",d.active," alive=",d.alive(),"")

func run():
	mode = (OS.get_cmdline_user_args() + PackedStringArray(["checks"]))[0]
	seed(128)
	load("res://scripts/core/profile.gd").current = "AudioReview"
	Main._new_player_checked = true
	Main.saved_mode = mode if mode in ["training","ch1","ch2"] else "zombie"
	Main.saved_map = mode if mode in ["tokyo","warehouse","backrooms"] else "forest"
	Main.quick_restart = mode != "film"
	Main.saved_first_person = true
	change_scene_to_file("res://scenes/main.tscn")
	await frames(55)
	m = current_scene
	p = m.player
	d = m.director
	Settings.set_preset(2)
	Settings.v.fov = 86.0
	Settings.v.master_volume = 0.9
	Settings.v.music_volume = 0.7
	Settings.v.sfx_volume = 0.9
	m.apply_graphics()
	m.music.muted = false
	m.tod.running = false
	m.tod.hour = 15
	m.tod.apply_now()
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280,720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	p.set_process_input(false)
	p.health = 100000
	if d != null: d.timer = 9999.0
	if mode in ["tokyo","warehouse","backrooms","training","ch1","ch2"]:
		await frames(76)
		var expected := "forest" if mode.begins_with("ch") else mode
		var beds: Dictionary = m.ambience._beds
		var ok: bool = beds.values().all(func(b): return b.playing) and beds.has("forest" if mode.begins_with("ch") else mode)
		print("QA ", "PASS " if ok else "FAIL ", mode, " ", m.mode, " ", m.map_id, " beds=", beds.keys(), " ground=", Sound.Mix.surface(p, p.global_position), " space=", Sound.Mix.space(p, p.global_position), " wet=", AudioServer.get_bus_effect(AudioServer.get_bus_index("SFX"), 0).wet)
		Settings.mark_clean_exit()
		await shutdown()
		quit(0 if ok else 1)
		return
	await frames(65)
	if mode == "film":
		m.start_first_person = true
		mark_section("landscape")
		await frames(75)
		m.hud._deploy(false)
		await frames(12)
	p.set_first_person(true)
	p.set_loadout([["hk33",{}],["g17",{}],["knife_combat",{}]])
	reset_player()
	await frames(25)
	if mode == "film":
		Input.action_press("move_forward")
		Input.action_press("walk")
		await frames(105)
		Input.action_release("move_forward")
		Input.action_release("walk")
		await frames(23)
		m.set_meta("audio_trace",[])
		mark_section("handling")
		await frames(12)
		await burst(13)
		await frames(10)
		p.start_reload()
		await frames(95)
		await burst(9)
		await frames(6)
		p.start_reload()
		await frames(21)
		p.switch_to(1)
		await frames(37)
		p.switch_to(0)
		await frames(37)
		print("CANCEL slot=",p.weapon_index," reload=",p.rig.reload_t," cues=",m.get_meta("audio_trace"))
		m.remove_meta("audio_trace")
		reset_player()
		await frames(24)
		d.wave = 13
		d.timer = 1.4
		mark_section("crowd")
		await frames(45)
		d.to_spawn = 0
		d._boss_pending = false
		spawn_group(36)
		await frames(10)
		for i in 5:
			p.fp_pitch = -0.08
			await burst(13)
			await frames(13)
		p.start_reload()
		await frames(65)
		mark_section("end")
		await frames(4)
	elif mode == "bench":
		m.hud.visible = false
		d.wave = 14
		d.active = true
		d.to_spawn = 0
		for count in [3,36]:
			spawn_group(count)
			await frames(120)
			var data := PackedFloat64Array()
			var t := Time.get_ticks_usec()
			var start := t
			for i in 600:
				# A constant replay cadence avoids changing the number of live
				# enemies or severing meshes between benchmark runs.
				if i % 12 == 0: p.current_weapon().fire_fx([])
				await process_frame
				var now := Time.get_ticks_usec()
				data.append((now-t)*0.001)
				t=now
			print("TIMES ",count," ",data)
			data.sort()
			print("BENCH count=", count," alive=",d.alive()," mean=",(t-start)/600000.0," median=",data[299]," p95=",data[569]," size=",root.size," audio=",AudioServer.get_bus_peak_volume_left_db(0,0))
	else:
		await checks()
	Settings.mark_clean_exit()
	await shutdown()
	quit(1 if failures else 0)

func shutdown():
	# Let the audio driver release playing streams before destroying the tree.
	m.ambience.stop()
	m.process_mode = Node.PROCESS_MODE_DISABLED
	for node in m.get_children():
		if node is AudioStreamPlayer or node is AudioStreamPlayer3D: node.stop()
	# Fixed-FPS tests may run much faster than the output device.
	var until := Time.get_ticks_msec()+220
	while Time.get_ticks_msec() < until: await process_frame

func checks():
	m.set_meta("audio_trace",[])
	await burst(12)
	await frames(12)
	p.start_reload()
	await frames(28)
	p.switch_to(1)
	await frames(40)
	d.wave = 13
	d._begin_wave()
	d.to_spawn = 0
	d._boss_pending = false
	spawn_group(8)
	await frames(90)
	print("QA trace ",m.get_meta("audio_trace").slice(0,20)," reload=",p.rig.reload_t," alive=",d.alive()," music=",m.music._cmb.volume_db)

func reset_player():
	p.global_position = Vector3(1,0.05,92)
	p.velocity = Vector3.ZERO
	p.aim_yaw = 0
	p.fp_pitch = -0.08
	p.reset_physics_interpolation()

func burst(n: int):
	Input.action_press("fire")
	await frames(n)
	Input.action_release("fire")

func spawn_group(count: int):
	seed(792)
	var kinds := ["walker","runner","brute","armored","berserker","dog","bat","crawler","runner","walker","armored","walker"]
	for i in range(d.alive(),count):
		assert(d._spawn_one(kinds[i%kinds.size()]))
		var z = m.enemies.back()
		z.global_position = Vector3(1+(i%6-2.5)*1.22,0.4,86-floori(i/6.0)*1.55)
		z.reset_physics_interpolation()
		z._groan = 0.12 + (i%11)*0.16
		if mode == "bench": z.health = 100000.0
