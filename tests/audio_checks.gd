extends "res://tests/previews/audio_review.gd"
## Run with --fixed-fps 60 -s res://tests/audio_checks.gd -- checks
const Mix = preload("res://scripts/audio/mix.gd")
const WData = preload("res://scripts/weapons/weapon_data.gd")
const FX = preload("res://scripts/fx/fx.gd")

func verify(condition: bool, msg: String):
	print("QA ", "PASS " if condition else "FAIL ", msg)
	if not condition: failures += 1

func checks():
	m.set_meta("audio_trace",[])
	var trace: Array = m.get_meta("audio_trace")
	for bus in ["Music","SFX","UI","Voice","Ambience"]:
		var key: String = bus.to_lower()+"_volume"
		var original: float = Settings.v[key]
		Settings.v[key] = 0.0
		Settings.apply()
		var index := AudioServer.get_bus_index(bus)
		var silence := AudioServer.is_bus_mute(index)
		Settings.v[key] = original
		Settings.apply()
		verify(silence and not AudioServer.is_bus_mute(index),bus+" slider")
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var wet := func(): return AudioServer.get_bus_effect(AudioServer.get_bus_index("SFX"), 0).wet
	var box = m.level.acoustic_rooms[0]
	p.global_position = box[0].affine_inverse().origin+Vector3.UP*0.12
	await frames(70)
	verify(Mix.room > 0.94 and Mix.surface(p,p.global_position)=="wood","cabin wet "+str(wet.call()))
	reset_player()
	await frames(70)
	verify(Mix.room < 0.05 and Mix.surface(p,p.global_position)=="dirt","past south edge wet "+str(wet.call()))
	verify(Mix.surface(p,m.level.lz_south)=="stone","concrete pad centre")
	verify(Mix.surface(p,m.level.bridge)=="wood","bridge deck")
	await burst(14)
	await frames(14)
	p.start_reload()
	await frames(ceili(60*p.reload_duration*0.32))
	var out := trace.any(func(e): return e[0].begins_with("mag_out"))
	p.switch_to(1)
	await frames(145)
	verify(out and not trace.any(func(e): return e[0].begins_with("mag_in")) and p.rig.reload_t<0.0,"cancel between animation markers "+str(trace.map(func(e):return e[0])))
	p.set_loadout([["hk33",{}],["g17",{}],["knife_combat",{}]])
	p.current_weapon().ammo = 0
	m.hud._open_shop()
	var rows: Array = m.hud._shop_rows_now()
	var refill := rows.find_custom(func(row): return row.id == "ammo")
	m.hud._shop_activate(refill)
	await frames(8)
	m.hud._shop_activate(refill)
	m.hud._close_shop()
	verify(trace.any(func(e):return e[0]=="buy") and trace.any(func(e):return e[0]=="deny"),"shop buy and reject")
	var total := 0
	for id in WData.WEAPONS:
		var cfg := WData.compute(id,{})
		var key: String = id + ("_soft" if cfg.sound=="shot_suppressed" else "")
		p.set_loadout([[id,{}]])
		await frames(2)
		trace.clear()
		p.current_weapon().fire_fx([])
		var ok := trace.any(func(e):return e[0]==key and e[1]=="local")
		if cfg.kind != "melee": ok = ok and Mix.has(id+"_soft")
		if ok: total += 1
		else: verify(false,"missing id "+id+" actual "+str(trace))
		await frames(3)
	verify(total==WData.WEAPONS.size(),"weapon replay "+str(total))
	p.set_loadout([["scar_h",{"muzzle":"suppressor"}]])
	trace.clear()
	p.current_weapon().fire_fx([])
	verify(trace.any(func(e):return e[0]=="scar_h_soft"),"suppressed route")
	Sound.play(p,"launcher",p.global_position)
	verify(trace.back()[0]=="launcher","launcher audio")
	p.set_first_person(false)
	await frames(4)
	p.current_weapon().fire_fx([])
	var lanes: Dictionary = m.get_meta("audio_lanes")
	verify(lanes.local.back().node is AudioStreamPlayer3D,"third person spatial")
	p.set_first_person(true)
	await frames(40)
	trace.clear()
	var head: Vector3 = p.global_position+Vector3.UP*p.head_height()
	for material in ["stone","metal","wood","dirt"]:
		FX.impact(p.current_weapon(),head+Vector3.FORWARD*4,Vector3.UP,material)
	FX.tracer(m,head+Vector3.LEFT*5+Vector3.FORWARD,head+Vector3.RIGHT*5+Vector3.FORWARD,false)
	verify(trace.filter(func(e): return e[0]!="ricochet").size()==5 and trace.back()[0]=="pass","four impacts and near miss")
	for i in 32:
		Mix.emit(m,Mix.take("strike_stone"),"far"+str(i),head+Vector3.RIGHT*(20+i),-8,0.05,"SFX","field",true)
	Mix.emit(m,Mix.take("land_stone"),"near",head,-9,0.0,"SFX","field",true)
	Mix.emit(m,Mix.take("land_stone"),"farther",head+Vector3.RIGHT*90,-9,0.0,"SFX","field",true)
	Sound.play_ui(m,"warning")
	Sound.play_ui(m,"hitmarker")
	verify(lanes.field.size()==16 and lanes.field.back().key=="near" and lanes.alert_warning.back().node.playing and lanes.alert_hitmarker.back().node.playing,"near replaces far and alerts survive saturation")
	for i in 60: p.current_weapon().fire_fx([])
	verify(lanes.local.size()<=6 and lanes.local.back().node.bus=="SFX" and lanes.tail.size()<=4,"repeated local effects")
	await frames(75)
	trace.clear()
	d.wave = 13
	d._begin_wave()
	d.to_spawn = 0
	d._boss_pending = false
	spawn_group(8)
	await frames(90)
	verify(d.active and trace.any(func(e):return e[1]=="alert_warning"),"wave warning")
	var heard := 0
	# Exercise one route at a time after the deliberate saturation test.
	for z in m.enemies: z._groan = 100.0
	await frames(110)
	for kind in ["walker","runner","brute","armored","berserker","dog","bat","crawler","bloater","boss"]:
		if not d._spawn_one(kind):
			verify(false,"unable to spawn "+kind)
			continue
		var actor = m.enemies.back()
		actor._groan = 100.0
		actor.global_position = p.global_position + Vector3.FORWARD*1.5
		trace.clear()
		lanes.get("calls", []).clear()   # the group around the player is biting; this checks the route alone
		actor._vocalize()
		if trace.any(func(e):return e[0]=="call_"+kind and e[4]==actor.get_instance_id()): heard += 1
		else: verify(false,"missing call "+kind+" "+str(trace))
		await frames(32)
	verify(heard==10,"infected call routes "+str(heard)+"/10")
	d._end_wave()
	await frames(165)
	verify(trace.any(func(e):return e[0]=="clear"),"wave clear")
	m.ambience.fade_out(0.2)
	await frames(25)
	verify(m.ambience._beds.values().all(func(b): return not b.playing),"map change fade and release")
	print("QA failures=",failures)
