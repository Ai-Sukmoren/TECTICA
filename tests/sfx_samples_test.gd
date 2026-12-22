extends SceneTree
## The soundbank against the code that plays it: every event has its cues, every take is imported and decodes, every gun
## has its own shot and handling, every creature its voice, and an event reaches the world.
##   godot --headless --path . -s res://tests/sfx_samples_test.gd
const Sfx = preload("res://scripts/fx/sfx.gd")
const Mix = Sfx.Mix
const WData = preload("res://scripts/weapons/weapon_data.gd")
const Cine = preload("res://scripts/cinematics/cine_audio.gd")
const FILL := {"{gun}": ["pistol", "smg", "rifle", "heavy", "bolt"], "{ground}": ["dirt", "stone", "wood", "metal", "carpet"],
		"{kind}": ["walker", "runner", "brute", "armored", "berserker", "dog", "bat", "crawler", "bloater", "boss"]}
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
	print(("  ok   " if ok else "  FAIL ") + label)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var files := 0
	var broken := []
	for key in Mix.Bank.TAKES:
		for i in Mix.Bank.TAKES[key]:
			var s := load(Mix.ROOT + "%s_%d.ogg" % [key, i]) as AudioStreamOggVorbis
			files += 1
			if s == null or s.get_length() < 0.03:
				broken.append("%s_%d" % [key, i])
	check(broken.is_empty(), "%d takes of %d cues load %s" % [files, Mix.Bank.TAKES.size(), broken])
	var missing := []
	for event in Sfx.EVENTS:
		var cues := [String(Sfx.EVENTS[event][0])]
		for slot in FILL:
			if cues[0].contains(slot):
				var fill: Array = FILL[slot] if event != "casing" else ["hard", "soft"]
				cues = fill.map(func(f): return String(Sfx.EVENTS[event][0]).replace(slot, f))
		for c in cues:
			if not Mix.has(c):
				missing.append(c)
	for ground in FILL["{ground}"]:
		for pace in ["walk_", "run_"]:
			if Mix.Bank.TAKES.get(pace + ground, 0) < 6:
				missing.append(pace + ground)
	for size in ["light", "mid", "heavy"]:
		for c in ["far_" + size, "tail_%s_open" % size, "tail_%s_town" % size, "tail_%s_hall" % size, "tail_%s_cell" % size]:
			if not Mix.has(c):
				missing.append(c)
	check(missing.is_empty(), "every event has its cues %s" % [missing])
	for id in WData.WEAPONS:
		var st: Dictionary = WData.compute(id, {})
		if st.kind == "melee":
			check(String(st.sound) == "knife_swing" and Mix.has(id), "%s has its own swing" % id)
		else:
			check(Sfx.FAMILIES.has(st.sound) and Mix.has(id + "_soft") and (st.sound == "shot_suppressed" or Mix.Bank.TAKES.get(id, 0) >= 4), "%s has its own shot" % id)
	check(String(WData.compute("scar_h", {"muzzle": "suppressor"}).sound) == "shot_suppressed", "a suppressor switches the SCAR-H to the quiet takes")
	for name in ["wind", "birds", "insects", "rotor", "generator", "fire", "static", "drone"]:
		var s = Cine.stream(name)
		check(s != null and s.loop, "cutscene loop: " + name)
	check(Cine.stream("squelch") != null and Cine.stream("squelch_out") != null, "cutscene radio squelch")
	var last := ""
	var repeats := 0
	for i in 200:
		var path := Mix.take("walk_dirt").resource_path
		repeats += int(path == last)
		last = path
	check(repeats == 0, "no take plays twice in a row")
	var root := Node3D.new()
	get_root().add_child(root)
	current_scene = root
	await process_frame
	Sfx.play(root, "shot_ak", Vector3.ZERO, -3.0)
	await process_frame
	var players := root.get_children().filter(func(n): return n is AudioStreamPlayer3D)
	check(players.size() == 2 and players[0].stream.resource_path.contains("akm"), "a shot plays its body and its echo in the world")
	# a cancelled reload: one of its sounds has already ended and gone, the other is still ringing
	Sfx.play(root, "mag_out", Vector3.ZERO)
	(root.get_meta("audio_lanes").remote_hands[0].node as Node).free()
	Sfx.play(root, "mag_in", Vector3.ZERO)
	root.get_meta("audio_lanes").remote_hands.push_front({"node": null, "key": "mag_out", "owner": root.get_instance_id()})
	Mix.cancel(root)
	await create_timer(0.15).timeout
	check(not root.get_children().any(func(n): return n is AudioStreamPlayer3D and n.stream.resource_path.contains("mag_in")), "cancelling a reload silences what is left of it")
	print("SFX SAMPLES: failures=%d" % failures)
	quit(1 if failures > 0 else 0)
