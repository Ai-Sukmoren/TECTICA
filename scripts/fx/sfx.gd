extends RefCounted
## What every event in the game sounds like. Callers name the event; this table says which cue of the soundbank it is,
## on which bus, in which lane (scripts/audio/mix.gd) and at what level.
## The cues are built by tools/audio/build_soundbank.py; where they come from is in soundbank/CREDITS.md.
const Mix = preload("res://scripts/audio/mix.gd")

## event: [cue, bus, lane, trim dB]. Lane "hands" becomes "remote_hands" for anyone but the local player. In a cue,
## {gun} is the class of the weapon in hand, {kind} the creature, {ground} what it lands on.
const EVENTS := {
	# hands and equipment
	"mag_out": ["mag_out_{gun}", "Foley", "hands", 1.5], "mag_in": ["mag_in_{gun}", "Foley", "hands", 1.5],
	"bolt": ["bolt_{gun}", "Foley", "hands", 1.5], "bolt_open": ["bolt_open", "Foley", "hands", 1.5],
	"bolt_close": ["bolt_close", "Foley", "hands", 1.5], "dry": ["dry", "Foley", "hands", 4.5],
	"switch": ["switch", "Foley", "hands", 1.5], "equip": ["equip", "Foley", "hands", 1.5], "pin": ["pin", "Foley", "hands", -0.5],
	"casing": ["casing_{ground}", "Foley", "field", 1.0], "mag_drop": ["mag_drop", "Foley", "field", 4.0],
	"bounce": ["bounce", "SFX", "field", -3.0], "launcher": ["launcher", "SFX", "field", 3.0],
	# movement
	"splash_step": ["splash_step", "Foley", "steps", 6.0], "gear": ["gear", "Foley", "steps", 2.0],
	"climb": ["climb", "Foley", "steps", 2.0], "land": ["land_{ground}", "Foley", "steps", 2.0], "stomp": ["stomp", "Foley", "steps", 4.0],
	# hits and damage
	"strike_stone": ["strike_stone", "SFX", "field", 1.0], "strike_metal": ["strike_metal", "SFX", "field", 0.0],
	"strike_wood": ["strike_wood", "SFX", "field", 1.0], "strike_dirt": ["strike_dirt", "SFX", "field", 1.0],
	"ricochet": ["ricochet", "SFX", "field", -1.0], "pass": ["pass", "Foley", "alert_pass", 4.0],
	"hit": ["hit", "SFX", "field", -0.5], "helmet_ping": ["helmet_ping", "SFX", "field", 0.0], "knife_hit": ["knife_hit", "SFX", "field", 0.0],
	"swipe": ["swipe", "SFX", "field", -1.5], "knife_swing": ["knife_combat", "SFX", "field", -0.5],
	"break_wood": ["break_wood", "SFX", "field", -1.0], "break_sand": ["break_sand", "SFX", "field", -1.0], "break_hard": ["break_hard", "SFX", "field", -1.0],
	"explosion": ["explosion", "SFX", "field", -1.0], "flashbang": ["flashbang", "SFX", "field", -5.0],
	"heartbeat": ["heartbeat", "Foley", "alert_heartbeat", 0.0], "tinnitus": ["tinnitus", "UI", "alert_tinnitus", 0.0],
	# voices
	"groan": ["call_{kind}", "Voice", "calls", 2.5], "bite": ["bite_{kind}", "Voice", "calls", -3.0],
	"die": ["die_small", "Voice", "calls", -1.5], "die_big": ["die_big", "Voice", "calls", -0.5], "grunt": ["grunt", "Voice", "calls", -2.5],
	"squelch": ["squelch", "Voice", "alert_guard", 0.0],
	# interface
	"focus": ["focus", "UI", "ui", 4.0], "accept": ["accept", "UI", "ui", 5.0], "back": ["back", "UI", "ui", 5.0],
	"deny": ["deny", "UI", "ui", 4.0], "buy": ["buy", "UI", "ui", 5.0], "pickup": ["pickup", "UI", "ui", 5.0],
	"hitmarker": ["hitmarker", "UI", "alert_hitmarker", 3.0], "kill": ["kill", "UI", "alert_kill", 3.0], "headshot": ["headshot", "UI", "alert_headshot", 4.0],
	"warning": ["warning", "UI", "alert_warning", 1.0], "clear": ["clear", "UI", "alert_clear", 1.0],
	"card_flip": ["card_flip", "UI", "ui", 3.0], "pack_tear": ["pack_tear", "UI", "ui", 4.0], "pack_riser": ["pack_riser", "UI", "ui", 6.0],
	"pack_burst": ["pack_burst", "UI", "ui", 2.0], "focus_in": ["focus_in", "UI", "ui", 1.0], "focus_out": ["focus_out", "UI", "ui", 1.0],
	"reveal_0": ["reveal_0", "UI", "ui", 4.0], "reveal_1": ["reveal_1", "UI", "ui", 4.0], "reveal_2": ["reveal_2", "UI", "ui", 4.0],
	"reveal_3": ["reveal_3", "UI", "ui", 4.0], "reveal_4": ["reveal_4", "UI", "ui", 2.0], "reveal_5": ["reveal_5", "UI", "ui", 2.0],
}
## The gun heard when a scripted shot names only a family, and how big an echo that family leaves.
const FAMILIES := {
	"shot_pistol": ["g17", "light"], "shot_smg": ["mgp7", "light"], "shot_rifle": ["hk33", "mid"], "shot_ak": ["akm", "mid"],
	"shot_loud": ["scar_h", "heavy"], "shot_sniper": ["mosin", "heavy"], "shot_lever": ["marlin", "heavy"], "shot_suppressed": ["as_val", ""],
}
const SHOT_TRIM := -1.5
const SOFT_TRIM := -3.0
const TAIL_TRIM := 2.0
const FAR_TRIM := 3.0
const FAR := 38.0          # beyond this a shot is only its report rolling in
const STEP_TRIM := 9.0
const LOUDEST := 5.0       # no caller pushes a world sound past this


