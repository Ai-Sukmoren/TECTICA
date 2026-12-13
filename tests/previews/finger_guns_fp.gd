extends SceneTree
## Movie-writer clip of the first-person gloves on a list of weapons in a real match
## (town, zombie mode): each is held at the hip, then aimed with two shots.
##   godot --path . --fixed-fps 60 --resolution 1920x1080 --write-movie out.avi -s res://tests/previews/finger_guns_fp.gd -- [classic] id[+underbarrel] ...
##   classic: the one-piece glove (for a before / after).
## Prints SEG <id> <frame> at each weapon, for captions.
const Main = preload("res://scripts/main.gd")
const OUTFIT := "desert"   # an outfit that draws the rig's own arms in first person

var p
var yaw := 0.0

func _initialize() -> void:
	call_deferred("run")

func wait(seconds: float) -> void:
	for i in int(seconds * 60.0):
		p.aim_yaw = yaw
		await process_frame

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var classic := args.size() > 0 and args[0] == "classic"
	var ids: Array = args.slice(1 if classic else 0)
	load("res://scripts/core/profile.gd").current = "lilin"
	Main.saved_mode = "zombie"
	Main.saved_map = "town"
	Main.quick_restart = true
	Main.saved_first_person = true
	change_scene_to_file("res://scenes/main.tscn")
	for i in 90: await process_frame
	var main = current_scene
	p = main.player
	p.health = 100000.0
	main.director.timer = 9999.0
	main.hud.visible = false
	main.tod.set("running", false)
	main.tod.set("hour", 15.0)
	p.set_outfit(OUTFIT)
	p.set_first_person(true)
	p.set_process_input(false)   # no mouse look while filming
	yaw = p.aim_yaw
	p.fp_pitch = -0.12
	for id in ids:
		var parts: PackedStringArray = String(id).split("+")
		var att := {}
		if parts.size() > 1:
			att["underbarrel"] = parts[1]
		p.set_loadout([[parts[0], att]])
		if classic:
			p.rig._set_fp_fingers(false)
		await wait(0.5)             # draw
		print("SEG ", id, " ", Engine.get_frames_drawn())
		await wait(1.5)             # hip
		if p.current_weapon().is_melee():
			p.rig.play_inspect()
			await wait(2.0)
			continue
		Input.action_press("aim")
		await wait(0.9)
		for k in 2:
			Input.action_press("fire")
			await wait(0.08)
			Input.action_release("fire")
			await wait(0.3)
		Input.action_release("aim")
		await wait(0.4)
	print("SEG end ", Engine.get_frames_drawn())
	preload("res://scripts/core/settings.gd").mark_clean_exit()
	quit(0)
