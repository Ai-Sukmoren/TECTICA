extends Node
## Zombie Survival director: endless escalating waves, balanced by wave number
## with a mercy slow-down when the player is hurt. Between waves the player is
## healed and resupplied. The run ends when the player dies.
##
## Balance (wave n):
##   zombies per wave   6 + 4n
##   max alive          min(6 + 2n, 28)
##   spawn interval     max(0.35, 1.5 - 0.08n) s   (x1.6 when HP < 35)
##   health             60 * (1 + 0.18(n-1))       runner x0.8, brute x3
##   damage             8 + 1.2n                   brute x2
##   weighted roster and variant stats are defined in zombie_types.gd
##   boss               every 5th wave one Juggernaut joins after 3 spawns:
##                      slam (close), charge (7-22 m, dazed by walls), enrages at 50%

const Types = preload("res://scripts/characters/zombie_types.gd")
const Zombie = preload("res://scripts/characters/zombie.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const Net = preload("res://scripts/net/net.gd")
const Terrain = preload("res://scripts/world/terrain.gd")
const Shop = preload("res://scripts/modes/zombie_shop.gd")

## Seconds between waves: time to shop.
const BREAK_TIME := 20.0

static var best_wave := 0
static var best_score := 0

var main: Node
var wave := 0
var active := false
var timer := 6.0
var to_spawn := 0
var kills := 0
var headshots := 0
var score := 0
var _spawn_cd := 0.0
var _variant := 0
## Boss wave: the Juggernaut still has to arrive (it joins a few spawns in).
var _boss_pending := false
## Live boss health 0..1 (-1: no boss). Host computes it; clients get it in net_state.
var boss_frac := -1.0
var boss_name := "JUGGERNAUT"
## This peer's wallet and purchases (see zombie_shop.gd).
var shop := Shop.new()
## Solo: the break clock stops while the shop is open.
var shop_open := false


func setup(p_main: Node) -> void:
	main = p_main


func alive() -> int:
	var n := 0
	for e in main.enemies:
		if is_instance_valid(e) and not e.is_dead:
			n += 1
	return n


func remaining() -> int:
	return alive() + to_spawn + (1 if _boss_pending else 0)


## Headshot bonus (kills themselves are counted from the zombie's died signal,
## so grenade kills count too).
func on_kill(headshot: bool) -> void:
	if headshot:
		headshots += 1
		score += 50


func _on_zombie_died(z: Node) -> void:
	kills += 1
	score += 100
	if z.get("kind") == "boss":
		score += Types.BOSS_SCORE
		if Net.sync:
			Net.sync.game_event("wave", ["boss_down", wave])
		boss_down()


## The Juggernaut fell: credits and a moment of slow-mo on every peer.
func boss_down() -> void:
	boss_frac = -1.0
	preload("res://scripts/skins/collection.gd").add_credits(Types.BOSS_CREDITS)
	main.hud.add_feed("%s DOWN  ·  +%d SCORE  ·  +%d CR" % [boss_name, Types.BOSS_SCORE, Types.BOSS_CREDITS], Color(1.0, 0.8, 0.3))
	main.hud.wave_banner("%s DOWN" % boss_name)
	main.hud.slowmo(0.3, 0.7)
	preload("res://scripts/core/progression.gd").on_boss_kill()


func on_player_died() -> void:
	best_wave = maxi(best_wave, wave - 1 if active else wave)
	best_score = maxi(best_score, score)


func _physics_process(delta: float) -> void:
	if main == null or main.game_over or not main._deployed:
		return
	_cleanup()
	if not Net.is_server():
		# clients mirror the host: countdown only, waves arrive as events
		if not active:
			timer = maxf(timer - delta, 0.0)
		return
	if not active:
		if not (shop_open and not Net.active):
			timer -= delta
		if timer <= 0.0:
			_begin_wave()
		return

	var max_alive := mini(6 + 2 * wave, preload("res://scripts/core/platform.gd").max_alive())
	var interval := maxf(0.35, 1.5 - 0.08 * wave)
	for p in main.alive_players():
		if p.health < 35.0:
			interval *= 1.6
			break
	_spawn_cd -= delta
	if _boss_pending and _spawn_cd <= 0.0 and (6 + 4 * wave) - to_spawn >= 3:
		_spawn_cd = interval
		if _spawn_one("boss"):
			_boss_pending = false
	elif to_spawn > 0 and _spawn_cd <= 0.0 and alive() < max_alive:
		_spawn_cd = interval
		if _spawn_one():
			to_spawn -= 1
	_update_boss_frac()
	if to_spawn == 0 and alive() == 0 and not _boss_pending:
		_end_wave()


func _update_boss_frac() -> void:
	boss_frac = -1.0
	for e in main.enemies:
		if is_instance_valid(e) and not e.is_dead and e.get("kind") == "boss":
			boss_frac = clampf(e.health / e.max_health, 0.0, 1.0)
			return


func _begin_wave() -> void:
	wave += 1
	active = true
	to_spawn = 6 + 4 * wave
	_spawn_cd = 0.5
	_boss_pending = Types.is_boss_wave(wave)
	_announce_wave()
	if Net.sync:
		Net.sync.game_event("wave", ["begin", wave, to_spawn])


func _announce_wave() -> void:
	Sfx.play_ui(main, "warning", -6.0)
	main.hud.add_feed("WAVE %d  ·  %d INFECTED INBOUND" % [wave, to_spawn], Color(1.0, 0.4, 0.3))
	main.hud.wave_banner("WAVE %d" % wave, "%d INFECTED INBOUND" % to_spawn)
	match wave:
		3: main.hud.add_feed("CRAWLERS  ·  WATCH THE GROUND", Color(0.7, 0.9, 0.3))
		5: main.hud.add_feed("ARMORED  ·  AIM FOR HEAD OR FLANK", Color(0.6, 0.8, 1.0))
		6: main.hud.add_feed("BERSERKERS  ·  WOUNDED INFECTED ENRAGE", Color(1.0, 0.35, 0.12))
	if Types.is_boss_wave(wave):
		main.hud.wave_banner("WAVE %d  ·  BOSS" % wave, "%s INBOUND  ·  BAIT ITS CHARGE INTO A WALL" % boss_name)
		main.hud.add_feed("%s INBOUND  ·  AIM HIGH  ·  BAIT ITS CHARGE INTO A WALL" % boss_name, Color(1.0, 0.25, 0.2))
		Sfx.play(main, "groan", main.player.global_position + Vector3(0, 6, 0), 2.0, 0.05)
		if main.level != null and main.level.has_method("test_flash"):
			main.level.test_flash()   # ATOMIC ACRES: the test shot goes off


func _end_wave() -> void:
	active = false
	timer = BREAK_TIME
	score += wave * 250
	if Net.sync:
		Net.sync.game_event("wave", ["end", wave])
	apply_wave_end()


## Wave cleared: every peer heals / resupplies its own operator; a downed
## operator (multiplayer) gets back up for the next wave.
func apply_wave_end() -> void:
	var p = main.player
	if p.is_dead and Net.active:
		main.respawn_near_team()
		p = main.player
	var health_before := ceili(p.health)
	p.health = minf(p.health + 35.0, p.max_health)
	var restored := ceili(p.health) - health_before
	# a basic top-up only: full ammo is sold in the shop
	for w in p.weapons:
		if not w.is_melee():
			w.reserve = maxi(w.reserve, int(w.stats.mag) * 2)
	main.refresh_ammo()
	p.grenades = mini(p.grenades + 1, 5)
	var pts := shop.wave_bonus(wave)
	var cr := 20 * wave
	preload("res://scripts/skins/collection.gd").add_credits(cr)
	preload("res://scripts/core/progression.gd").on_wave_cleared(wave, String(main.get("map_id")) if main.get("map_id") != null else "forest")
	var reward := "+%d PTS  ·  +%d CR" % [pts, cr]
	if restored > 0:
		reward = "+%d HP  ·  " % restored + reward
	main.hud.add_feed("WAVE %d CLEARED  ·  " % wave + reward, Color(0.55, 1.0, 0.6))
	main.hud.wave_banner("WAVE %d CLEARED" % wave, reward + "  ·  ARCADE SHOP OPEN")
	Sfx.play_ui(main, "clear", -6.0)


## Host events on clients.
func net_event(args: Array) -> void:
	match String(args[0]):
		"begin":
			wave = int(args[1])
			to_spawn = int(args[2])
			active = true
			_announce_wave()
		"boss_down":
			boss_down()
		"end":
			wave = int(args[1])
			active = false
			timer = BREAK_TIME
			apply_wave_end()


func net_state() -> Array:
	return [wave, active, timer, to_spawn, kills, score, headshots, boss_frac]


func apply_net_state(s: Array) -> void:
	wave = int(s[0])
	active = bool(s[1])
	timer = float(s[2])
	to_spawn = int(s[3])
	kills = int(s[4])
	score = int(s[5])
	headshots = int(s[6])
	boss_frac = float(s[7]) if s.size() > 7 else -1.0


## The model zombies wear: the Polyart zombie pack on every map. ("partygoer",
## the Backrooms entity, is still supported by zombie_skin.gd.)
func skin_for_map() -> String:
	return ""   # the procedural TECTICA zombie body ("polyart" = the Polyart pack)


## A host-spawned zombie on a client.
func spawn_puppet(nm: String, pos: Vector3, args: Array) -> void:
	var z := Zombie.new()
	z.name = nm
	z.puppet = true
	z.skin_id = skin_for_map()
	main.add_child(z)
	z.global_position = pos
	z.init_zombie(main.player, String(args[0]), float(args[1]), float(args[2]), float(args[3]), int(args[4]))
	z.reset_physics_interpolation()
	main.enemies.append(z)


## Closer than this to any living player: no spawn there.
const SPAWN_MIN := 14.0


func _near_any(ops: Array, p: Vector3) -> bool:
	for op in ops:
		if (op as Node3D).global_position.distance_to(p) < SPAWN_MIN:
			return true
	return false


## True when any living player has a clear line to `p`, or `p` is inside this machine's top-down view.
func _seen(ops: Array, p: Vector3) -> bool:
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	for op in ops:
		var eye: Vector3 = (op as Node3D).global_position + Vector3(0, 1.5, 0)
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, p + Vector3(0, 1.2, 0), 1)).is_empty():
			return true
	var cam := main.get_viewport().get_camera_3d()
	if cam != null and main.player != null and not main.player.first_person and cam.is_position_in_frustum(p + Vector3.UP):
		return true   # behind a tree but on screen: it would pop into view
	return false


