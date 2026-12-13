extends SceneTree
## Start two headless processes with -- host coop and -- client coop.
## Repeat with pvp. Wait for the world snapshot before measuring poses.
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
	print("SYNC ",mode," host=",host," passed=",ok," ",why)
	Net.leave()
	quit(0 if ok else 1)

func run() -> void:
	load("res://scripts/core/profile.gd").current = "CheckHost" if host else "CheckClient"
	Main._new_player_checked = true
	Main.saved_mode = "pvp" if host and mode == "pvp" else "ch1"
	Main.saved_map = "forest"
	Main.quick_restart = host
	Main.saved_first_person = true
	Main.saved_bots = 0
	var port := 17984 if mode == "coop" else 17985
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
	var p0: Vector3 = remote.global_position
	var own: Vector3 = m.player.global_position
	var start := Time.get_ticks_msec()
	print("SPAWN ",own," remote=",p0," fit=",remote.outfit)
	var moved := 0.0
	var crouch := 0.0
	var pitch := 0.0
	var sprint := 0.0
	var sent := false
	var released := false
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not is_instance_valid(remote): break
		var elapsed := Time.get_ticks_msec() - start
		if host:
			m.player.fp_pitch = 0.32
			if elapsed > 1000: m.player.set_crouch(true)
		else:
			if elapsed > 550 and not sent:
				sent = true
				Input.action_press("move_forward")
				Input.action_press("sprint")
			if elapsed > 1500 and not released:
				released = true
				Input.action_release("move_forward")
				Input.action_release("sprint")
		if not remote.rig.hands[1].global_transform.is_finite():
			finish(false,"invalid remote pose")
			return
		moved = maxf(moved,remote.global_position.distance_to(p0))
		sprint = maxf(sprint,remote.rig.sprint_amt)
		crouch = maxf(crouch,remote.rig.crouch_amt)
		pitch = maxf(pitch,remote.rig.tp_aim_pitch)
		if elapsed > (5500 if host else 4000): break
	var ok := (moved > 0.25 and sprint > 0.75) if host else (pitch > 0.28 and crouch > 0.75)
	finish(ok,"remote motion=%.3fm sprint=%.3f crouch=%.3f pitch=%.3f" % [moved,sprint,crouch,pitch])

