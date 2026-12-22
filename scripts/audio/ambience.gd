extends Node
## The place around the player: a stereo bed per map (day and night in the woods), single distant sounds placed around
## the operator, the creek, and how much the space rings. Gives way when something important is heard (Mix.duck).
const Mix = preload("res://scripts/audio/mix.gd")
const BED_DB := -11.0
const OUTDOORS := ["forest", "tokyo"]

var _map := "forest"
var _beds := {}              # name -> AudioStreamPlayer
var _creek: AudioStreamPlayer3D
var _on := false
var _inside := false
var _probe := 0.0
var _spot := 6.0
var _duck := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var m := get_parent()
	_map = "training" if m.mode == "training" else String(m.map_id)
	_inside = _map not in OUTDOORS and _map != "training"
	Mix.room = 1.0 if _inside else 0.0
	for id in ["forest", "forest_night"] if _map == "forest" else [_map]:
		var p := AudioStreamPlayer.new()
		p.stream = Mix.loop("bed_" + id)
		p.bus = &"Ambience"
		p.volume_db = -80.0
		add_child(p)
		p.play(Mix.rng.randf_range(0.0, 30.0))   # not the same bird at the start of every match
		_beds[id] = p
	if _map == "forest":
		_creek = AudioStreamPlayer3D.new()
		_creek.stream = Mix.loop("creek")
		_creek.bus = &"Ambience"
		_creek.unit_size = 3.0
		_creek.max_distance = 34.0
		_creek.max_db = -15.0
		_creek.volume_db = -15.0
		add_child(_creek)
		_creek.play()
	_on = true


func fade_out(duration: float) -> void:
	if not _on:
		return
	_on = false
	var t := create_tween().set_parallel()
	for p in _beds.values() + ([_creek] if _creek != null else []):
		t.tween_property(p, "volume_db", -70.0, duration)
	t.chain().tween_callback(stop)


func stop() -> void:
	_on = false
	for p in _beds.values() + ([_creek] if _creek != null else []):
		p.stop()


func _physics_process(delta: float) -> void:
	_probe -= delta
	var m := get_parent()
	if _probe > 0.0 or not _on or not is_instance_valid(m.player):
		return
	_probe = 0.16
	var pos: Vector3 = m.player.global_position
	if _map == "forest":
		_inside = Mix.in_cabin(m.level, pos)
		_creek.global_position = _nearest_water(m.level.creek, pos)
	elif _map == "tokyo":
		var roof := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.5, pos + Vector3.UP * 7.0, Mix.WORLD_MASK)
		_inside = not m.player.get_world_3d().direct_space_state.intersect_ray(roof).is_empty()


func _nearest_water(line: PackedVector2Array, pos: Vector3) -> Vector3:
	var at := Vector2(pos.x, pos.z)
	var best := Vector2(1e6, 1e6)
	for i in range(1, line.size()):
		var c := Geometry2D.get_closest_point_to_segment(at, line[i - 1], line[i])
		if c.distance_squared_to(at) < best.distance_squared_to(at):
			best = c
	return Vector3(best.x, 0.0, best.y)


func _process(delta: float) -> void:
	if not _on:
		return
	Mix.room = move_toward(Mix.room, 1.0 if _inside else 0.0, delta * 1.5)
	_reverb("SFX", lerpf(0.07, 0.13, Mix.room))
	_reverb("Voice", lerpf(0.05, 0.14, Mix.room))
	Mix.duck = move_toward(Mix.duck, 0.0, delta * 2.2)
	_duck = lerpf(_duck, Mix.duck, 1.0 - exp(-delta * (30.0 if Mix.duck > _duck else 3.0)))
	var m := get_parent()
	var playing: bool = m._deployed and is_instance_valid(m.player)
	var level := BED_DB - 4.0 * _duck
	if not playing:
		level -= 4.0
	elif m.player.in_cutscene:
		level -= 14.0   # the scene brings its own wind and birds
	if _map in OUTDOORS:
		level -= 6.0 * Mix.room   # under a roof
	var night: float = smoothstep(0.25, 0.75, m.tod.night) if _map == "forest" and m.tod != null else 0.0
	for id in _beds:
		var share := 1.0
		if _map == "forest":
			share = sqrt(night) if id == "forest_night" else sqrt(1.0 - night)
		var p: AudioStreamPlayer = _beds[id]
		p.volume_linear = lerpf(p.volume_linear, db_to_linear(level) * share, 1.0 - exp(-2.5 * delta))
	if playing and not m.player.in_cutscene and not get_tree().paused:
		_spot -= delta
		if _spot <= 0.0:
			_spot = Mix.rng.randf_range(7.0, 19.0)
			_play_spot("spot_forest_night" if night > 0.5 else "spot_" + _map)


## A bird, a branch, a door somewhere: 14 to 30 m off, in any direction.
func _play_spot(key: String) -> void:
	var m := get_parent()
	var a := Mix.rng.randf_range(0.0, TAU)
	var at: Vector3 = m.player.global_position + Vector3(cos(a), 0.0, sin(a)) * Mix.rng.randf_range(14.0, 30.0) + Vector3.UP * 4.0
	Mix.emit(m, Mix.take(key), key, at, Mix.rng.randf_range(-10.0, -5.0), 0.05, "Ambience", "spot", true)


func _reverb(bus: String, wet: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i < 0 or AudioServer.get_bus_effect_count(i) == 0:
		return
	var rev := AudioServer.get_bus_effect(i, 0) as AudioEffectReverb
	if rev != null:
		rev.wet = wet
		rev.room_size = lerpf(0.3, 0.62, Mix.room)
		rev.damping = lerpf(0.85, 0.55, Mix.room)
