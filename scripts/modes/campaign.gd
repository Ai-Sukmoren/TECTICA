extends Node
## Campaign chapters and their objective chains.
##
##   CHAPTER 1  TIMBERLINE   (dawn -> day)   infiltrate the logging camp,
##              wipe out the garrison, download the intel, exfil to the bridge.
##   CHAPTER 2  NIGHTFALL    (night)         infiltrate the radio outpost, blow
##              the generator (lights die) and the radio tower, reach the LZ and
##              hold it against the reinforcements until the helicopter lands.
##
## Objective kinds: reach, clear (an enemy group), interact (hold F / X),
## charge (interact, then a timed demolition charge), hold (survive a timer).

const Blast = preload("res://scripts/weapons/blast.gd")
const FX = preload("res://scripts/fx/fx.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const M = preload("res://scripts/core/materials.gd")
const ML = preload("res://scripts/core/mesh_lib.gd")
const Net = preload("res://scripts/net/net.gd")
const Player = preload("res://scripts/characters/player.gd")

const SAVE_PATH := "user://campaign.cfg"   # per account: Profile.path()
const Profile = preload("res://scripts/core/profile.gd")
const HOLD_TIME := 3.0
const CHARGE_FUSE := 6.0

static var completed := {}   # "ch1": best grade; "training": "DONE" once the course is finished

var main
var level
var chapter := "ch1"
var step := 0
var objectives: Array = []
var hold_progress := 0.0
var holding := false
var charge_t := -1.0
var charge_node: Node3D
var hold_timer := 0.0
var _reinforced := false
var _wave2 := false
var _heli: Node3D
var _heli_rotor: Node3D
var _flare: Node3D
var _beep := 0.0
var _tower_down := false
## host: peer id -> holding the interact key at the objective
## Chapter 1 opens with the fight already on: gunfire carries from the camp in the
## first seconds and the radio calls it, so the landing is never a quiet walk.
## [seconds after deploy, shots in the burst] (sound only; nothing spawns).
const OPENING_BURSTS := [[1.5, 5], [4.0, 3], [7.5, 6], [11.0, 4]]
const OPENING_RADIO_AT := 3.0
const Layers = preload("res://scripts/core/layers.gd")
## the LZ hold only counts down while someone stands this close to it
const LZ_RADIUS := 9.0
## enemies brought in mid-mission appear at least this far from every player, out of sight
const SPAWN_CLEAR := 25.0
var _opening_t := -1.0
var _opening_shots: Array = []
var _opening_radio := false

var net_interact: Dictionary = {}
var _sent_interact := false


static func load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(Profile.path("campaign.cfg")) == OK:
		for k in ["ch1", "ch2", "training"]:
			if cfg.has_section_key("campaign", k):
				completed[k] = cfg.get_value("campaign", k)


static func save_progress() -> void:
	var cfg := ConfigFile.new()
	for k in completed:
		cfg.set_value("campaign", k, completed[k])
	cfg.save(Profile.path("campaign.cfg"))


static func chapter_info(ch: String) -> Dictionary:
	if ch == "ch2":
		return {
			"num": 2, "name": "NIGHTFALL", "hour": 20.6, "par": 780.0,
			"location": "PINEWOOD VALLEY  -  RADIO OUTPOST VEGA",
			"sitrep": "THE DRIVE: THEIR CARGO CONVOYS ARE ROUTED BY RADIO FROM THE RIDGE OUTPOST",
			"debrief": "OVERWATCH: The valley's gone dark. Without that relay, their convoys are blind - and so is whatever they were moving.",
			"intel": "CUT THE POWER FIRST - THE FLOODLIGHTS DIE WITH IT  -  [T] FLASHLIGHT",
		}
	return {
		"num": 1, "name": "TIMBERLINE", "hour": 8.0, "par": 600.0,
		"location": "PINEWOOD VALLEY  -  NORTHERN LOGGING CAMP",
		"sitrep": "THE RED PINE MILITIA SEIZED THE CAMP AT 0400  -  LOGGERS HELD INSIDE",
		"intel": "THE WOODS HIDE YOU - CROUCH IN BUSHES  -  TREES STOP BULLETS",
		"debrief": "OVERWATCH: Good work, Kilo. The loggers are out, and that drive is going to tell us what Red Pine is hauling.",
	}


func setup(p_main, p_chapter: String) -> void:
	main = p_main
	level = main.level
	chapter = p_chapter
	add_to_group("campaign")
	if chapter == "ch2":
		objectives = [
			{"kind": "reach", "text": "INFILTRATE THE RADIO OUTPOST", "pos": level.outpost, "radius": 26.0},
			{"kind": "charge", "text": "SABOTAGE THE GENERATOR", "id": "generator",
				"radio": "Generator first. Kill the power and those floodlights die with it."},
			{"kind": "charge", "text": "DESTROY THE RADIO TOWER", "id": "tower",
				"radio": "Lights are out. Now the tower - plant it and get clear."},
			{"kind": "reach", "text": "REACH THE EXTRACTION LZ", "pos": level.lz_north, "radius": 7.0,
				"radio": "Tower's down. The whole valley heard that - move to the LZ, north."},
			{"kind": "hold", "text": "HOLD THE LZ UNTIL THE HELO LANDS", "pos": level.lz_north, "time": 50.0,
				"radio": "RAVEN-6 is inbound. Hold that clearing, Kilo. Stay on the LZ."},
			{"kind": "reach", "text": "BOARD THE HELO", "pos": level.lz_north, "radius": 5.0,
				"who": "RAVEN-6", "radio": "Told you I'd come back. Get in!"},
		]
	else:
		objectives = [
			{"kind": "reach", "text": "INFILTRATE THE LOGGING CAMP", "pos": level.camp, "radius": 24.0},
			{"kind": "clear", "text": "ELIMINATE THE CAMP GARRISON", "group": "camp", "pos": level.camp,
				"radio": "You're in. Hostiles all over the camp - take them down before they finish the loggers."},
			{"kind": "interact", "text": "DOWNLOAD THE INTEL", "id": "intel",
				"radio": "Camp's clear. Loggers are running for the road. Their laptop is in the office - pull everything."},
			{"kind": "reach", "text": "EXFIL TO THE RIVER CROSSING", "pos": level.bridge, "radius": 6.0,
				"radio": "Drive's encrypted. Get it to the crossing, RAVEN-6 is waiting."},
		]


func info() -> Dictionary:
	return chapter_info(chapter)


func current() -> Dictionary:
	return objectives[step] if step < objectives.size() else {}


func objective_pos():
	var o := current()
	if o.is_empty():
		return null
	if o.has("id"):
		return level.interact_points[o.id].pos
	if String(o.kind) == "clear" and _group_alive(String(o.group)) <= 2:
		# the last guards often chased the player out of the camp: mark the nearest one
		var best = null
		var best_d := INF
		var pp: Vector3 = main.player.global_position
		for e in main.enemies:
			if is_instance_valid(e) and not e.is_dead and String(e.get_meta("group", "")) == String(o.group):
				var d: float = pp.distance_to(e.global_position)
				if d < best_d:
					best_d = d
					best = e.global_position
		if best != null:
			return best
	return o.get("pos")


## True while a living player is at the LZ (the hold timer pauses otherwise).
func _lz_manned(o: Dictionary) -> bool:
	var p: Vector3 = o.pos
	for op in main.alive_players():
		var q: Vector3 = op.global_position
		if Vector2(q.x - p.x, q.z - p.z).length() < LZ_RADIUS:
			return true
	return false


func objective_text() -> String:
	var o := current()
	if o.is_empty():
		return "CHAPTER COMPLETE"
	var t: String = o.text
	match String(o.kind):
		"clear":
			t += "   %d LEFT" % _group_alive(String(o.group))
		"hold":
			t += "   %d" % int(ceil(hold_timer))
			if _reinforced and not _lz_manned(o):
				t = "RETURN TO THE LZ  -  THE HELO WON'T LAND   %d" % int(ceil(hold_timer))
		"charge":
			if charge_t >= 0.0:
				t = "CHARGE SET  -  GET CLEAR   %.1f" % charge_t
	return t


func _group_alive(g: String) -> int:
	var n := 0
	for e in main.enemies:
		if is_instance_valid(e) and not e.is_dead and e.has_meta("group") and String(e.get_meta("group")) == g:
			n += 1
	return n


## True when the player can use the current interact objective (F / X).
func can_interact() -> bool:
	var o := current()
	if o.is_empty() or not (String(o.kind) in ["interact", "charge"]) or charge_t >= 0.0:
		return false
	var ip: Dictionary = level.interact_points[o.id]
	var pp: Vector3 = main.player.global_position
	return Vector2(pp.x - ip.pos.x, pp.z - ip.pos.z).length() < float(ip.radius) and not main.player.is_dead


func interact_label() -> String:
	var o := current()
	if o.is_empty() or not o.has("id"):
		return ""
	return String(level.interact_points[o.id].label)


func _local_interacting() -> bool:
	return can_interact() and Input.is_action_pressed("interact") and not Player.input_blocked


## Host: any operator holding interact inside the objective radius.
func _anyone_interacting() -> bool:
	if _local_interacting():
		return true
	var o := current()
	if o.is_empty() or not o.has("id"):
		return false
	var ip: Dictionary = level.interact_points[o.id]
	for id in net_interact:
		if not net_interact[id]:
			continue
		var p = main.players.get(id)
		if p != null and is_instance_valid(p) and not p.is_dead:
			var pp: Vector3 = p.global_position
			if Vector2(pp.x - ip.pos.x, pp.z - ip.pos.z).length() < float(ip.radius) + 0.5:
				return true
	return false


## Clients mirror the host: animations / timers only, objectives arrive as events.
func _client_tick(delta: float) -> void:
	_update_charge(delta, false)
	_update_heli(delta)
	var o := current()
	if not o.is_empty() and String(o.kind) == "hold" and _reinforced and _lz_manned(o):
		hold_timer = maxf(hold_timer - delta, 0.0)
	var pressed := _local_interacting()
	if pressed != _sent_interact and Net.sync:
		_sent_interact = pressed
		Net.sync.client_game("interact", [pressed])
	holding = pressed


func _physics_process(delta: float) -> void:
	if main == null or main.game_over or not main._deployed:
		return
	_opening(delta)
	if not Net.is_server():
		_client_tick(delta)
		return
	_update_charge(delta)
	_update_heli(delta)
	var o := current()
	if o.is_empty():
		return
	var pp: Vector3 = main.player.global_position
	match String(o.kind):
		"reach":
			var p: Vector3 = o.pos
			for op in main.alive_players():
				var q: Vector3 = op.global_position
				if Vector2(q.x - p.x, q.z - p.z).length() < float(o.radius):
					_advance()
					break
		"clear":
			if _group_alive(String(o.group)) == 0:
				_advance()
		"interact", "charge":
			holding = _anyone_interacting()
			if holding:
				hold_progress += delta / HOLD_TIME
				if hold_progress >= 1.0:
					hold_progress = 0.0
					holding = false
					if String(o.kind) == "interact":
						_advance()
					else:
						_plant_charge(String(o.id))
			else:
				hold_progress = maxf(hold_progress - delta * 2.0, 0.0)
		"hold":
			if not _reinforced:
				_reinforced = true
				hold_timer = float(o.time)
				if Net.sync:
					Net.sync.game_event("campaign", ["hold", hold_timer])
				_spawn_reinforcements()
				_spawn_heli()
			if _lz_manned(o):
				hold_timer -= delta
			if not _wave2 and hold_timer < 28.0:
				_wave2 = true
				_spawn_reinforcements()
			if hold_timer <= 0.0:
				_advance()


## Distant bursts from the camp and one radio call in the opening seconds of Chapter 1
## (played on every machine, so co-op players hear it too).
func _opening(delta: float) -> void:
	if chapter != "ch1" or step > 0 or _opening_t > 20.0:
		return
	if _opening_t < 0.0:
		_opening_t = 0.0
		for b in OPENING_BURSTS:
			for i in int(b[1]):
				_opening_shots.append(float(b[0]) + i * randf_range(0.09, 0.14))
	_opening_t += delta
	var pp: Vector3 = main.player.global_position
	var to_camp := Vector3(level.camp.x - pp.x, 0.0, level.camp.z - pp.z)
	while not _opening_shots.is_empty() and _opening_t >= float(_opening_shots[0]):
		_opening_shots.pop_front()
		# out by the camp but inside hearing range (sfx.gd: 90 m)
		var at := pp + to_camp.limit_length(55.0) + Vector3(randf_range(-6, 6), 1.5, randf_range(-6, 6))
		Sfx.play(main, "shot_ak", at, 2.0)
	if not _opening_radio and _opening_t >= OPENING_RADIO_AT and main.hud != null:
		_opening_radio = true
		main.hud.add_feed("RADIO  ·  THEY'RE EXECUTING THE LOGGERS  ·  MOVE UP, FAST", main.hud.WARN)


func _advance() -> void:
	var done := current()
	step += 1
	if Net.sync:
		Net.sync.game_event("campaign", ["advance", step])
	_after_advance(done)


func _after_advance(done: Dictionary) -> void:
	if chapter == "ch1" and String(done.get("kind", "")) == "interact" and Net.is_server():
		_spawn_exfil_squad()
	if String(done.get("kind", "")) == "interact":
		Sfx.play_ui(main, "kill", -4.0, 0.0)
		main.hud.add_feed("INTEL SECURED", Color(0.5, 1.0, 0.7))
	Sfx.play(main, "mag_in", main.player.global_position, 0.0, 0.0)
	if step >= objectives.size():
		completed[chapter] = main.grade if main.grade != "" else "C"
		main.on_chapter_complete()
		if main.grade != "":
			completed[chapter] = main.grade
		save_progress()
		return
	main.hud.add_feed("OBJECTIVE COMPLETE  ·  " + String(done.text), Color(0.5, 1.0, 0.7))
	main.hud.wave_banner(String(current().text))
	if current().has("radio"):
		main.hud.add_feed("%s  ·  %s" % [String(current().get("who", "OVERWATCH")), String(current().radio).to_upper()], main.hud.WARN)
	if String(current().kind) == "hold":
		hold_timer = float(current().time)


# ------------------------------------------------------------------ charges

func _plant_charge(id: String) -> void:
	if Net.sync:
		Net.sync.game_event("campaign", ["plant", id])
	var ip: Dictionary = level.interact_points[id]
	charge_t = CHARGE_FUSE
	_beep = 0.0
	charge_node = Node3D.new()
	main.add_child(charge_node)
	charge_node.global_position = (ip.pos as Vector3) + Vector3(0, 0.4, 0) - ((ip.pos as Vector3) - (ip.node as Node3D).global_position).normalized() * 0.6
	var brick := MeshInstance3D.new()
	brick.mesh = ML.box(Vector3(0.28, 0.12, 0.18))
	brick.material_override = M.solid(Color(0.55, 0.52, 0.4), 0.8)
	charge_node.add_child(brick)
	var led := OmniLight3D.new()
	led.light_color = Color(1, 0.1, 0.05)
	led.omni_range = 2.0
	led.position.y = 0.12
	charge_node.add_child(led)
	charge_node.set_meta("id", id)
	Sfx.play(main, "pin", charge_node.global_position, 0.0, 0.0)
	main.hud.add_feed("CHARGE PLANTED  ·  GET CLEAR", Color(1.0, 0.75, 0.3))


func _update_charge(delta: float, authoritative: bool = true) -> void:
	if charge_t < 0.0:
		return
	charge_t -= delta
	if not authoritative:
		charge_t = maxf(charge_t, 0.01)   # the host's detonation event ends it
	_beep -= delta
	if _beep <= 0.0 and is_instance_valid(charge_node):
		_beep = clampf(charge_t / CHARGE_FUSE, 0.12, 1.0) * 0.8
		Sfx.play(main, "hitmarker", charge_node.global_position, -2.0, 0.0)
		var led := charge_node.get_child(1) as OmniLight3D
		led.light_energy = 3.0
		create_tween().tween_property(led, "light_energy", 0.0, 0.15)
	if charge_t <= 0.0 and authoritative:
		var id := String(charge_node.get_meta("id"))
		var at := charge_node.global_position
		if Net.sync:
			Net.sync.game_event("campaign", ["detonate", id, at])
		_detonate(id, at, true)
		_advance()


func _detonate(id: String, at: Vector3, deal_damage: bool) -> void:
	charge_t = -1.0
	if is_instance_valid(charge_node):
		charge_node.queue_free()
	Blast.detonate(level, at, 220.0, 8.0, main.player, [], deal_damage)
	main.camera_rig.add_shake(0.6)
	if id == "generator":
		_wreck_generator()
	else:
		_topple_tower()


## Host events on clients.
func net_event(args: Array) -> void:
	match String(args[0]):
		"advance":
			var done := current()
			step = int(args[1])
			_after_advance(done)
		"plant":
			_plant_charge(String(args[1]))
		"detonate":
			_detonate(String(args[1]), args[2], false)
		"hold":
			_reinforced = true
			hold_timer = float(args[1])
			_spawn_heli()


func net_slow() -> Array:
	return [step, hold_timer, hold_progress]


func apply_net_slow(s: Array) -> void:
	hold_timer = float(s[1])
	hold_progress = float(s[2])


## Late join: rebuild what has already happened in this chapter.
func net_state() -> Dictionary:
	return {"step": step, "hold": hold_timer, "reinf": _reinforced, "power": level.outpost_powered, "tower": _tower_down}


func apply_net_state(st: Dictionary) -> void:
	step = int(st.get("step", 0))
	if not bool(st.get("power", true)):
		_wreck_generator()
	if bool(st.get("tower", false)) and is_instance_valid(level.radio_tower):
		_tower_down = true
		level.radio_tower.rotation.z = -1.48
	if bool(st.get("reinf", false)):
		_reinforced = true
		hold_timer = float(st.get("hold", 0.0))
		_spawn_heli()


func _wreck_generator() -> void:
	level.outpost_powered = false
	var g: Node3D = level.generator
	if is_instance_valid(g):
		for c in g.get_children():
			if c is MeshInstance3D:
				(c as MeshInstance3D).material_override = M.solid(Color(0.08, 0.07, 0.06), 0.9)
	_burning(g.global_position + Vector3(0, 1.2, 0))
	main.hud.add_feed("POWER CUT  ·  OUTPOST LIGHTS DOWN", Color(0.6, 0.85, 1.0))
	preload("res://scripts/stealth/stealth.gd").emit_sound(main, g.global_position, 45.0, "explosion")


func _topple_tower() -> void:
	_tower_down = true
	var t: Node3D = level.radio_tower
	var tw := create_tween()
	tw.tween_interval(0.4)
	tw.tween_property(t, "rotation:z", -1.48, 2.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		var land: Vector3 = t.global_position + Vector3(12, 0.2, 0)
		FX.explosion(level, land)
		Sfx.play(main, "break_hard", land, 6.0, 0.0)
		main.camera_rig.add_shake(0.5)
		_burning(t.global_position + Vector3(1.0, 0.8, 0)))
	main.hud.add_feed("RADIO TOWER DOWN  ·  COMMS SEVERED", Color(0.6, 0.85, 1.0))


func _burning(p: Vector3) -> void:
	var fire := CPUParticles3D.new()
	fire.amount = 36
	fire.lifetime = 1.1
	fire.mesh = ML.sphere(0.18, false, 6)
	fire.material_override = M.glow(Color(1.0, 0.45, 0.12, 0.8))
	fire.direction = Vector3.UP
	fire.spread = 20.0
	fire.initial_velocity_min = 0.8
	fire.initial_velocity_max = 1.8
	fire.gravity = Vector3(0, 0.6, 0)
	fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fire.emission_sphere_radius = 0.4
	fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	main.add_child(fire)
	fire.global_position = p
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.5, 0.2)
	l.light_energy = 2.5
	l.omni_range = 9.0
	main.add_child(l)
	l.global_position = p + Vector3(0, 0.8, 0)
	level.lamp_lights.append({"light": l, "base": 2.5, "group": "fire", "flicker": true})


