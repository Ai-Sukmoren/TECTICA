extends Node3D
## Game bootstrap: environment & quality presets, level, player, enemies,
## camera, adaptive music, HUD, rules and call-outs.

const InputSetup = preload("res://scripts/core/input_setup.gd")
const Level = preload("res://scripts/world/forest_level.gd")
const ModelLevel = preload("res://scripts/world/model_level.gd")
const Layers = preload("res://scripts/core/layers.gd")
## Maps for Zombie Survival / Deathmatch (the campaign is always the forest).
## DEAD END (town_level.gd) and ATOMIC ACRES (desert_level.gd) were removed on
## 17 Nov 2026; their scripts stay (model maps build on town_level.gd).
const MAPS := {"forest": "PINEWOOD VALLEY", "warehouse": "WAREHOUSE", "backrooms": "BACKROOMS",
		"tokyo": "TOKYO"}
## Maps left out of the browser / phone build (their model packs are most of the download: see the Web preset's
## exclude_filter in export_presets.cfg). MAPS still names them, so a lobby on one can be described and refused.
const WEB_EXCLUDED_MAPS := ["backrooms", "tokyo"]
## Shown on the title screen until the next game starts (e.g. a phone that tried to join a map it does not have).
static var title_notice := ""


## Whether this build has map `id` (the browser build leaves the big model maps out).
static func map_available(id: String) -> bool:
	return MAPS.has(id) and not (OS.has_feature("web") and id in WEB_EXCLUDED_MAPS)


## The maps a player can pick in this build, in menu order.
static func playable_maps() -> Array:
	return MAPS.keys().filter(func(id): return map_available(id))
const TimeOfDay = preload("res://scripts/world/time_of_day.gd")
const Campaign = preload("res://scripts/modes/campaign.gd")
const Training = preload("res://scripts/modes/training.gd")
const TrainingLevel = preload("res://scripts/world/training_level.gd")
const Nature = preload("res://scripts/world/nature.gd")
const Player = preload("res://scripts/characters/player.gd")
const Enemy = preload("res://scripts/characters/enemy.gd")
const CameraRig = preload("res://scripts/camera/camera_rig.gd")
const HUD = preload("res://scripts/ui/hud.gd")
const Music = preload("res://scripts/audio/music.gd")
const M = preload("res://scripts/core/materials.gd")
const ML = preload("res://scripts/core/mesh_lib.gd")
const PackProps = preload("res://scripts/core/pack_props.gd")
const Transition = preload("res://scripts/ui/transition.gd")
const GunWarmup = preload("res://scripts/weapons/gun_warmup.gd")
const ZombieWarmup = preload("res://scripts/characters/zombie_warmup.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const FX = preload("res://scripts/fx/fx.gd")
const WaveDirector = preload("res://scripts/modes/wave_director.gd")
const ZombieShop = preload("res://scripts/modes/zombie_shop.gd")
const ArcadeShop = preload("res://scripts/modes/arcade_shop.gd")
const Settings = preload("res://scripts/core/settings.gd")
const Loadout = preload("res://scripts/core/loadout.gd")
const PostFX = preload("res://scripts/fx/post_fx.gd")
const Net = preload("res://scripts/net/net.gd")
const NetSync = preload("res://scripts/net/net_sync.gd")
const Stealth = preload("res://scripts/stealth/stealth.gd")
const Collection = preload("res://scripts/skins/collection.gd")
const Progression = preload("res://scripts/core/progression.gd")

const PVP_KILL_LIMIT := 15
const PVP_TIME := 600.0
const COOP_RESPAWN := 10.0
const PVP_RESPAWN := 3.0
const SPAWN_SHIELD := 1.5   # deathmatch: seconds a respawned player can't be hurt (firing ends it)

static var best_grade := ""

## Persist across restarts within one session.
static var saved_quality := 1
static var saved_first_person := false
static var saved_muted := false
## "ch1", "ch2" (campaign chapters), "training" or "zombie"
static var saved_mode := "ch1"
## A MAPS id; only used by zombie and pvp modes.
static var saved_map := "forest"
static var saved_tdm := false
static var saved_bots := 0
## Skip the title screen once (used by restart).
static var quick_restart := false
## Set by continue_to(): the next chapter opens with its cutscene even though it
## loads like a restart (hud.gd reads and clears it).
static var play_intro_next := false
## The new-player check (_new_player_start) has run for a signed-in operator this launch.
static var _new_player_checked := false
## The guest auto sign-in is only tried on the launch's first map (signing out stays signed out).
static var _guest_tried := false
static var _launch_checked := false

var level   # forest_level.gd, town_level.gd or desert_level.gd
var map_id := "forest"
var player: Player
var camera_rig: CameraRig
var hud: HUD
var music: Music
var enemies: Array = []
var game_over := false
var victory := false
var elapsed := 0.0
var quality := 2
var start_first_person := false
var mode := "operation"
var director: WaveDirector
## Zombie Survival: the arcade cabinet the shop is bought at.
var arcade: ArcadeShop
var _ammo_by_pos: Dictionary = {}
var post_fx: PostFX
var damage_taken := 0.0
var headshot_kills := 0
var grade := ""
var mission_score := 0
var _lowpass: AudioEffectLowPassFilter
var env: Environment
var sun: DirectionalLight3D
var _ammo_nodes: Array = []
var _was_contact := false
var _deployed := false
var _base_exposure := 1.25
var tod: TimeOfDay
## Night vision 0..1 (fades in / out; see player.nvg_on).
var nvg_amt := 0.0
var campaign: Campaign
## The training course (mode "training" only).
var training: Training
var _variant := 0

# ---- multiplayer
## peer id -> operator (local included). Offline: {1: player}.
var players: Dictionary = {}
var net: Node
## PvP (host-authoritative): id -> [name, kills, deaths]
var pvp_scores: Dictionary = {}
var pvp_time_left := PVP_TIME
var pvp_winner := -1
var team_scores := [0, 0]
var team_assignments: Dictionary = {}
## seconds until the local operator gets back up (multiplayer), < 0 = not scheduled
var respawn_t := -1.0
var _initial_spawns_done := false
## Kill cam: who last hurt the local operator, and the camera while it runs.
var _last_attacker: Node3D
var _last_attacker_t := -100.0
var killcam: Node
var _ammo_taken: Array = []


## First launch on a PC with no accounts: straight in as the guest (no sign-in
## screen). Then, once per launch, an operator with no finished chapter and no
## finished training deploys into TRAINING instead of Chapter 1.
func _new_player_start() -> void:
	var Profile = preload("res://scripts/core/profile.gd")
	var first_map := not _guest_tried
	_guest_tried = true
	var players: Array = Profile.accounts().filter(func(a): return String(a).to_lower() != Profile.ADMIN_NAME)
	if first_map and not Profile.signed_in() and not Profile._is_test_run() and players.is_empty():
		Profile.play_as_guest()
		Net.player_name = Profile.current.to_upper()
	Campaign.load_progress()
	if _new_player_checked or not Profile.signed_in():
		return
	_new_player_checked = true
	if not quick_restart and mode == "ch1" and Campaign.completed.is_empty():
		mode = "training"
		saved_mode = mode


func _ready() -> void:
	randomize()
	Engine.time_scale = 1.0   # never carry a slow-mo / kill freeze / bullet time into a new map
	AudioServer.playback_speed_scale = 1.0
	preload("res://scripts/core/platform.gd").first_launch_defaults(get_script())   # phones start on the light map
	mode = saved_mode if saved_mode in ["ch1", "ch2", "training", "zombie", "pvp"] else "ch1"
	if mode == "pvp" and not Net.is_pvp():
		mode = "ch1"   # deathmatch only exists in a multiplayer session
	_new_player_start()
	Stealth.reset()   # a new map: calm, no bodies known, no search claims
	InputSetup.setup()
	_setup_audio_bus()
	Sfx.Mix.setup()
	Settings.ensure()
	preload("res://scripts/core/platform.gd").setup_once()   # phones: UI scale, light settings, no tap-to-fire
	preload("res://scripts/ui/retro.gd").install()
	Settings.apply()
	_build_environment()
	if not _launch_checked:
		_launch_checked = true
		Net.read_launch_link()
		Net.register_link_handler()
		Net.funnel_cleanup_stale()

	net = NetSync.new()
	net.name = "NetSync"
	add_child(net)
	net.setup(self)

	map_id = saved_map if mode in ["zombie", "pvp"] and map_available(saved_map) else "forest"
	# The map is built over several frames so the loading screen can draw real progress. Until it is complete
	# nothing in the scene runs and no network packet is handled: everything else only ever sees a whole map.
	_staged = Transition.is_loading()
	process_mode = Node.PROCESS_MODE_DISABLED
	get_tree().multiplayer_poll = false
	_loading_info()
	await _stage(26.0, "BUILDING MAP")
	if mode == "training":
		level = TrainingLevel.new()
	elif ModelLevel.CONFIGS.has(map_id):
		level = ModelLevel.new(map_id)
	else:
		level = Level.new()
	level.name = "Level"
	level.mode = mode
	add_child(level)
	await level.build_staged(func(done: int, total: int) -> void:
		await _stage(lerpf(26.0, 80.0, float(done) / total), "BUILDING MAP  %d / %d" % [done, total]))
	_apply_acoustics(bool(ModelLevel.CONFIGS.get(map_id, {}).get("indoor", false)))

	tod = TimeOfDay.new()
	tod.name = "TimeOfDay"
	add_child(tod)
	var start_hour := 18.4 if mode == "zombie" else (15.5 if mode == "pvp" else (11.0 if mode == "training" else float(Campaign.chapter_info(mode).hour)))
	tod.setup(env, sun, level, start_hour)
	if mode == "zombie":
		tod.red_tint = 0.6
	await _stage(82.0, "DEPLOYING OPERATOR")

	# zombie runs start with the pistol and knife only (the shop sells the rest)
	Player.zombie_specs = ZombieShop.starting_specs() if mode == "zombie" else []
	var my_id := Net.my_id()
	player = Player.new()
	player.name = "P%d" % my_id
	player.net_owner = my_id
	add_child(player)
	var start: Array = net_pvp_spawn() if mode == "pvp" else [level.player_spawn, level.player_yaw]
	player.global_position = start[0]
	player.setup_player(float(start[1]), null, false, Net.default_name())
	player.team = _team_for(my_id)
	_mark_side(player)
	player.fired.connect(_on_fired)
	player.damaged.connect(_on_player_damaged)
	player.died.connect(_on_player_died)
	players[my_id] = player
	if Net.active and Net.is_server():
		Net.roster[1] = {"name": Net.default_name(), "loadout": Player.net_loadout(), "team": player.team}
		_pvp_entry(1)

	camera_rig = CameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)
	camera_rig.target = player
	camera_rig.aim_source = player
	camera_rig.snap()
	player.camera_rig = camera_rig
	await _stage(89.0, "BRIEFING" if is_campaign() else ("SPAWNING HORDE DIRECTOR" if mode == "zombie" else "PLACING SPAWNS"))

	var spawns: Array = level.enemy_spawns if is_campaign() else []
	if mode == "pvp":
		if saved_bots > 0 and Net.is_server():
			call_deferred("_spawn_tdm_bots")
	elif mode == "zombie":
		director = WaveDirector.new()
		director.name = "WaveDirector"
		add_child(director)
		director.setup(self)
		director.shop.apply_mods(player)
		director.shop.sync(player)
		arcade = ArcadeShop.new()
		arcade.director = director
		add_child(arcade)
		arcade.place(level.player_spawn)
	elif mode == "training":
		training = Training.new()
		training.name = "Training"
		add_child(training)
		training.setup(self)
	else:
		campaign = Campaign.new()
		campaign.name = "Campaign"
		add_child(campaign)
		campaign.setup(self, mode)
	for data in spawns:
		spawn_enemy(data)
	_initial_spawns_done = true

	for p in level.ammo_crates:
		_spawn_ammo(p)

	music = Music.new()
	music.name = "Music"
	add_child(music)
	music.muted = saved_muted

	start_first_person = saved_first_person
	_base_exposure = env.tonemap_exposure
	add_to_group("graphics_listener")
	apply_graphics()
	await _stage(92.0, "HUD")

	post_fx = PostFX.new()
	post_fx.name = "PostFX"
	add_child(post_fx)

	hud = HUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup(self)
	await _stage(95.0, "WARMING UP WEAPONS")
	# the map is whole: the scene runs from here (physics bodies active, so the
	# level's cover scan on the next physics frames sees the map; a scan while
	# paused found nothing and was cached for the whole match)
	process_mode = Node.PROCESS_MODE_INHERIT
	get_tree().multiplayer_poll = true
	# every gun and attachment built and drawn once under the loading screen,
	# so switching guns mid-match does not stall to load and compile them. Under
	# the loading screen a few per frame, so it keeps moving; opened directly
	# (tests) all in the first frame, as before
	var warm := GunWarmup.new()
	warm.name = "GunWarmup"
	warm.all_at_once = not _staged
	add_child(warm)
	if _staged:   # and every combat effect once (first shot / hit / blast used to hitch on shader compiles)
		var fxwarm := preload("res://scripts/fx/fx_warmup.gd").new()
		fxwarm.name = "FxWarmup"
		add_child(fxwarm)
	var zwarm = null
	if director != null:   # and every zombie kind with its body, before the first wave
		zwarm = ZombieWarmup.new()
		zwarm.name = "ZombieWarmup"
		zwarm.skin_id = director.skin_for_map()
		zwarm.all_at_once = not _staged
		add_child(zwarm)
	# (each frees itself a few frames after it is done)
	while _staged and ((is_instance_valid(warm) and not warm.done) or (is_instance_valid(zwarm) and not zwarm.done)):
		if is_instance_valid(warm):
			Transition.stage(get_tree(), lerpf(95.0, 99.0, warm.progress), "WARMING UP WEAPONS")
		await get_tree().process_frame
	Transition.reveal(get_tree())   # fade in once the new map has rendered


