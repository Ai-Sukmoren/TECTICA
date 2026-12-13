extends Camera3D
## The title stays on the live operator. A shallow, continuous arc keeps
## the face and both hands between the menu panels even on long idles.

const SHOT_TIME := 9.0
const FADE := 0.6

var shots: Array = []        # [from, to, look_from, look_to]
var shot := 0
var t := 0.0
## 0..1 black overlay strength for the cut (the HUD draws it).
var fade := 1.0
## The operator on the title screen: the world is paused, so its body is told
## to keep animating (breathing, weapon held ready) and slowly looks around.
var _rig: Node
var _base_yaw := 0.0
var _idle_t := 0.0
## Everyone else standing in the world (guards, infected): [rig, base yaw, phase].
var _extras: Array = []
## The operator follows the armory / loadout / gunsmith live: what it wears and
## carries is re-checked a few times a second and rebuilt when it changes.
var _main: Node
var _look_sig := ""
var _look_t := 0.0


func setup(main: Node) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	fov = 32.0
	var p: Vector3 = main.player.global_position
	var yaw: float = main.player.aim_yaw
	_main = main
	_rig = main.player.rig
	_base_yaw = yaw
	_shown_specs = main.player.own_specs()
	_look_sig = ""   # first tick syncs anything the title screen changed already
	if _rig != null:
		_rig.process_mode = Node.PROCESS_MODE_ALWAYS
		_rig.title_idle = true
	for e in main.enemies:
		if is_instance_valid(e) and not e.is_dead and e.get("rig") != null:
			e.rig.process_mode = Node.PROCESS_MODE_ALWAYS
			_extras.append([e.rig, float(e.rig.aim_yaw), randf() * TAU])
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(-fwd.z, 0, fwd.x)
	var chest := p + Vector3.UP * 1.17
	var a := chest + fwd * 2.66 + right * 0.16 + Vector3.UP * 0.16
	var b := chest + fwd * 2.63 - right * 0.12 + Vector3.UP * 0.12
	shots.append([a, b, chest, chest])
	shots.append([b, a, chest, chest])
	# Title-only soft fill. The camera and this light are freed on deploy.
	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.94, 0.84)
	fill.light_energy = 3.8
	fill.omni_range = 3.2
	fill.position = Vector3(-0.68, 0.72, -1.28)
	add_child(fill)
	var edge := OmniLight3D.new()
	edge.light_color = Color(0.71, 0.84, 1.0)
	edge.light_energy = 2.1
	edge.omni_range = 1.75
	edge.position = Vector3(0.66, 0.54, -3.10)
	add_child(edge)
	shot = 0
	t = 0.0
	_apply(0.0)
	make_current()


## Hand the operator back to the game (called on deploy).
func release() -> void:
	if is_instance_valid(_rig):
		_rig.title_idle = false
		_rig.process_mode = Node.PROCESS_MODE_INHERIT
		_rig.aim_yaw = _base_yaw
	for x in _extras:
		if is_instance_valid(x[0]):
			x[0].process_mode = Node.PROCESS_MODE_INHERIT
			x[0].aim_yaw = float(x[1])
	_extras.clear()


## What the operator would deploy with: weapons (attachments, skins,
## stickers, charms) and outfit.
func _deploy_specs() -> Array:
	var d = _main.get("director")
	if d != null and d.get("shop") != null:
		return d.shop.specs()
	return preload("res://scripts/core/loadout.gd").weapon_list()


func _signature() -> String:
	if _main == null or not is_instance_valid(_main.player):
		return ""
	return var_to_str(_deploy_specs()) + "|" + preload("res://scripts/skins/collection.gd").outfit


func _refresh_look() -> void:
	var sig := _signature()
	if sig == _look_sig or sig == "":
		return
	_look_sig = sig
	var p = _main.player
	var specs := _deploy_specs()
	if var_to_str(specs) != var_to_str(_shown_specs):
		_shown_specs = specs
		p.preview_loadout(specs)
	var fit: String = preload("res://scripts/skins/collection.gd").outfit
	if fit != String(p.outfit):
		p.set_outfit(fit)
	_rig = p.rig
	_rig.title_idle = true
	_rig.process_mode = Node.PROCESS_MODE_ALWAYS
	_rig.aim_yaw = _base_yaw


var _shown_specs: Array = []


func _process(delta: float) -> void:
	t += delta
	_idle_t += delta
	_look_t -= delta
	if _look_t <= 0.0:
		_look_t = 0.25
		_refresh_look()
	if is_instance_valid(_rig):
		# an unhurried scan left and right, with a second slower drift on top
		_rig.aim_yaw = _base_yaw - 0.065 + sin(_idle_t * 0.45) * 0.095 + sin(_idle_t * 0.17 + 1.3) * 0.036
	for x in _extras:
		if is_instance_valid(x[0]):
			# guards scan their sector; each on its own rhythm
			var ph: float = x[2]
			x[0].aim_yaw = float(x[1]) + sin(_idle_t * 0.32 + ph) * 0.5 + sin(_idle_t * 0.11 + ph * 2.0) * 0.25
	if t >= SHOT_TIME:
		t = 0.0
		shot = (shot + 1) % shots.size()
	fade = clampf(1.0 - _idle_t / FADE, 0.0, 1.0)
	_apply(t / SHOT_TIME)


func _apply(u: float) -> void:
	if shots.is_empty():
		return
	var s: Array = shots[shot]
	var e := u * u * (3.0 - 2.0 * u)
	var pos: Vector3 = (s[0] as Vector3).lerp(s[1], e)
	var look: Vector3 = (s[2] as Vector3).lerp(s[3], e)
	if pos.distance_to(look) < 0.05:
		return
	global_position = pos
	look_at(look, Vector3.UP)
	# Desktop has panels on both sides, touch has a wide left panel.
	var d := pos.distance_to(look)
	var offset := 0.275 if _main.hud.touch != null else -0.005
	look_at(look - global_transform.basis.x * d * offset, Vector3.UP)