static func play(ctx: Node, sound: String, pos: Vector3, volume_db: float = 0.0, pitch_var: float = 0.07) -> void:
	if not _ready_for(ctx):
		return
	if FAMILIES.has(sound):
		_shot(ctx, sound, pos, volume_db)
		return
	var e: Array = EVENTS.get(sound, [])
	if e.is_empty():
		return
	var cue := _cue(ctx, sound, String(e[0]), pos)
	var lane := String(e[2])
	if lane == "hands" and not _own(ctx):
		lane = "remote_hands"
	elif lane == "steps" and _own(ctx):
		lane = "own_step"
	elif sound in ["knife_swing", "launcher", "swipe"] and _own(ctx):
		lane = "local"
	elif lane == "calls" and ctx.get("kind") == "boss":
		lane = "alert_boss"
		volume_db -= 6.5   # it calls at up to +7: always above the horde, never above the guns
	if sound == "explosion" and pos.distance_to(Mix.ear(ctx.get_tree().current_scene)) > FAR:
		cue = "explosion_far"
	Mix.emit(ctx, Mix.take(cue), cue, pos, minf(volume_db + float(e[3]), LOUDEST), pitch_var, String(e[1]), lane, true)
	if sound in ["strike_stone", "strike_metal"] and Mix.rng.randf() < 0.14:
		play(ctx, "ricochet", pos, volume_db)


## Menu sounds and confirms: in the head, dry, wherever the camera is.
static func play_ui(ctx: Node, sound: String, volume_db: float = 0.0, pitch_var: float = 0.0) -> void:
	if not _ready_for(ctx) or not EVENTS.has(sound):
		return
	var e: Array = EVENTS[sound]
	var lane := String(e[2]) if e[1] == "UI" else "ui"
	Mix.emit(ctx, Mix.take(e[0]), sound, Vector3.ZERO, volume_db + float(e[3]), pitch_var, "UI", lane, false)