## What the loading screen names: the map and the mode.
func _loading_info() -> void:
	var title: String = MAPS.get(map_id, "PINEWOOD VALLEY")
	var sub := ""
	match mode:
		"zombie":
			sub = "ZOMBIE SURVIVAL"
		"pvp":
			sub = "DEATHMATCH"
		"training":
			title = "TRAINING GROUNDS"
			sub = "TRAINING"
		_:
			var ch: Dictionary = Campaign.chapter_info(mode)
			title = String(ch.location)
			sub = "CHAPTER %d  -  %s" % [int(ch.num), String(ch.name)]
	Transition.set_info(get_tree(), title, sub)


## Whether this build draws frames between its stages: only under the loading screen. Opened any other way (a
## test, a tool) the scene builds in one go, complete by the end of _ready as it always was.
var _staged := false

## Shows the loading stage and lets one frame draw before the build goes on.
func _stage(percent: float, what: String) -> void:
	if not _staged:
		return
	Transition.stage(get_tree(), percent, what)
	await get_tree().process_frame


func alive_players() -> Array:
	var out: Array = []
	if player != null and not player.is_dead:
		out.append(player)
	for id in players:
		var p = players[id]
		if is_instance_valid(p) and p != player and not p.is_dead:
			out.append(p)
	return out


func _exit_tree() -> void:
	Net.join_threads()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		print("[quit] window close request from the OS")
		Settings.mark_clean_exit()
		Net.leave()   # also removes the Tailscale Funnel mapping when hosting online
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Settings.set_background(true)    # alt-tabbed: throttle the GPU
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		Settings.set_background(false)


func is_zombie_mode() -> bool:
	return mode == "zombie"


func is_campaign() -> bool:
	return mode == "ch1" or mode == "ch2"


## What the HUD's objective line, waypoint and radar marker follow: the campaign
## chapter or the training course (null in other modes).
func objectives():
	return campaign if campaign != null else training


