extends RefCounted
## Sound effects. Gunshots and reload foley are real recordings (assets/audio/sfx/, see CREDITS.md there), a
## random take each time; everything else is synthesised here. Synthesised streams are generated once and cached.

static var _streams: Dictionary = {}

const RATE := 22050
## Recorded takes: <name>_0.ogg ... <name>_<count-1>.ogg. Played instead of the synthesised sound of that name.
const SAMPLE_DIR := "res://assets/audio/sfx/"
const SAMPLES := {"shot_pistol": 4, "shot_smg": 5, "shot_rifle": 4, "shot_loud": 4, "shot_ak": 4, "shot_sniper": 4,
		"shot_lever": 3, "shot_shotgun": 4, "shot_suppressed": 4, "mag_out": 2, "mag_in": 2, "bolt": 2}
## Extra level (dB) for recorded takes: a real shot peaks as high as a synthesised one but carries less energy
## (shots default to +4).
const SAMPLE_GAIN := {"shot_suppressed": 8.0, "mag_out": 3.0, "mag_in": 1.0, "bolt": 0.0}
static var _takes: Dictionary = {}


static func play(ctx: Node, sound: String, pos: Vector3, volume_db: float = 0.0, pitch_var: float = 0.07) -> void:
	if ctx == null or not ctx.is_inside_tree():
		return
	var stream := _stream_for(sound)
	if stream == null:
		return
	var root := ctx.get_tree().current_scene
	if root == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = volume_db + _level(sound)
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.unit_size = 14.0
	p.max_distance = 90.0
	p.bus = &"SFX"
	root.add_child(p)
	p.global_position = pos
	p.play()
	p.finished.connect(p.queue_free)


## Close, dry body sounds (footsteps): quieter with distance, no room echo.
static func play_foley(ctx: Node, sound: String, pos: Vector3, volume_db: float = 0.0, pitch_var: float = 0.07) -> void:
	if ctx == null or not ctx.is_inside_tree():
		return
	var stream := _stream_for(sound)
	var root := ctx.get_tree().current_scene
	if stream == null or root == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = volume_db + _level(sound)
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.unit_size = 5.0
	p.max_distance = 30.0
	p.bus = &"Foley" if AudioServer.get_bus_index("Foley") != -1 else &"SFX"
	root.add_child(p)
	p.global_position = pos
	p.play()
	p.finished.connect(p.queue_free)


## Menu / UI sound: not positional, so it is heard wherever the camera is.
static func play_ui(ctx: Node, sound: String, volume_db: float = 0.0, pitch_var: float = 0.0) -> void:
	if ctx == null or not ctx.is_inside_tree():
		return
	var stream := _stream_for(sound)
	if stream == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = volume_db + _level(sound)
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.bus = &"UI" if AudioServer.get_bus_index("UI") != -1 else &"SFX"   # dry: no room echo, compressor or muffle
	p.process_mode = Node.PROCESS_MODE_ALWAYS   # menus run while the game is paused
	ctx.get_tree().root.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


## The recorded takes of `sound` (empty when it has none or the files are missing), loaded once.
static func _takes_of(sound: String) -> Array:
	if not _takes.has(sound):
		var list: Array = []
		for i in int(SAMPLES.get(sound, 0)):
			var path := SAMPLE_DIR + "%s_%d.ogg" % [sound, i]
			if ResourceLoader.exists(path):
				list.append(load(path))
		_takes[sound] = list
	return _takes[sound]


static func _level(sound: String) -> float:
	if _takes_of(sound).is_empty():
		return 0.0
	return float(SAMPLE_GAIN.get(sound, 4.0 if sound.begins_with("shot_") else 0.0))


