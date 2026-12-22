extends RefCounted
## One-shot admission belongs to the live level. Separate lanes keep a crowd
## from stealing the local hands, footsteps, UI confirmations or wave calls.
const LIMITS := {"field":16, "remote_hands":4, "calls":6, "steps":6, "hands":6, "local":6, "ui":4, "own_step":4}
const ROOT := "res://soundbank/"
static var _bank := {}
static var _last := {}
static var rng := RandomNumberGenerator.new()
static var duck := 0.0
static var room := 0.0

static func setup() -> void:
	duck = 0.0
	room = 0.0
	for label in ["Voice","Ambience","Close"]:
		if AudioServer.get_bus_index(label) >= 0: continue
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i,label)
		AudioServer.set_bus_send(i,"SFX" if label == "Close" else "World")
		if label == "Close":
			var shelf := AudioEffectLowShelfFilter.new()
			shelf.cutoff_hz = 235
			shelf.gain = 1.24
			AudioServer.add_bus_effect(i,shelf)
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0,i) is AudioEffectHardLimiter: return
	var safety := AudioEffectHardLimiter.new()
	safety.ceiling_db = -2.0
	safety.release = 0.105
	AudioServer.add_bus_effect(0,safety)

static func in_cabin(level: Node, pos: Vector3) -> bool:
	if not is_instance_valid(level) or level.get("acoustic_rooms") == null: return false
	for box in level.acoustic_rooms:
		var v: Vector3 = box[0] * pos
		if absf(v.x)<box[1].x and absf(v.z)<box[1].y and v.y < 3.2: return true
	return false

static func surface(ctx: Node, pos: Vector3) -> String:
	var scene := ctx.get_tree().current_scene
	if scene == null: return "stone"
	var level = scene.get("level")
	if not is_instance_valid(level): return "stone"
	if scene.get("mode") == "training": return "stone"
	if scene.get("map_id") == "warehouse" and pos.y > 1.5: return "metal"
	if level.get("acoustic_rooms") == null: return "stone"
	var xz := Vector2(pos.x,pos.z)
	if in_cabin(level,pos) or xz.distance_to(Vector2(level.bridge.x,level.bridge.z)) < 3.6: return "wood"
	for pad in level.pads:
		if xz.distance_to(pad) < 6: return "stone"
	return "dirt"

static func pick(key: String, count: int) -> int:
	if count <= 1: return 0
	var idx := rng.randi_range(0,count-2)
	if idx >= int(_last.get(key,count-1)): idx += 1
	_last[key] = idx
	return idx

static func take(key: String, count: int = 1) -> AudioStream:
	var id := key if count == 1 else key + "_" + str(pick(key,count))
	if not _bank.has(id):
		var path := ROOT + id + ".wav"
		_bank[id] = load(path) if ResourceLoader.exists(path) else null
	return _bank[id]

static func cancel(ctx: Node) -> void:
	if not ctx.is_inside_tree(): return
	var scene := ctx.get_tree().current_scene
	if scene == null: return
	var lanes: Dictionary = scene.get_meta("audio_lanes",{})
	for entry in lanes.get("hands",[]) + lanes.get("remote_hands",[]):
		if entry.owner == ctx.get_instance_id() and is_instance_valid(entry.node):
			var fade: Tween = entry.node.create_tween()
			fade.tween_property(entry.node,"volume_db",-70.0,0.025)
			fade.tween_callback(entry.node.queue_free)

static func emit(ctx: Node, stream: AudioStream, key: String, pos: Vector3, gain: float, spread: float,
		bus: String, lane: String, spatial: bool, pitch := 1.0) -> void:
	if stream == null or not ctx.is_inside_tree(): return
	var scene := ctx.get_tree().current_scene
	if scene == null: return
	var ear = scene.get("player")
	var listener: Vector3 = ear.global_position + Vector3.UP * 1.4 if is_instance_valid(ear) else Vector3.ZERO
	var distance := pos.distance_to(listener) if spatial else 0.0
	var range_m := 28.0 if lane == "steps" else (48.0 if bus == "Voice" else 94.0)
	if distance >= range_m and LIMITS.has(lane): return
	if not scene.has_meta("audio_lanes"): scene.set_meta("audio_lanes",{})
	var lanes: Dictionary = scene.get_meta("audio_lanes")
	if not lanes.has(lane): lanes[lane] = []
	var pool: Array = lanes[lane]
	var rank := distance - clampf(gain,-25.0,0.0)*0.19
	var victim := -1
	var weakest := -INF
	for i in range(pool.size()-1,-1,-1):
		if not is_instance_valid(pool[i].node) or pool[i].node.is_queued_for_deletion():
			pool.remove_at(i)
	for i in pool.size():
		var old = pool[i]
		if old.key == key and old.owner == ctx.get_instance_id():
			if old.frame == Engine.get_process_frames(): return
			if key == "focus" and Time.get_ticks_msec()-old.msec < 75: return
		var score: float = old.bias
		if old.node is AudioStreamPlayer3D: score += listener.distance_to(old.node.global_position)
		if score >= weakest:
			weakest = score
			victim = i
	if pool.size() >= int(LIMITS.get(lane,2)):
		if lane in ["field","steps","calls","remote_hands"] and rank > weakest: return
		var stale = pool.pop_at(victim).node
		stale.stop()
		stale.queue_free()
	var node
	if spatial:
		node = AudioStreamPlayer3D.new()
		node.unit_size = 4.5 if bus == "Foley" else 6.0
		node.max_distance = range_m
		node.max_db = 0.0
		node.attenuation_filter_cutoff_hz = 3100.0
		node.attenuation_filter_db = -18.0
	else:
		node = AudioStreamPlayer.new()
	if bus == "UI": node.process_mode = Node.PROCESS_MODE_ALWAYS
	node.stream = stream
	node.bus = bus
	var crowd := minf(7.0, pool.size()*0.83) if lane in ["field","calls","steps"] else 0.0
	node.volume_db = gain - crowd
	# Keep point-blank sounds at their authored gain as actors converge.
	if spatial: node.max_db = minf(0.0,node.volume_db+1.5)
	node.pitch_scale = pitch * (1.0+rng.randf_range(-spread,spread))
	scene.add_child(node)
	if spatial: node.global_position = pos
	node.finished.connect(node.queue_free)
	pool.append({"node":node,"key":key,"owner":ctx.get_instance_id(),"bias":rank-distance,"frame":Engine.get_process_frames(),"msec":Time.get_ticks_msec()})
	node.play()
	if lane.begins_with("alert") or lane == "local" or (bus=="Voice" and distance<10): duck = 1.0
	elif lane=="own_step": duck=maxf(duck,0.32)
	if scene.has_meta("audio_trace"):
		scene.get_meta("audio_trace").append([key,lane,node.pitch_scale,Engine.get_process_frames(),ctx.get_instance_id()])