# ------------------------------------------------------------------ extraction

func _spawn_reinforcements() -> void:
	var lz: Vector3 = level.lz_north
	# around the LZ (the old fixed spots were partly inside the outpost wall), away from and out of
	# sight of every player
	var spots := _spawn_spots(lz, 30.0, 48.0, 3 if _wave2 else 4)
	for s in spots:
		var e = main.spawn_enemy({"pos": s, "yaw": 0.0, "patrol": [], "group": "reinforce"})
		if e:
			e.alert(lz)
	main.hud.add_feed("ENEMY QRF INBOUND  ·  HOLD THE LZ", Color(1.0, 0.45, 0.35))


## Chapter 1: the download is noticed. A squad comes up the road from the river, so the exfil is a
## fighting withdrawal instead of a walk.
func _spawn_exfil_squad() -> void:
	var mid: Vector3 = level.camp.lerp(level.bridge, 0.6)
	for s in _spawn_spots(mid, 8.0, 26.0, 4):
		var e = main.spawn_enemy({"pos": s, "yaw": 0.0, "patrol": [], "group": "exfil"})
		if e:
			e.alert(main.player.global_position)
	main.hud.add_feed("RADIO  ·  THEY KNOW THE DRIVE IS GONE  ·  SQUAD ON THE RIVER ROAD", Color(1.0, 0.45, 0.35))


