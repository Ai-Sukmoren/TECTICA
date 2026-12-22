extends SceneTree
## Films one scene for listening and level checks. Uses only what the game had before the audio overhaul too, so the
## same script records the "before" in an older checkout.
##   godot --path . --write-movie out.avi --fixed-fps 30 --resolution 960x540 -s res://tests/previews/audio_film.gd -- <scene>
## Scenes: moves, guns, wave, warehouse, backrooms, tokyo, night, menu. Prints "MARK <frame> <caption>".
const Main = preload("res://scripts/main.gd")
const Settings = preload("res://scripts/core/settings.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const FX = preload("res://scripts/fx/fx.gd")
const Blast = preload("res://scripts/weapons/blast.gd")
var m
var p
var t0 := 0
var scene := ""


func _initialize() -> void:
	run.call_deferred()


func wait(sec: float) -> void:
	for i in int(sec * 30.0):
		await process_frame


func mark(label: String) -> void:
	print("MARK %d %s" % [Engine.get_process_frames() - t0, label])


func hold(action: String, sec: float) -> void:
	Input.action_press(action)
	await wait(sec)
	Input.action_release(action)


func place(at: Vector3, yaw := 0.0) -> void:
	p.global_position = at
	p.velocity = Vector3.ZERO
	p.aim_yaw = yaw
	p.fp_pitch = -0.08
	p.reset_physics_interpolation()


func walk(sec: float, sprint := false, crouch := false) -> void:
	p.set_crouch(crouch)
	if sprint:
		Input.action_press("sprint")
	await hold("move_forward", sec)
	Input.action_release("sprint")
	p.set_crouch(false)


func gun(id: String, mods := {}) -> void:
	p.set_loadout([[id, mods], ["g17", {}], ["knife_combat", {}]])
	await wait(0.5)


func run() -> void:
	scene = OS.get_cmdline_user_args()[0]
	seed(128)
	load("res://scripts/core/profile.gd").current = "AudioFilm"
	Main._new_player_checked = true
	Main.saved_mode = "zombie"
	Main.saved_map = scene if scene in ["warehouse", "backrooms", "tokyo"] else "forest"
	Main.quick_restart = scene != "menu"
	Main.saved_first_person = true
	change_scene_to_file("res://scenes/main.tscn")
	await wait(2.0)
	m = current_scene
	while m.player == null or m.hud == null:
		await process_frame
	p = m.player
	Settings.v.master_volume = 0.9
	Settings.v.music_volume = 0.7
	Settings.v.sfx_volume = 0.9
	Settings.apply()
	m.music.muted = true   # effects only: the score is the same in both
	m.tod.running = false
	m.tod.hour = 23.0 if scene == "night" else 15.0
	m.tod.apply_now()
	m.director.timer = 9999.0
	p.health = 1e6
	p.max_health = 1e6
	p.set_process_input(false)
	if scene != "menu":
		p.set_first_person(true)
	await wait(2.0)
	t0 = Engine.get_process_frames()
	print("T0 ", t0)
	await call("film_" + scene)
	mark("end")
	await wait(0.5)
	Settings.mark_clean_exit()
	quit()


func film_moves() -> void:
	place(Vector3(1, 0.05, 70))
	mark("The woods, standing still")
	await wait(4.0)
	mark("Walk, then sprint, on dirt")
	await walk(2.6)
	await walk(2.6, true)
	mark("Crouched")
	await walk(1.8, false, true)
	mark("Bridge deck")
	place(m.level.bridge + Vector3(0, 0.3, 2.5))
	await wait(0.4)
	await walk(1.4)
	mark("Wading the creek")
	var c: Vector2 = m.level.creek[m.level.creek.size() / 4]
	place(Vector3(c.x, 0.0, c.y), -PI * 0.5)
	await wait(0.5)
	await walk(2.0)
	mark("Drop from height, on concrete")
	place(m.level.lz_south + Vector3(0, 3.0, 0))
	await wait(1.8)
	await walk(1.5, true)
	mark("Swap weapons, knife")
	for i in [1, 2]:
		p.switch_to(i)
		await wait(0.9)
	for i in 3:
		await hold("fire", 0.1)
		await wait(0.55)


func film_guns() -> void:
	place(Vector3(1, 0.05, 70))
	for g in [["g17", 3, 0.22], ["mgp7", 1, 0.7], ["hk33", 1, 0.7], ["akm", 1, 0.7], ["scar_h", 3, 0.25], ["honey_badger", 1, 0.7]]:
		await gun(g[0])
		mark("%s" % p.current_weapon().stats.name)
		for i in g[1]:
			await hold("fire", g[2] if g[1] == 1 else 0.07)
			await wait(g[2])
		await wait(0.9)
	mark("Reload, empty")
	await gun("hk33")
	p.current_weapon().ammo = 0
	p.start_reload()
	await wait(p.reload_duration + 0.4)
	for g in ["l96a1", "marlin"]:
		await gun(g)
		mark("%s" % p.current_weapon().stats.name)
		for i in 2:
			await hold("fire", 0.1)
			await wait(1.6)
	mark("Hits on stone, steel, timber, earth")
	await gun("hk33")
	var head: Vector3 = p.global_position + Vector3.UP * 1.5
	for s in ["stone", "metal", "wood", "dirt"]:
		for i in 3:
			if ResourceLoader.exists("res://scripts/audio/bank.gd"):
				Sfx.play(p, "strike_" + s, head + Vector3.FORWARD * 4.0, -8.0, 0.09)
			FX.impact(p, head + Vector3.FORWARD * 4.0, Vector3.BACK, s)
			await wait(0.25)
		await wait(0.2)
	mark("Same rifle, 60 m away")
	for i in 5:
		Sfx.play(m, "shot_ak", p.global_position + Vector3(20, 1, -57), -3.0)
		await wait(0.14)
	await wait(1.6)
	mark("Explosion near, then far")
	Blast.detonate(m, p.global_position + Vector3(3, 0.3, -9), 0.0, 5.0, p, [], false)
	await wait(2.6)
	Sfx.play(m, "explosion", p.global_position + Vector3(-20, 0, -60), 6.0, 0.05)
	await wait(2.6)


func film_wave() -> void:
	place(Vector3(1, 0.05, 92))
	var d = m.director
	await gun("hk33")
	mark("Wave call")
	d.wave = 13
	d._begin_wave()
	d.to_spawn = 0
	d._boss_pending = false
	await wait(2.0)
	mark("24 infected close in")
	seed(792)
	var kinds := ["walker", "runner", "brute", "armored", "berserker", "dog", "bat", "crawler", "runner", "walker", "armored", "walker"]
	for i in 24:
		d._spawn_one(kinds[i % kinds.size()])
		var z = m.enemies.back()
		z.global_position = Vector3(1 + (i % 6 - 2.5) * 1.6, 0.4, 82 - floori(i / 6.0) * 2.2)
		z.reset_physics_interpolation()
		z._groan = 0.2 + (i % 11) * 0.2
	await wait(2.0)
	mark("Automatic fire into the crowd")
	for i in 6:
		await hold("fire", 0.6)
		await wait(0.25)
	mark("Reload under pressure")
	p.start_reload()
	await wait(2.2)
	mark("Grenade blast, then fire")
	Blast.detonate(m, p.global_position + Vector3(2, 0.3, -7), 200.0, 5.0, p, [], true)
	await wait(1.0)
	for i in 3:
		await hold("fire", 0.6)
		await wait(0.3)
	mark("Juggernaut")
	d._spawn_one("boss")
	var b = m.enemies.back()
	b.global_position = p.global_position + Vector3(0, 0.3, -6)
	b._boss_fx("charge")
	await wait(1.6)
	b._boss_fx("impact")
	await wait(1.6)
	mark("Wave cleared")
	for z in m.enemies.duplicate():
		if not z.is_dead:
			z.die(Vector3.FORWARD)
	d._end_wave()
	await wait(2.4)


func _place_tour(name: String) -> void:
	mark(name + ", standing still")
	await wait(5.0)
	mark("Walk, then sprint")
	await walk(2.2)
	await walk(1.6, true)
	await gun("hk33")
	mark("Rifle, then a suppressed pistol")
	for i in 3:
		await hold("fire", 0.3)
		await wait(0.7)
	await gun("vp9")
	for i in 3:
		await hold("fire", 0.07)
		await wait(0.4)
	mark("Infected in the next room")
	m.director._spawn_one("brute")
	var z = m.enemies.back()
	z.global_position = p.global_position + p.global_basis.z * 5.0
	for i in 3:
		z._vocalize()
		await wait(1.3)


func film_warehouse() -> void:
	await _place_tour("Warehouse")


func film_backrooms() -> void:
	await _place_tour("Backrooms")


func film_tokyo() -> void:
	await _place_tour("Tokyo")


func film_night() -> void:
	place(Vector3(1, 0.05, 70))
	await _place_tour("The woods at night")


func press(action: String) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	await wait(0.32)


func film_menu() -> void:
	mark("Title menu")
	for i in 5:
		await press("ui_down")
	for i in 3:
		await press("ui_up")
	mark("Settings")
	m.hud.settings_open = true
	for i in 4:
		await press("ui_down")
	for i in 3:
		await press("ui_right")
	await press("ui_cancel")
	mark("Shop: buy, refuse")
	await wait(0.4)
	Sfx.play_ui(m.hud, "buy" if ResourceLoader.exists("res://scripts/audio/bank.gd") else "ui_tick", -7.0)
	await wait(0.9)
	Sfx.play_ui(m.hud, "deny" if ResourceLoader.exists("res://scripts/audio/bank.gd") else "ui_tick", -8.0)
	await wait(0.9)
	mark("Supply pack")
	Sfx.play_ui(m.hud, "pack_tear", -3.0)
	Sfx.play_ui(m.hud, "pack_riser", -6.0)
	await wait(1.35)
	Sfx.play_ui(m.hud, "pack_burst", -2.0)
	await wait(0.9)
	for r in [0, 2, 3, 5]:
		Sfx.play_ui(m.hud, "card_flip", -4.0, 0.08)
		Sfx.play_ui(m.hud, "reveal_%d" % r, [-9.0, -7.0, -5.0, -3.0, -1.0, 1.0][r])
		await wait(1.2)
	mark("Hit, kill, headshot")
	for k in [["hitmarker", -10.0], ["hitmarker", -10.0], ["hitmarker", -10.0], ["kill", -6.0], ["headshot", -7.0]]:
		Sfx.play_ui(m.hud, k[0], k[1], 0.04)
		await wait(0.35 if k[0] == "hitmarker" else 0.9)