## `net_name` / `variant` are given when the host replicates a spawn.
func spawn_enemy(data: Dictionary, net_name: String = "", variant: int = -1):
	var v := _variant if variant < 0 else variant
	var e := Enemy.new()
	e.name = net_name if net_name != "" else "Enemy%d" % v
	e.puppet = Net.active and not Net.is_server()
	add_child(e)
	e.global_position = data.pos
	e.init_enemy(player, level, data, v)
	if String(data.get("group", "")).begins_with("tdm_bot:"):
		var bot_id := int(String(data.group).split(":")[1])
		e.net_owner = bot_id
		var bot_parts := String(data.group).split(":")
		if bot_parts.size() > 2:
			team_assignments[bot_id] = int(bot_parts[2])
		e.team = _team_for(bot_id)
		e.set_meta("tdm_bot", bot_id)
		e.add_to_group("player")
		pvp_scores.get_or_add(bot_id, ["BOT %d" % (bot_id - 1000), 0, 0])
		e.add_name_tag("BOT %d" % (bot_id - 1000))
		_mark_side(e)
	e.set_meta("group", String(data.get("group", "")))
	e.fired.connect(_on_fired)
	e.died.connect(_on_enemy_died)
	e.reset_physics_interpolation()
	enemies.append(e)
	_variant = maxi(_variant, v + 1)
	if _initial_spawns_done and Net.active and Net.is_server():
		# spawned mid-match (reinforcements): every peer needs a copy
		e.set_meta("net_extra", ["enemy", String(e.name), data.pos, float(data.get("yaw", 0.0)), String(data.get("group", "")), v])
		if Net.sync:
			Net.sync.send_spawn_enemy(e, data, v)
	return e


## Straight into the next chapter (skips the title, plays its briefing).
func continue_to(next_mode: String) -> void:
	if _net_reload(next_mode):
		return
	saved_mode = next_mode
	quick_restart = true
	play_intro_next = true
	saved_first_person = player.first_person or start_first_person
	saved_muted = music.muted
	Transition.change_map(get_tree())


func on_chapter_complete() -> void:
	if game_over:
		return
	game_over = true
	victory = true
	_grade_mission()
	var reward: int = {"S": 500, "A": 350, "B": 250}.get(grade, 150)
	Progression.on_chapter_complete(grade)
	Collection.add_credits(reward)
	hud.add_feed("CHAPTER %d COMPLETE  ·  +%d CR" % [int(campaign.info().num), reward], Color(0.5, 1.0, 0.7))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## The last training step is done: the course ends here (no grade). `reward` is the
## first-time credit bonus (0 after that).
func on_training_complete(reward: int) -> void:
	if game_over:
		return
	game_over = true
	victory = true
	if reward > 0:
		Collection.add_credits(reward)
	hud.add_feed("TRAINING COMPLETE" + ("  ·  +%d CR" % reward if reward > 0 else ""), Color(0.5, 1.0, 0.7))
	hud.wave_banner("TRAINING COMPLETE")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func set_mode(m: String) -> void:
	title_notice = ""
	if _net_reload(m):
		return
	saved_mode = m
	saved_first_person = start_first_person
	saved_muted = music.muted
	Transition.change_map(get_tree())


func restart() -> void:
	if _net_reload(mode):
		return
	quick_restart = true
	saved_first_person = player.first_person or start_first_person
	saved_muted = music.muted
	Transition.change_map(get_tree())


## Respawns any picked-up ammo cans (between zombie waves).
func refresh_ammo() -> void:
	for p in level.ammo_crates:
		var key := str(p)
		if not _ammo_by_pos.has(key) or not is_instance_valid(_ammo_by_pos[key]):
			_spawn_ammo(p)


func on_deploy() -> void:
	_deployed = true
	if director != null:
		Player.zombie_specs = director.shop.specs()   # the class pistol picked on the title screen
	player.apply_loadout()
	if director != null:
		director.shop.apply_mods(player)
	if Net.active and Net.is_server():
		Net.roster[1] = {"name": Net.default_name(), "loadout": Player.net_loadout(), "team": player.team}
	player.grenades = 2
	player.flashbangs = 2
	player.launcher_rounds = player.LAUNCHER_MAX
	if director != null:
		player.grenades = 3
		player.regen_cap = 70.0
	if tod.night > 0.5:
		player.set_flashlight(true)
		for w in player.weapons:
			w.reserve = int(w.stats.reserve) * 2
	if director != null:
		# zombie survival runs from dusk into the night: deploy with the light on
		player.set_flashlight(true)
		hud.add_feed("FLASHLIGHT ON  ·  [%s] TOGGLE" % Settings.Controls.short("flashlight"), Color(1.0, 0.92, 0.7))
	saved_first_person = start_first_person
	saved_muted = music.muted
	hud.add_feed("OPERATOR DEPLOYED", Color(0.62, 0.92, 0.58))
	if training != null:
		training.start()


# ================================================================ audio

func _setup_audio_bus() -> void:
	if AudioServer.get_bus_index("Music") == -1:
		AudioServer.add_bus()
		var mi := AudioServer.bus_count - 1
		AudioServer.set_bus_name(mi, "Music")
		AudioServer.set_bus_send(mi, "Master")
	# World: everything heard in the game world (SFX + Foley send here). The low-health muffle and the
	# flashbang duck live on it, so music, menu sounds and hit / kill confirms (UI bus) stay clear.
	# A bus can only send to buses before it, so World is made before SFX and Foley.
	if AudioServer.get_bus_index("World") == -1:
		AudioServer.add_bus()
		var wi := AudioServer.bus_count - 1
		AudioServer.set_bus_name(wi, "World")
		AudioServer.set_bus_send(wi, "Master")
		var lpf := AudioEffectLowPassFilter.new()
		lpf.cutoff_hz = 20000.0
		AudioServer.add_bus_effect(wi, lpf)
		AudioServer.add_bus_effect(wi, AudioEffectAmplify.new())   # flashbang duck (hud.flash_white)
	_lowpass = AudioServer.get_bus_effect(AudioServer.get_bus_index("World"), 0) as AudioEffectLowPassFilter
	# UI: menu sounds and hit / kill / headshot confirms: dry, not positional, never muffled or ducked
	if AudioServer.get_bus_index("UI") == -1:
		AudioServer.add_bus()
		var ui := AudioServer.bus_count - 1
		AudioServer.set_bus_name(ui, "UI")
		AudioServer.set_bus_send(ui, "Master")
	if AudioServer.get_bus_index("SFX") != -1:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, "SFX")
	AudioServer.set_bus_send(idx, "World")
	# a short, damped room: shots get some body without a long echo tail
	var rev := AudioEffectReverb.new()
	rev.room_size = 0.3
	rev.damping = 0.85
	rev.wet = 0.07
	rev.dry = 1.0
	AudioServer.add_bus_effect(idx, rev)
	var comp := AudioEffectCompressor.new()
	comp.threshold = -12.0
	comp.ratio = 3.0
	AudioServer.add_bus_effect(idx, comp)
	# footsteps: dry (no reverb), follow the effects volume through SFX's send
	AudioServer.add_bus()
	var fi := AudioServer.bus_count - 1
	AudioServer.set_bus_name(fi, "Foley")
	AudioServer.set_bus_send(fi, "World")


## The room the shots ring in: indoor maps (WAREHOUSE, BACKROOMS) get a bigger, wetter room with an early echo; outdoors
## stays short and damped (the recorded shots carry their own outdoor tail). The bus outlives the scene: set every map.
func _apply_acoustics(indoor: bool) -> void:
	var bus := AudioServer.get_bus_index("SFX")
	if bus < 0 or AudioServer.get_bus_effect_count(bus) == 0:
		return
	var rev := AudioServer.get_bus_effect(bus, 0) as AudioEffectReverb
	if rev == null:
		return
	rev.room_size = 0.62 if indoor else 0.3
	rev.damping = 0.55 if indoor else 0.85
	rev.predelay_msec = 28.0 if indoor else 150.0
	rev.predelay_feedback = 0.25 if indoor else 0.4
	rev.wet = 0.17 if indoor else 0.07


# ================================================================ graphics