func _spawn_one(force_kind: String = "") -> bool:
	var alive_ops: Array = main.alive_players()
	if alive_ops.is_empty():
		return false
	var player = alive_ops[randi() % alive_ops.size()]
	var level = main.level
	var map: RID = main.get_world_3d().navigation_map
	# near the chosen player, but kept clear of EVERY player (co-op used to spawn one beside another)
	var hidden: Array = []
	var visible: Array = []
	for sp in level.zombie_spawns:
		var p: Vector3 = sp
		var d := p.distance_to(player.global_position)
		if d < 14.0 or d > 45.0 or _near_any(alive_ops, p):
			continue
		(visible if _seen(alive_ops, p) else hidden).append(p)
	if hidden.is_empty():
		# the player ran far from the map's spawn ring (a wave used to stall forever): spawn off the
		# navigation mesh around him instead
		for i in 16:
			var a := randf() * TAU
			var r := randf_range(20.0, 34.0)
			var p := NavigationServer3D.map_get_closest_point(map, player.global_position + Vector3(cos(a) * r, 0.0, sin(a) * r))
			if p.distance_to(player.global_position) >= 14.0 and not _near_any(alive_ops, p) and not _seen(alive_ops, p):
				hidden.append(p)
				break
	var pool := hidden if not hidden.is_empty() else visible
	if pool.is_empty():
		return false
	var pos: Vector3 = pool[randi() % pool.size()] + Vector3(randf_range(-1.0, 1.0), 0, randf_range(-1.0, 1.0))
	pos = NavigationServer3D.map_get_closest_point(map, pos)
	# maps built from a model have no terrain: stand on the navigation mesh's floor
	pos.y = maxf(Terrain.height(pos.x, pos.z), pos.y - 0.3) + 0.05

	var kind := force_kind if force_kind != "" else Types.pick(wave, randf())
	var stats := Types.stats(kind, wave)
	var hp: float = stats.hp
	var dmg: float = stats.damage
	var spd: float = stats.speed
	if kind == "walker":
		spd = minf(randf_range(1.4, 2.1) + 0.05 * wave, 2.7)

	var z := Zombie.new()
	z.name = "Zombie%d" % _variant
	z.skin_id = skin_for_map()
	main.add_child(z)
	z.global_position = pos
	z.init_zombie(player, kind, hp, spd, dmg, _variant)
	z.died.connect(_on_zombie_died)
	z.reset_physics_interpolation()
	if Net.active and Net.sync:
		var zargs := [kind, hp, spd, dmg, _variant]
		z.set_meta("net_extra", ["zombie", String(z.name), pos, zargs])
		Net.sync.send_spawn_zombie(z, zargs)
	_variant += 1
	main.enemies.append(z)
	return true


## Frees corpses after a while (and keeps at most MAX_CORPSES) so long runs stay fast.
const CORPSE_TIME := 8.0
const MAX_CORPSES := 10
var _cleanup_t := 0.0


func _cleanup() -> void:
	_cleanup_t -= get_physics_process_delta_time()
	if _cleanup_t > 0.0:
		return
	_cleanup_t = 0.5
	var now := Time.get_ticks_msec() / 1000.0
	var corpses: Array = []
	for e in main.enemies.duplicate():
		if not is_instance_valid(e):
			main.enemies.erase(e)
		elif e.is_dead and e.get("death_time") != null and e.death_time > 0.0:
			if now - e.death_time > CORPSE_TIME:
				main.enemies.erase(e)
				e.queue_free()
			else:
				corpses.append(e)
	if corpses.size() > MAX_CORPSES:
		corpses.sort_custom(func(a, b): return a.death_time < b.death_time)
		for i in corpses.size() - MAX_CORPSES:
			main.enemies.erase(corpses[i])
			corpses[i].queue_free()
