# TECTICA audio bank

The 48-second D minor score (dusk and pulse), all five 24-second stereo beds, creature calls, interface notes, air, cloth, contact sounds and melee sweeps were synthesized for this project. The source is tools/audio/build_soundbank.py. These original parts contain no third-party music, voice, sample packs or downloaded models. They are supplied as project source and assets. No independent license is asserted on behalf of the owner.

The fictional shot variants combine new synthesis with reprocessed transients from the project's existing assets/audio/sfx/shot_*.ogg. The original recordings come from Still North Media, [The Free Firearm Sound Library](https://opengameart.org/content/the-free-firearm-sound-library), CC0. The in-game magazine and bolt events still use Joaken's [Gun reload sounds](https://opengameart.org/content/gun-reload-sounds), CC0, from assets/audio/sfx. See [the original preprocessing credits](../assets/audio/sfx/CREDITS.md). The license descriptions follow the project's included credits. No new external audio was downloaded.

Existing procedural effects in scripts/fx/sfx.gd and scripts/cinematics/cine_audio.gd continue to provide tactical alerts, prop breaks, radio effects, pack reveals and cutscene loops. The additional launcher cue is synthesized in scripts/fx/sfx.gd.

## Rebuild

From the Godot project root, run `py tools/audio/build_soundbank.py` with Python, NumPy, SciPy and FFmpeg with libvorbis on PATH. Reimport soundbank in Godot 4.7. The game uses committed-source formats WAV and Ogg Vorbis and requires no generator at runtime. The proof flag only builds a subset for development. It does not clear any existing resources.

The generator seeds each source separately. Normal and soft sets each have three variations for every non-melee ID, even when the current loadout rules expose only one of those sets. Each infected type has two variations. Short cues use mono PCM at 24 kHz. Stereo loops use Vorbis at 24 kHz. Music and ambience loop flags are enabled by the runtime.
