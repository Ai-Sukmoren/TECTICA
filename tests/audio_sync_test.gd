extends SceneTree
## Start two headless processes with -- host coop and -- client coop.
## Repeat with pvp. Wait for the world snapshot before counting local vs replicated sounds.
const Main = preload("res://scripts/main.gd")
const Net = preload("res://scripts/net/net.gd")
var host: bool
var mode: String
var deadline: int

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	host = args[0] == "host"
	mode = args[1]
	deadline = Time.get_ticks_msec() + 35000
	run.call_deferred()

func finish(ok: bool, why: String) -> void:
	print("PASS " if ok else "FAIL ", "sync ", mode, " host=", host, " ", why)
	Net.leave()
	if current_scene is Main and current_scene.music:
		current_scene.ambience.stop()
		for n in current_scene.get_children():
			if n is AudioStreamPlayer or n is AudioStreamPlayer3D: n.stop()
		await create_timer(0.28,true,false,true).timeout
	quit(0 if ok else 1)

func run() -> void:
	load("res://scripts/core/profile.gd").current = "AudioHost" if host else "AudioClient"
	Main._new_player_checked = true
	Main.saved_mode = "pvp" if host and mode == "pvp" else "ch1"
	Main.saved_map = "forest"
	Main.quick_restart = host
	Main.saved_first_person = true
	Main.saved_bots = 0
	var port := 18474 if mode == "coop" else 18475
	if host and Net.host(mode,port,false) != OK:
		finish(false,"host startup")
		return
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	if not host and Net.join("127.0.0.1",port) != OK:
		finish(false,"join")
		return
	var m
	var remote
	while Time.get_ticks_msec() < deadline:
		await process_frame
		m = current_scene
		if not m is Main or not Net.active or paused or not m._deployed or m.net.awaiting_world:
			continue
		if m.players.size() != 2 or m.mode != ("ch1" if mode == "coop" else "pvp"):
			continue
		for op in m.players.values():
			if op.puppet: remote = op
		if is_instance_valid(remote) and remote.rig != null:
			break
	if not is_instance_valid(remote):
		finish(false,"waiting for replicated player")
		return
	m.player.set_first_person(true)
	m.player.set_process_input(false)
	# Random deathmatch spawns can be outside the 94 m audible radius.
	# Set both local operators on the same clear pad, then let the network settle.
	print("Initial separation ",m.player.global_position.distance_to(remote.global_position))
	m.player.global_position = Vector3(-4 if host else 4,0.1,86)
	m.player.velocity = Vector3.ZERO
	m.player.reset_physics_interpolation()
	m.set_meta("audio_trace",[])
	var user = remote if host else m.player
	var weapon_id := 0
	var start := Time.get_ticks_msec()
	var pressed := false
	var released := false
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var elapsed := Time.get_ticks_msec() - start
		if elapsed >= 700 and weapon_id == 0:
			weapon_id = user.current_weapon().get_instance_id()
			print("Test separation ",m.player.global_position.distance_to(remote.global_position))
		if not host:
			m.player.fp_pitch = 0.65
			if elapsed > 1200 and not pressed:
				Input.action_press("fire")
				pressed = true
			if elapsed > 1620 and not released:
				Input.action_release("fire")
				released = true
		if elapsed > (4900 if host else 3300): break
	var shots := 0
	var echoes := 0
	for e in m.get_meta("audio_trace"):
		if e[4] != weapon_id: continue
		if e[0].begins_with("strike") or e[0].begins_with("tail_") or e[0] in ["pass", "ricochet"]: continue
		if e[1] == ("field" if host else "local"): shots += 1
		else: echoes += 1
	var expected: int = -1 if host else m.player.shots_fired
	finish(shots > 0 and echoes == 0 and (host or shots == expected),"count=%d wrong lane=%d client fired=%d" % [shots,echoes,expected])