## One footfall: the ground, then (moving fast) the kit on the body. `intensity` 0..1 is the pace.
static func step(ctx: Node, pos: Vector3, volume_db: float, intensity: float, heavy := false) -> void:
	if not _ready_for(ctx) or pos.distance_to(Mix.ear(ctx.get_tree().current_scene)) > Mix.RANGE.steps:
		return
	var lane := "own_step" if _own(ctx) else "steps"
	var cue := ("run_" if intensity > 0.6 else "walk_") + Mix.surface(ctx, pos)
	Mix.emit(ctx, Mix.take(cue), cue, pos, volume_db + STEP_TRIM, 0.06, "Foley", lane, true)
	if heavy:
		play(ctx, "stomp", pos, volume_db)
	elif intensity > 0.6 and ctx.get("kind") == null:
		play(ctx, "gear", pos + Vector3.UP, volume_db, 0.1)


static func _shot(ctx: Node, family: String, pos: Vector3, volume_db: float) -> void:
	var scene := ctx.get_tree().current_scene
	var id = ctx.get("id")   # the weapon itself, when it is one that fires
	var gun: String = id if id is String and (Mix.has(id) or Mix.has(id + "_soft")) else String(FAMILIES[family][0])
	var own := _own(ctx)
	var in_head: bool = own and scene.player.first_person
	var lane := "local" if own else "field"
	if family == "shot_suppressed":
		Mix.emit(ctx, Mix.take(gun + "_soft"), gun + "_soft", pos, volume_db + SOFT_TRIM, 0.03, "SFX", lane, not in_head)
		return
	var size := String(FAMILIES[_base_family(gun, family)][1])
	if pos.distance_to(Mix.ear(scene)) > FAR:
		Mix.emit(ctx, Mix.take("far_" + size), "far_" + size, pos, volume_db + FAR_TRIM, 0.05, "SFX", lane, true)
		return
	Mix.emit(ctx, Mix.take(gun), gun, pos, volume_db + SHOT_TRIM, 0.03, "SFX", lane, not in_head)
	var tail := "tail_%s_%s" % [size, Mix.space(ctx, pos)]
	Mix.emit(ctx, Mix.take(tail), tail, pos, volume_db + TAIL_TRIM, 0.04, "SFX", "tail", not own)


## Some guns share a family sound in the data but not a calibre; everything else keeps its family.
static func _base_family(gun: String, family: String) -> String:
	return "shot_loud" if gun == "mcx_spear" else family


static func _cue(ctx: Node, sound: String, cue: String, pos: Vector3) -> String:
	if sound == "knife_swing" and ctx.get("id") is String and Mix.has(ctx.id):
		return ctx.id
	if cue.contains("{gun}"):
		return cue.format({"gun": _gun_class(ctx)})
	if cue.contains("{kind}"):
		var kind = ctx.get("kind")
		return cue.format({"kind": kind if kind is String and Mix.has("call_" + kind) else "walker"})
	if cue.contains("{ground}"):
		var ground := Mix.surface(ctx, pos)
		if sound == "casing":
			ground = "soft" if ground in ["dirt", "carpet"] else "hard"
		return cue.format({"ground": ground})
	return cue


## pistol, smg, rifle, heavy or bolt: how the gun in hand (or the gun itself) handles.
static func _gun_class(ctx: Node) -> String:
	var w = ctx.get("weapon")
	if w == null or not w is Node or not w.has_method("is_pistol"):
		return "rifle"
	if w.is_pistol():
		return "pistol"
	if String(w.stats.cycle) != "":
		return "bolt"
	match String(load("res://scripts/weapons/weapon_data.gd").WEAPONS[w.id].sound):
		"shot_smg":
			return "smg"
		"shot_loud", "shot_ak":
			return "heavy"
	return "rifle"


static func _ready_for(ctx: Node) -> bool:
	return is_instance_valid(ctx) and ctx.is_inside_tree() and ctx.get_tree().current_scene != null


## The local player, or something he holds.
static func _own(ctx: Node) -> bool:
	var p = ctx.get_tree().current_scene.get("player")
	return is_instance_valid(p) and (ctx == p or p.is_ancestor_of(ctx))
