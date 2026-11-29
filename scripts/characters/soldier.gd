extends CharacterBody3D
## Shared soldier body used by the player and AI: physics movement, health,
## hit zones, weapon inventory, reload / switch timing and death.

signal fired(soldier: Node, weapon: Node, result: Dictionary)
signal damaged(soldier: Node, amount: float, attacker: Node)
signal died(soldier: Node)

const SoldierRig = preload("res://scripts/characters/soldier_rig.gd")
const Weapon = preload("res://scripts/weapons/weapon.gd")
const FX = preload("res://scripts/fx/fx.gd")
const Sfx = preload("res://scripts/fx/sfx.gd")
const Layers = preload("res://scripts/core/layers.gd")
const Grenade = preload("res://scripts/weapons/grenade.gd")
const Net = preload("res://scripts/net/net.gd")
const Water = preload("res://scripts/world/water.gd")

const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 1.15
const SWITCH_TIME := 0.5
const GRAVITY := 18.0
const COYOTE_TIME := 0.12
## Highest step (stair riser, kerb) a body walks up without jumping, in metres. Anything taller is a wall to climb
## or vault. Floor snapping reaches as far down, so running down the same stairs stays on the ground.
const STEP_HEIGHT := 0.42
## Share of a headshot that still lands when a helmet stops the round.
const HELMET_STOP := 0.25

var max_health := 100.0
var health := 100.0
var team := 0
var is_dead := false
var crouching := false
var aiming := false
var sprinting := false
## Upward speed to apply on the next grounded move (set by the jump input).
var jump_request := 0.0
var air_time := 0.0
var aim_yaw := 0.0
var aim_point := Vector3.ZERO
var accel := 16.0
var decel := 22.0

var rig: SoldierRig
var weapons: Array = []
var weapon_index := 0
var reload_timer := 0.0
var reload_duration := 1.0
var reload_tactical := false
var switch_timer := 0.0
var _switch_target := 0
var _switch_swapped := true
var _shape: CapsuleShape3D
var _peek_off := Vector3.ZERO
var grenades := 0
## 40 mm rounds for an under-barrel GP-25.
var launcher_rounds := 0
const LAUNCHER_MAX := 3
## Seconds until the GP-25 is reloaded after a shot.
var launcher_cd := 0.0
const LAUNCHER_RELOAD := 1.6
const LAUNCHER_SPEED := 62.0
var flashbangs := 0
var _throw_kind := "frag"
## Seconds left blinded by a flashbang.
var blind_t := 0.0
var throwing := 0.0
var since_damage := 99.0
var _throw_target := Vector3.ZERO
var _col: CollisionShape3D

# ---- multiplayer
## Peer that simulates this body (its player, or the host for AI).
var net_owner := 1
## Driven by network snapshots instead of input / AI.
var puppet := false
var display_name := ""
## Overhead name (other operators, deathmatch bots); coloured by set_side().
var name_tag: Label3D
var _team_bands: Array[MeshInstance3D] = []
var _side: Array = []   # last set_side() call: [friendly, bands]
## Side colours as the local operator sees them: teammates blue, opponents red.
const ALLY_COLOR := Color(0.35, 0.68, 1.0)
const FOE_COLOR := Color(1.0, 0.32, 0.28)
var last_attacker_name := ""
var last_headshot := false
## Wearing a helmet: the first non-piercing headshot knocks it off instead of landing.
var helmet_on := false
var _net_pos := Vector3.ZERO
var _net_vel := Vector3.ZERO
var _net_yaw := 0.0
var _net_age := 0.0
var _net_has := false
# knockback (kicks): a shove that overrides steering for a moment
var _knock := Vector3.ZERO
var _knock_t := 0.0
## time spent hung up off the ground on edges (see _unperch)
var _perch_t := 0.0