func _build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.background_color = Color(0.04, 0.05, 0.065)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.56, 0.68)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	# contact shadows: wide, strong ambient occlusion that also dims direct light a little
	env.ssao_radius = 1.4
	env.ssao_intensity = 2.2
	env.ssao_power = 1.7
	env.ssao_detail = 0.7
	env.ssao_light_affect = 0.22
	env.ssao_ao_channel_affect = 0.35
	env.ssil_radius = 4.0
	env.ssil_intensity = 1.2
	env.ssr_max_steps = 64
	env.ssr_depth_tolerance = 0.3
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.5
	env.glow_enabled = true
	env.glow_intensity = 0.62
	env.glow_bloom = 0.09
	env.glow_strength = 1.05
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.volumetric_fog_density = 0.009
	env.volumetric_fog_albedo = Color(0.62, 0.66, 0.74)
	env.volumetric_fog_anisotropy = 0.72      # forward scattering: visible sun shafts through the trees
	env.volumetric_fog_length = 72.0
	env.volumetric_fog_detail_spread = 1.6
	env.volumetric_fog_ambient_inject = 0.08
	env.volumetric_fog_temporal_reprojection_enabled = true
	# distance haze: far ridges and the tree line fade into the sky colour
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.0026
	env.fog_aerial_perspective = 0.7
	env.fog_sky_affect = 0.0
	env.sdfgi_use_occlusion = true
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.2
	env.sdfgi_energy = 0.9
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 0.9       # muted, neutral tones (no candy colours)
	env.adjustment_brightness = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	var attrs := CameraAttributesPractical.new()
	attrs.auto_exposure_enabled = false
	we.camera_attributes = attrs
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -28, 0)
	sun.light_color = Color(1.0, 0.84, 0.66)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.shadow_blur = 1.1
	sun.light_volumetric_fog_energy = 0.6
	sun.light_angular_distance = 0.5          # soft penumbra that widens with distance
	sun.directional_shadow_max_distance = 80.0
	sun.directional_shadow_fade_start = 0.85
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.035
	sun.shadow_normal_bias = 1.1
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)


## 0 = SAFE, 1 = LOW, 2 = HIGH, 3 = ULTRA
## F2 / title-menu shortcut: cycles the presets.
func set_quality(q: int) -> void:
	Settings.set_preset(clampi(q, 0, Settings.CUSTOM - 1))
	Settings.save()


## Applies every VIDEO setting (called whenever a setting changes).
func apply_graphics() -> void:
	if env == null:
		return
	var v: Dictionary = Settings.v
	quality = int(v.preset)
	saved_quality = quality
	env.ssao_enabled = bool(v.ssao)
	env.ssr_enabled = bool(v.ssr)
	env.ssil_enabled = bool(v.ssil)
	env.sdfgi_enabled = bool(v.gi)
	env.volumetric_fog_enabled = bool(v.fog)
	env.glow_enabled = bool(v.bloom)
	if tod == null:
		env.tonemap_exposure = _base_exposure * float(v.brightness)
	var vp := get_viewport()
	var aa := int(v.aa)
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X,
			Viewport.MSAA_DISABLED, Viewport.MSAA_2X][aa]
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa == 1 or aa == 5 else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = aa == 4
	var rs := float(v.render_scale)
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if rs >= 0.999 else Viewport.SCALING_3D_MODE_FSR
	vp.scaling_3d_scale = rs
	# shadows: OFF / LOW / HIGH / ULTRA
	var sh := int(v.shadows)
	if sun:
		sun.shadow_enabled = sh > 0
		sun.shadow_blur = [1.0, 1.0, 1.6, 1.4][sh]
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if sh <= 1 else \
				(DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if sh == 2 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096, 8192][sh], true)
	# softer filtering costs more samples per pixel; ULTRA keeps the original look
	var soft: int = [RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
			RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][sh]
	RenderingServer.directional_soft_shadow_filter_set_quality(soft)
	RenderingServer.positional_soft_shadow_filter_set_quality(soft)
	if sun:
		sun.directional_shadow_max_distance = [80.0, 50.0, 70.0, 80.0][sh]
	vp.positional_shadow_atlas_size = [1024, 2048, 4096, 8192][sh]
	if level:
		level.apply_quality(sh - 1)
	if camera_rig and camera_rig.cam:
		camera_rig.cam.fov = float(v.tactical_fov)