## Up to `count` walkable points `rmin`-`rmax` m around `center`, each at least SPAWN_CLEAR m from every
## living player and hidden from their eyes; closer or visible points only if nothing else qualifies.
func _spawn_spots(center: Vector3, rmin: float, rmax: float, count: int) -> Array:
	var nav: RID = main.get_world_3d().navigation_map
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var players: Array = main.alive_players()
	var good: Array = []
	var fallback: Array = []
	for i in 48:
		if good.size() >= count:
			break
		var a := randf() * TAU
		var r := randf_range(rmin, rmax)
		var p := NavigationServer3D.map_get_closest_point(nav, center + Vector3(cos(a) * r, 0.0, sin(a) * r))
		var ok := true
		for op in players:
			var eye: Vector3 = op.global_position + Vector3.UP * 1.6
			if eye.distance_to(p) < SPAWN_CLEAR:
				ok = false
				break
			var q := PhysicsRayQueryParameters3D.create(eye, p + Vector3.UP * 1.4, Layers.WORLD)
			if space.intersect_ray(q).is_empty():
				ok = false   # in plain view
				break
		(good if ok else fallback).append(p)
	while good.size() < count and not fallback.is_empty():
		good.append(fallback.pop_back())
	return good


func _spawn_heli() -> void:
	_heli = Node3D.new()
	main.add_child(_heli)
	var dark := M.painted_metal("heli", Color(0.2, 0.24, 0.18))
	var glass := M.solid(Color(0.1, 0.13, 0.16), 0.1, 0.5)
	var parts := [
		[ML.capsule(1.1, 4.8), dark, Vector3(0, 1.2, 0), Vector3(PI * 0.5, 0, 0), Vector3.ONE],
		[ML.box(Vector3(0.5, 0.6, 5.0)), dark, Vector3(0, 1.6, 4.6), Vector3.ZERO, Vector3.ONE],
		[ML.box(Vector3(0.1, 1.4, 0.9)), dark, Vector3(0, 2.2, 7.0), Vector3.ZERO, Vector3.ONE],
		[ML.sphere(0.9, false, 12), glass, Vector3(0, 1.4, -1.9), Vector3.ZERO, Vector3(1, 0.8, 1)],
		[ML.box(Vector3(0.12, 0.12, 3.2)), _metal(), Vector3(-0.9, 0.1, 0), Vector3.ZERO, Vector3.ONE],
		[ML.box(Vector3(0.12, 0.12, 3.2)), _metal(), Vector3(0.9, 0.1, 0), Vector3.ZERO, Vector3.ONE],
	]
	for p in parts:
		var mi := MeshInstance3D.new()
		mi.mesh = p[0]
		mi.material_override = p[1]
		mi.position = p[2]
		mi.rotation = p[3]
		mi.scale = p[4]
		_heli.add_child(mi)
	_heli_rotor = Node3D.new()
	_heli_rotor.position = Vector3(0, 2.55, 0)
	_heli.add_child(_heli_rotor)
	for k in 4:
		var blade := MeshInstance3D.new()
		blade.mesh = ML.box(Vector3(0.3, 0.04, 6.2))
		blade.material_override = M.solid(Color(0.1, 0.1, 0.1), 0.7)
		blade.position = Basis(Vector3.UP, k * PI * 0.5) * Vector3(0, 0, 3.1)
		blade.rotation.y = k * PI * 0.5
		_heli_rotor.add_child(blade)
	var spot := SpotLight3D.new()
	spot.position = Vector3(0, 0.4, -1.5)
	spot.rotation.x = -1.2
	spot.spot_range = 40.0
	spot.spot_angle = 18.0
	spot.light_energy = 6.0
	_heli.add_child(spot)
	_heli.position = level.lz_north + Vector3(-60, 40, 60)
	_heli.visible = false
	# green smoke + flare on the pad
	_flare = Node3D.new()
	main.add_child(_flare)
	_flare.global_position = level.lz_north + Vector3(2, 0.1, 2)
	var smoke := CPUParticles3D.new()
	smoke.amount = 40
	smoke.lifetime = 5.0
	smoke.mesh = ML.sphere(0.5, false, 6)
	var sm := StandardMaterial3D.new()
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(0.4, 0.95, 0.45, 0.35)
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke.material_override = sm
	smoke.direction = Vector3.UP
	smoke.spread = 15.0
	smoke.initial_velocity_min = 0.6
	smoke.initial_velocity_max = 1.4
	smoke.gravity = Vector3(0.3, 0.2, 0)
	smoke.scale_amount_min = 1.0
	smoke.scale_amount_max = 3.0
	_flare.add_child(smoke)
	var gl := OmniLight3D.new()
	gl.light_color = Color(0.3, 1.0, 0.4)
	gl.light_energy = 2.0
	gl.omni_range = 7.0
	gl.position.y = 0.5
	_flare.add_child(gl)


func _metal() -> Material:
	return M.solid(Color(0.15, 0.16, 0.15), 0.5, 0.6)


func _update_heli(delta: float) -> void:
	if _heli == null:
		return
	_heli_rotor.rotate_y(delta * 28.0)
	var o := current()
	var remaining := hold_timer if (not o.is_empty() and String(o.kind) == "hold") else 0.0
	var lz: Vector3 = level.lz_north
	if remaining < 22.0:
		_heli.visible = true
		var k := clampf(1.0 - remaining / 22.0, 0.0, 1.0)
		var approach := lz + Vector3(-60, 40, 60)
		var hover := lz + Vector3(0, 12, 0)
		var target: Vector3
		if k < 0.7:
			target = approach.lerp(hover, smoothstep(0.0, 0.7, k))
		else:
			target = hover.lerp(lz + Vector3(0, 0.2, 0), smoothstep(0.7, 1.0, k))
		_heli.global_position = _heli.global_position.lerp(target, 1.0 - exp(-3.0 * delta))
		var dir := lz - approach
		_heli.rotation.y = atan2(dir.x, dir.z) + PI