func setup_soldier(palette: Dictionary, weapon_ids: Array, layer: int, mask: int, yaw: float = 0.0) -> void:
	collision_layer = layer
	collision_mask = mask
	floor_snap_length = STEP_HEIGHT
	_shape = CapsuleShape3D.new()
	_shape.radius = 0.32
	_shape.height = STAND_HEIGHT
	_col = CollisionShape3D.new()
	_col.shape = _shape
	_col.position.y = STAND_HEIGHT * 0.5
	add_child(_col)
	rig = SoldierRig.new()
	rig.name = "Rig"
	add_child(rig)
	rig.build(palette)
	helmet_on = rig.helmet_node != null
	rig.throw_release.connect(_on_throw_release)
	rig.footstep.connect(_on_footstep)
	for id in weapon_ids:
		weapons.append(_make_weapon(id))
	aim_yaw = yaw
	rig.snap_yaw(yaw)
	if not weapons.is_empty():
		_equip_current()


## Swap the body for one in a new palette (outfit change on the title screen):
## the weapons move over to the new rig, the old one is freed.
func rebuild_rig(palette: Dictionary) -> void:
	var old := rig
	var pm := old.process_mode
	var yaw := aim_yaw
	var fp: bool = old.fp_mode
	for w in weapons:
		if is_instance_valid(w) and w.get_parent() != null:
			w.get_parent().remove_child(w)
	remove_child(old)
	old.queue_free()
	rig = SoldierRig.new()
	rig.name = "Rig"
	add_child(rig)
	rig.build(palette)
	rig.process_mode = pm
	helmet_on = rig.helmet_node != null
	_team_bands.clear()   # they went with the old body
	if not _side.is_empty():
		set_side(_side[0], _side[1])
	rig.throw_release.connect(_on_throw_release)
	rig.footstep.connect(_on_footstep)
	rig.aim_yaw = yaw
	rig.snap_yaw(yaw)
	if not weapons.is_empty():
		_equip_current()
	rig.set_first_person(fp)
	_flash_meshes.clear()


## The base character: the tactical soldier (Character Creator rig, local only,
## not in the repository) drawn over the procedural rig, which keeps doing all
## the animation; model_skin.gd copies its pose. Guns come from the rig.
const CHARACTER_MODEL := "res://assets/thirdparty/tactical_soldier/tactical_soldier.glb"


## On: player, bots and soldiers wear CHARACTER_MODEL (when the file is present).
## Off: the original procedural TECTICA operator body.
const USE_CHARACTER_MODEL := false


func use_character_model(tint: Color) -> void:
	if USE_CHARACTER_MODEL and rig != null and ResourceLoader.exists(CHARACTER_MODEL):
		rig.use_model(CHARACTER_MODEL, tint, ["Pistol"])
		if rig.model_skin != null:
			# the tactical soldier's padded sleeves hide the gun in first person:
			# keep the rig's slim arms there
			rig.model_skin.use_fp_arms = false


## Level of detail for AI bodies (each is ~100 small meshes): small parts stop
## casting shadows and fade out with distance, where they are only a few
## pixels. Cuts draw calls in big zombie waves without changing the close-up look.
const LOD_TINY := 0.08
const LOD_SMALL := 0.2


func optimize_detail() -> void:
	for n in find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var sz: Vector3 = mi.mesh.get_aabb().size * mi.global_transform.basis.get_scale().abs()
		var m := maxf(sz.x, maxf(sz.y, sz.z))
		if m < LOD_TINY:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 28.0
		elif m < LOD_SMALL:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = 45.0
	# then fuse the parts that ride on the same bone (≈100 meshes -> ≈35)
	if rig.visible:
		rig.merge_static_parts(_merge_exclude())
		if _bake_body():
			rig.bake_skinned(_merge_exclude())
	_flash_meshes.clear()
	rig.lod_enabled = true


## Crowd bodies (the infected) draw as one skinned mesh: see SoldierRig.bake_skinned.
func _bake_body() -> bool:
	return false


## Meshes a subclass still changes after spawn (kept out of the merge).
func _merge_exclude() -> Array:
	return []


func _make_weapon(spec) -> Weapon:
	var w := Weapon.new()
	w.set_meta("spec", str(spec))   # what it was built from (set_loadout reuse)
	if spec is Array:
		w.setup(String(spec[0]), spec[1])
		if spec.size() > 2:
			# [id, attachments, skin, sticker placement, charm, part skins]
			w.apply_skin(String(spec[2]), spec[5] if spec.size() > 5 and spec[5] is Dictionary else {})
		if spec.size() > 3 and spec[3] is Dictionary:
			w.apply_sticker(spec[3])
		if spec.size() > 4:
			w.apply_charm(String(spec[4]))
	else:
		w.setup(String(spec))
	return w


