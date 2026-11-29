extends SceneTree
## Movie clip: climbing onto a 1.6 m box straight from a crouch (Space while crouched stands up and climbs),
## once from a side camera and once in first person.
##   godot --path . --resolution 1280x720 --fixed-fps 30 --write-movie climb.avi -s res://tests/previews/crouch_climb_preview.gd
const Main = preload("res://scripts/main.gd")
const Layers = preload("res://scripts/core/layers.gd")
var caption: Label


func _initialize() -> void:
	run.call_deferred()


func wait(s: float) -> void:
	for i in int(s * 30.0):
		await process_frame


func run() -> void:
	load("res://scripts/core/profile.gd").current = "crouch_climb_preview"
	Main.saved_mode = "zombie"
	Main.saved_map = "forest"
	Main.quick_restart = true
	Main.saved_first_person = false
	change_scene_to_file("res://scenes/main.tscn")
	for i in 120:
		await process_frame
	var main = current_scene
	if main.director != null:
		main.director.set_physics_process(false)
	main.hud.visible = false
	main.tod.set("running", false)
	main.tod.set("hour", 14.0)
	var p = main.player
	p.health = 1.0e9
	var layer := CanvasLayer.new()
	caption = Label.new()
	caption.position = Vector2(40, 30)
	caption.add_theme_font_size_override("font_size", 34)
	caption.add_theme_color_override("font_outline_color", Color.BLACK)
	caption.add_theme_constant_override("outline_size", 8)
	layer.add_child(caption)
	main.add_child(layer)
	var at: Vector3 = main.level.player_spawn
	var dir := Vector3(0, 0, -1)
	var box := StaticBody3D.new()
	box.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(3.0, 1.6, 1.5)
	cs.shape = shape
	box.add_child(cs)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = shape.size
	mesh.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.4, 0.33)
	mesh.material_override = mat
	box.add_child(mesh)
	main.add_child(box)
	box.global_position = at + dir * 1.35 + Vector3(0, 0.8, 0)
	var side_cam := Camera3D.new()
	main.add_child(side_cam)
	for view in ["side", "first"]:
		p.set_first_person(view == "first")
		p.global_position = at + Vector3.UP * 0.05
		p.velocity = Vector3.ZERO
		p.aim_yaw = 0.0
		p.set_crouch(true)
		if view == "side":
			side_cam.global_position = at + Vector3(4.2, 1.4, -0.9)
			side_cam.look_at(at + Vector3(0, 1.0, -0.9))
			main.camera_rig.process_mode = Node.PROCESS_MODE_DISABLED   # the gameplay camera would take the view back
			side_cam.current = true
		else:
			main.camera_rig.process_mode = Node.PROCESS_MODE_INHERIT
			side_cam.current = false
			main.camera_rig.active_camera().current = true
		print("CLIP_MARK %d" % Engine.get_frames_drawn())
		caption.text = "Crouched at a 1.6 m wall (%s)" % ("side view" if view == "side" else "first person")
		await wait(1.5)
		caption.text = "Space: stands up and climbs (v1.53 only jumped)"
		Input.action_press("move_forward")   # walking at the wall, as a player would (third person aims at the mouse)
		Input.action_press("vault")
		await process_frame
		await process_frame
		Input.action_release("vault")
		Input.action_release("move_forward")
		await wait(2.5)
	quit(0)
