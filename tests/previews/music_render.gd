extends SceneTree
## Decode one cycle of each stereo stem and check levels and seam.
## godot --headless --path . -s res://tests/previews/music_render.gd -- <out_dir>
const Music = preload("res://scripts/audio/music.gd")
func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else "user://"
	var m = Music.new()
	root.add_child(m)
	var rate := roundi(AudioServer.get_mix_rate())
	var failures := 0
	for pair in [["calm",m._amb.stream],["combat",m._cmb.stream]]:
		var st: AudioStreamOggVorbis = pair[1]
		var reader := st.instantiate_playback()
		reader.start()
		var n := roundi(st.get_length()*rate)
		var data := PackedByteArray()
		data.resize(n*4)
		var peak := 0.0
		var energy := 0.0
		var first := Vector2.ZERO
		var last := Vector2.ZERO
		for base in range(0,n,4096):
			var block := reader.mix_audio(1.0,mini(4096,n-base))
			for i in block.size():
				var v := block[i]
				if base+i==0: first = v
				last = v
				peak = maxf(peak,maxf(absf(v.x),absf(v.y)))
				energy += v.length_squared()
				data.encode_s16((base+i)*4,clampi(roundi(v.x*32767),-32768,32767))
				data.encode_s16((base+i)*4+2,clampi(roundi(v.y*32767),-32768,32767))
		reader.stop()
		print("[music] %s %.1f s peak %.3f RMS %.3f seam %.4f" % [pair[0],st.get_length(),peak,sqrt(energy/(2*n)),first.distance_to(last)])
		var wave := AudioStreamWAV.new()
		wave.mix_rate = rate
		wave.stereo = true
		wave.format = AudioStreamWAV.FORMAT_16_BITS
		wave.data = data
		if peak >= 1 or peak < 0.01 or wave.save_to_wav(out+"/tectica_"+pair[0]+".wav") != OK: failures += 1
	m.stop_loops()
	await create_timer(0.15).timeout
	quit(failures)
