extends SceneTree
## Hudson H9: a sidearm of its own (not a Glock appearance). It is built from its own model file with a moving slide
## and magazine, can be picked next to every older pistol, survives a save, and starts a zombie run. Older saves keep
## their Glock and its attachments.
##   godot --headless --path . -s res://tests/hudson_h9_test.gd
const Data = preload("res://scripts/weapons/weapon_data.gd")
const Loadout = preload("res://scripts/core/loadout.gd")
const Model = preload("res://scripts/weapons/weapon_model.gd")
const Weapon = preload("res://scripts/weapons/weapon.gd")
const Fingers = preload("res://scripts/characters/glove_fingers.gd")
const Shop = preload("res://scripts/modes/zombie_shop.gd")
const Profile = preload("res://scripts/core/profile.gd")
const ID := "hudson_h9"
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
	print(("  ok   " if ok else "  FAIL ") + label)

func _initialize() -> void:
	run.call_deferred()

func reload_saved() -> void:
	Loadout._loaded = false
	Loadout.ensure()

func run() -> void:
	Profile.current = "hudson_h9_test"
	check(Data.SECONDARIES == ["g17", "zc57", "vp9", ID], "the H9 joins the three older pistols")
	check(ResourceLoader.exists(Model.model_path(ID)), "its model file is there")
	check(Model.model_path(ID) != Model.model_path("g17"), "it does not share the Glock's model")

	var parts := Model.build(ID, Data.WEAPONS[ID].defaults)
	check(parts.bolt != null and parts.bolt.get_child_count() > 0, "the slide moves")
	check(parts.mag != null and parts.mag.get_child_count() > 0, "the magazine comes out")
	var own_parts: Array = parts.root.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.has_meta("pack4"))
	check(own_parts.size() >= 3, "body, slide and magazine come from the model (%d parts)" % own_parts.size())
	check(own_parts.all(func(m): return m.transform.basis.get_scale().is_equal_approx(Vector3.ONE)), "H9 model scale is baked for in-game skins")
	parts.root.free()

	var gun := Weapon.new()
	gun.setup(ID, {})
	root.add_child(gun)
	check(gun.is_pistol(), "handled as a pistol")
	check(not Fingers.fit_for(gun).is_empty(), "the gloves have a pistol hold for it")
	gun.free()

	# an older save: a Glock with a suppressor
	var cfg := ConfigFile.new()
	cfg.set_value("main", "class", 0)
	cfg.set_value("class0_secondary", "id", "g17")
	cfg.set_value("class0_secondary", "att", {"muzzle": "suppressor"})
	cfg.save(Profile.path("loadout.cfg"))
	reload_saved()
	var e := Loadout.entry("secondary")
	check(String(e.id) == "g17" and String(e.att.muzzle) == "suppressor", "an older save keeps its Glock and suppressor")

	# the gunsmith's weapon row reaches the H9, and the choice is saved
	for i in Data.SECONDARIES.size():
		if String(Loadout.entry("secondary").id) == ID:
			break
		Loadout.cycle_weapon("secondary", 1)
	check(String(Loadout.entry("secondary").id) == ID, "the gunsmith reaches the H9")
	Loadout.save()
	reload_saved()
	check(String(Loadout.entry("secondary").id) == ID, "the H9 is still picked after a restart")
	check(String(Shop.starting_specs()[0][0]) == ID, "a zombie run starts with it")

	DirAccess.remove_absolute(Profile.path("loadout.cfg"))
	print("HUDSON H9: failures=%d" % failures)
	quit(1 if failures > 0 else 0)