## Replaces the whole inventory (used when the loadout changes). `reuse`: a gun
## whose spec hasn't changed is kept as it is (its ammo too) instead of rebuilt,
## so tweaking one attachment in the gunsmith doesn't rebuild the whole loadout.
func set_loadout(specs: Array, reuse: bool = false) -> void:
	var old := weapons.duplicate()
	var keep_index := weapon_index
	weapons.clear()
	for i in specs.size():
		var spec = specs[i]
		if reuse and i < old.size() and is_instance_valid(old[i]) and old[i].get_meta("spec", "") == str(spec):
			weapons.append(old[i])
			old[i] = null
		else:
			weapons.append(_make_weapon(spec))
	for w in old:
		if w != null and is_instance_valid(w):
			w.queue_free()
	weapon_index = keep_index if reuse and keep_index < weapons.size() else 0
	reload_timer = 0.0
	switch_timer = 0.0
	_equip_current()


## The weapon in hand, or null for a body that carries none (an infected, a blast's unarmed source).
func current_weapon() -> Weapon:
	return weapons[weapon_index] if weapon_index >= 0 and weapon_index < weapons.size() else null


func _equip_current() -> void:
	var others: Array = []
	for i in weapons.size():
		if i != weapon_index:
			others.append(weapons[i])
	rig.set_weapon(current_weapon(), others)


# ------------------------------------------------------------------ movement