func _spawn_ammo(pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	var green := M.painted_metal("ammo_can", Color(0.26, 0.33, 0.2))
	if not PackProps.add(root, "metal_ammo_box", Vector3.ZERO, 0.0, 0.3).is_empty():
		# asset pack 4: two metal ammo cans, a box of 9mm and a 5.56 belt on top
		PackProps.add(root, "metal_ammo_box", Vector3(0, 0.3, 0), 0.3, 0.3)
		PackProps.add(root, "ammo_box", Vector3(0.12, 0.6, 0.02), 0.6, 0.13)
		PackProps.add(root, "belt_556", Vector3(-0.12, 0.6, 0.0), 1.2, 0.05)
	else:
		_spawn_ammo_fallback(root, green)
	var light := OmniLight3D.new()
	light.light_color = Color(0.4, 1.0, 0.6)
	light.light_energy = 0.8
	light.omni_range = 1.8
	light.position = Vector3(0, 0.9, 0)
	root.add_child(light)
	root.set_meta("key", str(pos))
	_ammo_nodes.append(root)
	_ammo_by_pos[str(pos)] = root


func _spawn_ammo_fallback(root: Node3D, green: Material) -> void:
	for i in 2:
		var mi := MeshInstance3D.new()
		mi.mesh = ML.box(Vector3(0.5, 0.3, 0.26))
		mi.material_override = green
		mi.position = Vector3(0, 0.15 + i * 0.3, 0)
		mi.rotation.y = i * 0.3
		root.add_child(mi)


# ================================================================ rules

func _physics_process(delta: float) -> void:
	Stealth.tick(delta)
	if not game_over and _deployed:
		elapsed += delta
		if mode == "pvp" and Net.is_server():
			pvp_time_left -= delta
			if pvp_time_left <= 0.0:
				_pvp_end(_pvp_leader())
	_update_music()
	if player == null or player.is_dead:
		return
	for n in _ammo_nodes.duplicate():
		if not is_instance_valid(n):
			continue
		var d := Vector2(n.global_position.x - player.global_position.x, n.global_position.z - player.global_position.z).length()
		if d < 1.2 and absf(n.global_position.y - player.global_position.y) < 1.8:
			for w in player.weapons:
				w.reserve = maxi(w.reserve, int(w.stats.reserve))
			player.health = minf(player.health + 35.0, player.max_health)
			player.grenades = mini(player.grenades + 1, 4)
			player.flashbangs = mini(player.flashbangs + 1, 3)
			player.launcher_rounds = player.LAUNCHER_MAX
			hud.add_feed("RESUPPLIED  ·  +AMMO  +FRAG  +FLASH  +35 HP", Color(0.5, 1.0, 0.7))
			Sfx.play_foley(player, "cloth", n.global_position, -10.0)
			Sfx.play_ui(player, "accept", -8.0)
			_ammo_nodes.erase(n)
			var key := str(n.get_meta("key", ""))
			n.queue_free()
			if Net.active and Net.sync:
				if Net.is_server():
					_ammo_taken.append(key)
					Net.sync.game_event("ammo", [key])
				else:
					Net.sync.client_game("ammo", [key])


func _process(_delta: float) -> void:
	if player == null or hud == null:
		return
	_update_respawn(_delta)
	if player.is_dead:
		player.nvg_on = false
	var nvg_want := 1.0 if player.nvg_on and _deployed and not hud.title else 0.0
	nvg_amt = move_toward(nvg_amt, nvg_want, _delta * 5.0)
	tod.nvg = nvg_amt
	if post_fx:
		post_fx.nvg = nvg_amt
	var vcam := get_viewport().get_camera_3d()
	if vcam != null:
		Nature.set_view(vcam.global_position)
	# zombie survival: the light comes on by itself as night falls
	# (unless the player switched it off on purpose)
	if director != null and _deployed and not player.is_dead and not player.flashlight_on 			and not player.flashlight_manual and tod.night > 0.35:
		player.set_flashlight(true)
		hud.add_feed("NIGHTFALL  ·  FLASHLIGHT ON  [%s]" % Settings.Controls.short("flashlight"), Color(1.0, 0.92, 0.7))
	# low health: muffled hearing, washed-out colour, lens fringing on hits
	var low := 0.0 if player.is_dead else clampf((40.0 - player.health) / 40.0, 0.0, 1.0)
	if _lowpass:
		_lowpass.cutoff_hz = lerpf(20000.0, 900.0, low)
	if player.first_person:
		Nature.set_fade(Vector3(0, -1000, 0), 0.0, 0.0)
	else:
		var fc: Vector3 = player.get_global_transform_interpolated().origin
		Nature.set_fade(fc + Vector3(0, 0, 1.5), 7.5, 15.0)
	var fx_on := bool(Settings.v.film_grain)
	post_fx.grain = 0.012 if fx_on else 0.0
	post_fx.aberration = (hud.damage_flash + low * 0.5) if fx_on and not player.first_person else 0.0
	post_fx.desaturate = 0.85 if player.is_dead else low * 0.6


func _update_music() -> void:
	if music == null:
		return
	var contact := false
	var e_contact: Node3D
	for e in enemies:
		if not e.is_dead and e.is_in_combat():
			contact = true
			e_contact = e
			break
	if contact and not _was_contact and director == null and _deployed and mode != "pvp":
		# An existing radio texture locates the first alert without extra dialogue.
		if e_contact and not e_contact.get("dummy"):
			Sfx.Mix.emit(e_contact, preload("res://scripts/cinematics/cine_audio.gd").stream("squelch"),
				"guard", e_contact.global_position + Vector3.UP * 1.45, -8.0, 0.04, "Voice", "alert_guard", true)
	if contact and not _was_contact and hud and not player.is_dead and director == null and _deployed:
		hud.add_feed("CONTACT  ·  YOU'VE BEEN SPOTTED", Color(1.0, 0.45, 0.35))
	_was_contact = contact
	if game_over:
		music.intensity = 0.0
		music.master = 0.6
	elif not _deployed:
		music.intensity = 0.0
	elif director != null:
		music.intensity = 1.0 if director.active else 0.25
	elif mode == "pvp":
		music.intensity = 1.0 if contact or Time.get_ticks_msec() < int(get_meta("music_contact_until",0)) else 0.0
	else:
		music.intensity = 1.0 if contact else 0.0


func enemies_alive() -> int:
	var n := 0
	for e in enemies:
		if not e.is_dead:
			n += 1
	return n


## An operator's shot as the guards hear it: the report (a suppressed one carries
## a fraction as far and only makes them check) and, for a shot that missed, the
## round smacking into something: guards near the impact investigate it.
func _shot_sounds(shooter: Node3D, weapon: Node, result: Dictionary) -> void:
	var suppressed := bool(weapon.stats.suppressed)
	if not weapon.is_melee():
		Stealth.emit_sound(self, shooter.global_position, float(weapon.stats.noise_radius), "suppressed" if suppressed else "gunshot", shooter)
	var at = result.get("position")
	if result.hit == null and at is Vector3 and (at as Vector3).distance_to(shooter.global_position) > 6.0:
		Stealth.emit_sound(self, at, 7.0, "impact", shooter)


func time_string() -> String:
	return "%d:%02d" % [int(elapsed) / 60, int(elapsed) % 60]


func _on_fired(soldier: Node, weapon: Node, result: Dictionary) -> void:
	if soldier == player:
		camera_rig.add_shake(float(weapon.stats.shake) * (0.5 if player.first_person else 1.0))
		_shot_sounds(player, weapon, result)
		if result.hit != null and result.hit != player:
			player.shots_hit += 1
			hud.on_hit(result.killed, result.headshot, float(result.get("damage", 0.0)), result.get("hit_at", Vector3.ZERO), result.hit)
			if result.get("melee", false):
				_knife_impact(result)
			if result.killed and director != null:
				director.on_kill(result.headshot)
			if director != null and result.hit.is_in_group("zombies"):
				director.shop.on_hit(bool(result.killed), bool(result.headshot))
			if result.killed and result.hit.get("dummy") == true:
				player.add_focus(bool(result.headshot))
				hud.add_feed(("HEADSHOT  ·  " if result.headshot else "") + "TARGET DOWN", Color(1.0, 0.75, 0.45))
			elif result.killed:
				player.add_focus(bool(result.headshot))
				if result.headshot:
					headshot_kills += 1
				var wname := String(weapon.stats.name)
				var cr := 10 + (5 if result.headshot else 0)
				Collection.add_credits(cr)
				Progression.on_kill(String(weapon.id), wname, weapon.is_pistol(), result.headshot)
				var gained := Progression.XP_KILL + (Progression.XP_HEADSHOT if result.headshot else 0)
				hud.add_feed(("HEADSHOT  ·  " if result.headshot else "") + "TANGO DOWN  ·  " + wname + "  ·  +%d CR  +%d XP" % [cr, gained], Color(1.0, 0.55, 0.45))
	else:
		hud.ping_enemy(soldier)
		var p: Vector3 = result.position
		var shooter_pos: Vector3 = (soldier as Node3D).global_position
		var closest := Geometry3D.get_closest_point_to_segment(player.global_position + Vector3.UP, shooter_pos + Vector3.UP, p)
		if closest.distance_to(player.global_position + Vector3.UP) < 1.5:
			camera_rig.add_shake(0.08)


## Knife connected: blood off the blade, a camera punch, a crunch layered on
## the hit sound and a split-second freeze (single-player), all heavier for
## kills and backstabs.
func _knife_impact(result: Dictionary) -> void:
	var heavy: bool = result.killed or result.backstab
	var fwd := Vector3(-sin(player.aim_yaw), 0, -cos(player.aim_yaw))
	var side := Vector3(-fwd.z, 0, fwd.x) * -float(player.rig._slash_side)
	FX.knife_spray(self, result.hit_at, (side + fwd * 0.4).normalized(), heavy)
	camera_rig.add_shake(0.42 if heavy else 0.26)
	Sfx.play(player, "hit", result.hit_at, -3.0, 0.08)
	if heavy:
		Sfx.play(player, "break_wood", result.hit_at, -14.0, 0.1)   # bone crunch under the cut
	hud._hitstop(0.085 if heavy else 0.05)


func _on_player_damaged(_soldier: Node, amount: float, attacker: Node) -> void:
	damage_taken += amount
	if attacker is Node3D and attacker != player:
		_last_attacker = attacker
		_last_attacker_t = elapsed
	hud.on_player_damaged(amount, attacker)
	camera_rig.add_shake(0.25)


func _on_player_died(_soldier: Node) -> void:
	_start_killcam()
	if Net.active:
		# multiplayer: teammates fight on; the host decides when it's over
		if mode == "pvp":
			respawn_t = PVP_RESPAWN
		elif is_campaign():
			respawn_t = COOP_RESPAWN
		else:
			respawn_t = -1.0   # zombies: back up when the wave is cleared
		if Net.is_server():
			on_any_player_died(player)
		return
	if training != null:
		training.on_player_died()   # back up at the last station, the run goes on
		return
	if director != null:
		director.on_player_died()
	game_over = true
	victory = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _start_killcam() -> void:
	if not bool(Settings.v.get("killcam", true)) or not is_instance_valid(_last_attacker) or elapsed - _last_attacker_t > 8.0:
		return
	if is_instance_valid(killcam):
		killcam.finish()
	var kc = preload("res://scripts/fx/kill_cam.gd").new()
	kc.name = "KillCam"
	add_child(kc)
	if kc.start(self, _last_attacker, player):
		killcam = kc
		hud.slowmo(0.35, 1.1)
	else:
		kc.queue_free()


func killcam_active() -> bool:
	return is_instance_valid(killcam) and killcam.active()


func _on_enemy_died(e: Node) -> void:
	if e.has_meta("tdm_bot"):
		if Net.is_server():
			_pvp_on_death(e)
			_respawn_tdm_bot(int(e.get_meta("tdm_bot")))
		e.remove_from_group("player")
		return
	# host: headshot bonus for kills made by other operators
	if Net.active and Net.is_server() and director != null and e.last_headshot \
			and e.last_attacker_name != "" and e.last_attacker_name != String(player.name):
		director.on_kill(true)


## Operation debrief: score from speed, accuracy, headshots and damage taken.
var stealth_bonus := 0


func _grade_mission() -> void:
	var acc := 0.0 if player.shots_fired == 0 else float(player.shots_hit) / player.shots_fired
	var par: float = float(campaign.info().par) if campaign else 420.0
	# stealth is slower, so it earns its own points: never seen, quiet takedowns, bodies out of sight
	stealth_bonus = (0 if Stealth.alarm_raised else 350) + 50 * Stealth.takedowns + mini(100 * Stealth.bodies_hidden, 300)
	mission_score = int(1000.0 + maxf(0.0, par - elapsed) * 1.5 + acc * 600.0 + headshot_kills * 60.0 - damage_taken * 2.5) + stealth_bonus
	mission_score = maxi(mission_score, 0)
	if mission_score >= 2200:
		grade = "S"
	elif mission_score >= 1800:
		grade = "A"
	elif mission_score >= 1400:
		grade = "B"
	else:
		grade = "C"
	if best_grade == "" or "SABC".find(grade) < "SABC".find(best_grade):
		best_grade = grade


# ================================================================ multiplayer

func _team_for(id: int) -> int:
	if mode == "pvp" and saved_tdm:
		if not team_assignments.has(id):
			var counts := [0, 0]
			for t in team_assignments.values():
				counts[int(t)] += 1
			team_assignments[id] = 0 if counts[0] <= counts[1] else 1
		return int(team_assignments[id])
	return 100 + id if mode == "pvp" else 0


## Host broadcasts a mode change / restart; clients ignore their own requests.
func _net_reload(m: String) -> bool:
	if not Net.active:
		return false
	if Net.is_server():
		if Net.sync:
			Net.sync.game_event("reload", [_token_for(m) + ("@" + saved_map if saved_map != "forest" else "")])
		saved_mode = m
		quick_restart = true
		saved_first_person = player.first_person or start_first_person
		saved_muted = music.muted
		Transition.change_map(get_tree())
	return true


## Mode plus map as sent to clients: "zombie" or "zombie@town".
func mode_token() -> String:
	return _token_for(mode) + ("@" + map_id if map_id != "forest" else "")


## "tdm<bots>" (team deathmatch), "ffa<bots>" (free for all vs AI) or the plain mode.
func _token_for(m: String) -> String:
	if m == "pvp" and saved_tdm:
		return "tdm%d" % saved_bots
	if m == "pvp" and saved_bots > 0:
		return "ffa%d" % saved_bots
	return m


## True in a deathmatch where every fighter is on their own (no teams).
func is_ffa() -> bool:
	return mode == "pvp" and not saved_tdm


## Name-tag colour and team armbands on `f` as the local operator sees it:
## teammates blue, opponents red (everyone in free for all), co-op squad blue.
func _mark_side(f: Node) -> void:
	if f == player:
		player.set_side(true, false)   # no armband on yourself: it fills the first-person view
	elif mode != "pvp":
		f.set_side(true, false)
	else:
		f.set_side(saved_tdm and f.team == player.team, saved_tdm)


func refresh_sides() -> void:
	if player == null:
		return
	for f in get_tree().get_nodes_in_group("player"):
		_mark_side(f)


## Switches the Zombie / Deathmatch map and reloads into it.
func set_map(id: String) -> void:
	if not map_available(id):
		return
	saved_map = id
	set_mode(mode)


## Joined a session / host changed the mode: load straight into that world.
func net_enter_world(m: String) -> void:
	var parts := m.split("@")
	m = parts[0]
	saved_tdm = m.begins_with("tdm")
	var vs_bots := saved_tdm or m.begins_with("ffa")
	saved_bots = clampi(int(m.substr(3)), 0, 8) if vs_bots else 0
	if vs_bots:
		m = "pvp"
	if parts.size() > 1 and MAPS.has(parts[1]) and not map_available(parts[1]):
		# the host is on a map this (phone) build does not include: leave rather than load a different world
		title_notice = "%s IS NOT IN THE PHONE VERSION  ·  ASK THE HOST FOR ANOTHER MAP" % String(MAPS[parts[1]])
		leave_to_title()
		return
	title_notice = ""
	saved_map = parts[1] if parts.size() > 1 and MAPS.has(parts[1]) else "forest"
	saved_mode = m
	quick_restart = true
	saved_first_person = (player.first_person if player else false) or start_first_person
	saved_muted = music.muted if music else saved_muted
	Transition.change_map(get_tree())


func leave_to_title() -> void:
	Net.leave()
	if saved_mode == "pvp" or mode == "pvp":
		saved_mode = "ch1"
	else:
		saved_mode = mode
	quick_restart = false
	Player.input_blocked = false
	Transition.change_map(get_tree())


func feed(text: String, kind: String = "") -> void:
	if hud == null:
		return
	var col := Color(0.62, 0.92, 0.58) if kind == "good" else (Color(1.0, 0.55, 0.45) if kind == "bad" else Color(0.86, 0.7, 0.46, 0.88))
	hud.add_feed(text, col)


func local_name() -> String:
	return String(player.name) if player else ""


func display_name_of(id: int) -> String:
	if id == Net.my_id():
		return Net.default_name()
	var p = players.get(id)
	if p != null and is_instance_valid(p) and p.display_name != "":
		return p.display_name
	return String(Net.roster.get(id, {}).get("name", "PLAYER %d" % id))


func _make_operator(id: int, info: Dictionary, pos: Vector3, yaw: float, remote: bool) -> Node:
	var p := Player.new()
	p.name = "P%d" % id
	p.net_owner = id
	add_child(p)
	p.global_position = pos
	p.setup_player(yaw, info.get("loadout", []) if remote else null, remote, String(info.get("name", "PLAYER")))
	p.team = _team_for(id)
	p.set_meta("info", info)
	p.reset_physics_interpolation()
	return p


func add_remote_player(id: int, info: Dictionary, pos: Vector3, yaw: float, dead: bool = false) -> Node:
	remove_remote_player(id)
	var p = _make_operator(id, info, pos, yaw, true)
	_mark_side(p)
	p.died.connect(_on_remote_player_died)
	players[id] = p
	if Net.is_server():
		_pvp_entry(id)
	if dead:
		p.die(Vector3.FORWARD)
	return p


func remove_remote_player(id: int) -> void:
	var p = players.get(id)
	players.erase(id)
	if p != null and is_instance_valid(p) and p != player:
		p.queue_free()


## Keep the old body as a corpse for a while, under another name.
func _retire_body(b: Node) -> void:
	b.name = "%s_down%d" % [b.name, Time.get_ticks_msec() % 100000]
	b.remove_from_group("player")
	get_tree().create_timer(12.0).timeout.connect(func():
		if is_instance_valid(b):
			b.queue_free())


func respawn_remote(old: Node, pos: Vector3, yaw: float) -> void:
	var id := int(old.net_owner)
	var info: Dictionary = old.get_meta("info", {"name": old.display_name, "loadout": []})
	_retire_body(old)
	players.erase(id)
	add_remote_player(id, info, pos, yaw)


func respawn_local(pos: Vector3, yaw: float) -> void:
	var id := Net.my_id()
	var was_fp: bool = start_first_person
	var old := player
	if Net.sync:
		Net.sync.send_event(old, "respawn", [pos, yaw])   # before the old body is renamed
	_retire_body(old)
	var p := _make_operator(id, {"name": Net.default_name()}, pos, yaw, false) as Player
	p.fired.connect(_on_fired)
	p.damaged.connect(_on_player_damaged)
	p.died.connect(_on_player_died)
	player = p
	if director != null:
		director.shop.apply_mods(p)   # perks and gun upgrades survive going down
	players[id] = p
	camera_rig.target = p
	camera_rig.aim_source = p
	p.camera_rig = camera_rig
	camera_rig.snap()
	hud.player = p
	p.grenades = 3 if director != null else 2
	p.launcher_rounds = p.LAUNCHER_MAX
	p.flashbangs = 2
	if director != null:
		p.regen_cap = 70.0
	if tod.night > 0.5 or director != null:
		p.set_flashlight(true)
	p.set_first_person(was_fp)
	respawn_t = -1.0
	hud.add_feed("BACK IN THE FIGHT", Color(0.62, 0.92, 0.58))


## Next to a living teammate (or the mission start if nobody is up).
func respawn_near_team() -> void:
	var mates: Array = []
	for p in alive_players():
		if p != player:
			mates.append(p)
	var pos: Vector3 = level.player_spawn
	var yaw: float = level.player_yaw
	if not mates.is_empty():
		var m = mates[randi() % mates.size()]
		pos = _clear_spot_near(m.global_position)
		yaw = m.aim_yaw
	respawn_local(pos, yaw)


## Joiners and respawns appear next to a teammate: a random offset alone put
## them inside walls and crates (or off the floor) on the model-built maps, so
## each candidate is checked: no overlap with the world and a floor below.
## Falls back to the teammate's own spot (always standable).
func _clear_spot_near(base: Vector3) -> Vector3:
	for i in 16:
		var r := 1.2 + 0.25 * i
		var a := randf() * TAU
		var p := base + Vector3(cos(a) * r, 0, sin(a) * r)
		if level.has_method("ground_y"):
			p.y = level.ground_y(p.x, p.z)
		var floor_y = _floor_below(p)
		if floor_y == null:
			continue
		p.y = float(floor_y)
		if _spot_clear(p):
			return p
	return base


## Height of the floor within 1 m of `p` (null over a hole / inside a wall).
func _floor_below(p: Vector3):
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.0, 0), p + Vector3(0, -1.0, 0), Layers.WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return null if hit.is_empty() else (hit.position as Vector3).y


