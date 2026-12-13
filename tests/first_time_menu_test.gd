extends SceneTree
## First-time title menu: an operator with no finished training or chapter sees
## PRACTICE, START CHAPTER 1 and ZOMBIE SURVIVAL at the top of PLAY (keyboard /
## controller focus starts there and moves through them); START CHAPTER 1 goes
## straight into Chapter 1; once anything is finished the usual DEPLOY / MODE
## menu is back.
##   godot --headless --path . -s res://tests/first_time_menu_test.gd
const Main = preload("res://scripts/main.gd")
const Profile = preload("res://scripts/core/profile.gd")
const Campaign = preload("res://scripts/modes/campaign.gd")
const Settings = preload("res://scripts/core/settings.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
	print(("  ok   " if ok else "  FAIL ") + label)

func _initialize() -> void:
	call_deferred("run")

func frames(n: int) -> void:
	for i in n:
		await process_frame

func settle() -> void:
	var T = load("res://scripts/ui/transition.gd")
	for i in 600:
		await process_frame
		if T._inst == null or not T._inst._busy:
			break
	await frames(5)

func press(hud, action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	hud._unhandled_input(ev)

func run() -> void:
	Profile.current = "first_time_menu_test"
	Main.quick_restart = false
	Main.saved_mode = "training"
	change_scene_to_file("res://scenes/main.tscn")
	await frames(30)
	await settle()
	var hud = current_scene.hud
	Campaign.completed = {}
	hud.menu_index = 0
	var ids: Array = hud._menu_entries().map(func(e): return String(e.id))
	check(ids.slice(0, 3) == ["start_training", "start_ch1", "start_zombie"], "first time: PRACTICE, START CHAPTER 1, ZOMBIE SURVIVAL lead PLAY (%s)" % str(ids.slice(0, 4)))
	var labels: Array = hud._menu_entries().slice(0, 3).map(func(e): return String(e.label))
	check(labels == ["PRACTICE", "START CHAPTER 1", "ZOMBIE SURVIVAL"], "their labels read plainly (%s)" % str(labels))
	check(not ids.has("deploy") and ids.has("mode"), "training loaded: no separate DEPLOY, MORE MODES still there")
	check(ids.has("loadout") and ids.has("settings") and ids.has("account") and ids.has("quit"), "the other rows are unchanged")
	press(hud, "ui_down")
	check(hud.menu_index == 1, "down moves focus to START CHAPTER 1")
	press(hud, "ui_up")
	press(hud, "ui_up")
	check(hud.menu_index == hud._menu_entries().size() - 1, "focus wraps like the usual menu")
	hud.menu_index = 1
	var before = current_scene
	press(hud, "ui_accept")
	check(Main.saved_mode == "ch1", "START CHAPTER 1 loads Chapter 1")
	for i in 600:
		await process_frame
		if current_scene != before and current_scene != null and current_scene.get("hud") != null:
			break
	await settle()
	await frames(10)
	hud = current_scene.hud
	check(current_scene.mode == "ch1" and not hud.title, "... and goes straight in (mode=%s, title=%s)" % [current_scene.mode, hud.title])

	# a returning operator: the usual menu
	Campaign.completed = {"training": "DONE"}
	var back: Array = hud._menu_entries().map(func(e): return String(e.id))
	check(back.slice(0, 2) == ["deploy", "mode"] and not back.has("start_ch1"), "returning: DEPLOY and MODE as before (%s)" % str(back.slice(0, 3)))
	Campaign.completed = {}
	print("FIRST_TIME_MENU: failures=%d" % failures)
	Settings.mark_clean_exit()
	quit(1 if failures > 0 else 0)