func move_with(desired: Vector3, delta: float) -> void:
	var hv := Vector3(velocity.x, 0, velocity.z)
	var rate := accel if desired.length() > hv.length() else decel
	if not is_on_floor():
		rate *= 0.3   # limited air control
	hv = hv.move_toward(desired, rate * delta)
	if _knock_t > 0.0:
		# shoved: slide back along the knock, losing speed quickly
		_knock_t -= delta
		hv = _knock
		_knock = _knock.move_toward(Vector3.ZERO, 20.0 * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	if is_on_floor():
		air_time = 0.0
		velocity.y = -0.1
	else:
		air_time += delta
		velocity.y -= GRAVITY * delta
	# coyote time: a jump still counts a moment after running off an edge
	if jump_request > 0.0 and air_time < COYOTE_TIME:
		velocity.y = jump_request
		air_time = COYOTE_TIME
	jump_request = 0.0
	_step_up(delta)
	move_and_slide()
	_unperch(delta)


## A body hung up off the ground on edges (a planter rim against a trunk, the top of a railing) is held by surfaces
## too steep to count as floor, so it can neither fall nor jump. After a moment it is pushed off them, away from the
## upward-facing contacts, and the perch counts as ground for a jump.
func _unperch(delta: float) -> void:
	# judged by how the body really moved, not by its velocity, which gravity keeps growing while it is held
	if is_on_floor() or get_slide_collision_count() == 0 or get_real_velocity().length() > 0.6:
		_perch_t = 0.0
		return
	_perch_t += delta
	velocity.y = maxf(velocity.y, -2.0)   # held up: no fall speed builds up to slam down with later
	if _perch_t < 0.15:
		return
	var push := Vector3.ZERO
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		if n.y > 0.05:
			push += Vector3(n.x, 0.0, n.z)
	if push.length() > 0.01:
		push = push.normalized() * 2.5
		velocity.x = push.x
		velocity.z = push.z
	air_time = 0.0


## Stair stepping. A capsule meets the edge of a step at a steep angle, which move_and_slide() treats as a wall,
## so on the ground a step up to STEP_HEIGHT is climbed here: the move is swept ahead; if it is blocked by a steep
## face, the body is swept up, forward and back down, and when that lands on walkable floor the body is lifted to
## it (move_and_slide() then carries it on over the step). Every sweep is a real collision test, so this can never
## lift a body through a ceiling or onto something it does not fit on.
func _step_up(delta: float) -> void:
	if (not is_on_floor() and air_time > COYOTE_TIME) or velocity.y > 0.5:
		return
	var h := Vector3(velocity.x, 0.0, velocity.z) * delta
	if h.length() < 0.0005:
		return
	var ahead := h.normalized() * maxf(h.length(), 0.06)   # look a little ahead: catch the step before it stops us
	var xf := global_transform
	# swept from just above the floor, so the floor under us (a ramp, a sloped stair) is not taken for the obstacle
	var skim := Vector3.UP * 0.04
	if test_move(xf, skim):
		return
	var hit := KinematicCollision3D.new()
	if not test_move(xf.translated(skim), ahead, hit) or hit.get_normal().y > 0.7:
		return   # nothing in the way, or a slope the floor already handles
	if hit.get_collider() is CharacterBody3D:
		return   # another body, never a step (a crowd pressing in would test every tick)
	var rise := Vector3.UP * STEP_HEIGHT
	var ceiling := KinematicCollision3D.new()
	if test_move(xf, rise, ceiling):
		rise = ceiling.get_travel()   # low ceiling: only as high as it allows
	if rise.y < 0.04:
		return
	var raised := xf.translated(rise)
	# land a body-radius past the edge, on the step's flat top (just past it the base would sit on the corner)
	var onto := ahead.normalized() * (ahead.length() + _shape.radius * 0.6)
	if test_move(raised, onto):
		return   # still blocked up there: a wall, not a step
	var down := KinematicCollision3D.new()
	if not test_move(raised.translated(onto), -rise - Vector3(0, 0.02, 0), down) or down.get_normal().y < 0.7:
		return   # no floor to stand on past it
	var top := raised.origin.y + down.get_travel().y
	if top - xf.origin.y > 0.02:
		global_position.y = top


func set_crouch(c: bool) -> void:
	if c == crouching:
		return
	if not c and not _headroom():
		return   # standing up here would push the head into the ceiling: stay crouched
	crouching = c
	_shape.height = CROUCH_HEIGHT if c else STAND_HEIGHT
	_col.position.y = _shape.height * 0.5


## Room above a crouched body to stand up.
func _headroom() -> bool:
	return not test_move(global_transform, Vector3.UP * (STAND_HEIGHT - CROUCH_HEIGHT + 0.02))


func chest_height() -> float:
	return lerpf(1.3, 0.82, rig.crouch_amt)


func head_height() -> float:
	return lerpf(1.62, 1.05, rig.crouch_amt)


## Hit zone test used by apply_damage (creatures override it).
func is_head_hit(hit_pos: Vector3) -> bool:
	return hit_pos.y - global_position.y > head_height() - 0.14


func peek_offset() -> Vector3:
	return _peek_off


func get_fire_origin() -> Vector3:
	return global_position + _peek_off + Vector3(0, lerpf(1.42, 0.98, rig.crouch_amt), 0)


func _sync_rig() -> void:
	rig.move_velocity = velocity
	rig.aim_yaw = aim_yaw
	rig.crouch_target = 1.0 if crouching else 0.0
	rig.aim_target = 1.0 if (aiming and not sprinting) else 0.0
	rig.sprint_target = 1.0 if sprinting else 0.0
	rig.air_target = 1.0 if (velocity.y > 1.0 or air_time > 0.15) and not is_on_floor() else 0.0
	if not weapons.is_empty():
		rig.ads_speed = float(current_weapon().stats.ads_speed)


# ------------------------------------------------------------------ combat

func can_act() -> bool:
	return not is_dead and reload_timer <= 0.0 and switch_timer <= 0.0 and throwing <= 0.0


func get_spread() -> float:
	var s := current_weapon().stats
	var base := lerpf(float(s.spread_hip), float(s.spread_aim), rig.aim_amt)
	var hv := Vector2(velocity.x, velocity.z).length()
	base += float(s.spread_move) * _move_spread(hv)
	if crouching:
		base *= 0.7
	return base


## How much of the weapon's moving spread applies at horizontal speed `hv`.
func _move_spread(hv: float) -> float:
	return clampf(hv / 4.5, 0.0, 1.5)


func current_spread() -> float:
	return get_spread() + current_weapon().bloom


func try_fire(target: Vector3) -> bool:
	if not can_act() or sprinting:
		return false
	var w := current_weapon()
	if w.ammo <= 0:
		if w.cooldown <= 0.0:
			w.cooldown = 0.3
			Sfx.play(self, "dry", w.muzzle.global_position, -6.0)
			start_reload()
		return false
	if not w.ready_to_fire():
		return false
	var result := w.fire(self, get_fire_origin(), target, get_spread())
	if w.is_melee():
		rig.play_slash(60.0 / float(w.stats.rpm))
		var heavy: bool = result.killed or result.backstab
		if result.hit != null:
			rig.slash_impact(heavy)
		_slash_trail(result.hit != null, heavy)
	else:
		rig.add_recoil(float(w.stats.recoil) * (float(w.stats.recoil_crouch) if crouching else 1.0))
	fired.emit(self, w, result)
	if Net.active and Net.sync:
		Net.sync.send_event(self, "shot", [result.ends])
	return true


## Another peer's shot: tracers, impacts, flash and sound only.
func net_shot(ends: Array) -> void:
	if weapons.is_empty() or is_dead:
		return
	var w := current_weapon()
	w.fire_fx(ends)
	if w.is_melee():
		rig.play_slash(60.0 / float(w.stats.rpm))
		_slash_trail(false, false)
	else:
		rig.add_recoil(float(w.stats.recoil) * (float(w.stats.recoil_crouch) if crouching else 1.0))


## A pale arc where the blade swept, so a slash reads in top-down view too.
func _slash_trail(hit: bool, heavy: bool) -> void:
	var fwd := Vector3(-sin(aim_yaw), 0, -cos(aim_yaw))
	FX.slash_trail(self, global_position + Vector3.UP * chest_height(), fwd, rig.slash_arc(), hit, heavy)


func start_reload() -> void:
	if not can_act():
		return
	var w := current_weapon()
	if w.ammo >= int(w.stats.mag) or w.reserve <= 0:
		return
	reload_tactical = w.ammo > 0
	reload_duration = float(w.stats.reload) if reload_tactical else float(w.stats.reload_empty)
	if bool(w.stats.get("dual", false)):
		# taped dual mag: every second reload just flips to the other magazine
		if w.dual_flip:
			reload_duration *= 0.45
		w.dual_flip = not w.dual_flip
	reload_timer = reload_duration
	rig.play_reload(reload_duration, not reload_tactical)
	if Net.active and Net.sync:
		Net.sync.send_event(self, "reload", [reload_duration, not reload_tactical])


func switch_to(i: int) -> void:
	if i == weapon_index or i < 0 or i >= weapons.size() or is_dead or switch_timer > 0.0 or throwing > 0.0:
		return
	_cancel_reload()   # switching weapons drops a reload in progress (the magazine is not refilled)
	_switch_target = i
	_switch_swapped = false
	switch_timer = SWITCH_TIME
	rig.play_switch(SWITCH_TIME)
	Sfx.play(self, "switch", global_position + Vector3.UP, -10.0)
	if Net.active and Net.sync:
		Net.sync.send_event(self, "switch", [i])


func net_switch(i: int) -> void:
	if i < 0 or i >= weapons.size():
		return
	_cancel_reload()
	_switch_target = i
	_switch_swapped = false
	switch_timer = SWITCH_TIME
	rig.play_switch(SWITCH_TIME)
	Sfx.play(self, "switch", global_position + Vector3.UP, -10.0)


## Stops a reload part-way: no ammo is added and the hands let go of the magazine.
func _cancel_reload() -> void:
	if reload_timer <= 0.0:
		return
	reload_timer = 0.0
	rig.cancel_reload()


func _tick_actions(delta: float) -> void:
	throwing = maxf(throwing - delta, 0.0)
	launcher_cd = maxf(launcher_cd - delta, 0.0)
	since_damage += delta
	if reload_timer > 0.0:
		reload_timer -= delta
		if reload_timer <= 0.0:
			current_weapon().finish_reload(reload_tactical)
	if switch_timer > 0.0:
		switch_timer -= delta
		if not _switch_swapped and switch_timer <= SWITCH_TIME * 0.5:
			_switch_swapped = true
			weapon_index = _switch_target
			_equip_current()


## Lobs a frag grenade so it lands near `target`.
func throw_grenade(target: Vector3, kind: String = "frag") -> bool:
	if not can_act():
		return false
	if kind == "flash":
		if flashbangs <= 0:
			return false
		flashbangs -= 1
	elif kind == "decoy":
		pass   # a pebble: the player's cooldown limits it (player.gd throw_decoy)
	else:
		if grenades <= 0:
			return false
		grenades -= 1
	_throw_kind = kind
	throwing = 0.7
	_throw_target = target
	rig.play_throw(0.7)
	Sfx.play(self, "pin", global_position + Vector3.UP * 1.3, -6.0)
	if Net.active and Net.sync:
		Net.sync.send_event(self, "throw")
	return true


## Fires the current weapon's GP-25 toward `target`: a 40 mm round from its
## muzzle on a flat arc, exploding where it hits. False when it cannot fire.
func fire_launcher(target: Vector3) -> bool:
	var w = current_weapon() if has_method("current_weapon") else null
	if w == null or w.launcher == null or not can_act() or launcher_rounds <= 0 or launcher_cd > 0.0:
		return false
	launcher_rounds -= 1
	launcher_cd = LAUNCHER_RELOAD
	var p0: Vector3 = w.launcher.global_position
	var dir := (target - p0).normalized()
	if dir.length() < 0.5:
		dir = -w.global_transform.basis.z
	var g := Grenade.new()
	g.thrower = self
	g.kind = "vog"
	get_tree().current_scene.add_child(g)
	g.global_position = p0 + dir * 0.05
	# a little loft so it carries like a 40 mm round, not a bullet
	g.linear_velocity = dir * LAUNCHER_SPEED + Vector3.UP * 1.2
	g.reset_physics_interpolation()
	Sfx.play(self, "shot_shotgun", p0, -2.0, 0.1)
	FX.muzzle_flash(w.launcher, 1.4)
	if rig != null:
		rig.add_recoil(1.6)
	if Net.active and Net.sync:
		Net.sync.send_event(self, "grenade", [g.global_position, g.linear_velocity, Vector3.ZERO, "vog"])
	return true


func _on_throw_release() -> void:
	if is_dead or not is_inside_tree() or puppet:
		return   # a puppet's grenade arrives as its own network event
	var g := Grenade.new()
	g.thrower = self
	g.kind = _throw_kind
	get_tree().current_scene.add_child(g)
	var p0: Vector3 = rig.hands[1].global_position
	g.global_position = p0
	var to := _throw_target - p0
	var t := clampf(Vector2(to.x, to.z).length() / 13.0, 0.45, 1.3)
	var v := to / t
	v.y = (to.y + 0.5 * 9.8 * t * t) / t
	g.linear_velocity = v
	g.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))
	g.reset_physics_interpolation()
	if Net.active and Net.sync:
		Net.sync.send_event(self, "grenade", [p0, g.linear_velocity, g.angular_velocity, _throw_kind])


