extends RefCounted
## Sound for cutscenes, from the soundbank: ambience loops (wind, dawn birds, night insects, fire, a generator), the
## helicopter's rotor, radio squelch and hiss, and a low tension drone.
const Mix = preload("res://scripts/audio/mix.gd")


## A loop or one-shot by name; null when there is none.
static func stream(sound: String) -> AudioStream:
	return Mix.loop("cine_" + sound) if Mix.has("cine_" + sound) else Mix.take(sound)
