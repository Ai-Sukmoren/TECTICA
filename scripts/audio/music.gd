extends Node
## The stereo stems share a cycle. Keep both transports running even in silence.
const Mix = preload("res://scripts/audio/mix.gd")
var intensity := 0.0
var master := 1.0
var muted := false
var _amb: AudioStreamPlayer
var _cmb: AudioStreamPlayer
var _bed: AudioStreamPlayer
var _ready_to_play := false
var _map := "forest"
var _inside := false
var _probe := 0.0
var _clock := 0.0
var _duck := 0.0
var _rev: AudioEffectReverb

func _loop(id: String, bus: String) -> AudioStreamPlayer:
	var node := AudioStreamPlayer.new()
	var sound := load(Mix.ROOT + id + ".ogg") as AudioStreamOggVorbis
	sound.loop = true
	node.stream = sound
	node.bus = bus
	node.volume_db = -80.0
	add_child(node)
	return node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var m = get_parent()
	if m.get("map_id") != null:
		_map = "training" if m.mode == "training" else m.map_id
	_inside = _map in ["warehouse","backrooms"]
	Mix.room = 1.0 if _inside else 0.0
	var idx := AudioServer.get_bus_index("SFX")
	if idx >= 0 and AudioServer.get_bus_effect_count(idx):
		_rev = AudioServer.get_bus_effect(idx,0) as AudioEffectReverb
	_amb = _loop("dusk","Music")
	_cmb = _loop("pulse","Music")
	_bed = _loop(_map,"Ambience")
	_amb.play()
	_cmb.play()
	_bed.play()
	_ready_to_play = true

func fade_out(duration: float) -> void:
	if not _ready_to_play: return
	_ready_to_play = false
	var fade := create_tween().set_parallel()
	for node in [_amb,_cmb,_bed]:
		fade.tween_property(node,"volume_linear",0.0,duration)
	fade.chain().tween_callback(stop_loops)

func stop_loops() -> void:
	_ready_to_play = false
	for node in [_amb,_cmb,_bed]:
		if is_instance_valid(node):
			node.stop()
			node.stream = null

func _exit_tree() -> void:
	stop_loops()

func toggle_mute() -> void:
	muted = not muted

func _physics_process(delta: float) -> void:
	_probe -= delta
	if _probe > 0.0 or _map not in ["forest","tokyo"]: return
	_probe = 0.16
	var m = get_parent()
	if not is_instance_valid(m.get("player")): return
	var pos: Vector3 = m.player.global_position
	if _map == "forest":
		_inside = Mix.in_cabin(m.level,pos)
	else:
		var roof := PhysicsRayQueryParameters3D.create(pos+Vector3.UP*1.5,pos+Vector3.UP*7,1)
		_inside = not m.player.get_world_3d().direct_space_state.intersect_ray(roof).is_empty()

func _fade(node: AudioStreamPlayer, target: float, speed: float, delta: float) -> void:
	node.volume_linear = maxf(0.00001,lerpf(node.volume_linear,target,1.0-exp(-speed*delta)))

func _process(delta: float) -> void:
	if not _ready_to_play: return
	_clock += delta
	Mix.room = move_toward(Mix.room,1.0 if _inside else 0.0,delta*1.5)
	if _rev:
		_rev.wet = lerpf(0.07,0.19,Mix.room)
		_rev.room_size = lerpf(0.3,0.62,Mix.room)
		_rev.damping = lerpf(0.85,0.55,Mix.room)
	var m = get_parent()
	var menu: bool = m.get("_deployed") != true
	var build := 0.0
	if not menu and is_instance_valid(m.get("director")) and not m.director.active:
		build = clampf(1.0-m.director.timer/6.0,0.0,1.0)
	var combat := smoothstep(0.25,1.0,intensity)
	var air := smoothstep(-0.9,0.22,cos(_clock*0.113))
	var pad := 0.38 if menu else lerpf(0.18*air,0.078,combat)
	var beat := 0.0 if menu else maxf(build*0.19,combat*0.29)
	Mix.duck = move_toward(Mix.duck,0.0,delta*2.2)
	_duck = lerpf(_duck,Mix.duck,1.0-exp(-delta*(32.0 if Mix.duck>_duck else 3.0)))
	var level := 0.0 if muted else master*(1.0-0.46*_duck)
	_fade(_amb,pad*level,1.6,delta)
	_fade(_cmb,beat*level,1.15,delta)
	_fade(_bed,(0.18 if menu else 0.29)*(1.0-0.42*_duck)*(1.0-0.51*Mix.room if _map in ["forest","tokyo"] else 1.0),2.5,delta)