func _on_footstep(pos: Vector3, intensity: float) -> void:
	var vol := lerpf(-31.0, -20.0, intensity) - (6.0 if crouching else 0.0)
	if Water.wading(pos):
		Sfx.play_foley(self, "splash_step", pos, vol + 5.0, 0.2)
		FX.water_splash(self, Vector3(pos.x, Water.surface_y, pos.z), intensity)
		return
	Sfx.play_foley(self, "footstep", pos, vol, 0.25)


## Shoves this body: `v` is the launch velocity (y lifts it off its feet).
func apply_knockback(v: Vector3, stun: float = 0.5) -> void:
	if is_dead:
		return
	_knock = Vector3(v.x, 0, v.z)
	_knock_t = stun
	if v.y > 0.0:
		jump_request = v.y
		air_time = 0.0
	rig.hit_react(v.normalized(), 70.0)


## A melee kick: damage plus knockback, each applied by whoever owns this body.
## The shove goes first so a lethal kick still launches the body (dead bodies
## ignore knockback); a killing kick sends it further and higher.
func take_kick(amount: float, hit_pos: Vector3, dir: Vector3, attacker: Node, knock: Vector3) -> void:
	var lethal := Net.owns(self) and not is_dead and health - amount <= 0.0
	if Net.owns(self):
		apply_knockback(knock * (1.5 if lethal else 1.0) + (Vector3.UP * 2.5 if lethal else Vector3.ZERO), 0.9 if lethal else 0.5)
	elif Net.sync:
		Net.sync.send_knock(self, knock)
	apply_damage(amount, hit_pos, dir, attacker)


