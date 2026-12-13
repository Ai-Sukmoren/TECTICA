extends Node3D
## gun_warmup.gd for effects: plays every combat effect once, right in front of the camera, while the loading
## screen still covers the map. Their materials and particle shaders compile here instead of on the first
## shot / hit / explosion of the match (each first use was a visible hitch). Frees itself when done.

const FX = preload("res://scripts/fx/fx.gd")
## Frames the effects stay in view (Transition shows the map after 6).
const FRAMES := 4

var done := false


func _ready() -> void:
	await get_tree().process_frame
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		done = true
		queue_free()
		return
	var fwd := -cam.global_transform.basis.z
	var at := cam.global_position + fwd * 1.2
	var marks_before: int = FX._decals.size()
	# some effects hang on the scene root and fade out with tweens; on the title screen the tree is paused, so
	# they froze in front of the operator (a glow, a ring, a flash square). Note them all to free them below.
	var spawned: Array[Node] = []
	var note := func(n: Node) -> void: spawned.append(n)
	get_tree().node_added.connect(note)
	var muzzle := Node3D.new()
	add_child(muzzle)
	muzzle.global_position = at
	FX.muzzle_flash(muzzle, 1.0)
	FX.tracer(self, at - fwd * 0.3, at + fwd * 0.3, false)
	for surface in FX.SURFACE_CODE:
		FX.impact(self, at, -fwd, String(surface))
	FX.blood(self, at, fwd)
	FX.blood_pool(self, at + Vector3.DOWN)
	FX.explosion(self, at + fwd * 2.0)
	FX.water_splash(self, at)
	FX.chips(self, at, -fwd, Color(0.5, 0.5, 0.5))
	get_tree().node_added.disconnect(note)
	done = true
	for i in FRAMES:
		await get_tree().process_frame
	# the blood pool and bullet marks must not stay on the map (particles and lights free themselves)
	while FX._decals.size() > marks_before:
		var m = FX._decals.pop_back()
		if is_instance_valid(m):
			m.queue_free()
	for n in spawned:
		if is_instance_valid(n) and not is_ancestor_of(n) and n.is_inside_tree():
			n.queue_free()
	queue_free()