## Room for an operator standing at `p` (feet position).
func _spot_clear(p: Vector3) -> bool:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = 1.6
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(), p + Vector3(0, 0.95, 0))
	q.collision_mask = Layers.WORLD
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _update_respawn(delta: float) -> void:
	if not Net.active or not player.is_dead or game_over or respawn_t < 0.0:
		return
	respawn_t -= delta
	if respawn_t > 0.0:
		return
	if mode == "pvp":
		var sp := net_pvp_spawn()
		respawn_local(sp[0], float(sp[1]))
		if player != null:
			player.spawn_shield = SPAWN_SHIELD
	elif alive_players().is_empty():
		respawn_t = 1.0   # nobody to regroup with: wait (the host may end the mission)
	else:
		respawn_near_team()


## Where a joining / respawning operator appears.
func net_spawn_for(_id: int) -> Array:
	if mode == "pvp":
		return net_pvp_spawn()
	var alive := alive_players()
	var base: Vector3 = alive[0].global_position if not alive.is_empty() else level.player_spawn
	return [_clear_spot_near(base), alive[0].aim_yaw if not alive.is_empty() else level.player_yaw]


## Deathmatch spawn farthest from every other living operator.
## `exclude`: the fighter being placed (it should not keep away from itself);
## a new bot passes null so it also keeps clear of the local operator.
func net_pvp_spawn(exclude: Node = player, team: int = -999) -> Array:
	var spots: Array = level.get("pvp_spawns") if level.get("pvp_spawns") != null else []
	if spots.is_empty():
		return [level.player_spawn, level.player_yaw]
	# keep away from every other fighter, TDM bots included: with nobody to
	# measure from every spot scored INF, so all bots spawned on spot 0 and
	# piled up on top of each other
	var others: Array = []
	for p in alive_players():
		if p != exclude:
			others.append(p)
	for e in enemies:
		if is_instance_valid(e) and not e.is_dead and e.has_meta("tdm_bot"):
			others.append(e)
	# a spot a prop ended up on (some fixed spawns on Atomic Acres) is skipped
	var clear := spots.filter(func(s): return _spot_clear(s))
	if not clear.is_empty():
		spots = clear
	# score: far from enemies only (teammates don't count against a spot, in TDM they help), and a
	# big penalty when an enemy can already see it
	var my_team: int = int(exclude.team) if team == -999 and exclude != null else team
	var foes: Array = others.filter(func(o): return my_team == -999 or int(o.get("team")) != my_team)
	var mates: Array = others.filter(func(o): return my_team != -999 and int(o.get("team")) == my_team)
	var space := get_world_3d().direct_space_state
	var best: Vector3 = spots[randi() % spots.size()]
	var best_d := -INF
	for s in spots:
		var sv: Vector3 = s
		var d := 1000.0 if foes.is_empty() else INF
		for p in foes:
			d = minf(d, sv.distance_to(p.global_position))
			var q := PhysicsRayQueryParameters3D.create(p.global_position + Vector3.UP * 1.6, sv + Vector3.UP * 1.4, Layers.WORLD)
			if space.intersect_ray(q).is_empty():
				d -= 40.0   # in an enemy's sight
		if not mates.is_empty():
			var m := INF
			for p in mates:
				m = minf(m, sv.distance_to(p.global_position))
			if m < 4.0:
				d -= 200.0   # never on top of a teammate (two bots on one spot stick together)
			elif saved_tdm and m < 22.0:
				d += 12.0    # TDM: near the team, not on top of the enemy
		d += randf() * 6.0   # a little variety when nobody is around
		if d > best_d:
			best_d = d
			best = sv
	return [best, _open_yaw(best)]