## Caught by a flashbang (see grenade.gd). Subclasses add the reaction.
func flashbang(seconds: float, _strength: float) -> void:
	blind_t = maxf(blind_t, seconds)


## Hit flash: every visible body mesh gets a brief white overlay.
static var _flash_mat: StandardMaterial3D
var _flash_meshes: Array = []
var _flash_id := 0


func flash_hit() -> void:
	if is_in_group("player"):
		return   # operators show hits through the HUD, not a body flash
	if _flash_mat == null:
		_flash_mat = StandardMaterial3D.new()
		_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_flash_mat.albedo_color = Color(1.0, 0.92, 0.85, 0.55)
	if _flash_meshes.is_empty() or not is_instance_valid(_flash_meshes[0]):
		_flash_meshes = find_children("*", "MeshInstance3D", true, false)
	for mi in _flash_meshes:
		if is_instance_valid(mi):
			(mi as MeshInstance3D).material_overlay = _flash_mat
	_flash_id += 1
	var id := _flash_id
	get_tree().create_timer(0.07, false).timeout.connect(func():
		if is_instance_valid(self) and id == _flash_id:
			_clear_flash())


func _clear_flash() -> void:
	for mi in _flash_meshes:
		if is_instance_valid(mi):
			(mi as MeshInstance3D).material_overlay = null


