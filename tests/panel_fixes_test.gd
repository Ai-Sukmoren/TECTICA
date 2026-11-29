extends SceneTree
## Regression checks for the 2026-11-29 review fixes:
##  - dying mid-takedown frees the guard (he used to stay grabbed: frozen and unhurtable)
##  - a flanker that gives up and searches frees the squad's flank slot
##  - an enemy whose target was freed drops it instead of reading a freed object
##  - hits that are refused (grabbed / dead / teammate) are not "damageable"
##  - a client's loadout is reduced to known weapons and valid values on the host
##   godot --headless --path . -s res://tests/panel_fixes_test.gd
const Main = preload("res://scripts/main.gd")
const Enemy = preload("res://scripts/characters/enemy.gd")
const NetSync = preload("res://scripts/net/net_sync.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
	print(("  ok   " if ok else "  FAIL ") + label)

func _initialize() -> void:
	call_deferred("run")

func _guards(main) -> Array:
	var out: Array = []
	for e in main.enemies:
		if e is Enemy and not e.is_dead:
			out.append(e)
	return out

func run() -> void:
	load("res://scripts/core/profile.gd").current = "lilin"
	Main.saved_mode = "ch1"
	Main.quick_restart = true
	change_scene_to_file("res://scenes/main.tscn")
	for i in 90: await process_frame
	var main = current_scene
	var p = main.player
	var guards := _guards(main)
	check(guards.size() >= 3, "chapter 1 has guards to test with (%d)" % guards.size())
	if guards.size() < 3:
		quit(1)
		return

	# --- flank slot is freed when the flanker leaves combat
	var f = guards[0]
	f.state = Enemy.State.COMBAT
	f.phase = Enemy.Phase.FLANK
	Enemy._flanker = f
	f._enter_search()
	check(Enemy._flanker == null, "a flanker that starts searching frees the flank slot")
	check(f.phase != Enemy.Phase.FLANK, "and stops flanking")

	# --- refused hits
	var g = guards[1]
	check(g.can_be_damaged_by(p), "a free guard can be hurt by the player")
	g.grabbed = true
	check(not g.can_be_damaged_by(p), "a grabbed guard is shielded")
	g.grabbed = false
	var mate_team: int = g.team
	check(not g.can_be_damaged_by(guards[2]) if guards[2].team == mate_team else true, "a teammate can't hurt him")

	# --- dying mid-takedown frees the guard
	var t = guards[2]
	t.global_position = p.global_position + Vector3(0, 0, -1.0)
	p._start_takedown(t, false)
	check(t.grabbed, "the takedown grabs the guard")
	p.health = 1.0
	p.die(Vector3.FORWARD)
	for i in 4: await physics_frame
	check(not t.grabbed, "the player dies mid-takedown: the guard is released")
	check(not p.is_taking_down(), "and the takedown is over")

	# --- a freed target is dropped
	var e = guards[1]
	var ghost := Node3D.new()
	main.add_child(ghost)
	e.player = ghost
	ghost.free()
	for i in 3: await physics_frame
	check(e.player == null or is_instance_valid(e.player), "an enemy whose target was freed no longer holds it")

	# --- top-down sight limit and spawn protection
	var q = main.player
	if q.is_dead:
		q.is_dead = false
		q.health = 100.0
	q.set_first_person(false)
	check(q.view_radius() < 30.0, "top-down: enemies see this operator only as far as the screen shows (%.1f m)" % q.view_radius())
	q.set_first_person(true)
	check(q.view_radius() == INF, "first person: no limit")
	q.spawn_shield = 1.0
	check(not q.can_be_damaged_by(guards[1]), "spawn protection blocks damage")
	q.spawn_shield = 0.0
	check(q.can_be_damaged_by(guards[1]), "and ends")

	# --- hold-or-toggle aim
	var Settings = load("res://scripts/core/settings.gd")
	Settings.v.aim_toggle = true
	var press := InputEventAction.new()
	press.action = "aim"
	press.pressed = true
	q._latch_input(press)
	check(q._held("aim"), "toggle aim: one press latches it")
	q._latch_input(press)
	check(not q._held("aim"), "the next press releases it")
	Settings.v.aim_toggle = false

	# --- loadout cleaning (host side)
	var junk := [
		["not_a_gun", {}],
		["akm", {"optic": 5, "muzzle": "no_such_part", 7: "x"}, "x".repeat(500), [], "c", "p"],
		"akm",
		{"outfit": "multicam", "evil": 1},
		42,
		[],
	]
	for i in 20:
		junk.append("akm")
	var clean := NetSync.clean_loadout(junk)
	check(clean.size() <= NetSync.MAX_LOADOUT, "loadout capped at %d entries (got %d)" % [NetSync.MAX_LOADOUT, clean.size()])
	var ok_shape := true
	for s in clean:
		if s is Array:
			ok_shape = ok_shape and s[0] == "akm" and s[1] is Dictionary and String(s[2]).length() <= 48 \
					and s[3] is Dictionary and s[5] is Dictionary
		elif s is Dictionary:
			ok_shape = ok_shape and s.keys() == ["outfit"]
		else:
			ok_shape = ok_shape and s == "akm"
	check(ok_shape, "only known weapons with plain, short values survive")
	check(NetSync.clean_loadout("not an array").is_empty(), "a non-array loadout becomes empty")

	print("panel_fixes_test: %s" % ("PASS" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures else 0)