## Facing for a new spawn: toward the most open direction (new players used to face a wall or a tree).
func _open_yaw(at: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var best_yaw := randf() * TAU
	var best_len := -1.0
	for i in 8:
		var yaw := i * TAU / 8.0
		var dir := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var from := at + Vector3.UP * 1.5
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * 40.0, Layers.WORLD))
		var len := 40.0 if hit.is_empty() else from.distance_to(hit.position)
		if len > best_len + 0.5:
			best_len = len
			best_yaw = yaw
	return best_yaw


func _on_remote_player_died(p: Node) -> void:
	if Net.is_server():
		on_any_player_died(p)


## Host: a death anywhere in the session.
func on_any_player_died(p: Node) -> void:
	if mode == "pvp":
		_pvp_on_death(p)
	else:
		net_check_all_down()


## Host (co-op): the mission is lost only when nobody is left standing.
func net_check_all_down() -> void:
	if not Net.is_server() or game_over or not _deployed or mode == "pvp":
		return
	if alive_players().is_empty():
		if Net.sync:
			Net.sync.game_event("over", ["down"])
		_net_over(["down"])


func _net_over(args: Array) -> void:
	if game_over:
		return
	game_over = true
	if String(args[0]) == "pvp":
		pvp_winner = int(args[1])
		victory = pvp_winner == (_team_for(Net.my_id()) if saved_tdm else Net.my_id())
		var reward := 300 if victory else 100
		Collection.add_credits(reward)
		hud.add_feed("MATCH OVER  ·  +%d CR" % reward, Color(1.0, 0.85, 0.4))
	else:
		victory = false
		if director != null:
			director.on_player_died()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _pvp_entry(id: int) -> void:
	if mode != "pvp" or pvp_scores.has(id):
		return
	pvp_scores[id] = [display_name_of(id), 0, 0]


func _pvp_on_death(victim: Node) -> void:
	var vid := int(victim.net_owner)
	_pvp_entry(vid)
	var killer: Node = get_node_or_null(victim.last_attacker_name) if victim.last_attacker_name != "" else null
	var kid := int(killer.net_owner) if killer != null and killer.get("net_owner") != null and (killer is Player or killer.has_meta("tdm_bot")) else -1
	pvp_scores[vid][2] += 1
	var text := "%s  WENT DOWN" % pvp_scores[vid][0]
	if kid > 0 and kid != vid and (not saved_tdm or _team_for(kid) != _team_for(vid)):
		_pvp_entry(kid)
		pvp_scores[kid][1] += 1
		if saved_tdm:
			team_scores[_team_for(kid)] += 1
		text = "%s  >>  %s%s" % [pvp_scores[kid][0], pvp_scores[vid][0], "  (HEADSHOT)" if victim.last_headshot else ""]
	feed(text, "bad")
	if Net.sync:
		Net.sync.game_event("feed", [text])
	if saved_tdm:
		if team_scores.max() >= PVP_KILL_LIMIT:
			_pvp_end(_pvp_leader())
		return
	if kid > 0 and int(pvp_scores[kid][1]) >= PVP_KILL_LIMIT:
		_pvp_end(kid)


func _pvp_leader() -> int:
	if saved_tdm:
		return -1 if team_scores[0] == team_scores[1] else (0 if team_scores[0] > team_scores[1] else 1)
	var ranked := pvp_ranked()
	return -1 if ranked.is_empty() else int(ranked[0])


## Score ids, best first: most kills, then fewest deaths.
func pvp_ranked() -> Array:
	var ids: Array = pvp_scores.keys()
	ids.sort_custom(func(a, b):
		var ea: Array = pvp_scores[a]
		var eb: Array = pvp_scores[b]
		return int(ea[1]) > int(eb[1]) or (int(ea[1]) == int(eb[1]) and int(ea[2]) < int(eb[2])))
	return ids


func _pvp_end(winner: int) -> void:
	if game_over:
		return
	if Net.sync:
		Net.sync.game_event("over", ["pvp", winner])
	_net_over(["pvp", winner])