## Whether a hit from `attacker` would be applied at all (not dead, not a teammate). Weapons ask this
## first so a refused hit is not counted as a hit (accuracy, hit marker, grade).
func can_be_damaged_by(attacker: Node) -> bool:
	if is_dead:
		return false
	return attacker == null or attacker == self or attacker.get("team") != team


## Called by hitscan weapons. Returns true on a headshot.
func apply_damage(amount: float, hit_pos: Vector3, dir: Vector3, attacker: Node) -> bool:
	if not can_be_damaged_by(attacker):
		return false
	var headshot := is_head_hit(hit_pos)
	if not Net.owns(self):
		# another peer simulates this body: show the hit here, let its owner apply it
		FX.blood(self, hit_pos, dir)
		Sfx.play(self, "hit", hit_pos, -4.0)
		rig.hit_react(dir, amount * (2.5 if headshot else 1.0))
		flash_hit()
		if Net.sync:
			Net.sync.send_damage(self, amount, hit_pos, dir, attacker)
		return headshot
	var helmet_saved := false
	if headshot:
		if helmet_on and not _round_pierces(attacker):
			# the helmet takes the round and flies off; this hit can't kill
			helmet_saved = true
			headshot = false
			amount *= HELMET_STOP
			knock_off_helmet(dir)
		elif helmet_on:
			# armor-piercing / high-powered: straight through, one-shot kill
			amount = maxf(amount * 2.5, health + 1.0)
			knock_off_helmet(dir)
		else:
			amount *= 2.5
	if helmet_saved:
		amount = minf(amount, maxf(health - 1.0, 0.0))
	last_attacker_name = String(attacker.name) if is_instance_valid(attacker) else ""
	last_headshot = headshot
	health -= amount
	since_damage = 0.0
	FX.blood(self, hit_pos, dir)
	Sfx.play(self, "hit", hit_pos, -4.0)
	rig.hit_react(dir, amount)
	flash_hit()
	damaged.emit(self, amount, attacker)
	if health <= 0.0:
		die(dir)
	return headshot


## True when the attacker's current round goes through helmets (AP ammo, snipers).
func _round_pierces(attacker: Node) -> bool:
	if not is_instance_valid(attacker) or not attacker.has_method("current_weapon"):
		return false
	var ws = attacker.get("weapons")
	if ws == null or (ws as Array).is_empty():
		return false
	return bool(attacker.current_weapon().stats.get("pierce", false))


