extends RefCounted
## Playback: picks a take, finds a voice for it and places it in the world. What each event sounds like is in
## scripts/fx/sfx.gd, the place around the player in scripts/audio/ambience.gd.
##
## Every kind of sound has its own lane, so a crowd can never steal the voices of the player's own hands, footsteps,
## hit confirms or wave calls. Full lanes drop whatever is quietest from where the player stands.
const Bank = preload("res://scripts/audio/bank.gd")
const ROOT := "res://soundbank/"
const LIMITS := {"field": 16, "remote_hands": 4, "calls": 6, "steps": 6, "hands": 6, "local": 6, "ui": 4, "own_step": 4, "tail": 4, "spot": 2}
const RANGE := {"steps": 30.0, "calls": 60.0}
const FIELD_RANGE := 94.0
## Lanes shared by a crowd: a distant sound never replaces a nearer one, and each extra voice sits a little lower.
const SHARED := ["field", "steps", "calls", "remote_hands"]
const WORLD_MASK := 1

static var _streams := {}
static var _last := {}
## Audio has its own dice: gameplay's random sequence is never touched by a sound.
static var rng := RandomNumberGenerator.new()
static var duck := 0.0    # 0..1: something important was just heard (ambience.gd lowers the bed)
static var room := 0.0    # 0 outdoors .. 1 enclosed, where the player stands


## Buses for voices and ambience, and a limiter that keeps the sum from clipping. The other buses are main.gd's.
static func setup() -> void:
	duck = 0.0
	room = 0.0
	for label in ["Voice", "Ambience"]:
		if AudioServer.get_bus_index(label) >= 0:
			continue
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, label)
		AudioServer.set_bus_send(i, "World")
		if label == "Voice":
			var rev := AudioEffectReverb.new()
			rev.damping = 0.8
			rev.room_size = 0.3
			rev.wet = 0.05
			AudioServer.add_bus_effect(i, rev)
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter:
			return
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.5
	limiter.release = 0.1
	AudioServer.add_bus_effect(0, limiter)
	# read the one-shots in the background, so the first shot of a match does not wait for the disk
	for key in Bank.TAKES:
		if not (key.begins_with("bed_") or key.begins_with("cine_")):
			for i in Bank.TAKES[key]:
				ResourceLoader.load_threaded_request(ROOT + "%s_%d.ogg" % [key, i])


static func has(key: String) -> bool:
	return Bank.TAKES.has(key)


## A take of `key`, never the one played last. Null when the bank has no such cue.
static func take(key: String) -> AudioStream:
	var count := int(Bank.TAKES.get(key, 0))
	if count == 0:
		return null
	var i := 0
	if count > 1:
		i = rng.randi_range(0, count - 2)
		if i >= int(_last.get(key, count - 1)):
			i += 1
		_last[key] = i
	return _stream("%s_%d" % [key, i])


## A bed or loop, set to repeat.
static func loop(key: String) -> AudioStream:
	var s := _stream(key + "_0") as AudioStreamOggVorbis if has(key) else null
	if s != null:
		s.loop = true
	return s


static func _stream(id: String) -> AudioStream:
	if not _streams.has(id):
		var path := ROOT + id + ".ogg"
		var waiting := ResourceLoader.load_threaded_get_status(path) in [ResourceLoader.THREAD_LOAD_IN_PROGRESS, ResourceLoader.THREAD_LOAD_LOADED]
		_streams[id] = ResourceLoader.load_threaded_get(path) if waiting else load(path)
	return _streams[id]


static func in_cabin(level: Node, pos: Vector3) -> bool:
	if not is_instance_valid(level) or level.get("acoustic_rooms") == null:
		return false
	for box in level.acoustic_rooms:
		var v: Vector3 = box[0] * pos
		if absf(v.x) < box[1].x and absf(v.z) < box[1].y and v.y < 3.2:
			return true
	return false


## What a foot, a casing or a body lands on at `pos`: dirt, stone, wood, metal or carpet.
static func surface(ctx: Node, pos: Vector3) -> String:
	var scene := ctx.get_tree().current_scene
	var level = scene.get("level") if scene != null else null
	if not is_instance_valid(level):
		return "stone"
	# standing on a prop: its material
	if ctx is Node3D:
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.5, pos + Vector3.DOWN * 0.4, WORLD_MASK)
		var hit := (ctx as Node3D).get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and hit.collider != null and (hit.collider.get("kind") is String or hit.collider.has_meta("surface")):
			return load("res://scripts/fx/fx.gd").surface_of(hit.collider, hit.position, hit.normal)
	if scene.get("mode") == "training":
		return "stone"
	match scene.get("map_id"):
		"backrooms":
			return "carpet"
		"warehouse":
			return "metal" if pos.y > 1.5 else "stone"
	if level.get("acoustic_rooms") == null:
		return "stone"
	var xz := Vector2(pos.x, pos.z)
	if in_cabin(level, pos) or xz.distance_to(Vector2(level.bridge.x, level.bridge.z)) < 3.6:
		return "wood"
	for pad in level.pads:
		if xz.distance_to(pad) < 6.0:
			return "stone"
	return "dirt"


## The kind of place a shot rings in: open, town, hall or cell (names of the tail_* cues).
static func space(ctx: Node, pos: Vector3) -> String:
	var scene := ctx.get_tree().current_scene
	match scene.get("map_id"):
		"tokyo":
			return "town"
		"warehouse":
			return "hall"
		"backrooms":
			return "cell"
	return "cell" if in_cabin(scene.get("level"), pos) else "open"


