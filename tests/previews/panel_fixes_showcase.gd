extends SceneTree
## Clips of the 29 Nov 2026 review fixes, one shot per run, for Godot's movie writer:
##   godot --path . --resolution 1920x1080 --fixed-fps 60 --write-movie <shot>.avi \
##         -s res://tests/previews/panel_fixes_showcase.gd -- <shot>
## Shots: lz (hold only counts on the LZ, then BOARD THE HELO), exfil (chapter 1 exfil squad + radio),
## scope (hit marker through a scope), debrief (end screen: debrief + stealth bonus), menu (new colours,
## map picked without reloading).
## Prints "SHOT_START <frame>" when the shot begins so loading can be trimmed.
const Main = preload("res://scripts/main.gd")
const Settings = preload("res://scripts/core/settings.gd")

var shot := "lz"


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		shot = a[0]
	call_deferred("run")


func wait(seconds: float) -> void:
	for i in int(seconds * 60.0):
		await process_frame


func start() -> void:
	print("SHOT_START ", Engine.get_frames_drawn())


func finish() -> void:
	Settings.mark_clean_exit()
	quit(0)


func run() -> void:
	load("res://scripts/core/profile.gd").current = "lilin"
	Settings.v.cutscenes = false
	Settings.v.show_fps = false
	match shot:
		"menu":
			Main.saved_mode = "zombie"
			Main.saved_map = "forest"
			Main.quick_restart = false
		"lz":
			Main.saved_mode = "ch2"
			Main.quick_restart = true
		_:
			Main.saved_mode = "ch1"
			Main.quick_restart = true
	Main.saved_first_person = shot == "scope"
	change_scene_to_file("res://scenes/main.tscn")
	for i in 90:
		await process_frame
	var main = current_scene
	if shot == "menu":
		await _menu(main)
		return
	if main.hud.briefing_t >= 0.0:
		main.hud.briefing_t = -1.0
	var p = main.player
	p.health = 100000.0
	p.max_health = 100000.0
	match shot:
		"lz":
			await _lz(main, p)
		"exfil":
			await _exfil(main, p)
		"scope":
			await _scope(main, p)
		"debrief":
			await _debrief(main, p)
	finish()


func _clear_group(main, group: String) -> void:
	for e in main.enemies:
		if not e.is_dead and String(e.get_meta("group", "")) == group:
			e.apply_damage(9999.0, e.global_position + Vector3.UP, Vector3.FORWARD, main.player)


func _menu(main) -> void:
	await wait(1.0)
	start()
	await wait(2.5)
	var hud = main.hud
	var entries: Array = hud._menu_entries()
	var mi := -1
	for i in entries.size():
		if String(entries[i].id) == "map":
			mi = i
	if mi >= 0:
		hud.menu_index = mi
		for k in 3:
			hud._menu_activate(mi, 1)   # browse: the name changes, nothing reloads
			await wait(1.2)
	await wait(1.5)


func _lz(main, p) -> void:
	var cp = main.campaign
	for e in main.enemies:
		e.process_mode = Node.PROCESS_MODE_DISABLED   # the outpost garrison sits this one out
	cp.step = 4   # HOLD THE LZ
	var lz: Vector3 = main.level.lz_north
	p.global_position = lz + Vector3(16, 0.2, 10)   # away from the clearing
	await wait(0.5)
	start()
	await wait(3.5)   # RETURN TO THE LZ, the timer does not move
	p.global_position = lz + Vector3(1.5, 0.2, 1.5)
	await wait(2.0)
	cp.hold_timer = 9.0   # (skip ahead) the helo comes in
	await wait(10.5)      # lands; next objective: BOARD THE HELO, RAVEN-6 on the radio
	await wait(1.5)


func _exfil(main, p) -> void:
	var cp = main.campaign
	_clear_group(main, "camp")
	await wait(0.3)
	while cp.step < 2:
		cp._advance()
	var ip: Dictionary = main.level.interact_points["intel"]
	p.global_position = ip.pos
	await wait(0.5)
	start()
	await wait(1.0)
	cp._advance()   # intel downloaded: radio, and a squad on the river road
	await wait(2.0)
	p.global_position = main.level.camp.lerp(main.level.bridge, 0.35) + Vector3(0, 0.2, 0)
	await wait(6.0)   # they come in; off-screen ones shooting get a red arrow


func _scope(main, p) -> void:
	for e in main.enemies:
		e.process_mode = Node.PROCESS_MODE_DISABLED
	# a sniper, scoped, on a guard: the hit marker now shows on the scope
	p.set_loadout([["m700", {}], ["g17", {}]])
	await wait(0.5)
	var target = null
	for e in main.enemies:
		if not e.is_dead:
			target = e
			break
	# put the guard 20 m ahead in the open camp clearing, nothing between
	var at: Vector3 = main.level.camp + Vector3(0, 0, 0)
	at = NavigationServer3D.map_get_closest_point(main.get_world_3d().navigation_map, at)
	(target as Node3D).global_position = at
	var stand: Vector3 = NavigationServer3D.map_get_closest_point(main.get_world_3d().navigation_map, at + Vector3(0, 0, 20))
	p.global_position = stand
	p.aim_yaw = 0.0
	await wait(0.5)
	start()
	Input.action_press("aim")
	await wait(1.5)
	target.health = 100000.0   # survives, so the plain hit marker shows (not just a kill)
	for k in 50:   # hold the crosshair on his chest wherever he stands
		var aim_at: Vector3 = (target as Node3D).global_position + Vector3(0, target.chest_height(), 0)
		var to: Vector3 = aim_at - (p.global_position + Vector3(0, p.head_height(), 0))
		p.aim_yaw = atan2(-to.x, -to.z)
		p.fp_pitch = atan2(to.y, Vector2(to.x, to.z).length())
		await process_frame
	Input.action_press("fire")
	await wait(0.1)
	Input.action_release("fire")
	await wait(2.2)
	Input.action_release("aim")
	await wait(0.6)


func _debrief(main, p) -> void:
	var cp = main.campaign
	_clear_group(main, "camp")
	await wait(0.3)
	main.player.shots_fired = 10
	main.player.shots_hit = 8
	while cp.step < cp.objectives.size():
		cp._advance()
	start()
	await wait(6.0)