static func _stream_for(sound: String) -> AudioStream:
	var takes := _takes_of(sound)
	if not takes.is_empty():
		return takes[randi() % takes.size()]
	if sound == "footstep":
		return _footstep_variant()
	if sound == "splash_step":
		return _splash_variant()
	if _streams.has(sound):
		return _streams[sound]
	var s: AudioStreamWAV = null
	match sound:
		"shot_loud", "shot_ak":
			s = _shot(0.6, 14.0, 0.32, 62.0, 1.0)
		"shot_pistol":
			s = _shot(0.4, 22.0, 0.42, 85.0, 0.85)
		"shot_rifle":
			s = _shot(0.5, 18.0, 0.38, 70.0, 0.9)
		"shot_smg":
			s = _shot(0.32, 26.0, 0.45, 95.0, 0.75)
		"shot_sniper", "shot_lever":
			s = _shot(1.1, 9.0, 0.25, 48.0, 1.15)
		"shot_shotgun":
			s = _shot(0.75, 11.0, 0.22, 52.0, 1.1)
		"shot_suppressed":
			s = _suppressed()
		"dry":
			s = _click(0.04, 3200.0, 0.5)
		"mag_out":
			s = _click(0.09, 1400.0, 0.7)
		"mag_in":
			s = _click(0.08, 1900.0, 0.85)
		"bolt":
			s = _double_click()
		"casing":
			s = _tink()
		"hit":
			s = _thud()
		"switch":
			s = _click(0.12, 900.0, 0.5)
		"hitmarker":
			s = _click(0.05, 2600.0, 0.55)
		"kill":
			s = _ding()
		"headshot":
			s = _headshot()
		"flashbang":
			s = _flashbang()
		"tinnitus":
			s = _tinnitus()
		"explosion":
			s = _explosion()
		"heartbeat":
			s = _heartbeat()
		"pin":
			s = _click(0.14, 3400.0, 0.5)
		"groan":
			s = _groan()
		"swipe":
			s = _swipe()
		"knife_swing":
			s = _knife_swing()
		"knife_hit":
			s = _knife_hit()
		"ui_tick":
			s = _ui_tick()
		"pack_tear":
			s = _pack_tear()
		"pack_riser":
			s = _pack_riser()
		"pack_burst":
			s = _pack_burst()
		"card_flip":
			s = _card_flip()
		"reveal_0", "reveal_1", "reveal_2", "reveal_3", "reveal_4", "reveal_5":
			s = _reveal(int(sound.substr(7)))
		"break_wood":
			s = _break(0.55, 0.22, 140.0, 9.0)
		"break_sand":
			s = _break(0.45, 0.05, 70.0, 7.0)
		"break_hard":
			s = _break(0.8, 0.35, 95.0, 5.0)
		"impact_wood":
			s = _knock(0.09, 0.25, 220.0)
		"impact_sand":
			s = _knock(0.07, 0.05, 90.0)
		"impact_hard":
			s = _knock(0.08, 0.5, 520.0)
		"helmet_ping":
			s = _knock(0.22, 0.95, 1350.0)
		"focus_in":
			s = _focus_whoosh(true)
		"focus_out":
			s = _focus_whoosh(false)
	_streams[sound] = s
	return s


