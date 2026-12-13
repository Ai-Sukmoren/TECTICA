extends "res://tests/previews/fps_rig_fit_preview.gd"
## Close views of both first-person hands on each weapon (hip hold), from outside,
## from the palm side and from below, to check how the glove's fingers close round it.
## godot --path . -s res://tests/previews/finger_diag.gd -- <out> [classic] [ids...]
##   classic: the one-piece glove instead of the jointed fingers (for before / after).
var close_cam: Camera3D

func view(path: String, hand: Node3D, offset: Vector3) -> void:
	var e: Transform3D = rig.fp_eye
	var h := hand.global_position
	close_cam.global_position = h + e.basis * offset
	close_cam.look_at(h, e.basis.y if absf(offset.normalized().y) < 0.9 else e.basis.z)
	close_cam.current = true
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)

func run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var classic := args.size() > 1 and args[1] == "classic"
	var ids: Array = args.slice(2 if classic else 1)
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(900, 700)
	var scene := Node3D.new()
	root.add_child(scene)
	current_scene = scene
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.5, 0.55, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.9, 0.92, 1.0)
	env.environment.ambient_light_energy = 0.9
	scene.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -35, 0)
	scene.add_child(sun)
	close_cam = Camera3D.new()
	close_cam.near = 0.01
	close_cam.fov = 40
	scene.add_child(close_cam)
	if ids.is_empty():
		ids = ["hk33", "g17"]
	for id in ids:
		var attach := {}
		var parts := String(id).split("+")
		if parts.size() > 1:
			attach = {"underbarrel": parts[1]} if parts[1] != "hex" else {"handguard": "hex"}
		rig = Rig.new()
		scene.add_child(rig)
		rig.build(Palettes.player())
		rig.set_process(false)
		rig.set_first_person(true)
		if classic:
			rig._set_fp_fingers(false)
		var w := Weapon.new()
		w.setup(parts[0], attach)
		rig.set_weapon(w, [])
		w.set_process(false)
		rig.aim_target = 0.0
		for i in 90:
			rig._animate(1.0 / 60.0)
		for k in 2:
			var hand: Node3D = rig.hands[1 - k]
			var s := 1.0 if k == 0 else -1.0
			var tag := "R" if k == 0 else "L"
			await view(out.path_join("%s_%s_out.png" % [id, tag]), hand, Vector3(0.24 * s, 0.05, 0.04))
			await view(out.path_join("%s_%s_in.png" % [id, tag]), hand, Vector3(-0.24 * s, 0.05, 0.04))
			await view(out.path_join("%s_%s_low.png" % [id, tag]), hand, Vector3(0.03 * s, -0.25, 0.02))
		rig.free()
	quit()