## Where the player hears from: the operator's head, also in top-down (see Player._update_ear).
static func ear(scene: Node) -> Vector3:
	var p = scene.get("player")
	return p.global_position + Vector3.UP * 1.4 if is_instance_valid(p) else Vector3.ZERO


## Stops the hands of `ctx` mid-reload.
static func cancel(ctx: Node) -> void:
	if not ctx.is_inside_tree() or ctx.get_tree().current_scene == null:
		return
	var lanes: Dictionary = ctx.get_tree().current_scene.get_meta("audio_lanes", {})
	for entry in lanes.get("hands", []) + lanes.get("remote_hands", []):
		if entry.owner == ctx.get_instance_id():
			_fade(entry.node, 0.025)


static func _fade(node, sec: float) -> void:   # untyped: the node may have finished and be gone
	if is_instance_valid(node) and not node.is_queued_for_deletion():
		var t: Tween = node.create_tween()
		t.tween_property(node, "volume_db", -70.0, sec)
		t.tween_callback(node.queue_free)


## Plays `stream` once. `gain` is its level close up; `spatial` places it at `pos`, else it is heard in the head.
static func emit(ctx: Node, stream: AudioStream, key: String, pos: Vector3, gain: float, spread: float,
		bus: String, lane: String, spatial: bool) -> void:
	if stream == null or not ctx.is_inside_tree():
		return
	var scene := ctx.get_tree().current_scene
	if scene == null:
		return
	var listener := ear(scene)
	var distance := pos.distance_to(listener) if spatial else 0.0
	var reach := float(RANGE.get(lane, FIELD_RANGE))
	if distance >= reach:
		return
	if not scene.has_meta("audio_lanes"):
		scene.set_meta("audio_lanes", {})
	var lanes: Dictionary = scene.get_meta("audio_lanes")
	if not lanes.has(lane):
		lanes[lane] = []
	var pool: Array = lanes[lane]
	var owner := ctx.get_instance_id()
	var rank := distance - clampf(gain, -25.0, 0.0) * 0.19   # metres, plus some for being quiet
	var victim := -1
	var weakest := -INF
	for i in range(pool.size() - 1, -1, -1):
		if not is_instance_valid(pool[i].node) or pool[i].node.is_queued_for_deletion():
			pool.remove_at(i)
	for i in pool.size():
		var old: Dictionary = pool[i]
		if old.key == key and old.owner == owner:
			if old.frame == Engine.get_process_frames():
				return
			if key == "focus" and Time.get_ticks_msec() - int(old.msec) < 75:
				return   # sweeping the pointer over a list
		if lane == "tail" and old.owner == owner:
			_fade(old.node, 0.09)   # one gun has one echo: the last round's
		var score: float = old.bias
		if old.node is AudioStreamPlayer3D:
			score += listener.distance_to(old.node.global_position)
		if score >= weakest:
			weakest = score
			victim = i
	if pool.size() >= int(LIMITS.get(lane, 2)):
		if lane in SHARED and rank > weakest:
			return
		var stale: Node = pool.pop_at(victim).node
		stale.stop()
		stale.queue_free()
	var node
	var level := gain - (minf(7.0, pool.size() * 0.8) if lane in SHARED else 0.0)
	if spatial:
		node = AudioStreamPlayer3D.new()
		node.unit_size = 5.0 if bus == "Foley" else 7.0
		node.max_distance = reach
		node.attenuation_filter_cutoff_hz = 3100.0
		node.attenuation_filter_db = -18.0
		if _behind_wall(ctx, scene, listener, pos, distance):
			level -= 5.0
			node.attenuation_filter_cutoff_hz = 750.0
			node.attenuation_filter_db = -34.0
		node.max_db = minf(3.0, level + 1.5)   # as loud as it was made, never louder for being at arm's length
	else:
		node = AudioStreamPlayer.new()
	if bus == "UI":
		node.process_mode = Node.PROCESS_MODE_ALWAYS   # menus run while the game is paused
	node.stream = stream
	node.bus = bus
	node.volume_db = level
	node.pitch_scale = 1.0 + rng.randf_range(-spread, spread)
	scene.add_child(node)
	if spatial:
		node.global_position = pos
	node.finished.connect(node.queue_free)
	pool.append({"node": node, "key": key, "owner": owner, "bias": rank - distance, "frame": Engine.get_process_frames(), "msec": Time.get_ticks_msec()})
	node.play()
	if lane.begins_with("alert") or lane == "local" or (bus == "Voice" and distance < 10.0):
		duck = 1.0
	if scene.has_meta("audio_trace"):
		scene.get_meta("audio_trace").append([key, lane, node.pitch_scale, Engine.get_process_frames(), owner])


## A wall between the player and the sound. Only on the built-up maps: in the woods, trunks do not hide a sound.
static func _behind_wall(ctx: Node, scene: Node, from: Vector3, pos: Vector3, distance: float) -> bool:
	if distance < 3.0 or not (scene.get("map_id") in ["warehouse", "backrooms", "tokyo"]) or not scene is Node3D:
		return false
	var to := pos + Vector3.UP * 0.4
	var q := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK)
	var hit := (scene as Node3D).get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and hit.position.distance_to(to) > 0.8
