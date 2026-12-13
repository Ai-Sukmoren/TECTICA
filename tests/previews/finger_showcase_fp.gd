extends SceneTree
## Movie-writer clip of the first-person gloves in a real match (town, zombie mode):
## rifle at the hip, aimed with a few shots, inspected; then the pistol the same way.
##   godot --path . --fixed-fps 60 --resolution 1920x1080 --write-movie out.avi -s res://tests/previews/finger_showcase_fp.gd [-- classic]
##   classic: the one-piece glove (for a before / after).
## Prints SEG <name> <frame> at each segment start, for captions.
const Main = preload("res://scripts/main.gd")
const OUTFIT := "desert"   # an outfit that draws the rig's own arms in first person

var main
var p
var frame := 0
var yaw := 0.0

func _initialize() -> void:
	call_deferred("run")

func wait(seconds: float) -> void:
	for i in int(seconds * 60.0):
		p.aim_yaw = yaw
		frame += 1
		await process_frame

func seg(name: String) -> void:
	print("SEG ", name, " ", Engine.get_frames_drawn())

func show_weapon(label: String) -> void:
	seg(label + "_hip")
	await wait(2.2)
	seg(label + "_aim")
	Input.action_press("aim")
	await wait(1.2)
	for k in 3:
		Input.action_press("fire")
		await wait(0.08)
		Input.action_release("fire")
		await wait(0.35)
	await wait(0.6)
	Input.action_release("aim")
	await wait(0.6)
	seg(label + "_inspect")
	p.rig.play_inspect()
	await wait(3.0)

func run() -> void:
	var classic := "classic" in OS.get_cmdline_user_args()
	load("res://scripts/core/profile.gd").current = "lilin"
	Main.saved_mode = "zombie"
	Main.saved_map = "town"
	Main.quick_restart = true
	Main.saved_first_person = true
	change_scene_to_file("res://scenes/main.tscn")
	for i in 90: await process_frame
	main = current_scene
	p = main.player
	p.health = 100000.0
	main.director.timer = 9999.0
	main.hud.visible = false
	main.tod.set("running", false)
	main.tod.set("hour", 15.0)
	p.set_outfit(OUTFIT)
	p.set_loadout([["hk33", {}], ["g17", {}]])
	p.set_first_person(true)
	if classic:
		p.rig._set_fp_fingers(false)
	p.set_process_input(false)   # no mouse look while filming
	yaw = p.aim_yaw   # film from the spawn point, looking the way it faces
	p.fp_pitch = -0.12
	for i in 60: await process_frame
	await show_weapon("rifle")
	p.switch_to(1)
	for i in 50:
		frame += 1
		await process_frame
	await show_weapon("pistol")
	seg("end")
	preload("res://scripts/core/settings.gd").mark_clean_exit()
	quit(0)