## Kill confirmation for whoever fired the shot (any peer).
func on_net_kill(victim: Node, killer: String, headshot: bool) -> void:
	if killer == "" or killer != local_name():
		return
	hud.on_hit(true, headshot)
	if victim is Player:
		Collection.add_credits(25)
		Progression.on_pvp_kill()
		hud.add_feed("YOU TOOK DOWN  " + String(victim.display_name) + "  ·  +25 CR", Color(1.0, 0.55, 0.45))
	else:
		if headshot:
			headshot_kills += 1
		var cr := 10 + (5 if headshot else 0)
		Collection.add_credits(cr)
		var w = player.current_weapon()
		Progression.on_kill(String(w.id), String(w.stats.name), w.is_pistol(), headshot)
		hud.add_feed(("HEADSHOT  ·  " if headshot else "") + "TANGO DOWN  ·  +%d CR" % cr, Color(1.0, 0.55, 0.45))


## The local operator's jump kick connected.
func on_kick_hit(target: Node) -> void:
	var killed: bool = target.get("is_dead") == true
	hud.on_hit(killed, false, player.kick_damage, (target as Node3D).global_position + Vector3.UP * 1.3, target)
	if killed and target.get("dummy") != true:   # training targets give nothing
		Collection.add_credits(15)
		Progression.on_kick_kill()
		hud.add_feed(("FLYING KICK KILL" if player.flying_kick else "KICK KILL") + "  ·  +15 CR", Color(1.0, 0.55, 0.45))


## Another peer's shot was replayed here.
func on_remote_shot(shooter: Node, ends: Array) -> void:
	if player == null or ends.is_empty():
		return
	var from: Vector3 = (shooter as Node3D).global_position + Vector3.UP * 1.4
	var end: Vector3 = ends[0][0]
	if shooter is Player:
		if Net.is_server() and not shooter.weapons.is_empty():
			Stealth.emit_sound(self, shooter.global_position, float(shooter.current_weapon().stats.noise_radius),
					"suppressed" if bool(shooter.current_weapon().stats.suppressed) else "gunshot", shooter)
		if mode == "pvp":
			hud.ping_enemy(shooter)
	else:
		hud.ping_enemy(shooter)
	var closest := Geometry3D.get_closest_point_to_segment(player.global_position + Vector3.UP, from, end)
	if closest.distance_to(player.global_position + Vector3.UP) < 1.5:
		camera_rig.add_shake(0.08)


func _remove_ammo(key: String) -> void:
	var n = _ammo_by_pos.get(key)
	if n != null and is_instance_valid(n):
		_ammo_nodes.erase(n)
		n.queue_free()


# ---- host -> client world sync

func net_world_state() -> Dictionary:
	var dead: Array = []
	var extra: Array = []
	for e in enemies:
		if not is_instance_valid(e):
			continue
		if e.is_dead:
			dead.append(String(e.name))
		elif e.has_meta("net_extra"):
			extra.append(e.get_meta("net_extra"))
	return {
		"tod": tod.hour, "el": elapsed, "dead": dead, "extra": extra,
		"props": level.destroyed_ids.duplicate(),
		"camp": campaign.net_state() if campaign != null else {},
		"dir": director.net_state() if director != null else [],
		"pvp": [pvp_scores, pvp_time_left, team_scores],
		"ammo": _ammo_taken.duplicate(),
		"over": [game_over, "pvp" if mode == "pvp" else "down", pvp_winner],
	}


func net_apply_world(data: Dictionary) -> void:
	if saved_tdm and data.has("team"):
		team_assignments[Net.my_id()] = int(data.team)
		player.team = int(data.team)
		refresh_sides()
	var sp: Array = data.get("spawn", [])
	if sp.size() == 2:
		player.global_position = sp[0]
		player.aim_yaw = float(sp[1])
		player.rig.snap_yaw(float(sp[1]))
		player.reset_physics_interpolation()
		camera_rig.snap()
	for it in data.get("players", []):
		add_remote_player(int(it[0]), it[1], it[2], float(it[3]), bool(it[4]))
	var st: Dictionary = data.get("state", {})
	tod.hour = float(st.get("tod", tod.hour))
	tod.apply_now()
	elapsed = float(st.get("el", 0.0))
	for nm in st.get("dead", []):
		var e = get_node_or_null(String(nm))
		if e != null and not e.is_dead:
			e.die(Vector3.FORWARD)
	for ex in st.get("extra", []):
		if String(ex[0]) == "enemy":
			if get_node_or_null(String(ex[1])) == null:
				spawn_enemy({"pos": ex[2], "yaw": float(ex[3]), "patrol": [], "group": String(ex[4])}, String(ex[1]), int(ex[5]))
		elif String(ex[0]) == "zombie" and director != null:
			if get_node_or_null(String(ex[1])) == null:
				director.spawn_puppet(String(ex[1]), ex[2], ex[3])
	for id in st.get("props", []):
		var pr = level.prop_by_id(int(id))
		if pr != null and not pr.destroyed:
			pr.destroy(pr.center(), Vector3.UP, false)
	if campaign != null and not (st.get("camp", {}) as Dictionary).is_empty():
		campaign.apply_net_state(st.camp)
	if director != null and not (st.get("dir", []) as Array).is_empty():
		director.apply_net_state(st.dir)
	var pv: Array = st.get("pvp", [])
	if pv.size() == 2:
		pvp_scores = pv[0]
		pvp_time_left = float(pv[1])
		if pv.size() > 2:
			team_scores = pv[2]
	for key in st.get("ammo", []):
		_remove_ammo(String(key))
	var ov: Array = st.get("over", [false])
	if bool(ov[0]):
		_net_over([ov[1], ov[2]] if String(ov[1]) == "pvp" else ["down"])
	hud.add_feed("JOINED  ·  %d OPERATOR%s IN THE FIELD" % [players.size(), "" if players.size() == 1 else "S"], Color(0.62, 0.92, 0.58))


func net_slow_state() -> Dictionary:
	return {
		"tod": tod.hour, "el": elapsed,
		"dir": director.net_state() if director != null else [],
		"camp": campaign.net_slow() if campaign != null else [],
		"pvp": [pvp_scores, pvp_time_left, team_scores] if mode == "pvp" else [],
	}


func net_apply_slow(st: Dictionary) -> void:
	var h := float(st.get("tod", tod.hour))
	if absf(h - tod.hour) > 0.05:
		tod.hour = h
	elapsed = float(st.get("el", elapsed))
	if director != null and not (st.get("dir", []) as Array).is_empty():
		director.apply_net_state(st.dir)
	if campaign != null and not (st.get("camp", []) as Array).is_empty():
		campaign.apply_net_slow(st.camp)
	var pv: Array = st.get("pvp", [])
	if pv.size() == 2:
		pvp_scores = pv[0]
		pvp_time_left = float(pv[1])
		if pv.size() > 2:
			team_scores = pv[2]


## Host -> client game events.
func net_game_event(kind: String, args: Array) -> void:
	match kind:
		"reload":
			net_enter_world(String(args[0]))
		"campaign":
			if campaign != null:
				campaign.net_event(args)
		"wave":
			if director != null:
				director.net_event(args)
		"over":
			_net_over(args)
		"feed":
			feed(String(args[0]), "bad")
		"ammo":
			_remove_ammo(String(args[0]))


## Client -> host requests.
func net_client_game(id: int, kind: String, args: Array) -> void:
	match kind:
		"interact":
			if campaign != null:
				campaign.net_interact[id] = bool(args[0])
		"ammo":
			var key := String(args[0])
			# only a crate that exists, taken by that player standing at it
			var crate = _ammo_by_pos.get(key)
			var op = players.get(id)
			if crate == null or not is_instance_valid(crate) or op == null or not is_instance_valid(op) \
					or (op as Node3D).global_position.distance_to((crate as Node3D).global_position) > 4.0:
				return
			_remove_ammo(key)
			_ammo_taken.append(key)
			if Net.sync:
				Net.sync.game_event("ammo", [key])


func _spawn_tdm_bots() -> void:
	for i in saved_bots:
		_spawn_tdm_bot(1001 + i)


func _spawn_tdm_bot(id: int) -> void:
	if game_over:
		return
	var sp := net_pvp_spawn(null, _team_for(id))
	spawn_enemy({"pos": sp[0], "yaw": sp[1], "patrol": [], "group": "tdm_bot:%d:%d" % [id, _team_for(id)]})


func _respawn_tdm_bot(id: int) -> void:
	await get_tree().create_timer(PVP_RESPAWN).timeout
	if not game_over and saved_bots > 0:
		_spawn_tdm_bot(id)