static func _to_stream(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	return s


static func _shot(duration: float, decay: float, lp_amount: float, thump_hz: float, gain: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / RATE
		var white := randf() * 2.0 - 1.0
		lp += (white - lp) * lp_amount
		lp2 += (white - lp2) * 0.04
		var crack := white * exp(-t * 110.0) * 0.7
		var body := lp * exp(-t * decay) * 1.3
		var tail := lp2 * exp(-t * 3.5) * 1.4
		var thump := sin(TAU * thump_hz * t * (1.0 - t)) * exp(-t * 24.0) * 0.9
		out[i] = (crack + body + tail + thump) * gain
	return _to_stream(out)


static func _suppressed() -> AudioStreamWAV:
	var n := int(0.28 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var white := randf() * 2.0 - 1.0
		lp += (white - lp) * 0.35
		var hiss := (white - lp) * exp(-t * 38.0) * 0.55
		var puff := lp * exp(-t * 26.0) * 0.6
		var clack := 0.0
		if t > 0.028:
			clack = (randf() * 2.0 - 1.0) * exp(-(t - 0.028) * 160.0) * 0.45
		var thump := sin(TAU * 110.0 * t) * exp(-t * 40.0) * 0.35
		out[i] = hiss + puff + clack + thump
	return _to_stream(out)


## Bullet time: going in, a deep falling swell with a heartbeat-like thump; coming out, a short rising rush.
static func _focus_whoosh(into: bool) -> AudioStreamWAV:
	var dur := 0.9 if into else 0.45
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / dur
		var white := randf() * 2.0 - 1.0
		var cut := lerpf(0.25, 0.02, u) if into else lerpf(0.03, 0.3, u)
		lp += (white - lp) * cut
		var env := sin(PI * minf(u * (1.6 if into else 1.0), 1.0)) * (1.0 - u * 0.4)
		var f := lerpf(140.0, 45.0, u) if into else lerpf(50.0, 120.0, u)
		phase += TAU * f / RATE
		var sub := sin(phase) * (exp(-t * 6.0) if into else env) * 0.8
		out[i] = (lp * 1.6 * env + sub) * 0.8
	return _to_stream(out)


static func _click(duration: float, freq: float, gain: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var tone := sin(TAU * freq * t) * exp(-t * 90.0)
		var noise := (randf() * 2.0 - 1.0) * exp(-t * 140.0)
		out[i] = (tone * 0.6 + noise * 0.5) * gain
	return _to_stream(out)


static func _double_click() -> AudioStreamWAV:
	var n := int(0.22 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for start in [0.0, 0.11]:
			if t >= start:
				var u: float = t - start
				v += (sin(TAU * 1500.0 * u) * 0.5 + (randf() * 2.0 - 1.0) * 0.5) * exp(-u * 120.0)
		out[i] = v * 0.8
	return _to_stream(out)


static func _tink() -> AudioStreamWAV:
	var n := int(0.25 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = (sin(TAU * 4200.0 * t) + sin(TAU * 6100.0 * t) * 0.5) * exp(-t * 28.0) * 0.35
	return _to_stream(out)


static func _groan() -> AudioStreamWAV:
	var d := 1.1
	var n := int(d * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var lp := 0.0
	var lp2 := 0.0
	var base := randf_range(75.0, 105.0)
	for i in n:
		var t := float(i) / RATE
		var f := base * (1.0 - 0.25 * t / d) + sin(TAU * 5.5 * t) * 4.0
		ph += f / RATE
		var saw := 2.0 * fposmod(ph, 1.0) - 1.0
		var src := saw * 0.7 + (randf() * 2.0 - 1.0) * 0.5
		lp += (src - lp) * 0.09
		lp2 += (lp - lp2) * 0.2
		out[i] = (lp2 * 1.8 + (lp - lp2) * 0.6) * sin(PI * t / d)
	return _to_stream(out)


static func _swipe() -> AudioStreamWAV:
	var n := int(0.28 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * (0.05 + 0.4 * t / 0.28)
		out[i] = lp * sin(PI * t / 0.28) * 1.6
	return _to_stream(out)


# ---------------------------------------------------------------- knives

## A thin, fast whoosh: band-passed air rising then falling, plus a faint
## metallic ring off the blade.
static func _knife_swing() -> AudioStreamWAV:
	var d := 0.24
	var n := int(d * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var hp := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / d
		var w := randf() * 2.0 - 1.0
		lp += (w - lp) * (0.12 + 0.55 * sin(PI * u))
		hp = lp - hp * 0.6
		var env := pow(sin(PI * clampf(u * 1.25, 0.0, 1.0)), 1.6)
		out[i] = (hp * 0.9 + sin(TAU * 3100.0 * t) * 0.04 * exp(-t * 18.0)) * env
	return _to_stream(out)


## Blade into a body: a wet, dull thud with a short tearing tail.
static func _knife_hit() -> AudioStreamWAV:
	var d := 0.22
	var n := int(d * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.18
		var thud := sin(TAU * (95.0 + 60.0 * exp(-t * 40.0)) * t) * exp(-t * 26.0)
		out[i] = (thud * 0.9 + lp * 1.4 * exp(-t * 14.0)) * 0.55
	return _to_stream(out)


# ---------------------------------------------------------------- supply packs

static func _ui_tick() -> AudioStreamWAV:
	var n := int(0.05 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = sin(TAU * 2200.0 * t) * exp(-t * 120.0) * 0.45
	return _to_stream(out)


## Foil wrapper torn open: crackly bursts of high noise, getting louder.
static func _pack_tear() -> AudioStreamWAV:
	var d := 0.55
	var n := int(d * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var hp := 0.0
	var prev := 0.0
	var grain := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := randf() * 2.0 - 1.0
		hp = w - prev
		prev = w
		if randf() < 0.004:
			grain = 1.0
		grain *= 0.993
		var env := smoothstep(0.0, 0.05, t) * (0.4 + 0.6 * t / d) * (1.0 - smoothstep(d - 0.06, d, t))
		out[i] = hp * (0.25 + grain * 0.75) * env * 0.45
	return _to_stream(out)


## Tension while the pack opens: a rising tone with a swelling noise wash.
static func _pack_riser() -> AudioStreamWAV:
	var d := 1.35
	var n := int(d * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / d
		ph += TAU * (180.0 + 520.0 * u * u) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * (0.02 + 0.3 * u)
		var env := u * u * (1.0 - smoothstep(0.96, 1.0, u))
		out[i] = (sin(ph) * 0.25 + sin(ph * 1.5) * 0.12 + lp * 0.5) * env
	return _to_stream(out)


## The pack bursts open: a soft boom plus a sparkle.
static func _pack_burst() -> AudioStreamWAV:
	var d := 0.9
	var n := int(d * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.08
		var boom := sin(TAU * (60.0 + 80.0 * exp(-t * 18.0)) * t) * exp(-t * 7.0)
		var sparkle := 0.0
		for k in 3:
			sparkle += sin(TAU * (2093.0 * (1.0 + k * 0.5)) * t) * exp(-t * (6.0 + k * 3.0))
		out[i] = boom * 0.7 + lp * exp(-t * 9.0) * 0.9 + sparkle * 0.08
	return _to_stream(out)


## A card snapped over: short swish into a papery click.
static func _card_flip() -> AudioStreamWAV:
	var d := 0.16
	var n := int(d * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.35
		var swish := lp * sin(PI * clampf(t / 0.1, 0.0, 1.0)) * 0.5
		var click := (randf() * 2.0 - 1.0) * exp(-maxf(t - 0.1, 0.0) * 300.0) * (1.0 if t > 0.1 else 0.0)
		out[i] = swish + click * 0.6
	return _to_stream(out)


## Rarity sting: more notes, higher and longer as the rarity goes up.
## 0 common (one soft note) .. 5 mythic (a full arpeggio over a low swell).
static func _reveal(r: int) -> AudioStreamWAV:
	var scale := [523.25, 659.25, 783.99, 1046.5, 1318.5, 1568.0]
	var notes := clampi(r + 1, 1, 6)
	var d := 0.45 + r * 0.22
	var n := int(d * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var step := 0.075
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for k in notes:
			var t0 := k * step
			if t < t0:
				continue
			var tk := t - t0
			var f: float = scale[k] * (0.5 if r == 0 else 1.0)
			v += (sin(TAU * f * tk) + 0.3 * sin(TAU * f * 2.0 * tk)) * exp(-tk * (7.0 - r * 0.8)) * 0.22
		if r >= 3:   # warm swell under epic and up
			v += sin(TAU * 130.81 * t) * sin(PI * clampf(t / d, 0.0, 1.0)) * 0.12 * (r - 2)
		if r == 5:   # mythic shimmer
			v += sin(TAU * 2637.0 * t + sin(TAU * 7.0 * t) * 2.0) * exp(-t * 2.5) * 0.06
		out[i] = v
	return _to_stream(out)


static func _thud() -> AudioStreamWAV:
	var n := int(0.18 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * 0.15
		out[i] = (sin(TAU * 90.0 * t) * 0.8 + lp * 1.5) * exp(-t * 30.0)
	return _to_stream(out)


## Splintering / collapsing prop: noise crackle bursts over a low thump.
static func _break(duration: float, bright: float, thump_hz: float, decay: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var crackle := 0.0
	for i in n:
		var t := float(i) / RATE
		var white := randf() * 2.0 - 1.0
		lp += (white - lp) * bright
		if randf() < 0.004:
			crackle = 1.0
		crackle *= 0.995
		var thump := sin(TAU * thump_hz * t * (1.0 - t * 0.6)) * exp(-t * 18.0)
		out[i] = tanh((lp * (0.6 + crackle * 1.4) * exp(-t * decay) * 1.6 + thump * 0.9) * 1.2)
	return _to_stream(out)


## Bullet striking a prop.
static func _knock(duration: float, bright: float, hz: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp += ((randf() * 2.0 - 1.0) - lp) * bright
		out[i] = (lp * 1.4 + sin(TAU * hz * t) * 0.6) * exp(-t * 45.0)
	return _to_stream(out)


static func _ding() -> AudioStreamWAV:
	var n := int(0.35 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = (sin(TAU * 1320.0 * t) * 0.5 + sin(TAU * 1980.0 * t) * 0.25) * exp(-t * 11.0) * 0.6
	return _to_stream(out)


## Headshot: a bright metallic crack on top of a short high ping.
static func _headshot() -> AudioStreamWAV:
	var n := int(0.3 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var crack := (randf() * 2.0 - 1.0) * exp(-t * 220.0) * 0.7
		var ping := (sin(TAU * 2900.0 * t) * 0.6 + sin(TAU * 4350.0 * t) * 0.35) * exp(-t * 18.0)
		out[i] = (crack + ping) * 0.55
	return _to_stream(out)


## Flashbang: a hard, bright crack (much sharper and shorter than a frag).
static func _flashbang() -> AudioStreamWAV:
	var n := int(0.9 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := randf() * 2.0 - 1.0
		lp += (noise - lp) * 0.35
		var crack := noise * exp(-t * 38.0)
		var body := lp * exp(-t * 7.0) * 0.8
		out[i] = clampf((crack + body) * 1.1, -1.0, 1.0)
	return _to_stream(out)


## Ear ringing after being flashed.
static func _tinnitus() -> AudioStreamWAV:
	var n := int(3.5 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var env := minf(t * 8.0, 1.0) * exp(-t * 0.9)
		out[i] = (sin(TAU * 3520.0 * t) + sin(TAU * 3540.0 * t) * 0.5) * env * 0.12
	return _to_stream(out)


static func _explosion() -> AudioStreamWAV:
	var n := int(2.2 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var white := randf() * 2.0 - 1.0
		lp += (white - lp) * 0.12
		lp2 += (white - lp2) * 0.02
		ph += (35.0 + 70.0 * exp(-t * 6.0)) / RATE
		var boom := sin(TAU * ph) * exp(-t * 3.0) * 1.1
		var crack := white * exp(-t * 40.0) * 0.8
		var body := lp * exp(-t * 4.0) * 1.4
		var rumble := lp2 * exp(-t * 1.2) * 2.2
		out[i] = tanh((boom + crack + body + rumble) * 1.3)
	return _to_stream(out)


## Boot on forest ground: soft heel thud, a lighter toe-off, gritty crunch of
## dirt / needles and a little grass rustle. No tonal component (a sine
## "thump" reads as a cartoon boop). Several takes, picked at random, so a
## run never machine-guns the same sample.
const STEP_VARIANTS := 8
static var _steps: Array = []
const SPLASH_VARIANTS := 6
static var _splashes: Array = []


static func _footstep_variant() -> AudioStreamWAV:
	if _steps.is_empty():
		for v in STEP_VARIANTS:
			_steps.append(_footstep(v))
	return _steps[randi() % _steps.size()]


static func _footstep(variant: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9100 + variant
	var n := int(0.3 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var toe_t := rng.randf_range(0.055, 0.1)      # heel -> toe roll
	var toe_gain := rng.randf_range(0.35, 0.6)
	var heel_gain := rng.randf_range(0.8, 1.0)
	var grit_amt := rng.randf_range(0.5, 1.0)
	var rustle_amt := rng.randf_range(0.15, 0.4)
	var body_lp := rng.randf_range(0.035, 0.06)    # weight of the thud
	var lp_body := 0.0
	var lp_mid := 0.0
	var bp_a := 0.0
	var bp_b := 0.0
	var hp_prev := 0.0
	var hp := 0.0
	for i in n:
		var t := float(i) / RATE
		var white := rng.randf() * 2.0 - 1.0
		# impacts: short soft-attack envelopes (no click)
		var heel := heel_gain * smoothstep(0.0, 0.004, t) * exp(-t * 32.0)
		var tt := t - toe_t
		var toe := 0.0 if tt < 0.0 else toe_gain * smoothstep(0.0, 0.006, tt) * exp(-tt * 40.0)
		var impact := heel + toe
		# low thud: heavily low-passed noise
		lp_body += (white - lp_body) * body_lp
		lp_mid += (white - lp_mid) * 0.22
		var thud := lp_body * 5.5 * impact + lp_mid * 0.9 * impact
		# grit / needle crunch: sparse crackles band-passed to ~1-4 kHz
		var dens := exp(-t * 18.0) * grit_amt
		if tt >= 0.0:
			dens += 0.6 * exp(-tt * 22.0) * grit_amt
		var crackle := rng.randf_range(-1.0, 1.0) if rng.randf() < 0.09 * dens else 0.0
		bp_a += (crackle - bp_a) * 0.55
		bp_b += (bp_a - bp_b) * 0.12
		var grit := (bp_a - bp_b) * 1.6
		# grass / leaf rustle: high-passed noise with a slower tail
		hp = 0.86 * (hp + white - hp_prev)
		hp_prev = white
		var rustle := hp * rustle_amt * smoothstep(0.0, 0.02, t) * exp(-t * 11.0) * 0.35
		out[i] = tanh((thud + grit + rustle) * 1.1) * 0.9
	# fade to silence at the end
	var fade := int(0.03 * RATE)
	for i in fade:
		out[n - 1 - i] *= float(i) / fade
	return _to_stream(out)


static func _heartbeat() -> AudioStreamWAV:
	var n := int(0.5 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for st in [0.0, 0.17]:
			if t >= st:
				var u: float = t - st
				v += sin(TAU * 52.0 * u) * exp(-u * 22.0) * (1.0 if st == 0.0 else 0.7)
		out[i] = v * 0.9
	return _to_stream(out)


static func _splash_variant() -> AudioStreamWAV:
	if _splashes.is_empty():
		for v in SPLASH_VARIANTS:
			_splashes.append(_splash(v))
	return _splashes[randi() % _splashes.size()]


## A foot going into shallow water: a soft slap as it breaks the surface, a
## slosh of displaced water, a few rising bubble "bloops" and a spray hiss.
static func _splash(variant: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7300 + variant
	var n := int(0.55 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	# bubbles: start time, start pitch, pitch rise, gain, decay
	var bubbles: Array = []
	for b in rng.randi_range(4, 7):
		bubbles.append([rng.randf_range(0.02, 0.26), rng.randf_range(380.0, 900.0), rng.randf_range(900.0, 2600.0),
				rng.randf_range(0.12, 0.3), rng.randf_range(28.0, 55.0)])
	var slosh_t := rng.randf_range(0.07, 0.12)
	var lp_slap := 0.0
	var lp_slosh := 0.0
	var lp_slosh2 := 0.0
	var hp := 0.0
	var hp_prev := 0.0
	for i in n:
		var t := float(i) / RATE
		var white := rng.randf() * 2.0 - 1.0
		# slap: a short low-passed burst as the foot breaks the surface
		lp_slap += (white - lp_slap) * 0.25
		var slap := lp_slap * 2.4 * smoothstep(0.0, 0.003, t) * exp(-t * 45.0)
		# slosh: darker, slower body of water moving away, swelling after the slap
		lp_slosh += (white - lp_slosh) * 0.06
		lp_slosh2 += (lp_slosh - lp_slosh2) * 0.18
		var st := t - slosh_t
		var slosh := 0.0 if st < 0.0 else lp_slosh2 * 9.0 * smoothstep(0.0, 0.04, st) * exp(-st * 9.0)
		# bubbles: decaying sines that glide up in pitch
		var bub := 0.0
		for b in bubbles:
			var bt: float = t - b[0]
			if bt > 0.0 and bt < 0.2:
				# phase of a sine whose pitch rises linearly from b[1] at rate b[2]
				bub += sin(TAU * (b[1] * bt + 0.5 * b[2] * bt * bt)) * b[3] * exp(-bt * b[4]) * smoothstep(0.0, 0.002, bt)
		# spray: bright hiss that rides on the slap
		hp = 0.9 * (hp + white - hp_prev)
		hp_prev = white
		var spray := hp * 0.22 * smoothstep(0.0, 0.004, t) * exp(-t * 16.0)
		out[i] = tanh((slap + slosh + bub + spray) * 1.2) * 0.85
	var fade := int(0.04 * RATE)
	for i in fade:
		out[n - 1 - i] *= float(i) / fade
	return _to_stream(out)