func knock_off_helmet(dir: Vector3) -> void:
	if not helmet_on:
		return
	helmet_on = false
	rig.drop_helmet(dir)
	Sfx.play(self, "helmet_ping", global_position + Vector3.UP * head_height(), 0.0, 0.1)
	FX.impact(self, global_position + Vector3.UP * (head_height() + 0.1), -dir)
	if Net.active and Net.sync and not puppet:
		Net.sync.send_event(self, "helmet", [dir])


## Floating name above the head.
func add_name_tag(text: String) -> void:
	if name_tag == null:
		name_tag = Label3D.new()
		name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		name_tag.fixed_size = true
		name_tag.pixel_size = 0.0011
		name_tag.font_size = 22
		name_tag.outline_size = 6
		name_tag.position = Vector3(0, 2.15, 0)
		name_tag.font = preload("res://scripts/ui/retro.gd").bold()
		add_child(name_tag)
	name_tag.text = text


## Shows whose side this fighter is on, from the local operator's view. The
## name tag turns blue (teammate: shows through walls) or red (opponent: only
## in plain sight); `bands` (team modes) also puts an armband of that colour
## on each upper arm, so sides read on the body too.
func set_side(friendly: bool, bands: bool) -> void:
	_side = [friendly, bands]
	var col := ALLY_COLOR if friendly else FOE_COLOR
	if name_tag != null:
		name_tag.modulate = col
		name_tag.no_depth_test = friendly
	for b in _team_bands:
		if is_instance_valid(b):
			b.queue_free()
	_team_bands.clear()
	if not bands or rig == null:
		return
	var mat := preload("res://scripts/core/materials.gd").emissive("team_band_%s" % ("ally" if friendly else "foe"), col, 0.8)
	for sh in rig.shoulders:
		var mi := MeshInstance3D.new()
		mi.mesh = preload("res://scripts/core/mesh_lib.gd").cylinder(0.074, 0.071, 0.05, 14)
		mi.material_override = mat
		mi.position = Vector3(0, -0.085, 0)
		(sh as Node3D).add_child(mi)
		_team_bands.append(mi)


func die(dir: Vector3) -> void:
	if is_dead:
		return
	is_dead = true
	if name_tag != null:
		name_tag.visible = false
	health = 0.0
	reload_timer = 0.0
	switch_timer = 0.0
	collision_layer = 0
	collision_mask = Layers.WORLD
	velocity = Vector3.ZERO
	rig.play_death(dir)
	var fall := Vector3(dir.x, 0, dir.z).normalized()
	if not has_meta("knocked_out"):   # choked out: no wound, no blood
		get_tree().create_timer(0.9).timeout.connect(func():
			if is_inside_tree():
				FX.blood_pool(self, global_position + fall * 1.0))
	if Net.active and Net.sync and not puppet:
		Net.sync.send_event(self, "die", [dir, last_attacker_name, last_headshot])
	died.emit(self)


## The owning peer reported this body's death.
func net_die(dir: Vector3, killer: String, headshot: bool) -> void:
	if is_dead:
		return
	last_attacker_name = killer
	last_headshot = headshot
	die(dir)
	var m = get_tree().current_scene
	if m != null and m.has_method("on_net_kill"):
		m.on_net_kill(self, killer, headshot)


## Snapshot target for a puppet (position, velocity, facing).
func _net_set(pos: Vector3, vel: Vector3, yaw: float) -> void:
	if not _net_has:
		_net_has = true
		global_position = pos
		aim_yaw = yaw
		reset_physics_interpolation()
	_net_pos = pos
	_net_vel = vel
	_net_yaw = yaw
	_net_age = 0.0


## Smoothly follows the latest snapshot, extrapolating briefly with its velocity.
func _puppet_move(delta: float) -> void:
	if not _net_has:
		return
	_net_age += delta
	var target := _net_pos + _net_vel * minf(_net_age, 0.2)
	if global_position.distance_to(target) > 4.0:
		global_position = target
		reset_physics_interpolation()
	else:
		global_position = global_position.lerp(target, 1.0 - exp(-14.0 * delta))
	velocity = _net_vel
	aim_yaw = lerp_angle(aim_yaw, _net_yaw, 1.0 - exp(-16.0 * delta))
